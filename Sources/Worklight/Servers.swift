import Foundation

/// Which connectors really work. A session of Claude Code is asked for it, without a question to Claude, so it costs nothing.
/// `claude mcp list` is not enough: it does not start the servers on this Mac in a folder that nobody trusted yet (the app starts in "/"),
/// and it shows a plugin that is not signed in instead of the connector from claude.ai that does the work. Figma looked broken because of both.
enum Servers {
    enum State: Int, Comparable { case missing, failed, login, connected; static func < (a: State, b: State) -> Bool { a.rawValue < b.rawValue } }
    struct Server: Equatable { var name: String, status: String }

    static func ask(in folder: URL) async -> [Server]? {
        guard let claude = Config.claude else { return nil }
        return await withCheckedContinuation { done in DispatchQueue.global().async { done.resume(returning: read(claude, folder)) } }
    }

    private static func read(_ claude: String, _ folder: URL, _ more: [String] = []) -> [Server]? {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"] + more
        p.environment = Config.childEnvironment
        p.currentDirectoryURL = FileManager.default.fileExists(atPath: folder.path) ? folder : FileManager.default.homeDirectoryForCurrentUser
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // A server that never answers must not keep the check open.
        let watch = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: watch)
        defer { watch.cancel(); if p.isRunning { p.terminate() } }
        func send() { try? input.fileHandleForWriting.write(contentsOf: Data(#"{"type":"control_request","request_id":"servers","request":{"subtype":"mcp_status"}}"#.utf8) + Data([10])) }
        send()
        var buffer = Data(), last: [Server]?, rounds = 0
        while true {
            let d = output.fileHandleForReading.availableData
            guard !d.isEmpty else { return last }
            buffer.append(d)
            while let nl = buffer.firstIndex(of: 10) {
                let line = buffer.subdata(in: buffer.startIndex..<nl)
                buffer.removeSubrange(buffer.startIndex...nl)
                guard let found = parse(line) else { continue }
                last = found; rounds += 1
                // The connectors from claude.ai come a moment after the first answer.
                if rounds >= 3, !found.contains(where: { $0.status == "pending" }) || rounds > 20 { return found }
                Thread.sleep(forTimeInterval: 1); send()
            }
        }
    }

    /// The first run with Chrome writes the small file that lets the extension and Claude Code find each other. Chrome reads it when it starts.
    static func introduceChrome() async {
        guard let claude = Config.claude else { return }
        let file = NSHomeDirectory() + "/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.anthropic.claude_code_browser_extension.json"
        guard !FileManager.default.fileExists(atPath: file) else { return }
        _ = await withCheckedContinuation { done in DispatchQueue.global().async { done.resume(returning: read(claude, Config.folder, ["--chrome"])) } }
    }

    static func parse(_ line: Data) -> [Server]? {
        guard let m = try? JSONSerialization.jsonObject(with: line) as? [String: Any], m["type"] as? String == "control_response",
              let r = (m["response"] as? [String: Any])?["response"] as? [String: Any], let all = r["mcpServers"] as? [[String: Any]] else { return nil }
        return all.compactMap { s in (s["name"] as? String).map { Server(name: $0, status: s["status"] as? String ?? "") } }
    }

    /// A source can be connected in more than one way. The best one counts, because Claude uses the one that works.
    static func state(of source: String, in all: [Server]) -> State {
        all.filter { $0.name.localizedCaseInsensitiveContains(source) }.map { s in
            switch s.status { case "connected": .connected; case "needs-auth": .login; default: .failed }
        }.max() ?? .missing
    }
}
