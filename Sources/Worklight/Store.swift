import AppKit
import Observation
import SwiftUI
import UserNotifications

enum Page: String, CaseIterable { case today, strategy, context, daily, settings
    static let tabs: [Page] = [.today, .strategy, .context, .daily]
    /// The first page holds Today, Week and History, so it is called Tasks.
    var name: String { self == .today ? "Tasks" : rawValue.capitalized } }

struct Change: Identifiable, Codable { var title: String; var titleSr: String; var detail: String; var detailSr: String; var card: String?; var id: String { title } }

struct Problem: Equatable {
    enum Kind { case limit, signedOut, offline, noClaude, noBrief, source, other }
    var kind: Kind; var title: String; var text: String
}

@MainActor @Observable
final class Store {
    static let shared = Store()

    // the brief
    private(set) var en: Brief?
    private(set) var srBrief: Brief?
    private(set) var finished: [Finished] = []
    private(set) var ownFinished = Set<String>()
    var local = LocalState.load()
    /// The tasks that were made in the chat.
    var own = OwnTask.load()
    var brief: Brief? { sr ? srBrief : en }

    // what is on screen
    var page: Page = .today { didSet { if page != oldValue { openWidget = nil; if oldValue != .settings { pageBefore = oldValue } } } }
    /// Where the gear goes back to.
    @ObservationIgnored var pageBefore: Page = .today
    /// The three views of the first page.
    enum Span { case today, week, history }
    var span = Span.today { didSet { if span != oldValue { openWidget = nil; if span == .history { loadHistory() } } } }
    var week: Bool { get { span == .week } set { span = newValue ? .week : .today } }
    var openCard: String? { didSet { reveal(openCard) } }
    // the history: the saved days, and what is open there
    var past: [PastDay] = []
    var pastReady = false
    @ObservationIgnored var pastStamps: [String: Date] = [:]
    var pastDay: String? { didSet { if pastDay != oldValue { pastCard = nil } } }
    var pastCard: String?
    var noteTab = NoteTab.decisions
    var openNote: String? { didSet { if openNote != oldValue { openWidget = nil }; reveal(openNote) } }
    var openProposal: String? { didSet { if openProposal != oldValue { openWidget = nil }; reveal(openProposal) } }
    /// The card or proposal whose steps are open in a small window. Another card starts closed again.
    var openSteps: String?
    /// The title of the widget that "Show more" opened. The other widgets show only their titles.
    var openWidget: String?
    var tip: GuestTip?
    /// The dropdown that is open now.
    var drop: DropList.Open?
    /// The questions that were closed without an answer. A new one opens by itself again.
    var putAway = Set<String>()
    var toast: String?
    var banner: Banner?
    /// The person stopped a sync a moment ago. The ring says so.
    var syncStopped = false
    var explain: Explanation?
    /// The window with everybody who is away.
    var showAway = false
    /// The window with the Discord chats.
    var showChats = false
    var loading = true
    var noAccess = false
    var discordLogin = false
    var problem: Problem?
    var picture: (list: [Visual], index: Int)?
    var changes: [Change] = []
    var showChanges = false
    var light = 0
    var setupDone = UserDefaults.standard.bool(forKey: "setupDone") { didSet { UserDefaults.standard.set(setupDone, forKey: "setupDone") } }
    var sr = !Config.own && UserDefaults.standard.string(forKey: "lang") == "sr" { didSet { openWidget = nil; UserDefaults.standard.set(sr ? "sr" : "en", forKey: "lang") } }

    let chat = Chat()

    var projects = ProjectBook.load()
    /// The projects that the page shows now, one or more, or nothing for all of them. It changes only the view: the sync and the brief follow the choice in the settings.
    /// It is not saved, so a new day and a new start always show everything.
    var only = Set<String>()
    /// The missing project that the search now looks for.
    @ObservationIgnored var toldProject: String?
    /// Messages that wait for the person or were sent, by the step or the task they belong to.
    @ObservationIgnored var outbox: [String: Outgoing] = [:]
    /// The projects of every card in the brief, by the card's id.
    var projectsOf: [String: Set<String>] = [:]
    var settingsTab = SettingsPage.Tab.general

    // background work
    var jobs: [Job] = []
    var reader: Job? { jobs.first(where: \.writesBrief) }

    /// The work on tasks since the app was opened, also when it is finished. The window shows one of them.
    var works: [String: Job] = [:]
    var openWork: Job?
    var questions: [Job] { jobs.filter { $0.ask != nil } }

    @ObservationIgnored private var stamps: [Date] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var toastTimer: Timer?
    @ObservationIgnored private var scheduled = ""

    func L(_ en: String, _ sr: String) -> String { self.sr ? sr : en }

    // MARK: loading

