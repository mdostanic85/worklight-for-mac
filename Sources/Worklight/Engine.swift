import Foundation
import JavaScriptCore

/// What the skill's Python scripts do on the first Mac, for everybody else: the folder, the rules, the check of a new brief and its copy for the history.
enum Engine {
    static let rules = ["brief-prompt.md", "jira-ticket-prompt.md"]

    /// The folder of the brief, with the rules of this version of the app. The brief itself is never touched.
    static func prepare() {
        guard Config.own else { return }
        let f = Config.folder, fm = FileManager.default
        try? fm.createDirectory(at: f.appendingPathComponent("out/img"), withIntermediateDirectories: true)
        for r in rules { if let d = try? Data(contentsOf: Config.resources.appendingPathComponent("rules/" + r)) { try? d.write(to: f.appendingPathComponent(r), options: .atomic) } }
    }

    /// Everything that is wrong with the brief, in words that Claude can work with. Nothing means it is good.
    static func problems(_ file: URL, today: String?, finished: [Finished], sources: [String]) -> [String] {
        guard let source = try? String(contentsOf: file, encoding: .utf8) else { return ["data.js does not exist. Write it."] }
        guard let js = JSContext() else { return [] }
        var broken: String?
        js.exceptionHandler = { _, e in broken = e?.toString() }
        js.setObject(finished.map(\.task), forKeyedSubscript: "FINISHED" as NSString)
        js.setObject(sources, forKeyedSubscript: "SOURCES" as NSString)
        js.setObject(today ?? "", forKeyedSubscript: "TODAY" as NSString)
        let v = js.evaluateScript(source + "\n;" + check)
        if let broken { return ["data.js cannot be read: \(broken)"] }
        return (v?.toArray() as? [String]) ?? []
    }

    private static let check = #"""
    (() => { const E = BRIEF, bad = [], seen = new Set();
      const need = (o, ks, n) => ks.forEach(k => { if (o[k] === undefined || o[k] === '' || o[k] === null) bad.push(n + ' has no ' + k) });
      need(E, ['iso', 'dateLabel', 'summary', 'meetings', 'top', 'week', 'waiting', 'away', 'decisions', 'checks', 'later', 'sources', 'daily'], 'BRIEF');
      if (TODAY && E.iso !== TODAY) bad.push('iso is ' + E.iso + ', but today is ' + TODAY);
      for (const k of ['meetings', 'top', 'week', 'waiting', 'away', 'decisions', 'checks', 'later', 'sources']) if (E[k] !== undefined && !Array.isArray(E[k])) { bad.push(k + ' is not a list'); E[k] = []; }
      const cards = [...(E.top || []), ...(E.week || [])], notes = ['decisions', 'checks', 'later'].flatMap(k => E[k] || []), ideas = (E.strategy || {}).items || [];
      for (const t of cards) { const n = 'The card ' + (t.id || t.title); need(t, ['id', 'title', 'why', 'when', 'people', 'deliverable', 'basis', 'next', 'explain'], n); need(t.explain || {}, ['what', 'why', 'do'], n + ' explain'); for (const s of t.next || []) if (typeof s !== 'string' && !s.text) bad.push(n + ' has a step with no text') }
      for (const x of notes) need(x, ['id', 'title', 'what', 'you', 'when'], 'The item ' + (x.id || x.title));
      for (const x of ideas) need(x, ['id', 'title', 'steps', 'evidence', 'explain'], 'The proposal ' + (x.id || x.title));
      for (const x of [...cards, ...notes, ...ideas]) { if (!x.id) continue; if (!/^[a-z0-9]+(-[a-z0-9]+)+$/.test(x.id)) bad.push('The id ' + x.id + ' must be two or more words with hyphens'); if (seen.has(x.id)) bad.push('The id ' + x.id + ' is used twice'); seen.add(x.id); if (FINISHED.includes(x.id)) bad.push('The card ' + x.id + ' is already finished. Take it out') }
      const names = (E.sources || []).map(s => s.name); for (const s of SOURCES) if (!names.includes(s)) bad.push('sources has no ' + s);
      if (E.daily && !E.daily.text) bad.push('daily has no text');
      const links = JSON.stringify(E).match(/"(?:url|figma|proto|page)":"(?!https:\/\/)[^"]+"/g) || []; if (links.length) bad.push('Links must start with https://: ' + links.slice(0, 3).join(', '));
      return bad.slice(0, 20) })()
    """#

    /// Keeps the brief of each day, so the history can show it.
    static func keepDay(_ file: URL, iso: String) {
        guard iso.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil else { return }
        let to = Config.folder.appendingPathComponent("out/data-\(iso).js")
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: file) { try? d.write(to: to, options: .atomic) }
    }
}

extension Store {
    /// For the runs that write the brief, when there is no script to ask.
    var finishedText: String { finished.isEmpty ? "nothing yet" : finished.prefix(80).map { "\($0.task) (\($0.title), \($0.day))" }.joined(separator: "; ") }

    /// The check of a brief that a run just wrote. Claude gets two chances to repair it.
    func faults(_ job: Job) -> String? {
        guard Config.own, job.writesBrief, job.repairs < 2 else { return nil }
        let p = Engine.problems(Config.folder.appendingPathComponent("data.js"), today: job.kind == .build ? localDay() : nil, finished: finished, sources: job.kind == .build ? Source.mine.map(\.rawValue) : [])
        guard !p.isEmpty else { return nil }
        job.repairs += 1
        RunLog.add(job, "repair", ["said": p])
        return "The app checked data.js and found this:\n" + p.map { "- " + $0 }.joined(separator: "\n") + "\nFix it in data.js, and give the whole structured result again, with everything from before."
    }

    /// Chrome cannot hold a whole server at once.
    private var rounds: String { Profile.current.picked.count > 12 ? " There are many, so open them in rounds of at most 12 together: read them, close all of them but one empty tab, and open the next 12." : "" }
    private func addresses(_ l: [Profile.Chat]) -> String { l.map { "      \($0.url): \($0.kind == .channel ? "#\($0.name)" + ($0.server.map { " in \($0)" } ?? "") : "one-to-one chat with \($0.name)")" }.joined(separator: "\n") }
    /// On the first Mac the rules of the skill name the usual chats. These come on top.
    var alsoPicked: String {
        let l = Profile.current.picked
        return l.isEmpty ? "" : "- \(Config.me) also ticked these chats in the app. Read them in every sync and brief too. They count as allowed, also when another rule names only some chats.\(rounds)\n" + addresses(l) + "\n"
    }

    /// The chats that the person picked. Nothing else on Discord is ever opened.
    var pickedPlaces: String {
        let l = Profile.current.picked
        guard !l.isEmpty else { return "- Discord: the person picked no chat, so do not open Discord." }
        return "- The only Discord chats you may open. \(Config.me) picked them. Never open another one, also not when a link points to it. After you open one, check that its name is the right one before you read.\(rounds)\n" + addresses(l)
    }
}
