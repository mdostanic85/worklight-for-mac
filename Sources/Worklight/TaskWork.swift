import Foundation
import SwiftUI

/// What happens while Claude works on one task: its sentences, its actions, the answers it got, and the result.
@MainActor @Observable
final class TaskWork {
    struct Act: Identifiable, Equatable { var id: String, en: String, sr: String, source: Source?, mark: Job.Mark }
    struct Beat: Identifiable {
        enum Kind: Equatable { case claude(String?), you(question: String?, answer: String) }
        let id = UUID()
        var kind: Kind, acts: [Act] = []
    }
    struct Result {
        struct Message { var to: String, text: String, url: String? }
        var done: Bool, summary: String, links: [Link], message: Message?
        var changes: [TaskChange] = [], preview: LocalPreview? = nil
        /// Every address of the result, also the places that changed, so the history can open them later.
        var allLinks: [Link] { links + changes.compactMap { c in c.url.map { Link(label: c.where, url: $0) } }.filter { l in !links.contains { $0.url == l.url } } }
    }
    enum State { case running, stopped, failed(Problem), finished(Result) }

    let title: String
    private(set) var beats: [Beat] = []
    var state = State.running
    var ended: Date?
    /// the person allowed all changes in the prototype for this task.
    var mayEdit = false
    /// Claude Code's own id of the conversation, so the work can go on after the end.
    @ObservationIgnored var session: String?

    /// The comments for Figma from the result: they wait for one click, and only their exact texts may go out.
    enum Comments { case waiting, posting, posted, failed }
    var comments = Comments.waiting
    @ObservationIgnored var waiting: [String] = []
    /// The comments on their way, by the call. One counts as posted only when Figma took it.
    @ObservationIgnored var calls: [String: String] = [:]
    /// The result that comes back after the comments are posted.
    @ObservationIgnored var before: State?

    init(title: String) { self.title = title }

    var running: Bool { if case .running = state { return true }; return false }
    /// The action that runs now, or nothing while Claude thinks.
    var act: Act? { beats.last?.acts.last { $0.mark == .reading } }

    func said(_ t: String) { beats.append(.init(kind: .claude(t))) }
    func answered(_ q: String?, _ a: String) { beats.append(.init(kind: .you(question: q, answer: a))) }

    func began(_ call: String, _ tool: String, _ input: [String: Any]) {
        guard let (en, sr) = Self.words(tool, input) else { return }
        if case .claude? = beats.last?.kind {} else { beats.append(.init(kind: .claude(nil))) }
        let b = beats.count - 1
        beats[b].acts.removeAll { $0.en == en && $0.mark != .reading } // the same action again keeps one line
        beats[b].acts.append(.init(id: call, en: en, sr: sr, source: Source.of(tool: tool, input: input), mark: .reading))
    }

    func ended(_ call: String, failed: Bool) {
        for b in beats.indices { if let a = beats[b].acts.firstIndex(where: { $0.id == call }) { beats[b].acts[a].mark = failed ? .failed : .done } }
    }

    /// Nothing may still turn after the work has ended.
    func close(_ s: State) {
        for b in beats.indices { for a in beats[b].acts.indices where beats[b].acts[a].mark == .reading { beats[b].acts[a].mark = .failed } }
        state = s; ended = Date()
    }

    /// Everything that an action would send or write, complete, one value under the other.
    nonisolated static func details(_ input: [String: Any]) -> String {
        func lines(_ v: Any, _ key: String) -> [String] {
            switch v {
            case let d as [String: Any]: return d.keys.sorted().flatMap { lines(d[$0]!, $0) }
            case let l as [Any]: return l.flatMap { lines($0, key) }
            default: let t = "\(v)"; return ["cloudId", "sessionId", "tabId"].contains(key) || t.isEmpty ? [] : [t.contains("\n") ? "\(key):\n\(t)" : "\(key): \(t)"]
            }
        }
        return lines(input, "").joined(separator: "\n")
    }

