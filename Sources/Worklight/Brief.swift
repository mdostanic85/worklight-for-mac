import Foundation
import JavaScriptCore

/// Skips a broken element instead of losing the whole brief.
struct Lossy<T: Decodable>: Decodable {
    var items: [T] = []
    init(_ items: [T]) { self.items = items }
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd { if let v = try? c.decode(T.self) { items.append(v) } else { _ = try? c.decode(Skip.self) } }
    }
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
}

struct Link: Codable, Hashable { var label: String; var url: String }
struct Explain: Decodable, Hashable {
    var what: String? = nil
    var why: String? = nil
    var `do`: String? = nil
    init(from d: Decoder) throws {
        if let s = try? d.singleValueContainer().decode(String.self) { what = s; return }
        let c = try d.container(keyedBy: K.self)
        what = try? c.decode(String.self, forKey: .what); why = try? c.decode(String.self, forKey: .why); `do` = try? c.decode(String.self, forKey: .do)
    }
    enum K: String, CodingKey { case what, why, `do` }
}

struct Step: Decodable, Hashable {
    var text: String
    var tool: String? = nil
    var url: String? = nil
    var draft: String? = nil
    var done = false
    init(from d: Decoder) throws {
        if let s = try? d.singleValueContainer().decode(String.self) { text = s; return }
        let c = try d.container(keyedBy: K.self)
        text = try c.decode(String.self, forKey: .text)
        tool = try? c.decode(String.self, forKey: .tool); url = try? c.decode(String.self, forKey: .url)
        draft = try? c.decode(String.self, forKey: .draft); done = (try? c.decode(Bool.self, forKey: .done)) ?? false
    }
    enum K: String, CodingKey { case text, tool, url, draft, done }
}

/// A picture of a screen and where to look at it. Without `img` it is only the links. `page` is a document, when there is no design yet.
struct Visual: Decodable, Hashable { var label: String; var img: String?; var proto: String?; var figma: String?; var page: String? = nil
    /// The same screen on staging, when the brief knows the exact address.
    var staging: String? = nil
    /// The part that the small picture shows, in percent of the picture: left, top, width. The large picture is always whole.
    var focus: [Double]? = nil

    /// Where to see it on staging: the exact address from the brief, else the part of the app that the prototype or the Figma file is about.
    /// Only the catalog and the admin have a start page of their own there. For the rest it is the front page, because a guessed address could open nothing.
    var live: String? {
        if let staging { return staging }
        return Config.own ? nil : part // the parts are known only for the first team
    }
    var part: String? {
        let path = proto.flatMap { URL(string: $0)?.path() }, file = figma?.lowercased() ?? ""
        guard path != nil || ["catalog", "/admin"].contains(where: file.contains) else { return nil } // a library is on no screen
        if path?.hasPrefix("/admin") == true || (path == nil && file.contains("/admin")) { return Config.stagingAdmin }
        if path?.hasPrefix("/search") == true || path?.hasSuffix("/catalog") == true || (path == nil && file.contains("catalog")) { return "\(Config.staging)/\(Config.stagingCompany)/content/" }
        return Config.staging
    }
}

/// A card on Today or Week.
struct Card: Decodable, Identifiable {
    struct Basis: Decodable { var type: String?; var note: String?; var ref: String?; var source: [String]? }
    struct Deliverable: Decodable { var type: String; var what: String }
    struct Confirm: Decodable { var kind: String?; var title: String; var text: String? }
    var id: String; var title: String
    var tag: String?; var why: String?; var detail: String?; var when: String?; var context: String?
    var people: [String]?; var next: [Step]?; var steps: [Step]?; var visuals: [Visual]?; var sources: [Link]?
    var link: Link?; var basis: Basis?; var deliverable: Deliverable?; var confirm: Confirm?; var explain: Explain?
    var reason: String { why ?? detail ?? "" }
    var list: [Step] { (next?.isEmpty == false ? next : steps) ?? [] }
}

/// A card on Context: a decision, a check or something for later.
struct Note: Decodable, Identifiable { var id: String; var title: String; var what: String?; var you: String?; var more: String?; var when: String?; var who: String?; var link: Link?; var visuals: [Visual]? = nil }
struct Meeting: Decodable, Hashable {
    /// `status` is what the person answered in the calendar: yes, maybe, no or none.
    struct Guest: Decodable, Hashable { var who: String; var status: String? = nil }
    var time: String; var end: String?; var title: String; var note: String?; var noReply: [String]?; var guests: [Guest]? = nil
}
struct Waiting: Decodable, Hashable { var who: String; var what: String; var since: String?; var explain: String? }
struct Away: Decodable, Hashable {
    var who: String; var when: String; var today: Bool? = nil

