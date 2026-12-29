import AppKit
import SwiftUI

/// The conversation in the corner. One Claude Code process keeps it going, and it lives on while the chat is minimized.
@MainActor @Observable
final class Chat {
    enum Mode { case min, full }
    struct Place: Codable, Hashable { var source: String; var url: String? }
    struct Move: Codable, Hashable { var card: String; var day: String }
    struct Message: Codable, Identifiable, Equatable {
        var id = UUID()
        var me = false
        var text: String
        var cards: [String] = []
        var places: [Place] = []
        var done: [String] = []
        var moves: [Move] = []
        var copy = false
        /// The question Claude expects next. It waits in the input field until Tab takes it.
        var next: String? = nil
        var failed = false
        var login: Bool? = nil // Discord asked for a login
        /// A task that Claude wrote, as JSON, and the id it got when the person added it.
        var task: String? = nil
        var added: String? = nil
        /// The app's own question what to change on this card. The next message is the answer to it.
        var change: String? = nil
    }
    struct Permission { var request: String, input: [String: Any], what: String, details = ""
        /// It would go to other people, and where.
        var leaves = false, place: String? = nil
        /// What Claude wrote right before it, like what changes in a ticket.
        var why = ""
    }

    var mode = Mode.min
    private(set) var messages: [Message] = []
    var draft = ""
    /// Speaking instead of typing. The words come into the draft, after what is already there.
    let voice = Voice()
    private(set) var working = false
    /// What Claude looks at now, and the answer as far as it is written.
    private(set) var looking: Source?
    private(set) var readsBrief = true
    private(set) var live = ""
    private(set) var unread = 0
    /// What the person wrote while Claude was still answering. It goes out by itself, together, right after that answer.
    struct FollowUp: Identifiable { let id = UUID(); var text: String }
    private(set) var followUps: [FollowUp] = []
    private(set) var newFrom: UUID?
    private(set) var permission: Permission?
    /// An answer that came while the chat was minimized shows itself for a few seconds next to the button.
    private(set) var fresh = false

    /// The conversation that was cleared last. It can come back until the next question, or until the app quits.
    private(set) var cleared: (messages: [Message], session: String?, draft: String)?

    @ObservationIgnored private var run: ClaudeRun?
    @ObservationIgnored private var session: String?
    @ObservationIgnored private var day = ""
    @ObservationIgnored private var sentBrief = ""
    @ObservationIgnored private var places: [Place] = []
    /// Answers that were shown as finished before Claude Code reported the end of its turn.
    @ObservationIgnored private var early = 0
    @ObservationIgnored private var limit: Date?
    @ObservationIgnored private var retried = false
    @ObservationIgnored private var rest: Timer?
    @ObservationIgnored private var question = ""
    @ObservationIgnored private var said = ""
    /// The task that the question is about, in its block. Claude gets it, the chat does not show it.
    @ObservationIgnored private var about: String?
    @ObservationIgnored private var sentBack = false
    @ObservationIgnored private var discordLogin = false
    @ObservationIgnored private var heard = Date()
    /// Actions that still run. A long one, like another agent, is silent and still at work.
    @ObservationIgnored private var acts = Set<String>()
    @ObservationIgnored private var firstNew: UUID?
    /// The Artifacts that were made in this chat, with a yes from the person.
    @ObservationIgnored private var made = Set<String>()
    /// The actions that make one now, each with the type it starts from. The type itself is not the person's.
    @ObservationIgnored private var making: [String: String] = [:]
    /// Claude writes something larger now, so "Thinking" would say too little.
    private(set) var makes = false
    @ObservationIgnored private var watch: Timer?
    @ObservationIgnored private var hide: Timer?
    @ObservationIgnored private var awake: NSObjectProtocol?

    private var store: Store { Store.shared }
    private var visible: Bool { mode != .min && (NSApp.isActive || Config.env["WORKLIGHT_ACTIVE"] == "1") }