    /// One action in plain words. Nothing for the steps that only Claude needs.
    nonisolated static func words(_ tool: String, _ input: [String: Any]) -> (en: String, sr: String)? {
        func text(_ k: String) -> String { ((input[k] as? String) ?? "").replacingOccurrences(of: "\n", with: " ") }
        let name = tool.components(separatedBy: "__").last ?? tool, file = (text("file_path") as NSString).lastPathComponent
        switch tool {
        case "ToolSearch", "StructuredOutput", "AskUserQuestion", "Skill", "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ListMcpResourcesTool", "ReadMcpResourceTool": return nil
        case "Read": return ("Reads \(file)", "Čita \(file)")
        case "Grep", "Glob": return ("Searches the files", "Traži po fajlovima")
        case "Edit", "Write": return ("Changes \(file)", "Menja \(file)")
        case "Bash": let c = String(text("command").prefix(90)); return ("Runs \(c)", "Pokreće \(c)")
        case "Artifact", "ArtifactData",
             _ where tool.hasPrefix(Policy.pages):
            let makes = Policy.makesArtifact(tool, input), looks = Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false) == .allow
            let t = text("title").isEmpty ? "" : ": " + text("title")
            if makes { return ("Makes a private Artifact\(t). Only you can open it, and Claude can go on with it in this chat.", "Pravi privatni Artifact\(t). Samo ti možeš da ga otvoriš, a Claude može da nastavi da radi na njemu u ovom razgovoru.") }
            return text("action") == "delete" || name.hasPrefix("delete") ? ("Deletes an Artifact", "Briše Artifact") : looks ? ("Looks at Artifacts", "Gleda Artifacts") : ("Changes an Artifact", "Menja Artifact")
        case "WebSearch": return ("Searches the web: \(text("query"))", "Traži na webu: \(text("query"))")
        default: break
        }
        let all = (try? JSONSerialization.data(withJSONObject: input, options: .withoutEscapingSlashes)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        if tool.contains("claude-in-chrome") {
            if name.hasPrefix("tabs_") || name == "list_connected_browsers" { return nil }
            if name == "navigate" || all.contains("\"navigate\"") { return all.contains("discord.com") ? ("Opens Discord", "Otvara Discord") : ("Opens a page in Chrome", "Otvara stranicu u Chrome-u") }
            if Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false) != .allow { return ("Clicks or types in Chrome", "Klikće ili piše u Chrome-u") }
            return ("Reads the page in Chrome", "Čita stranicu u Chrome-u")
        }
        guard let s = Source.of(tool: tool, input: input) else {
            guard tool.hasPrefix("mcp__"), !["atlassianUserInfo", "getAccessibleAtlassianResources", "discover"].contains(name) else { return nil }
            return ("Uses \(name.replacingOccurrences(of: "_", with: " "))", "Koristi \(name.replacingOccurrences(of: "_", with: " "))")
        }
        let real = ["executeRead", "executeWrite", "executeDestructive"].contains(name) ? text("name") : name
        let verb = real.prefix { $0.isLowercase }, ref = (Policy.issue(input) ?? Record.refs(in: [all]).first).map { " \($0)" } ?? ""
        if ["search", "list", "find", "discover", "lookup"].contains(String(verb)) { return ("Searches \(s.rawValue)", "Traži: \(s.rawValue)") }
        if s == .posthog || Policy.decide(tool: tool, input: input, folder: Config.folder, mayWriteBrief: false) == .allow { return ("Reads \(s.rawValue)\(ref)", "Čita: \(s.rawValue)\(ref)") }
        return ("Changes \(s.rawValue)\(ref)", "Menja: \(s.rawValue)\(ref)")
    }
}

extension Store {
    var allowEdits: String { L("Allow file changes for this task", "Dozvoli izmene fajlova za ovaj task") }

    /// The title of a card, a proposal or a note.
    func title(of id: String) -> String? { Self.source(id).map { L("Fix \($0)", "Popravi: \($0)") } ?? brief?.card(id)?.title ?? proposal(id)?.title ?? brief?.note(id)?.title }
    /// The repair of a source is work like any other. Its id is the name of the source.
    nonisolated static func fixID(_ source: String) -> String { "source:" + source }
    nonisolated static func source(_ id: String) -> String? { id.hasPrefix("source:") ? String(id.dropFirst(7)) : nil }
    private func unread(_ name: String) -> SourceRead? { (en?.sources?.items ?? []).first { $0.name == name && !$0.ok } }

    /// Fixed for this brief: the same day and the same reason. A new brief that fails again shows the source as broken again.
    func isFixed(_ name: String) -> Bool { local.fixes?[name].map { f in f.day == en?.iso && f.note == (unread(name)?.note ?? "") } ?? false }
    private func fixed(_ name: String, how: String) {
        let line = String(how.replacingOccurrences(of: "\n", with: " ").prefix(240))
        local.fixes = (local.fixes ?? [:]).merging([name: .init(how: line, at: Date(), day: en?.iso ?? "", note: unread(name)?.note ?? "")]) { $1 }
    }
    /// How to reach the sources that Claude fixed earlier, for the next runs.
    func fixedSources() -> String { (local.fixes ?? [:]).sorted { $0.key < $1.key }.filter { !$0.value.how.isEmpty }.map { "- \($0.key) failed before and was fixed. Read it this way: \($0.value.how)" }.joined(separator: "\n") }

    private func proposal(_ id: String) -> Proposal? { brief?.strategy?.items?.items.first { $0.id == id } }

    /// Opens the window of a task, and starts the work when there is none yet.
    func work(on id: String) {
        if let j = works[id] { return showWork(j) }
        startWork(id)
    }

    func showWork(_ j: Job?) { withAnimation(.smooth(duration: 0.14)) { openWork = j } }