    /// The first read happens in the background: macOS may ask for access to the Documents folder, and the window must not wait for that.
    func start() {
        Engine.prepare()
        let file = Config.folder.appendingPathComponent("data.js")
        Task.detached {
            #if DEBUG
            if let s = Config.env["WORKLIGHT_SLOW"].flatMap(Double.init) { try? await Task.sleep(for: .seconds(s)) } // like the wait for the Documents question
            #endif
            let first = Swift.Result { try BriefFile.read(file) }
            await MainActor.run {
                if case .failure(let e) = first, [257, 513].contains((e as NSError).code) || ((e as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code == 1 { self.noAccess = true }
                self.reload(animated: true)
                self.openFirst()
                self.watch()
            }
        }
    }

    private func watch() {
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { Store.shared.tick() } }
    }

    private func tick() {
        if stampsNow() != stamps { reload(animated: true) }
        morning()
    }

    private func stampsNow() -> [Date] {
        ["data.js", "finished.json"].map { (try? FileManager.default.attributesOfItem(atPath: Config.folder.appendingPathComponent($0).path)[.modificationDate] as? Date) ?? .distantPast }
    }

    func reload(animated: Bool) {
        stamps = stampsNow()
        let old = en?.iso, r = Record.read()
        withAnimation(animated ? .smooth(duration: 0.28) : nil) {
            do {
                let b = try BriefFile.read(Config.folder.appendingPathComponent("data.js"))
                let mine = ownNow(Config.folder.appendingPathComponent("data.js"))
                en = b.en.adding(mine, finished: r.all, day: max(b.en.iso, localDay()), sr: false); srBrief = b.sr.adding(mine, finished: r.all, day: max(b.en.iso, localDay()), sr: true)
                if problem?.kind == .noBrief { problem = nil }
            } catch {
                if en == nil, !Config.own { problem = noAccess ? Problem(kind: .noBrief, title: L("Worklight may not read your Documents folder", "Worklight ne sme da čita Documents folder"), text: L("Turn it on under Files and Folders, then open Worklight again.", "Uključi ga pod Files and Folders, pa ponovo otvori Worklight.")) : Problem(kind: .noBrief, title: L("The brief was not found", "Brief nije pronađen"), text: L("Choose its folder in Settings.", "Izaberi folder u podešavanjima.")) }
            }
            finished = r.all; ownFinished = r.own
            sortProjects()
            loading = false // together with the data: changed before it, the window can draw itself once without the brief
        }
        if old != en?.iso { only = []; openFirst() }
        if span == .history { loadHistory() }
    }

    func openFirst() {
        openCard = openCards(week: false).first?.id
        openProposal = proposals(.progress).first?.id ?? proposals(.proposed).first?.id
        openNote = notes(.decisions).first?.id
    }

    var today: String { Date().formatted(.iso8601.year().month().day().dateSeparator(.dash)) }
    var isOld: Bool { en.map { $0.iso < localDay() } ?? false }
    func localDay() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }

    // MARK: cards

    func isFinished(_ id: String) -> Bool { finished.contains { $0.task == id } }
    /// Cards that were moved to a later day go to the end of the list.
    /// `all` leaves out the project switcher, for places outside of the page, like the menu bar.
    func cards(week: Bool, all everything: Bool = false) -> [Card] {
        let all = byPriority((week ? brief?.week?.items : brief?.top?.items) ?? []).filter { everything ? wanted($0.id) : inView($0.id) }
        return all.filter { local.checks[$0.id]?.later == nil } + all.filter { local.checks[$0.id]?.later != nil }
    }
    /// The brief already stands in the order of priority. A task from the chat that blocks somebody or has a deadline goes right after the ones like it, not to the end, and never before the main task.
    func byPriority(_ list: [Card]) -> [Card] { Self.byPriority(list, own: isOwn) }
    nonisolated static func byPriority(_ list: [Card], own: (String) -> Bool) -> [Card] {
        func rank(_ c: Card) -> Int { c.tag == "Blocks dev" ? 0 : c.tag == "Deadline" ? 1 : 2 }
        var out = list.filter { !own($0.id) }
        for c in list where own(c.id) { out.insert(c, at: rank(c) == 2 ? out.count : min(out.count, max(1, (out.lastIndex { rank($0) <= rank(c) } ?? 0) + 1))) }
        return out
    }
    func openCards(week: Bool, all: Bool = false) -> [Card] { cards(week: week, all: all).filter { !isFinished($0.id) } }
    func finishedCards(week: Bool, all: Bool = false) -> [Card] { cards(week: week, all: all).filter { isFinished($0.id) } }

    /// A tick follows the English text of the step, as on the web page, so it survives a language switch.
    func stepKey(_ card: String, _ i: Int, proposal: Bool = false) -> String {
        let list = proposal ? (en?.strategy?.items?.items.first { $0.id == card }?.steps ?? []) : (en?.card(card)?.list ?? [])
        return card + "|" + (i < list.count ? list[i].text : "\(i)")
    }
    func stepDone(_ card: String, _ i: Int, _ s: Step, proposal: Bool = false) -> Bool { local.steps[stepKey(card, i, proposal: proposal)] ?? s.done }
    func toggleStep(_ card: String, _ i: Int, _ s: Step, proposal: Bool = false) {
        let now = stepDone(card, i, s, proposal: proposal)
        withAnimation(.snappy(duration: 0.35)) { local.steps[stepKey(card, i, proposal: proposal)] = !now; local.ticked = (local.ticked ?? [:]).merging([stepKey(card, i, proposal: proposal): Date()]) { $1 }; light += 1 }
        local.save()
    }

    // MARK: steps that are not needed

