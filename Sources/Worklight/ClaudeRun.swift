import Foundation

struct Question: Identifiable {
    struct Option: Identifiable { var label: String, detail: String; var id: String { label } }
    var text: String, options: [Option], many = false
    var id: String { text }

    /// Claude says what it found before or after the question. The question itself is the title, everything else goes under it.
    private var parts: (title: String, rest: String?) {
        var all: [String] = [], from = text.startIndex
        for r in text.ranges(of: #/[.!?]\s+/#) { all.append(text[from..<r.upperBound].trimmingCharacters(in: .whitespacesAndNewlines)); from = r.upperBound }
        all.append(text[from...].trimmingCharacters(in: .whitespacesAndNewlines)); all.removeAll(where: \.isEmpty)
        guard all.count > 1 else { return (text, nil) }
        let title = all.remove(at: all.lastIndex { $0.hasSuffix("?") } ?? all.count - 1)
        return (title, all.joined(separator: " "))
    }
    var headline: String { parts.title }
    var finding: String? { parts.rest }
}

/// One background run of the Claude Code that is installed on this Mac, with the person's own login.
/// The app talks to it in JSON lines: Claude's actions come out, and answers and permissions go in.
final class ClaudeRun: @unchecked Sendable {
    enum Event {
        case started(model: String)
        case toolStarted(id: String, name: String, input: [String: Any])
        case toolEnded(id: String, failed: Bool)
        case permission(request: String, tool: String, input: [String: Any])
        case limit(until: Date?)
        case models([String])
        /// What Discord showed last: its login page, or the chats.
        case discord(login: Bool)
        case ended(Outcome)
        /// The addresses that Chrome's tabs show now, by the tab.
        case tabs([Int: String])
        case session(String)
        /// Addresses of Artifacts in the result of an action.
        case artifacts(call: String, [String])
        /// A whole sentence that Claude wrote between two actions.
        case note(String)
        // only in the chat, where one process answers many questions
        case textStarted, text(String), textEnded
        /// Claude Code wrote something, also when it means nothing for the app. A long document comes as minutes of such lines.
        case alive
        case answered(Outcome)
    }
    struct ChatSetup { var rules: String, resume: String? }
    enum Outcome { case done([String: Any], text: String), failed(String), stopped }

    private let process = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
    private var buffer = Data(), errors = "", finished = false, stopping = false, chatting = false
    private let queue = DispatchQueue(label: "worklight.claude")
    @MainActor var onEvent: @MainActor (Event) -> Void
    /// Looks at a finished run before it closes. A text means that something is missing, and Claude goes on with it.
    @MainActor var review: (@MainActor ([String: Any]) -> String?)?
    private var first: Outcome?
    /// The run has to end with a structured result.
    private var structured = false, asked = 0
    private var beat = Date.distantPast

    @MainActor init(onEvent: @escaping @MainActor (Event) -> Void) { self.onEvent = onEvent }