    /// The brief says it in `today`. An older brief does not, so then the English words decide: "Today, then 30 Dec to 4 Jan", "Until 5 Jan", "Back on 7 Jan".
    func isAway(on iso: String) -> Bool {
        if let today { return today }
        let day = iso.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3 else { return false }
        let now = day[1] * 100 + day[2], months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        // Around New Year, a month far behind belongs to the next year, and one far ahead to the last one.
        func date(_ d: Substring, _ m: Substring) -> Int { let n = (months.firstIndex(of: String(m.prefix(3))) ?? 0) + 1; return (n < day[1] - 6 ? n + 12 : n > day[1] + 6 ? n - 12 : n) * 100 + (Int(d) ?? 0) }
        let text = when.lowercased().replacing(#/\(.*?\)/#, with: "")
        for (i, part) in text.split(separator: #/, | and | then /#).enumerated() where !part.contains("declined") {
            if part.contains(#/\btoday\b|\bthis (morning|afternoon)\b/#) { return true }
            if let r = part.firstMatch(of: #/(\d{1,2})(?: ([a-z]{3})[a-z]*)? ?(?:to|–|-) ?(\d{1,2}) ([a-z]{3})/#) {
                if date(r.1, r.2 ?? r.4) <= now, now <= date(r.3, r.4) { return true }
            } else if let r = part.firstMatch(of: #/(\d{1,2}) ([a-z]{3})/#) {
                let d = date(r.1, r.2)
                if part.contains("back") { if i == 0 || text.hasPrefix("on leave"), now < d { return true } } else if part.contains("until") { if now <= d { return true } } else if now == d { return true }
            }
        }
        return false
    }
}
struct SourceRead: Decodable, Hashable { var name: String; var ok: Bool; var note: String? }
struct Number: Decodable, Hashable { var label: String; var value: String }

struct Proposal: Decodable, Identifiable {
    struct Callout: Decodable { var title: String; var text: String? }
    struct Result: Decodable, Hashable { var label: String; var url: String?; var when: String?; var note: String? }
    var id: String; var title: String; var layers: [String]?
    var insight: String?; var why: String?; var propose: String?; var verified: String?; var status: String?; var checked: String?
    var steps: [Step]?; var evidence: [Link]?; var numbers: [Number]?; var visuals: [Visual]?; var results: [Result]?
    var callout: Callout?; var explain: Explain?
}
struct Strategy: Decodable { var intro: String?; var items: Lossy<Proposal>? }
struct Daily: Decodable { var meeting: String?; var text: String; var facts: [Link]?; var explain: String? }

struct Brief: Decodable {
    var iso: String; var dateLabel: String; var dateShort: String?; var summary: String?
    var meetings: Lossy<Meeting>?; var top: Lossy<Card>?; var week: Lossy<Card>?; var waiting: Lossy<Waiting>?; var away: Lossy<Away>?
    /// People from the rest of the company. `away` holds only the people of the team.
    var awayCompany: Lossy<Away>?
    var decisions: Lossy<Note>?; var checks: Lossy<Note>?; var later: Lossy<Note>?; var sources: Lossy<SourceRead>?
    var strategy: Strategy?; var daily: Daily?
    func card(_ id: String) -> Card? { ((top?.items ?? []) + (week?.items ?? [])).first { $0.id == id } }
    func note(_ id: String) -> Note? { ((decisions?.items ?? []) + (checks?.items ?? []) + (later?.items ?? [])).first { $0.id == id } }
}

enum BriefFile {
    struct Broken: LocalizedError { var errorDescription: String? }

    /// data.js holds two constants, BRIEF and BRIEF_SR. JavaScriptCore reads them with no access to files or the network.
    static func read(_ url: URL) throws -> (en: Brief, sr: Brief) {
        let source = try String(contentsOf: url, encoding: .utf8)
        let js = JSContext()!
        var problem: String?
        js.exceptionHandler = { _, e in problem = e?.toString() }
        let out = js.evaluateScript(source + "\n;JSON.stringify([BRIEF, typeof BRIEF_SR === 'undefined' ? BRIEF : BRIEF_SR])")
        guard problem == nil, let text = out?.toString(), let data = text.data(using: .utf8) else { throw Broken(errorDescription: problem ?? "The brief could not be read.") }
        let both = try JSONDecoder().decode([Brief].self, from: data)
        guard both.count == 2 else { throw Broken(errorDescription: "The brief has no content.") }
        return (both[0], both[1])
    }

    /// The card, proposal or note exactly as it is in the file, for Claude to read.
    static func raw(card id: String, _ url: URL, sr: Bool = false) -> String? {
        guard let source = try? String(contentsOf: url, encoding: .utf8), let js = JSContext() else { return nil }
        js.setObject(id, forKeyedSubscript: "WANTED" as NSString)
        let v = js.evaluateScript(source + "\n;(B => JSON.stringify([B.top, B.week, B.strategy?.items, B.decisions, B.checks, B.later].flatMap(x => x ?? []).find(x => x.id === WANTED), null, 1))(\(sr ? "typeof BRIEF_SR === 'undefined' ? BRIEF : BRIEF_SR" : "BRIEF"))")
        return v?.isString == true ? v?.toString() : nil
    }

    /// `ALL` is a list of cards. The head is the title and the ticket, the rest is what else the card says.
    static func texts(js source: String) -> [Text] {
        guard let js = JSContext() else { return [] }
        let v = js.evaluateScript(source + """
        ;JSON.stringify(ALL.filter(x => x && x.id).map(x => ({ id: x.id, project: x.project,
          head: [x.title, x.basis?.ref, x.link?.label, x.link?.url].filter(Boolean).join(" \\n "),
          rest: JSON.stringify([x.why, x.detail, x.what, x.you, x.more, x.insight, x.propose, x.basis, x.next, x.steps, x.sources, x.evidence]) })))
        """)
        return (v?.isString == true ? v?.toString() : nil).flatMap { try? JSONDecoder().decode([Text].self, from: Data($0.utf8)) } ?? []
    }
}
