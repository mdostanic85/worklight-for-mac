import SwiftUI

/// One earlier day: the brief as it was at the end of that day. A day without a saved brief only has what was finished on it.
struct PastDay: Identifiable { var iso: String; var en: Brief? = nil; var sr: Brief? = nil; var id: String { iso } }

/// One task on an earlier day, and what became of it since then.
struct PastTask: Identifiable {
    enum Home: Equatable { case today, week, context }
    /// `lost` is a task that nobody marked as finished and that is not in today's brief any more. That is the one to check.
    enum State: Equatable { case finished(String), open(Home), lost }
    var id: String, title: String, card: Card?, note: Note?, record: Finished?, state: State
    /// The steps as they were at the end of that day.
    var steps: [Bool] = []
    /// The steps that the person took off the card.
    var gone = Set<Int>()
    /// Something was done on it that day, also when the whole task was not finished.
    var moved = false
    var work: [LocalState.Work] = []
    /// The day of the brief that the card comes from.
    var from: String?
    func isFinished(on iso: String) -> Bool { state == .finished(iso) }
}

enum History {
    // MARK: files

    /// build.py keeps the brief of every day as out/data-<day>.js.
    static func files(_ folder: URL) -> [String: URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("out"), includingPropertiesForKeys: nil)) ?? []
        return all.reduce(into: [:]) { if let m = $1.lastPathComponent.wholeMatch(of: #/data-(\d{4}-\d{2}-\d{2})\.js/#) { $0[String(m.output.1)] = $1 } }
    }

    // MARK: days

    /// The day that something belongs to. Work after midnight, until 5 in the morning, still belongs to the day before.
    static func day(_ at: String?, zone: TimeZone = .current) -> String? {
        guard let at, at.count >= 10 else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = at.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        guard at.count > 10, let d = f.date(from: at) else { return String(at.prefix(10)) }
        return day(d, zone: zone)
    }
    static func day(_ d: Date, zone: TimeZone = .current) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: d.addingTimeInterval(-5 * 3600))
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    private static let days = (en: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], sr: ["Nedelja", "Ponedeljak", "Utorak", "Sreda", "Četvrtak", "Petak", "Subota"])
    private static let months = (en: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"], sr: ["januar", "februar", "mart", "april", "maj", "jun", "jul", "avgust", "septembar", "oktobar", "novembar", "decembar"])
    private static func parts(_ iso: String) -> (week: Int, day: Int, month: Int, year: Int)? {
        let n = iso.split(separator: "-").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
        guard n.count == 3, (1...12).contains(n[1]), let d = c.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) else { return nil }
        return (c.component(.weekday, from: d) - 1, n[2], n[1] - 1, n[0])
    }
    /// "Friday, 25 December". Another year is named too.
    static func long(_ iso: String, sr: Bool, now: String) -> String {
        guard let p = parts(iso) else { return iso }
        let year = iso.prefix(4) == now.prefix(4) ? "" : sr ? " \(p.year)." : " \(p.year)"
        return sr ? "\(days.sr[p.week]), \(p.day). \(months.sr[p.month])\(year)" : "\(days.en[p.week]), \(p.day) \(months.en[p.month])\(year)"
    }
    /// "25 Dec", inside a sentence.
    static func short(_ iso: String, sr: Bool) -> String { parts(iso).map { sr ? "\($0.day). \(months.sr[$0.month].prefix(3))" : "\($0.day) \(months.en[$0.month].prefix(3))" } ?? iso }

    /// Every day before today that has a brief or something finished, the newest first.
    static func list(_ saved: [PastDay], _ finished: [Finished], _ work: [LocalState.Work], before today: String) -> [String] {
        Set(saved.map(\.iso) + finished.compactMap { day($0.at) } + work.map { day($0.at) }).filter { $0 < today }.sorted(by: >)
    }

    // MARK: tasks

    /// What the day was about: its main tasks, the week's tasks that moved that day, and everything that was finished.
    /// `saved` has the newest day first.
    static func tasks(on iso: String, _ saved: [PastDay], _ finished: [Finished], now: Brief?, _ local: LocalState, sr: Bool) -> [PastTask] {
        let here = saved.first { $0.iso == iso }, before = saved.first { $0.iso < iso }, work = (local.work ?? []).filter { day($0.at) == iso }
        let records = Dictionary(finished.map { ($0.task, $0) }, uniquingKeysWith: { a, _ in a })

        func state(_ id: String) -> PastTask.State {
            if let r = records[id] { return .finished(day(r.at) ?? iso) }
            if now?.top?.items.contains(where: { $0.id == id }) == true { return .open(.today) }
            if now?.week?.items.contains(where: { $0.id == id }) == true { return .open(.week) }
            return now?.note(id) != nil ? .open(.context) : .lost
        }
        /// Ticks follow the English text. A tick from a later day does not count yet.
        func ticks(_ c: Card, on day: String) -> [Bool] {
            c.list.map { s in
                let key = c.id + "|" + s.text, at = local.ticked?[key]
                if let on = local.steps[key], at.map({ History.day($0) <= day }) ?? true { return on }
                return s.done
            }
        }
        func task(_ c: Card, from d: PastDay) -> PastTask {
            let steps = ticks(c, on: iso), was = before?.en?.card(c.id).map { ticks($0, on: before!.iso).filter { $0 }.count }
            let mine = work.filter { $0.card == c.id }, shown = (sr ? d.sr?.card(c.id) : nil) ?? c
            var t = PastTask(id: c.id, title: shown.title, card: shown, note: nil, record: records[c.id], state: state(c.id), steps: steps, moved: !mine.isEmpty || was.map { steps.filter { $0 }.count > $0 } ?? false, work: mine, from: d.iso)
            t.gone = Set(c.list.indices.filter { local.removed?[c.id + "|" + c.list[$0].text] != nil })
            return t
        }

        var out: [PastTask] = []
        if let here, let en = here.en {
            out = (en.top?.items ?? []).map { task($0, from: here) }
            out += (en.week?.items ?? []).map { task($0, from: here) }.filter { $0.moved || $0.isFinished(on: iso) }
        }
        // Finished or worked on that day, but not in the brief of that day. An earlier brief may still have the card.
        for r in finished where day(r.at) == iso && !out.contains(where: { $0.id == r.task }) {
            let d = saved.first { $0.iso <= iso && ($0.en?.card(r.task) != nil || $0.en?.note(r.task) != nil) }
            if let d, let c = d.en?.card(r.task) { out.append(task(c, from: d)); continue }
            let n = (sr ? d?.sr : d?.en)?.note(r.task)
            out.append(PastTask(id: r.task, title: n?.title ?? r.title, card: nil, note: n, record: r, state: .finished(iso), work: work.filter { $0.card == r.task }, from: d?.iso))
        }
        for w in work where !out.contains(where: { $0.id == w.card }) {
            out.append(PastTask(id: w.card, title: w.title, card: nil, note: nil, record: records[w.card], state: state(w.card), moved: true, work: work.filter { $0.card == w.card }))
        }
        // Finished first, then what moved, then the rest. The order of the brief stays inside each group.
        func rank(_ t: PastTask) -> Int { t.isFinished(on: iso) ? 0 : t.moved ? 1 : 2 }
        return out.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// What was made that day for the Strategy proposals. The newest brief that knows a proposal has its whole list.
    static func results(on iso: String, _ briefs: [(en: Brief, sr: Brief)], sr: Bool) -> [Proposal.Result] {
        var seen = Set<String>(), out: [Proposal.Result] = []
        let want = short(iso, sr: false)
        for b in briefs {
            for p in b.en.strategy?.items?.items ?? [] {
                guard let all = p.results, !all.isEmpty, seen.insert(p.id).inserted else { continue }
                let shown = sr ? b.sr.strategy?.items?.items.first { $0.id == p.id }?.results ?? all : all
                for (i, r) in all.enumerated() where r.when?.firstMatch(of: #/\d{1,2} [A-Z][a-z]{2}/#).map({ String($0.output) }) == want { out.append(shown.count == all.count ? shown[i] : r) }
            }
        }
        return out
    }
}

extension Store {
    /// Reads the saved days in the background. Only new and changed files are read again.
    func loadHistory() {
        let files = History.files(Config.folder).filter { $0.key < localDay() }
        func stamp(_ u: URL) -> Date { (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast }
        let want = files.mapValues { ($0, stamp($0)) }.filter { pastStamps[$0.key] != $0.value.1 }, gone = Set(pastStamps.keys).subtracting(files.keys)
        guard !want.isEmpty || !gone.isEmpty else { pastReady = true; return }
        for (k, v) in want { pastStamps[k] = v.1 }
        for k in gone { pastStamps[k] = nil }
        Task.detached(priority: .userInitiated) {
            // A day that cannot be read keeps its place in the list, with what is known from the finished work.
            let read = want.sorted { $0.key > $1.key }.map { k, v in let b = try? BriefFile.read(v.0); return PastDay(iso: k, en: b?.en, sr: b?.sr) }
            await MainActor.run {
                let new = Set(read.map(\.iso)), read = read.map { d in PastDay(iso: d.iso, en: d.en?.adding(self.own.filter { $0.base == nil }, finished: self.finished, day: d.iso, sr: false), sr: d.sr?.adding(self.own.filter { $0.base == nil }, finished: self.finished, day: d.iso, sr: true)) }
                self.past = (self.past.filter { !new.contains($0.iso) && !gone.contains($0.iso) } + read).sorted { $0.iso > $1.iso }
                self.pastReady = true
            }
        }
    }

    var pastDays: [String] { History.list(past, finished, local.work ?? [], before: localDay()) }
    /// The day that is open now: the chosen one, or else the newest.
    var shownDay: String? { let l = pastDays; return l.first { $0 == pastDay } ?? l.first }
    func pastTasks(_ iso: String) -> [PastTask] { History.tasks(on: iso, past, finished, now: en, local, sr: sr).filter { inView($0) } }
    func pastResults(_ iso: String) -> [Proposal.Result] {
        let now = en.flatMap { e in srBrief.map { [(en: e, sr: $0)] } } ?? []
        return History.results(on: iso, now + past.compactMap { d in d.en.flatMap { e in d.sr.map { (en: e, sr: $0) } } }, sr: sr)
    }

    /// The card or the note as an earlier brief had it. Today's brief does not know every old task.
    func earlier(_ id: String) -> (card: Card?, note: Note?) {
        for d in past { if let c = d.en?.card(id) { return (c, nil) }; if let n = d.en?.note(id) { return (nil, n) } }
        return (nil, nil)
    }

    /// Goes from an old task to the same task as it is now.
    func openNow(_ t: PastTask) {
        guard case .open(let home) = t.state else { return }
        if home != .context { return openCard(from: t.id) }
        withAnimation(.morph) {
            noteTab = NoteTab.allCases.first { notes($0).contains { $0.id == t.id } } ?? .decisions
            openNote = t.id; page = .context; light += 1
        }
    }

    /// Asks in the chat if an old task is really finished. Claude gets the whole old card with the question.
    func check(_ t: PastTask) {
        guard !chat.working else { return }
        let when = t.from.map { L(", from the brief of \(History.short($0, sr: false))", ", iz briefa od \(History.short($0, sr: true))") } ?? ""
        let raw = t.from.flatMap { rawCard(t.id, Config.folder.appendingPathComponent("out/data-\($0).js")) }
        let about = [raw, t.record.flatMap { try? JSONEncoder().encode($0) }.map { "Marked as finished: " + String(decoding: $0, as: UTF8.self) }].compactMap { $0 }.joined(separator: "\n")
        chat.show(.full)
        chat.ask(L("Check in the sources if this is really finished: \(t.title)\(when). What is still open?", "Proveri u izvorima da li je ovo stvarno završeno: \(t.title)\(when). Šta je još otvoreno?"), about: about.isEmpty ? nil : "<task>\n\(about)\n</task>")
    }

    /// What Claude did on a task stays for the history, also after the app quits.
    func remember(_ id: String, _ title: String, _ r: TaskWork.Result) {
        guard Self.source(id) == nil, !r.summary.isEmpty else { return }
        local.work = Array(((local.work ?? []) + [.init(card: id, title: title, at: Date(), done: r.done, summary: r.summary, links: r.allLinks)]).suffix(500))
        local.save()
    }
}