    func start(prompt: String?, model: String, schema: String?, folder: URL, chrome: Bool, chat: ChatSetup? = nil, resume: String? = nil, notes: Bool = true) {
        guard let claude = Config.claude else { emit(.ended(.failed("not-found"))); return }
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--permission-mode", "default", "--permission-prompt-tool", "stdio", "--model", model]
        if let schema { args += ["--json-schema", schema]; structured = true }
        if let chat {
            chatting = true
            args += ["--include-partial-messages", "--append-system-prompt", chat.rules]
            if let id = chat.resume { args += ["--resume", id] }
        }
        if let resume { args += ["--resume", resume] }
        if chrome { args.append("--chrome") }
        #if DEBUG
        if Config.env["WORKLIGHT_PLAIN"] == "1" { args += ["--disallowedTools", "Skill,mcp__figma-console"] } // like a Mac where nobody added skills or Figma Console
        #endif
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = args
        process.currentDirectoryURL = folder
        process.environment = Config.childEnvironment.merging(chat == nil && notes ? [:] : ["CLAUDE_CODE_DISABLE_AUTO_MEMORY": "1"]) { $1 }.merging(chat == nil ? [:] : Self.making) { $1 } // the chat and the work on a task write no notes about the person
        process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            self?.queue.async { d.isEmpty ? () : self?.take(d) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            self?.queue.async { if let self, !d.isEmpty { self.errors = String((self.errors + String(decoding: d, as: UTF8.self)).suffix(2000)) } }
        }
        process.terminationHandler = { [weak self] p in
            self?.queue.asyncAfter(deadline: .now() + 0.4) {
                guard let self else { return }
                self.stdout.fileHandleForReading.readabilityHandler = nil; self.stderr.fileHandleForReading.readabilityHandler = nil
                self.finish(self.stopping ? .stopped : .failed(self.errors.isEmpty ? "Claude Code stopped with code \(p.terminationStatus)." : self.errors))
            }
        }
        do { try process.run() } catch { finish(.failed(error.localizedDescription)); return }
        write(["type": "control_request", "request_id": "init", "request": ["subtype": "initialize"]])
        if let prompt { say(prompt) }
    }

    /// Claude Code leaves its Artifact tool out of background runs. This turns it on for the chat. The app shows the link, so no browser opens by itself.
    static let making = ["CLAUDE_CODE_ARTIFACT": "1", "CLAUDE_CODE_ARTIFACT_AUTO_OPEN": "0"]