    init() {
        load()
        voice.heard = { [weak self] t in if let self { self.draft = Self.join(self.draft, t) } }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self, self.mode != .min { self.seen() } } }
    }

    // MARK: window

    func show(_ m: Mode) {
        let was = mode
        if m == .min { voice.leave() }
        withAnimation(.spring(response: 0.231, dampingFraction: 0.86)) {
            if m == .min { newFrom = nil } else if was == .min { seen() }
            mode = m; fresh = false
        }
        RunLog.chat("window", "\(m), working \(working)")
        if m != .min { warm() }
    }

    private func seen() { if unread > 0 { newFrom = firstNew }; unread = 0; dock() }
    private func dock() { NSApp.dockTile.badgeLabel = unread > 0 ? "\(unread)" : nil }

    nonisolated static func join(_ draft: String, _ said: String) -> String { let d = draft.trimmingCharacters(in: .whitespacesAndNewlines); return d.isEmpty ? said : d + " " + said }

    // MARK: talking

    func ask(_ text: String, about: String? = nil) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == q { draft = "" } // a click on a ready question keeps what is being written
        if working { RunLog.chat("follow-up", q); return withAnimation(.smooth(duration: 0.14)) { followUps.append(.init(text: q)) } }
        newFrom = nil; unread = 0; dock()
        send(q, about: about)
    }

    /// Asks what to change on a card. The question comes from the app, so it is there at once, and the answer takes the card along.
    func change(_ id: String, asking text: String) {
        guard !working else { return show(.full) }
        withAnimation(.smooth(duration: 0.14)) { if messages.last?.change != nil { messages.removeLast() }; messages.append(.init(text: text, change: id)); cleared = nil }
        save(); show(.full)
    }

    func drop(_ f: FollowUp) { withAnimation(.smooth(duration: 0.14)) { followUps.removeAll { $0.id == f.id } } }

    private func send(_ q: String, about: String? = nil) {
        let open = messages.last.flatMap { m in m.change.flatMap { store.changeBlock($0, asked: m.text) } }, about = about ?? open
        withAnimation(.smooth(duration: 0.14)) { messages.append(.init(me: true, text: q)); cleared = nil; working = true; looking = nil; readsBrief = true; makes = false; live = "" }
        retried = false; sentBack = open != nil; said = ""; question = q; self.about = about; save()
        RunLog.chat("question", q)
        begin()
        deliver(q)
    }

    private func deliver(_ q: String) {
        places = []; limit = nil; discordLogin = false
        Chrome.ready()
        warm()
        let brief = store.briefText()
        var parts = ["Now: " + Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "en_GB")))]
        if brief != sentBrief { parts.append("<brief>\n\(brief)\n</brief>"); sentBrief = brief }
        if session == nil, messages.count > 1 {
            parts.append("<earlier>\n" + messages.dropLast().suffix(8).map { ($0.me ? "\(Config.me): " : "You: ") + $0.text }.joined(separator: "\n") + "\n</earlier>")
        }
        if let about { parts.append(about) }
        parts.append(q)
        run?.say(parts.joined(separator: "\n\n"))
    }

    /// Starts Claude Code when the chat opens, so the first answer comes sooner. It uses nothing of the plan until there is a question.
    private func warm() {
        rest?.invalidate()
        rest = Timer.scheduledTimer(withTimeInterval: 900, repeats: false) { [weak self] _ in MainActor.assumeIsolated { if let self, !self.working { self.close() } } }
        guard run == nil else { return }
        let r = ClaudeRun { _ in }
        r.onEvent = { [weak self, weak r] e in if let self, let r, r === self.run { self.handle(e) } }
        run = r; early = 0
        if session == nil { sentBrief = "" }
        r.start(prompt: nil, model: Model.current, schema: nil, folder: Config.folder, chrome: true, chat: .init(rules: Prompts.chat(folder: Config.folder), resume: session))
    }

    /// While Claude works: macOS must not slow the app down when it is hidden, and a long silence counts as no answer.
    private func begin() {
        heard = Date(); acts = []
        if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Claude is answering") }
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, self.working, self.permission == nil, Date().timeIntervalSince(self.heard) > Self.patience(acting: !self.acts.isEmpty) else { return }
            self.close(); self.fail("silent")
        } }
    }

    /// Seconds without a sign of life: 4 minutes, or 20 while an action runs.
    nonisolated static func patience(acting: Bool) -> TimeInterval { acting ? 1200 : 240 }

    private func close() { let r = run; run = nil; r?.close() }

    func stop() {
        guard working else { return }
        if let p = permission { run?.deny(p.request, "\(Config.me) stopped this answer."); permission = nil }
        run?.interrupt()
        early += 1; sentBack = true
        settle(live.isEmpty ? store.L("You stopped this answer.", "Zaustavio si ovaj odgovor.") : live)
    }

    /// Asks the last question once more.
    func again() { if let q = messages.last(where: \.me) { ask(q.text, about: q.text == question ? about : nil) } }

    /// Clears the chat, stops the answer that is being written, and starts a new conversation.
    func reset() {
        guard !messages.isEmpty else { return }
        close(); watch?.invalidate(); if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        // A question without its answer comes back as a draft.
        let open = messages.last?.me == true
        withAnimation(.smooth(duration: 0.231)) { cleared = (open ? messages.dropLast() : messages, session, open ? messages.last!.text : ""); messages = []; working = false; looking = nil; fresh = false; live = ""; unread = 0; newFrom = nil; permission = nil; followUps = []; made = []; making = [:] }
        session = nil; sentBrief = ""; dock(); save()
        if mode == .min { show(.full) } else { warm() }
    }

    /// Brings back the chat that was just cleared.
    func restore() {
        guard let c = cleared, messages.isEmpty else { return }
        close()
        withAnimation(.smooth(duration: 0.231)) { messages = c.messages; cleared = nil }
        if draft.isEmpty { draft = c.draft }
        session = c.session; sentBrief = ""; save(); warm()
    }

    func decide(_ yes: Bool) {
        guard let p = permission else { return }
        if yes { run?.allow(p.request, input: p.input) } else { run?.deny(p.request, Policy.no(p.leaves)) }
        withAnimation(.smooth(duration: 0.231)) { permission = nil }
    }

    // MARK: what comes back

    private func handle(_ e: ClaudeRun.Event) {
        heard = Date()
        switch e {
        case .toolEnded(let id, _): acts.remove(id)
        case .note, .alive, .tabs: break
        case .artifacts(let call, let ids): if let type = making.removeValue(forKey: call) { made.formUnion(ids.filter { !type.contains($0) }) }
        case .started(let model): if Model.version(model).isEmpty { close(); if working { fail("wrong-model") } }
        case .models(let list): Model.learn(list)
        case .discord(let login): discordLogin = login
        case .session(let id): if session != id { session = id; save() }
        case .limit(let until): limit = until
        case .textStarted: if working { live = "" }
        case .text(let t): if working { withAnimation(.smooth(duration: 0.126)) { live += t } }
        case .toolStarted(let id, let name, let input):
            guard working else { return }
            acts.insert(id)
            if Policy.makesArtifact(name, input) { making[id] = (input["slug"] ?? input["type_url"]) as? String ?? "" }
            makes = name == "Artifact" || name.hasPrefix(Policy.pages) || Policy.isScratch(name, input)
            RunLog.chat(name.components(separatedBy: "__").last ?? name, (try? JSONSerialization.data(withJSONObject: input, options: .withoutEscapingSlashes)).map { String(decoding: $0, as: UTF8.self) } ?? "")
            let s = Source.of(tool: name, input: input)
            said = Self.read(live).text
            withAnimation(.smooth(duration: 0.231)) { live = ""; readsBrief = ["Read", "Grep", "Glob"].contains(name); if s != nil { looking = s } }
            if let s { note(s, input) }
        case .textEnded: if working, !live.isEmpty { early += 1; settle(live) }
        case .permission(let request, let tool, let input):
            guard working else { run?.deny(request, "This answer was stopped."); return }
            if tool == "AskUserQuestion" { run?.deny(request, "Ask \(Config.me) in your answer instead, as normal text."); return }
            if Policy.isScratch(tool, input) || Policy.goesOn(tool, input, mine: made) { run?.allow(request, input: input); return }
            if let why = DiscordGate.shared.refuse("chat", tool: tool, input: input) { run?.deny(request, why); RunLog.chat("discord order", why); return }
            let leaves = Policy.leaves(tool, input)
            if Policy.outside(tool, input) { run?.deny(request, "\(Config.me) did not choose this folder for changes. It can be added in Settings, Claude."); return }
            switch Policy.settle(Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false), leaves: leaves) {
            case .allow: run?.allow(request, input: input)
            case .deny(let why): run?.deny(request, why)
            case .ask(let what):
                let w = tool.contains("claude-in-chrome") ? nil : tool == "Bash" ? (en: "Runs a command", sr: "Pokreće komandu") : TaskWork.words(tool, input), plain = w.map { store.sr ? $0.sr : $0.en } ?? what
                withAnimation(.spring(response: 0.231, dampingFraction: 0.84)) { permission = .init(request: request, input: input, what: plain, details: TaskWork.details(input), leaves: leaves, place: leaves ? Policy.place(input) : nil, why: leaves ? said : "") }
                RunLog.chat("waits for \(Config.me)", plain)
                store.notify(leaves ? store.L("Check it before it goes out", "Proveri pre nego što ode") : store.L("Claude asks for permission", "Claude traži dozvolu"), plain)
            }
        case .answered(let o):
            if early > 0 { early -= 1; return }
            guard working else { return }
            switch o {
            case .done(_, let text): settle(text)
            case .stopped: settle(live)
            case .failed(let why): fail(why)
            }
        case .ended(let o):
            run = nil
            guard working else { return }
            if case .failed(let why) = o { fail(why) } else { settle(live) }
        }
    }

    private func note(_ s: Source, _ input: [String: Any]) {
        let all = (try? JSONSerialization.data(withJSONObject: input, options: .withoutEscapingSlashes)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let url: String? = switch s {
        case .discord: all.firstMatch(of: #/https:\/\/discord\.com\/channels\/[@\w\/]+/#).map { String($0.output) }
        case .jira: (Policy.issue(input) ?? Record.refs(in: [all]).first).map { Config.jira + $0 }
        default: nil
        }
        if let i = places.firstIndex(where: { $0.source == s.rawValue }) { if places[i].url == nil { places[i].url = url } } else { places.append(.init(source: s.rawValue, url: url)) }
    }

    /// A question that names Discord needs Discord itself. An answer without it goes back once.
    nonisolated static func needsDiscord(_ q: String) -> Bool { q.lowercased().contains(#/dis[ck]ord|#team-leads|#general|\bdm\b/#) }

    private func settle(_ text: String) {
        if !sentBack, Self.needsDiscord(question), !places.contains(where: { $0.source == Source.discord.rawValue }), run != nil {
            sentBack = true; RunLog.chat("sent back", "Discord was not opened")
            withAnimation(.smooth(duration: 0.231)) { live = ""; looking = .discord }
            run?.say("You answered without opening Discord. Open it now in Chrome, as the rules say, read the right chats, and then answer the question again.")
            return
        }
        var m = Self.read(text)
        m.cards = m.cards.filter { store.en?.card($0) != nil }; m.done = m.done.filter { store.en?.card($0) != nil }; m.moves = m.moves.filter { store.en?.card($0.card) != nil }
        m.places = places
        if text.contains("```task") {
            if m.task.flatMap({ OwnTask.read($0, made: "") }) == nil { m.task = nil; m.text += (m.text.isEmpty ? "" : "\n\n") + store.L("The task came back broken. Ask for it once more.", "Task nije stigao ceo. Zatraži ga još jednom.") }
            else if m.text.isEmpty { m.text = store.L("Here is the task.", "Evo taska.") }
        }
        if discordLogin { m.login = true }
        arrive(m)
    }

    private func fail(_ why: String) {
        if why.contains("No conversation found"), !retried, let q = messages.last, q.me { // the saved conversation is gone, so start it again
            retried = true; session = nil; close(); deliver(q.text); return
        }
        let p = Store.explain(why, limit, store); arrive(.init(text: p.title + ". " + p.text, next: store.L("Go on from where you stopped.", "Nastavi gde si stao."), failed: true))
    }

    private func arrive(_ m: Message) {
        withAnimation(.smooth(duration: 0.14)) {
            working = false; looking = nil; live = ""; permission = nil
            if !m.text.isEmpty { messages.append(m); if !visible { if unread == 0 { firstNew = m.id }; unread += 1 }; if mode == .min { fresh = true } }
        }
        DiscordGate.shared.leave("chat")
        watch?.invalidate(); if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        RunLog.chat("answer", "window \(mode), unread \(unread): \(m.text)")
        dock(); save()
        defer { goOn(after: m) }
        guard !m.text.isEmpty else { return }
        store.notify("Claude", String(Rich.chat(m.text).characters), question: false, chat: true)
        hide?.invalidate()
        hide = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in MainActor.assumeIsolated { withAnimation(.smooth(duration: 0.14)) { self?.fresh = false } } }
    }

    /// The follow-ups go out as one message. After a failure they come back into the field, so nothing is lost and nothing fails twice.
    private func goOn(after m: Message) {
        guard !followUps.isEmpty else { return }
        let text = followUps.map(\.text).joined(separator: "\n\n")
        withAnimation(.smooth(duration: 0.14)) { followUps = [] }
        if m.failed { draft = draft.isEmpty ? text : text + "\n\n" + draft } else { send(text) }
    }

    /// Takes the button lines out of an answer. A line that is still being written stays hidden.
    nonisolated static func read(_ raw: String) -> Message {
        var m = Message(text: ""), text = raw
        if let t = raw.firstMatch(of: #/(?s)```task\s*\n(.*?)```/#) { m.task = String(t.output.1); text = raw.replacingCharacters(in: t.range, with: "") }
        else if let t = raw.range(of: "```task") { text = String(raw[..<t.lowerBound]) }
        let raw = text
        for x in raw.matches(of: #/\[\[(card|done|later|copy)(?::([\w-]+))?(?:\|([^\]]+))?\]\]/#) {
            let id = x.output.2.map(String.init) ?? ""
            switch x.output.1 {
            case "copy": m.copy = true
            case "card": if !id.isEmpty, !m.cards.contains(id) { m.cards.append(id) }
            case "done": if !id.isEmpty, !m.done.contains(id) { m.done.append(id) }
            default: if !id.isEmpty, let d = x.output.3 { m.moves.append(.init(card: id, day: d.trimmingCharacters(in: .whitespaces))) }
            }
        }
        if let n = raw.matches(of: #/\[\[next:([^\]]+)\]\]/#).last { let q = n.output.1.trimmingCharacters(in: .whitespacesAndNewlines); if !q.isEmpty { m.next = q } }
        text = text.replacing(#/\[\[(card|done|later|copy|next)[^\]]*\]\]/#, with: "")
        if let i = text.range(of: "[[", options: .backwards), !text[i.lowerBound...].contains("]]") { text = String(text[..<i.lowerBound]) }
        else if text.hasSuffix("[") { text.removeLast() }
        m.text = text.replacing(#/\n{3,}/#, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return m
    }

    /// Puts the task from this answer into the list, and remembers that it is there.
    func add(_ m: Message) {
        guard let i = messages.firstIndex(where: { $0.id == m.id }), let json = m.task, let id = store.addTask(json) else { return }
        withAnimation(.morph) { messages[i].added = id }
        save()
    }

    // MARK: the next question

    /// The question that fits best now. Claude writes it at the end of each answer. Before that, it comes from what is open on the page.
    var suggestion: String? {
        guard !working, permission == nil else { return nil }
        if let m = messages.last { return m.me ? nil : m.next ?? ideas.first }
        switch store.page {
        case .today: if let c = store.shownCard { return store.L("What is left to do on \"\(c.title)\"?", "Šta je ostalo za \"\(c.title)\"?") }
        case .strategy: if let p = store.proposal(in: .all) { return store.L("What should I do first for \"\(p.title)\"?", "Šta prvo da uradim za \"\(p.title)\"?") }
        case .context: if let n = store.note(in: .decisions) { return store.L("What does \"\(n.title)\" mean for me?", "Šta znači za mene \"\(n.title)\"?") }
        case .daily: return store.L("Make my Daily text shorter.", "Skrati moj tekst za Daily.")
        case .settings: break
        }
        return ideas.first
    }

    // MARK: first questions

    var ideas: [String] {
        guard !working, newFrom == nil, messages.last?.failed != true, messages.last?.change == nil else { return [] }
        let all = [store.L("What matters most today?", "Šta je danas najvažnije?"), store.L("What do I say at the Daily?", "Šta da kažem na Daily-ju?"), store.L("Did anyone reply to me?", "Da li mi je neko odgovorio?"), store.L("What can wait?", "Šta može da sačeka?")]
        return Array(all.filter { q in !messages.contains { $0.text == q } }.prefix(messages.isEmpty ? 3 : 2))
    }

    // MARK: saved for the day, on this Mac only

    private struct Saved: Codable { var day: String; var session: String?; var messages: [Message] }
    private static var file: URL { Config.support.appendingPathComponent("chat.json") }
    private static func today() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }
    private func load() {
        day = Self.today()
        guard let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d), s.day == day else { return }
        messages = s.messages; session = s.session
        if messages.last?.me == true { messages.removeLast() } // a question that never got its answer
    }
    private func save() { if let d = try? JSONEncoder().encode(Saved(day: Self.today(), session: session, messages: messages)) { try? d.write(to: Self.file, options: .atomic) } }
}
