import Foundation

/// One entry in finished.json, the record that the skill, the web page and this app share.
struct Finished: Codable, Identifiable, Hashable {
    var task: String; var kind: String?; var title: String; var refs: [String]?; var done: Bool?; var by: String?; var at: String?; var note: String?; var note_sr: String? = nil
    var id: String { task }
    var day: String { String((at ?? "").prefix(10)) }
}

enum Record {
    static var file: URL { Config.folder.appendingPathComponent("finished.json") }

    /// Every finished item from every block, and which of them this app wrote (only those can be undone here).
    static func read() -> (all: [Finished], own: Set<String>) {
        guard let data = try? Data(contentsOf: file), let blocks = try? JSONDecoder().decode([String: Lossy<Finished>].self, from: data) else { return ([], []) }
        var seen = Set<String>()
        let all = blocks.values.flatMap(\.items).filter { $0.done != false }.sorted { ($0.at ?? "") > ($1.at ?? "") }.filter { seen.insert($0.task).inserted }
        return (all, Set((blocks["mac-app"]?.items ?? []).map(\.task)))
    }

    static func add(_ f: Finished) async -> Bool {
        guard let data = try? JSONEncoder().encode(f) else { return false }
        return await script("add", String(decoding: data, as: UTF8.self))
    }

    static func remove(_ id: String) async -> Bool { await script("remove", id) }

    /// The app's own folder has no scripts, and a new Mac has no Python. The main thread is the lock: only this app writes the file.
    @MainActor private static func write(_ cmd: String, _ value: String) -> Bool {
        var all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
        var block = all["mac-app"] as? [[String: Any]] ?? []
        if cmd == "add" {
            guard let e = (try? JSONSerialization.jsonObject(with: Data(value.utf8))) as? [String: Any], let id = e["task"] as? String else { return false }
            block.removeAll { $0["task"] as? String == id }; block.append(e)
        } else { block.removeAll { $0["task"] as? String == value } }
        all["mac-app"] = block
        guard let d = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }
        return (try? d.write(to: file, options: .atomic)) != nil
    }

    private static func script(_ cmd: String, _ value: String) async -> Bool {
        if Config.own { return await write(cmd, value) }
        let py = Config.resources.appendingPathComponent("record.py").path
        return await Shell.run("python3", ["-I", py, Config.folder.path, cmd, value]).code == 0
    }

    static func refs(in texts: [String?]) -> [String] {
        let all = texts.compactMap { $0 }.joined(separator: " ")
        let found = all.matches(of: #/\b[A-Z]{2,8}-\d+\b/#).map { String($0.output) }
        return found.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// What only this app needs to remember: ticks on steps, the last check of each card, strategy statuses.
struct LocalState: Codable {
    struct Check: Codable, Hashable { var short: String; var shortSr: String?; var note: String?; var at: Date; var looksDone: Bool; var later: String? }
    var steps: [String: Bool] = [:]
    var checks: [String: Check] = [:]
    var proposals: [String: String] = [:]
    var lastSync: Date?
    /// Sources that Claude fixed, by name. `how` goes along with every later run, so the next brief reads them.
    struct Fix: Codable, Hashable { var how: String; var at: Date; var day: String; var note: String }
    var fixes: [String: Fix]?
    /// When a step was ticked, so the history knows on which day.
    var ticked: [String: Date]?
    /// Steps that the person took off a card because they are not needed, by the same key as the ticks, and when.
    var removed: [String: Date]?
    /// What Claude did on the tasks, the oldest first.
    struct Work: Codable, Hashable { var card: String; var title: String; var at: Date; var done: Bool; var summary: String; var links: [Link] }
    var work: [Work]?

    static var file: URL { Config.support.appendingPathComponent("state.json") }
    static func load() -> LocalState { (try? JSONDecoder().decode(LocalState.self, from: Data(contentsOf: file))) ?? LocalState() }
    func save() { if let d = try? JSONEncoder().encode(self) { try? d.write(to: Self.file, options: .atomic) } }
}