    func say(_ text: String) { write(["type": "user", "message": ["role": "user", "content": text]]) }
    /// Stops the answer, but keeps the conversation.
    func interrupt() { write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]]) }
    func close() { queue.async { [stdin] in try? stdin.fileHandleForWriting.close() }; stopping = true }

    func allow(_ request: String, input: [String: Any]) { reply(request, ["behavior": "allow", "updatedInput": input]) }
    func deny(_ request: String, _ why: String) { reply(request, ["behavior": "deny", "message": why]) }

    func stop() {
        stopping = true
        write(["type": "control_request", "request_id": "stop", "request": ["subtype": "interrupt"]])
        queue.asyncAfter(deadline: .now() + 1.5) { [process] in if process.isRunning { process.terminate() } }
    }

    private func reply(_ request: String, _ body: [String: Any]) {
        write(["type": "control_response", "response": ["subtype": "success", "request_id": request, "response": body]])
    }

    private func write(_ o: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: o) else { return }
        queue.async { [stdin] in try? stdin.fileHandleForWriting.write(contentsOf: d + Data([10])) }
    }

    private func emit(_ e: Event) { DispatchQueue.main.async { MainActor.assumeIsolated { self.onEvent(e) } } }

    private func finish(_ o: Outcome) {
        guard !finished else { return }
        finished = true
        emit(.ended(o))
    }

    private func take(_ data: Data) {
        buffer.append(data)
        if chatting, Date().timeIntervalSince(beat) > 1 { beat = Date(); emit(.alive) }
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            if let m = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { for e in Self.parse(m) { handle(e) } }
        }
    }

    private func handle(_ e: Event) {
        if case .ended(let o) = e, chatting { emit(.answered(o)) }
        else if case .ended(let o) = e {
            guard case .done(let d, _) = o, !stopping else { return end(o) }
            // Claude Code also reports an end when something in the background stops, like a test server. Without the result the work is not over, so the conversation must stay open.
            if structured, d.isEmpty, asked < 2 { asked += 1; return say("Go on until the job is finished, and then give the structured result.") }
            if let first { return end(d.isEmpty ? first : o) }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let more = self.review?(d)
                self.queue.async { if let more { self.first = o; self.say(more) } else { self.end(o) } }
            } }
        } else { emit(e) }
    }

    private func end(_ o: Outcome) {
        finish(stopping ? .stopped : o)
        try? stdin.fileHandleForWriting.close()
    }

    /// Turns one line from Claude Code into what the app cares about. Kept free of state, so tests can feed it lines.
    static func parse(_ m: [String: Any]) -> [Event] {
        switch m["type"] as? String {
        case "system":
            return m["subtype"] as? String == "init" ? [.started(model: m["model"] as? String ?? "")] + ((m["session_id"] as? String).map { [.session($0)] } ?? []) : []
        case "stream_event": return m["parent_tool_use_id"] is String ? [] : stream(m["event"] as? [String: Any] ?? [:])
        case "control_request":
            guard let r = m["request"] as? [String: Any], r["subtype"] as? String == "can_use_tool", let id = m["request_id"] as? String else { return [] }
            return [.permission(request: id, tool: r["tool_name"] as? String ?? "", input: r["input"] as? [String: Any] ?? [:])]
        case "control_response":
            let r = (m["response"] as? [String: Any])?["response"] as? [String: Any]
            return ((r?["models"] as? [[String: Any]])?.compactMap { $0["resolvedModel"] as? String ?? $0["value"] as? String }).map { [.models($0)] } ?? []
        case "assistant", "user":
            guard let blocks = (m["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return [] }
            return blocks.flatMap { b -> [Event] in
                switch b["type"] as? String {
                case "text":
                    let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return m["type"] as? String == "assistant" && !(m["parent_tool_use_id"] is String) && !t.isEmpty ? [.note(t)] : []
                case "tool_use": return [.toolStarted(id: b["id"] as? String ?? "", name: b["name"] as? String ?? "", input: b["input"] as? [String: Any] ?? [:])]
                case "tool_result":
                    let text = (b["content"] as? String) ?? ((b["content"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
                    let page: [Event] = text.contains("discord.com/login") ? [.discord(login: true)] : text.contains("discord.com/channels") ? [.discord(login: false)] : []
                    let tabs = Policy.tabs(in: text)
                    return (tabs.isEmpty ? [] : [.tabs(tabs)]) + [.toolEnded(id: b["tool_use_id"] as? String ?? "", failed: b["is_error"] as? Bool ?? false)] + page + { $0.isEmpty ? [] : [.artifacts(call: b["tool_use_id"] as? String ?? "", $0)] }(Policy.artifacts(in: text))
                default: return []
                }
            }
        case "rate_limit_event":
            guard let i = m["rate_limit_info"] as? [String: Any], i["status"] as? String == "rejected" else { return [] }
            return [.limit(until: (i["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) })]
        case "result":
            let text = m["result"] as? String ?? ""
            if m["is_error"] as? Bool == true || m["subtype"] as? String != "success" { return [.ended(.failed(text.isEmpty ? (m["subtype"] as? String ?? "error") : text))] }
            return [.ended(.done(m["structured_output"] as? [String: Any] ?? [:], text: text))]
        default: return []
        }
    }

    /// The answer while it is being written, word by word.
    private static func stream(_ e: [String: Any]) -> [Event] {
        let delta = e["delta"] as? [String: Any]
        switch e["type"] as? String {
        case "content_block_start": return (e["content_block"] as? [String: Any])?["type"] as? String == "text" ? [.textStarted] : []
        case "content_block_delta": return delta?["type"] as? String == "text_delta" ? [.text(delta?["text"] as? String ?? "")] : []
        case "message_delta": return delta?["stop_reason"] as? String == "end_turn" ? [.textEnded] : []
        default: return []
        }
    }

    static func questions(_ input: [String: Any]) -> [Question] {
        ((input["questions"] as? [[String: Any]]) ?? []).map { q in
            Question(text: q["question"] as? String ?? "", options: ((q["options"] as? [[String: Any]]) ?? []).map { .init(label: $0["label"] as? String ?? "", detail: $0["description"] as? String ?? "") }, many: q["multiSelect"] as? Bool ?? false)
        }
    }
}