    func stepGone(_ card: String, _ i: Int, proposal: Bool = false) -> Bool { local.removed?[stepKey(card, i, proposal: proposal)] != nil }
    func removeStep(_ card: String, _ i: Int, proposal: Bool = false) {
        withAnimation(.morph) { local.removed = (local.removed ?? [:]).merging([stepKey(card, i, proposal: proposal): Date()]) { $1 } }
        local.save()
    }
    /// Brings back every step that was taken off this card.
    func restoreSteps(_ card: String) {
        withAnimation(.morph) { local.removed = local.removed?.filter { !$0.key.hasPrefix(card + "|") } }
        local.save()
    }
    /// What Claude has to know about the steps when it works on a card or checks it.
    func stepNotes(_ id: String, _ steps: [Step], proposal: Bool, done: String) -> String {
        func list(_ l: [Int]) -> String { l.map { "\($0 + 1)" }.joined(separator: ", ") }
        let gone = steps.indices.filter { stepGone(id, $0, proposal: proposal) }, ticked = steps.indices.filter { !gone.contains($0) && stepDone(id, $0, steps[$0], proposal: proposal) }
        return [ticked.isEmpty ? "" : "\(done): \(list(ticked)).", gone.isEmpty ? "" : "Steps that \(Config.me) removed because they are not needed, so leave them out: \(list(gone))."].filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// For the runs that write the brief, so a removed step does not come back in other words. Two weeks are enough.
    var removedForBrief: String {
        let keys = (local.removed ?? [:]).filter { $0.value > Date().addingTimeInterval(-14 * 86400) }.keys.sorted()
        return keys.isEmpty ? "" : " \(Config.me) removed these steps from their cards because they are not needed. The app hides them. Never write them again, also not in other words or on a new card for the same work. A quick sync leaves the old ones in data.js as they are: " + keys.map { $0.replacingOccurrences(of: "|", with: ": ", range: $0.range(of: "|")) }.joined(separator: "; ") + "."
    }

    func finish(_ id: String, by: String = "you", note: String = "") {
        let old = en?.card(id) == nil && en?.note(id) == nil ? earlier(id) : (nil, nil), c = en?.card(id) ?? old.0, n = en?.note(id) ?? old.1
        guard let title = c?.title ?? n?.title else { return }
        let refs = Record.refs(in: c.map { [$0.title, $0.why, $0.detail, $0.basis?.ref, $0.basis?.note, $0.link?.label, $0.link?.url] } ?? [n?.title, n?.what, n?.link?.label])
        let f = Finished(task: id, kind: c == nil ? "context" : "task", title: title, refs: refs, done: true, by: by, at: ISO8601DateFormatter().string(from: Date()), note: note)
        withAnimation(.spring(response: 0.259, dampingFraction: 0.84)) {
            finished.insert(f, at: 0); ownFinished.insert(id); light += 1
            local.checks[id] = nil
            if openCard == id { openCard = openCards(week: week).first?.id }
            if openNote == id { openNote = nil }
        }
        local.save()
        Task {
            if await Record.add(f) { stamps = stampsNow() } else { reload(animated: true); say(L("Could not save. The card is open again.", "Nije sačuvano. Kartica je opet otvorena.")) }
        }
    }

    func undo(_ id: String) {
        withAnimation(.spring(response: 0.259, dampingFraction: 0.84)) { finished.removeAll { $0.task == id }; ownFinished.remove(id); if en?.card(id) != nil { openCard = id } }
        Task { if await Record.remove(id) { stamps = stampsNow() } else { reload(animated: true) } }
    }

    // MARK: context and strategy

    enum NoteTab: String, CaseIterable { case decisions, checks, later }
    func notes(_ t: NoteTab) -> [Note] { let b = brief; return (t == .decisions ? b?.decisions : t == .checks ? b?.checks : b?.later)?.items.filter { inView($0.id) } ?? [] }

    enum ProposalView: String, CaseIterable { case progress, proposed, done, all }
    func status(_ p: Proposal) -> String { local.proposals[p.id] ?? p.status ?? "proposed" }
    func setStatus(_ p: Proposal, _ s: String) { withAnimation(.smooth(duration: 0.231)) { local.proposals[p.id] = s; light += 1 }; local.save() }
    func proposals(_ v: ProposalView) -> [Proposal] {
        (brief?.strategy?.items?.items ?? []).filter { p in
            guard inView(p.id) else { return false }
            let s = status(p)
            switch v { case .all: return true; case .done: return s == "done"; case .progress: return s == "progress" || s == "accepted"; case .proposed: return s == "proposed" }
        }
    }

    // MARK: background work

    func sync() { read(isOld || en == nil ? .build : .sync) }

    func read(_ kind: Job.Kind) {
        guard reader == nil else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { problem = nil; banner = nil }
        let job = Job(kind, lines: Source.mine.map { .init(id: $0.rawValue, title: $0.rawValue, titleSr: $0.rawValue, mark: .waiting) })
        let folder = Config.folder, data = folder.appendingPathComponent("data.js"), backup = Config.support.appendingPathComponent("data.before.js")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.copyItem(at: data, to: backup)
        let later = local.checks.compactMap { id, c in c.later.map { "\(id) to \($0)" } }.sorted().joined(separator: ", ")
        let moved = later.isEmpty ? "" : " \(Config.me) moved these cards to a later day, so respect that: \(later)."
        let since = (local.lastSync ?? stamps.first ?? Date()).formatted(date: .long, time: .shortened)
        launch(job, prompt: kind == .build ? Prompts.build(moved: moved + ownForBrief + removedForBrief + projectsForBrief, folder: folder) : Prompts.sync(since: since, moved: moved + ownForBrief + removedForBrief + projectsForBrief, open: openItems(), folder: folder), schema: Prompts.syncSchema)
    }

    /// Every step and every waiting item that is still open, numbered, with its link.
    func openItems() -> String {
        guard let b = en else { return "" }
        var lines: [String] = []
        for c in ((b.top?.items ?? []) + (b.week?.items ?? [])).filter({ !isFinished($0.id) && !isOwn($0.id) }) {
            for (i, s) in c.list.enumerated() where !stepDone(c.id, i, s) && !stepGone(c.id, i) { lines.append("card \(c.id), step \(i + 1): \(s.text)" + (s.url.map { " (\($0))" } ?? "")) }
        }
        for w in b.waiting?.items ?? [] { lines.append("waiting on \(w.who): \(w.what)") }
        return lines.enumerated().map { "    [\($0.offset + 1)] \($0.element)" }.joined(separator: "\n").trimmingCharacters(in: .whitespaces)
    }

    func launch(_ job: Job, prompt: String, schema: String) {
        let run = ClaudeRun { _ in }
        // A task can go on after a stop. The end of the earlier process must not end the new one.
        run.onEvent = { [weak self, weak job, weak run] e in if let self, let job, let run, run === job.run { self.handle(e, job) } }
        job.run = run
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { jobs.append(job); light += 1 }
        // macOS slows down apps that are hidden. Not this one while Claude works.
        job.awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Claude is working")
        if Source.mine.contains(.discord), job.kind != .projects { Chrome.ready() }
        run.review = { [weak self, weak job] o in
            guard let job else { return nil }
            if let t = job.task, t.comments != .posting, job.card.flatMap(Self.source) == nil, !job.askedLink, let why = TaskChange.missingLink(o) { job.askedLink = true; RunLog.add(job, "review", ["missing": why]); return why }
            guard !job.openedDiscord, !job.askedDiscord else { return self?.faults(job) }
            job.askedDiscord = true
            RunLog.add(job, "review", ["missing": "Discord was not opened"])
            return "You did not open Discord. Open it now in Chrome, as the rules say, and read the chats and channels that belong to this job. Then do what follows from it, and give the whole structured result again, with everything from before."
        }
        // Always in the brief's folder. The prototype's folder has saved permissions, and they would skip the questions of this app.
        run.start(prompt: prompt, model: Model.current, schema: schema, folder: Config.folder, chrome: true, resume: job.task?.session, notes: job.task == nil)
    }

    func stop(_ job: Job) { job.run?.stop(); end(job); restore(job); if job.task != nil { worked(job, .stopped) } else if job.kind == .send { sentOrNot(job, .stopped) } }

    func stopSync(_ job: Job) { withAnimation(.morph) { syncStopped = true }; stop(job) }

    func end(_ job: Job) { DiscordGate.shared.leave(job.id.uuidString); if let a = job.awake { ProcessInfo.processInfo.endActivity(a); job.awake = nil }; withAnimation(.spring(response: 0.259, dampingFraction: 0.84)) { jobs.removeAll { $0.id == job.id }; light += 1 } }

    /// A stopped or broken sync must not leave a half-written brief.
    private func restore(_ job: Job) {
        guard job.writesBrief else { return }
        let backup = Config.support.appendingPathComponent("data.before.js"), data = Config.folder.appendingPathComponent("data.js")
        if let old = try? Data(contentsOf: backup), old != (try? Data(contentsOf: data)) { try? old.write(to: data, options: .atomic) }
        reload(animated: true)
    }

    private func handle(_ e: ClaudeRun.Event, _ job: Job) {
        guard jobs.contains(where: { $0.id == job.id }) else { return }
        let before = job.steps
        switch e {
        case .started(let model):
            guard Model.version(model).isEmpty else { break }
            job.run?.stop()
            if job.task != nil { worked(job, .failed("wrong-model")) } else { end(job); restore(job); show("wrong-model", job) }
        case .models(let list): Model.learn(list)
        case .discord(let login): job.discordLogin = login
        case .toolStarted(let id, let name, let input):
            RunLog.add(job, name, input)
            if let t = job.task, t.comments == .posting, let c = Self.figmaComment(name, input) { t.calls[id] = c }
            withAnimation(.smooth(duration: 0.231)) {
                if job.card != nil, name.hasPrefix("mcp__") { job.mark("card", .done) }
                if job.writesBrief, ["Edit", "Write"].contains(name) || (input["command"] as? String)?.contains("build.py") == true { job.writing = true }
                if name == "StructuredOutput" { job.mark("decide", .reading) }
                job.toolStarted(id, Source.of(tool: name, input: input))
                job.task?.began(id, name, input)
            }
        case .toolEnded(let id, let failed):
            if let t = job.task, let c = t.calls[id] { if failed { t.calls[id] = nil } else if let i = t.waiting.firstIndex(of: c) { t.waiting.remove(at: i) } }
            withAnimation(.smooth(duration: 0.231)) { job.toolEnded(id, failed: failed); job.task?.ended(id, failed: failed) }
        case .permission(let request, let tool, let input): permission(job, request, tool, input)
        case .limit(let until): job.limit = until
        case .ended(let o): finish(job, o)
        case .session(let id): job.task?.session = id
        case .tabs(let t): job.tabs.merge(t) { $1 }
        case .note(let t): withAnimation(.smooth(duration: 0.231)) { job.task?.said(t) }
        case .textStarted, .text, .textEnded, .answered, .alive, .artifacts: break // only in the chat
        }
        if job.steps != before { light += 1 }
    }

    private func permission(_ job: Job, _ request: String, _ tool: String, _ input: [String: Any], asksFirst: Bool = Config.asksFirst) {
        if job.kind == .send { return sendPermission(job, request, tool, input) }
        if tool == "AskUserQuestion" {
            let q = ClaudeRun.questions(input)
            guard !q.isEmpty else { job.run?.allow(request, input: input); return }
            return ask(job, .init(request: request, input: input, questions: q, permission: false))
        }
        // A run that only looks. Everything else is refused, whatever the settings say.
        if job.onlyLooks, case .ask = Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false) { job.run?.deny(request, "This run only reads. Go on without it."); return }
        if let why = DiscordGate.shared.refuse(job.id.uuidString, tool: tool, input: input) { job.run?.deny(request, why); RunLog.add(job, "discord order", ["said": why]); return }
        // The comments that the person approved with one click, each once and word for word. Nothing else goes out in that run.
        if let t = job.task, t.comments == .posting {
            if let c = Self.figmaComment(tool, input) {
                guard t.waiting.contains(c), t.calls.values.filter({ $0 == c }).count <= 1 else { job.run?.deny(request, "Only the approved comments, word for word, each one once."); return }
                job.run?.allow(request, input: input); return
            }
            if Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false) != .allow { job.run?.deny(request, "Now only the approved comments are posted."); return }
        }
        let leaves = Policy.leaves(tool, input) && !(job.task != nil && Policy.local(tool, input, job.tabs))
        if job.task != nil, Policy.outside(tool, input) { job.run?.deny(request, "\(Config.me) did not choose this folder for changes. \(Config.workFolders.isEmpty ? "Ask for one with AskUserQuestion and the answer \"\(Self.pickFolder)\"." : "Work only in: \(Config.workFolders.joined(separator: ", ")).")"); return }
        switch Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: job.writesBrief) {
        case .allow: job.run?.allow(request, input: input)
        case .deny(let why): job.run?.deny(request, why)
        // Work in the background never waits for a shell command. Claude has other ways to read.
        case .ask where tool == "Bash" && job.task == nil: job.run?.deny(request, "This command is not on the list, and \(Config.me) is not asked about commands. Use Read with offset and limit, or Grep, or go on without it.")
        case .ask where leaves && job.task == nil: job.run?.deny(request, "Nothing is sent, posted or clicked in this run. Only read.")
        case .ask where !asksFirst && !leaves: job.run?.allow(request, input: input)
        case .ask where job.task?.mayEdit == true && Policy.isPrototypeEdit(tool, input): job.run?.allow(request, input: input)
        case .ask(let what):
            var q = leaves ? Question(text: L("Check it before it goes out", "Proveri pre nego što ode"), options: [.init(label: L("Approve", "Odobri"), detail: ""), .init(label: L("Keep it as a draft", "Ostavi kao draft"), detail: L("Nothing is sent", "Ništa se ne šalje"))]) : Question(text: L("May Claude do this?", "Sme li Claude ovo da uradi?"), options: [.init(label: L("Allow once", "Dozvoli jednom"), detail: ""), .init(label: L("Do not allow", "Ne dozvoli"), detail: L("Claude goes on without it", "Claude nastavlja bez toga"))])
            if job.task != nil, Policy.isPrototypeEdit(tool, input) { q.options.insert(.init(label: allowEdits, detail: L("Only files in the prototype, only for this task", "Samo fajlovi u prototipu, samo za ovaj task")), at: 1) }
            var a = Job.Ask(request: request, input: input, questions: [q], permission: true)
            a.answers["what"] = what
            // the person sees in plain words what it is, and under it exactly what Claude would do.
            if !tool.contains("claude-in-chrome"), tool != "Bash", let w = TaskWork.words(tool, input) { a.answers["what"] = sr ? w.sr : w.en }
            if tool == "Bash" { a.answers["what"] = L("Runs a command", "Pokreće komandu") }
            if leaves, let k = Policy.textKey(tool, input) { a.edit = Policy.text(input, k) }
            a.answers["details"] = TaskWork.details(a.edit == nil ? input : Policy.with(input, Policy.textKey(tool, input)!, ""))
            if leaves { a.answers["leaves"] = "yes"; a.answers["place"] = Policy.place(input) }
            ask(job, a)
        }
    }

    #if DEBUG
    func permissionForTest(_ job: Job) { permission(job, "r", "Edit", ["file_path": Config.prototypeFolder + "/src/App.tsx", "old_string": "<Button>Save</Button>", "new_string": (1...14).map { "<Line n={\($0)} />" }.joined(separator: "\n")], asksFirst: true) }
    /// A comment that Claude wants to post, with the questions off.
    func sendForTest(_ job: Job) { permission(job, "s", "mcp__claude_ai_Atlassian_MCP__addOrEditJiraIssueComment", ["issueIdOrKey": "ABC-12", "commentBody": (1...14).map { "Line \($0) of the comment for Ana." }.joined(separator: "\n")], asksFirst: false) }
    #endif

    private func ask(_ job: Job, _ a: Job.Ask) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { job.asks.append(a); light += 1 }
        // The question of a task stands in the window of that task, so the window opens by itself. It never takes the place of another one.
        if job.task != nil, openWork == nil { showWork(job) }
        notify(L("Claude needs your answer", "Claude čeka tvoj odgovor"), a.permission ? (a.answers["what"] ?? "") : a.current.text)
    }

    /// The person's answer goes back to Claude word for word.
    func answer(_ job: Job, _ text: String) {
        guard var a = job.ask else { return }
        if a.permission {
            if text == allowEdits { job.task?.mayEdit = true }
            let yes = text == a.current.options[0].label || text == allowEdits
            job.task?.answered(yes ? L("You allowed", "Dozvoljeno") : L("You did not allow", "Nije dozvoljeno"), a.answers["what"] ?? "")
            var input = a.input
            if let t = a.edit, let k = Policy.textKey("mcp__", input) { input = Policy.with(input, k, t) }
            if yes { job.run?.allow(a.request, input: input) } else { job.run?.deny(a.request, Policy.no(a.answers["leaves"] != nil)) }
        } else {
            var text = text
            if Config.own, text == Self.pickFolder { guard let f = addFolder() else { return }; text = "I chose the folder \(f.path). You may change files there." }
            a.answers[a.current.text] = text
            job.task?.answered(a.current.headline, text)
            if a.index + 1 < a.questions.count { a.index += 1; a.pick = []; a.own = ""; withAnimation(.spring(response: 0.231, dampingFraction: 0.84)) { job.asks[0] = a }; return }
            var input = a.input; input["answers"] = a.answers
            job.run?.allow(a.request, input: input)
        }
        withAnimation(.spring(response: 0.259, dampingFraction: 0.84)) { _ = job.asks.removeFirst(); light += 1 }
    }

    private func finish(_ job: Job, _ outcome: ClaudeRun.Outcome) {
        if job.task != nil { return worked(job, outcome) }
        if case .check(let id) = job.kind { return checked(job, id, outcome) }
        if job.kind == .projects { return foundProjects(job, outcome) }
        if job.kind == .send { return sentOrNot(job, outcome) }
        switch outcome {
        case .stopped: end(job); restore(job)
        case .failed(let why): end(job); restore(job); show(why, job)
        case .done(let o, _):
            RunLog.add(job, "result", o)
            Task {
                // The same check as the skill: a brief that does not pass is not kept.
                let file = Config.folder.appendingPathComponent("data.js")
                let ok = Config.own ? (code: Int32(Engine.problems(file, today: nil, finished: [], sources: []).isEmpty ? 0 : 1), out: "") : await Shell.run("python3", ["-I", "build.py", "--page"], in: Config.folder)
                let readable = (try? BriefFile.read(Config.folder.appendingPathComponent("data.js"))) != nil
                guard ok.code == 0, readable else {
                    end(job); restore(job)
                    problem = Problem(kind: .other, title: L("The sync did not finish", "Sinhronizacija nije završena"), text: L("The new version had a mistake, so your earlier brief is back.", "Nova verzija je imala grešku, pa je vraćen raniji brief."))
                    return
                }
                if Config.own, let iso = try? BriefFile.read(file).en.iso { Engine.keepDay(file, iso: iso) }
                synced(job, o)
            }
        }
    }

    func synced(_ job: Job, _ o: [String: Any]) {
        let found = ((o["changes"] as? [[String: Any]]) ?? []).map { c in
            Change(title: c["title"] as? String ?? "", titleSr: c["title_sr"] as? String ?? "", detail: c["detail"] as? String ?? "", detailSr: c["detail_sr"] as? String ?? "", card: c["card"] as? String)
        }.filter { !$0.title.isEmpty }
        var failed = ((o["sources"] as? [[String: Any]]) ?? []).filter { $0["ok"] as? Bool == false }
        // The app saw for itself whether Discord was open, so a claim is not enough.
        if job.discordLogin || !job.openedDiscord, Source.mine.contains(.discord), !failed.contains(where: { ($0["name"] as? String)?.contains("Discord") == true }) { failed.append(["name": "Discord", "note": job.discordLogin ? L("Discord asked for a login in Chrome", "Discord je tražio prijavu u Chrome-u") : L("Claude did not open it", "Claude ga nije otvorio")]) }
        discordLogin = job.discordLogin
        local.lastSync = job.started; local.save()
        reload(animated: true); end(job)
        withAnimation(.spring(response: 0.329, dampingFraction: 0.82)) { changes = found; showChanges = !found.isEmpty; light += 1 }
        let read = max(0, Source.mine.count - failed.count), n = found.count
        banner = Banner(title: job.kind == .build ? L("Your brief is ready", "Tvoj brief je spreman") : L("Sync is finished", "Sinhronizacija je gotova"),
                        text: n == 0 ? L("Nothing new in \(read) sources", "Ništa novo, izvora: \(read)") : L("\(n) \(n == 1 ? "change" : "changes") from \(read) sources", "Promena: \(n), izvora: \(read)"))
        if !failed.isEmpty {
            let names = failed.compactMap { $0["name"] as? String }.joined(separator: ", "), why = failed.compactMap { $0["note"] as? String }.map { $0.prefix(1).uppercased() + $0.dropFirst() + ($0.hasSuffix(".") ? "" : ".") }.joined(separator: " ")
            withAnimation(.smooth(duration: 0.231)) { problem = Problem(kind: .source, title: L("\(names) was not read", "Nije pročitano: \(names)"), text: (why.isEmpty ? "" : why + " ") + L("Everything else is up to date.", "Sve ostalo je ažurno.")) }
        }
        notify(L("Your brief is up to date", "Tvoj brief je ažuran"), found.isEmpty ? L("Nothing new", "Ništa novo") : found.map { sr ? $0.titleSr : $0.title }.joined(separator: "\n"), question: false)
    }

    func show(_ why: String, _ job: Job) {
        let p = Self.explain(why, job.limit, self)
        withAnimation(.smooth(duration: 0.231)) { problem = p }
        notify(p.title, p.text, question: false)
    }

    /// Says in plain words why Claude could not go on.
    static func explain(_ why: String, _ limit: Date?, _ store: Store) -> Problem {
        let w = why.lowercased(), L = store.L
        if why == "wrong-model" { return .init(kind: .other, title: L("Claude did not start with Opus", "Claude nije krenuo sa Opus modelom"), text: L("Worklight works only with Opus, so nothing was done.", "Worklight radi samo sa Opus modelom, pa ništa nije urađeno.")) }
        if why == "silent" { return .init(kind: .other, title: L("Claude did not answer", "Claude nije odgovorio"), text: L("Ask again. The conversation is still here.", "Pitaj ponovo. Razgovor je i dalje tu.")) }
        if why == "not-found" { return .init(kind: .noClaude, title: L("Claude Code was not found", "Claude Code nije pronađen"), text: L("Worklight needs it to read your sources.", "Worklight ga koristi da čita tvoje izvore.")) }
        if w.contains("limit") || limit != nil {
            let at = limit.map { L(" You can try again at ", " Možeš ponovo u ") + $0.formatted(date: .omitted, time: .shortened) + "." } ?? ""
            return .init(kind: .limit, title: L("Your plan limit is reached", "Dostignut je limit tvog plana"), text: L("The work stopped and your brief is unchanged.", "Rad je stao, a brief je ostao isti.") + at)
        }
        if w.contains("logged in") || w.contains("/login") || w.contains("authenticat") || w.contains("oauth") { return .init(kind: .signedOut, title: L("You are signed out of Claude", "Nisi prijavljen u Claude"), text: L("Sign in again to sync. Your brief is still here.", "Prijavi se ponovo. Tvoj brief je i dalje tu.")) }
        if w.contains("network") || w.contains("connection") || w.contains("enotfound") || w.contains("offline") { return .init(kind: .offline, title: L("No internet", "Nema interneta"), text: L("You can still read the brief and tick cards.", "Možeš da čitaš brief i označavaš kartice.")) }
        return .init(kind: .other, title: L("Claude stopped early", "Claude je stao ranije"), text: String(why.trimmingCharacters(in: .whitespacesAndNewlines).suffix(180)))
    }

    /// The Explain buttons open one modal over the page.
    func explain(_ title: String, _ e: Explain?, _ extra: (String, String)?, _ from: (String, String)? = nil) {
        let parts = [(L("What this is", "Šta je ovo"), e?.what), (L("Why it is like this", "Zašto je tako"), e?.why), (L("What you do", "Šta ti radiš"), e?.do), (extra?.0 ?? "", extra?.1), (from?.0 ?? "", from?.1)].compactMap { h, t in t.flatMap { $0.isEmpty ? nil : Explanation.Part(title: h, text: $0) } }
        withAnimation(.smooth(duration: 0.119)) { explain = Explanation(title: title, parts: parts) }
    }

    // MARK: for the chat

    /// Every Discord address in the brief, with what the brief says about it, so Claude knows where to look.
    func discordPlaces() -> String {
        if Config.own { return pickedPlaces }
        guard let b = en else { return "" }
        var found: [(url: String, about: [String])] = []
        func add(_ url: String?, _ about: String) {
            guard let url, url.contains("discord.com/channels/") else { return }
            if let i = found.firstIndex(where: { $0.url == url }) { if found[i].about.count < 3, !found[i].about.contains(about) { found[i].about.append(about) } } else { found.append((url, [about])) }
        }
        for c in (b.top?.items ?? []) + (b.week?.items ?? []) { let who = (c.people ?? []).joined(separator: ", "); for l in (c.sources ?? []) + [c.link].compactMap({ $0 }) { add(l.url, l.label) }; for s in c.list { add(s.url, s.text + (who.isEmpty ? "" : " (\(who))")) } }
        for n in (b.decisions?.items ?? []) + (b.checks?.items ?? []) + (b.later?.items ?? []) { add(n.link?.url, n.link?.label ?? n.title) }
        for l in b.daily?.facts ?? [] { add(l.url, l.label) }
        for p in b.strategy?.items?.items ?? [] { for l in p.evidence ?? [] { add(l.url, l.label) }; for r in p.results ?? [] { add(r.url, r.label) } }
        guard !found.isEmpty else { return alsoPicked }
        return alsoPicked + "- Discord addresses from today's brief, with what they are about. For a chat that is not here, open https://discord.com/channels/@me in a new tab and find the person's link with read_page.\n" + found.map { "      \($0.url): " + $0.about.joined(separator: "; ") }.joined(separator: "\n")
    }

    /// Today's brief as short text, with what is finished, ticked or moved in this app.
    func briefText() -> String {
        guard let b = en else { return "The brief is not loaded." }
        func card(_ c: Card) -> String {
            var out = "- [\(c.id)] \(c.title)" + (isFinished(c.id) ? " (finished)" : "") + (local.checks[c.id]?.later.map { " (moved to \($0))" } ?? "")
            out += [c.when.map { "when: \($0)" }, c.reason.isEmpty ? nil : "why: \(c.reason)", c.people.map { "people: " + $0.joined(separator: ", ") }, c.confirm.map { "note: \($0.title) \($0.text ?? "")" }, c.basis?.ref.map { "from: \($0)" }].compactMap { $0 }.map { "\n    " + $0 }.joined()
            for (i, s) in c.list.enumerated() where !stepGone(c.id, i) { out += "\n    step \(i + 1) [\(stepDone(c.id, i, s) ? "done" : "open")]: \(s.text)" + (s.url.map { " \($0)" } ?? "") }
            return out
        }
        var p = ["Brief of \(b.dateLabel)" + (isOld ? " (from an earlier day)" : ""), "TODAY\n" + cardsEn(b.top).map(card).joined(separator: "\n"), "THIS WEEK\n" + cardsEn(b.week).map(card).joined(separator: "\n")]
        if let m = b.meetings?.items, !m.isEmpty { p.append("MEETINGS TODAY\n" + m.map { "- \($0.time)" + ($0.end.map { "–\($0)" } ?? "") + " \($0.title)" + ($0.note.map { ". \($0)" } ?? "") }.joined(separator: "\n")) }
        if let w = b.waiting?.items, !w.isEmpty { p.append("\(Config.me.uppercased()) WAITS FOR\n" + w.map { "- \($0.who): \($0.what)" + ($0.since.map { " (since \($0))" } ?? "") }.joined(separator: "\n")) }
        if let a = b.away?.items, !a.isEmpty { p.append("AWAY, PEOPLE ON \(Config.team.uppercased())\n" + a.map { "- \($0.who): \($0.when)" }.joined(separator: "\n")) }
        if let a = b.awayCompany?.items, !a.isEmpty { p.append("AWAY, OTHERS IN \(Config.companyName.uppercased())\n" + a.map { "- \($0.who): \($0.when)" }.joined(separator: "\n")) }
        for (h, l) in [("DECISIONS", b.decisions), ("CHECKS", b.checks), ("LATER", b.later)] { if let l = l?.items, !l.isEmpty { p.append(h + "\n" + l.map { "- \($0.title)" + (isFinished($0.id) ? " (finished)" : "") + ($0.you.map { ". \($0)" } ?? "") }.joined(separator: "\n")) } }
        if let d = b.daily { p.append("TEXT FOR THE DAILY\n" + d.text) }
        return p.joined(separator: "\n\n")
    }
    private func cardsEn(_ l: Lossy<Card>?) -> [Card] { l?.items ?? [] }

    func openCard(from id: String) {
        withAnimation(.morph) { page = .today; week = en?.top?.items.contains { $0.id == id } != true; openCard = id; light += 1; if chat.mode == .full { chat.show(.min) } } // the open chat would cover the card
    }

    func move(_ id: String, to day: String) {
        withAnimation(.morph) { local.checks[id] = .init(short: "You moved it in the chat", shortSr: "Pomereno u chatu", note: nil, at: Date(), looksDone: false, later: day); if openCard == id { openCard = openCards(week: week).first?.id }; light += 1 }
        local.save()
    }

    // MARK: schedule

    /// Off unless the person turns it on. The Claude app already has its own morning task.
    private func morning() {
        guard UserDefaults.standard.bool(forKey: "morning"), setupDone, reader == nil else { return }
        let now = Calendar.current.dateComponents([.weekday, .hour, .minute], from: Date()), at = UserDefaults.standard.object(forKey: "morningAt") as? Int ?? 510
        let minutes = (now.hour ?? 0) * 60 + (now.minute ?? 0), day = localDay()
        guard (2...6).contains(now.weekday ?? 1), minutes >= at, minutes < at + 240, scheduled != day, en.map({ $0.iso < day }) ?? true else { return }
        scheduled = day
        read(.build)
    }

    // MARK: small things

    func say(_ t: String) {
        withAnimation(.spring(response: 0.21, dampingFraction: 0.75)) { toast = t }
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2.8, repeats: false) { _ in MainActor.assumeIsolated { withAnimation(.smooth(duration: 0.231)) { Store.shared.toast = nil } } }
    }

    func open(_ url: String?) { if let u = url.flatMap(URL.init(string:)), ["http", "https"].contains(u.scheme ?? "") { NSWorkspace.shared.open(u) } }

    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }

    func notify(_ title: String, _ body: String, question: Bool = true, chat: Bool = false) {
        guard Bundle.main.bundleIdentifier != nil, !NSApp.isActive, UserDefaults.standard.object(forKey: question ? "notifyAsk" : "notifyDone") as? Bool ?? true else { return }
        let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = question ? .default : nil
        UNUserNotificationCenter.current().add(.init(identifier: (chat ? "chat-" : "") + UUID().uuidString, content: c, trigger: nil))
    }
}

#if DEBUG
extension Store {
    /// A sync without Claude, for looking at the result on screen.
    func pretendSync() {
        let job = Job(.sync, lines: Source.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, titleSr: $0.rawValue, mark: .waiting) })
        withAnimation(.smooth(duration: 0.231)) { banner = nil; jobs.append(job) }
        for (i, s) in Source.allCases.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.95) { withAnimation(.smooth(duration: 0.231)) { job.mark(s.rawValue, .reading) } }; DispatchQueue.main.asyncAfter(deadline: .now() + Double(i + 1) * 0.95) { withAnimation(.smooth(duration: 0.231)) { job.mark(s.rawValue, .done); self.light += 1 } } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.2) { self.synced(job, ["changes": [["title": "First", "title_sr": "Prvo", "detail": "Jira", "detail_sr": "Jira"], ["title": "Second", "title_sr": "Drugo", "detail": "Discord", "detail_sr": "Discord"]]]) }
    }
}
#endif