    func startWork(_ id: String) {
        guard let title = title(of: id), works[id]?.task?.running != true else { return }
        let job = Job(.work(id), lines: [])
        job.task = TaskWork(title: title)
        works[id] = job
        if local.checks[id]?.later == nil { local.checks[id] = nil } // the last result does not belong to the new work
        showWork(job)
        if let s = Self.source(id) { return launch(job, prompt: Prompts.fix(source: s, note: unread(s)?.note ?? "no reason given", folder: Config.folder, sr: sr), schema: Prompts.fixSchema) }
        let steps = en?.card(id)?.list ?? en?.strategy?.items?.items.first { $0.id == id }?.steps ?? []
        launch(job, prompt: Prompts.work(id: id, open: stepNotes(id, steps, proposal: proposal(id) != nil, done: "Steps that are already finished"), folder: Config.folder, sr: sr), schema: Prompts.workSchema)
    }

    /// The same conversation goes on, with what the person wrote. Without a conversation the work starts again.
    func goOn(_ job: Job, _ text: String) {
        guard let t = job.task, let id = job.card, !t.running else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.session != nil else { works[id] = nil; return startWork(id) }
        withAnimation(.smooth(duration: 0.231)) { t.answered(nil, words.isEmpty ? L("Go on", "Nastavi") : words); t.state = .running; t.ended = nil }
        job.started = Date(); job.asks = []; job.limit = nil; job.discordLogin = false
        t.comments = .waiting
        launch(job, prompt: words.isEmpty ? "Go on with the task from where you stopped. Finish with the structured result." : "\(Config.me) writes: \(words)\n\nGo on with the task. The same rules apply. Finish with the whole structured result.", schema: Self.source(id) == nil ? Prompts.workSchema : Prompts.fixSchema)
    }

    func worked(_ job: Job, _ outcome: ClaudeRun.Outcome) {
        guard let t = job.task, let id = job.card, t.running else { return }
        end(job); job.asks = []
        if t.comments == .posting, let old = t.before {
            withAnimation(.morph) { t.comments = t.waiting.isEmpty ? .posted : .failed; t.close(old) }
            t.waiting = []; t.calls = [:]; t.before = nil; return
        }
        let state: TaskWork.State
        switch outcome {
        case .stopped: state = .stopped
        case .failed(let why):
            RunLog.add(job, "failed", ["why": why])
            if why.contains("No conversation found") { t.session = nil }
            state = .failed(Self.explain(why, job.limit, self))
        case .done(let o, let text):
            RunLog.add(job, "result", o)
            let r = Self.result(o, text)
            state = .finished(r)
            keep(id, o); remember(id, t.title, r)
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) { t.close(state) }
        switch state {
        case .finished(let r): notify(r.done ? L("The task is finished", "Task je gotov") : L("Claude finished its part", "Claude je završio svoj deo"), t.title, question: false)
        case .failed(let p): notify(p.title, p.text, question: false)
        default: break
        }
    }

    nonisolated static func result(_ o: [String: Any], _ text: String) -> TaskWork.Result {
        let links = ((o["links"] as? [[String: Any]]) ?? []).compactMap { l -> Link? in
            guard let u = l["url"] as? String, u.hasPrefix("https://") || u.hasPrefix("http://") else { return nil }
            return Link(label: l["label"] as? String ?? u, url: u)
        }
        let m = o["message"] as? [String: Any], body = m?["text"] as? String ?? ""
        return .init(done: o["done"] as? Bool ?? false, summary: o["summary"] as? String ?? text, links: links, message: body.isEmpty ? nil : .init(to: m?["to"] as? String ?? "", text: body, url: m?["url"] as? String), changes: TaskChange.read(o), preview: LocalPreview(o["preview"] as? [String: Any]))
    }

    /// The card remembers what is finished and what is left. Only the person marks the whole task as done.
    private func keep(_ id: String, _ o: [String: Any]) {
        if let s = Self.source(id) { if o["done"] as? Bool == true { fixed(s, how: o["how"] as? String ?? "") }; return local.save() }
        let p = proposal(id), count = en?.card(id)?.list.count ?? p?.steps?.count ?? 0
        for n in (o["steps_done"] as? [Int]) ?? [] where n >= 1 && n <= count { let k = stepKey(id, n - 1, proposal: p != nil); if local.steps[k] != true { local.ticked = (local.ticked ?? [:]).merging([k: Date()]) { $1 } }; local.steps[k] = true }
        if let p, status(p) != "done" { local.proposals[id] = "progress" }
        if en?.card(id) != nil, let short = o["short"] as? String { local.checks[id] = .init(short: short, shortSr: o["short_sr"] as? String, note: o["summary"] as? String, at: Date(), looksDone: o["done"] as? Bool ?? false, later: nil) }
        local.save()
    }

    func finishWork(_ job: Job) {
        guard let id = job.card else { return }
        showWork(nil)
        if let s = Self.source(id) { if !isFixed(s) { fixed(s, how: ""); local.save() } } else if let p = proposal(id) { setStatus(p, "done") } else { finish(id) }
        works[id] = nil
    }
}
