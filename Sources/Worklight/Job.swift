import Foundation
import Observation

/// One piece of work that Claude does in the background: a sync, a full brief, the check of one card, or the work on one task.
@MainActor @Observable
final class Job: Identifiable {
    enum Kind: Equatable { case sync, build, work(String), check(String), projects, send }
    enum Mark { case waiting, reading, done, failed }
    struct Line: Identifiable { var id: String, title: String, titleSr: String, mark: Mark }

    /// A question from Claude, or a permission it needs.
    struct Ask {
        var request: String, input: [String: Any], questions: [Question], permission: Bool
        var answers: [String: String] = [:], index = 0
        /// The text that would go out, when it can be changed here before the answer.
        var edit: String?
        /// What the person chose or started to write. It stays here, so closing a window never loses it.
        var pick = Set<String>(), own = ""
        var reply: String { answer(pick, own) }
        var current: Question { questions[index] }
        var key: String { request + "\(index)" }
    }

    let id = UUID(), kind: Kind
    var started = Date()
    /// Only for the work on a task: what the window shows.
    var task: TaskWork?
    /// Only for sending: the message.
    var outgoing: Outgoing?
    var lines: [Line]
    var asks: [Ask] = []
    var steps = 0
    var writing = false
    /// What Chrome's tabs show, so a click in a prototype on this Mac is not taken for one that sends.
    @ObservationIgnored var tabs: [Int: String] = [:]
    /// How often Claude had to repair the brief it wrote.
    @ObservationIgnored var repairs = 0
    @ObservationIgnored var askedDiscord = false
    @ObservationIgnored var askedLink = false
    var ask: Ask? { asks.first }
    @ObservationIgnored var run: ClaudeRun?
    @ObservationIgnored private var open: [String: String] = [:]
    @ObservationIgnored var limit: Date?
    @ObservationIgnored var logged = false
    /// Discord showed its login page at the end, so it was not read.
    @ObservationIgnored var discordLogin = false
    @ObservationIgnored var awake: NSObjectProtocol?
    var openedDiscord: Bool { lines.first { $0.id == Source.discord.rawValue }.map { $0.mark != .waiting } ?? true }

    init(_ kind: Kind, lines: [Line]) { self.kind = kind; self.lines = lines }

    /// The runs that write data.js. All the others only read it.
    var writesBrief: Bool { kind == .sync || kind == .build }
    /// The check of a card and the search for projects only look, whatever the settings say.
    var onlyLooks: Bool { switch kind { case .check, .projects: true; default: false } }
    var card: String? { switch kind { case .work(let id), .check(let id): id; default: nil } }
    var readCount: Int { lines.filter { $0.mark == .done || $0.mark == .failed }.count }
    var now: Line? { lines.last { $0.mark == .reading } ?? lines.first { $0.mark == .waiting } }
    /// Real steps only. The part that runs counts as half, so the bar never claims more than happened.
    var progress: Double { lines.isEmpty ? 0 : min(1, (Double(readCount) + (lines.contains { $0.mark == .reading } ? 0.5 : 0.15)) / Double(lines.count)) }

    func toolStarted(_ call: String, _ source: Source?) {
        guard let source, let i = lines.firstIndex(where: { $0.id == source.rawValue }) else { return }
        open[call] = source.rawValue
        if lines[i].mark != .done { lines[i].mark = .reading; steps += 1 }
    }

    func toolEnded(_ call: String, failed: Bool) {
        guard let s = open.removeValue(forKey: call), let i = lines.firstIndex(where: { $0.id == s }) else { return }
        if !failed, lines[i].mark != .done, !open.values.contains(s) { lines[i].mark = .done; steps += 1 }
    }

    func mark(_ id: String, _ m: Mark) { if let i = lines.firstIndex(where: { $0.id == id }) { lines[i].mark = m; steps += 1 } }
}

/// What Claude did in the last runs, on this Mac only. Each kind of run keeps its newest log.
@MainActor enum RunLog {
    /// The chat's log starts again every day.
    static func chat(_ what: String, _ text: String = "") {
        let file = Config.support.appendingPathComponent("last-chat.log")
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(what) \(text.prefix(300).replacingOccurrences(of: "\n", with: " "))\n"
        let made = (try? FileManager.default.attributesOfItem(atPath: file.path)[.creationDate] as? Date) ?? .distantPast
        if Calendar.current.isDateInToday(made), let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() } else { try? FileManager.default.removeItem(at: file); try? line.write(to: file, atomically: true, encoding: .utf8) }
    }

    static func add(_ job: Job, _ what: String, _ data: [String: Any]) {
        let name = switch job.kind { case .sync: "sync"; case .build: "brief"; case .work: "work"; case .check: "check"; case .projects: "projects"; case .send: "send" }
        let file = Config.support.appendingPathComponent("last-\(name).log")
        let text = (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(what) \(text.prefix(what == "result" ? 8000 : 400))\n"
        if job.logged, let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() } else { try? line.write(to: file, atomically: true, encoding: .utf8); job.logged = true }
    }
}
