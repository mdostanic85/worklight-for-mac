import AppKit
import SwiftUI

// What Claude changed in a task: where, what exactly, a link to look at it, and the comments in Figma at each place.

/// One place that Claude made or changed.
struct TaskChange: Identifiable, Hashable {
    var `where`: String, what: String, url: String?, comment: String?
    var id: String { `where` + "|" + what }
    /// A comment needs the exact layer. The address of the change has it.
    var figma: String? { url.flatMap { u in u.contains("figma.com/") && u.contains("node-id=") ? u : nil } }

    static func read(_ o: [String: Any]) -> [TaskChange] {
        ((o["changes"] as? [[String: Any]]) ?? []).compactMap { c in
            func t(_ k: String) -> String? { (c[k] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
            guard let w = t("where"), let what = t("what") else { return nil }
            return .init(where: w, what: what, url: t("url").flatMap { $0.hasPrefix("https://") || $0.hasPrefix("http://") ? $0 : nil }, comment: t("comment"))
        }
    }
    /// Nobody should have to look for the result. What is wrong is said to Claude once.
    static func missingLink(_ o: [String: Any]) -> String? {
        let all = (o["changes"] as? [[String: Any]]) ?? [], links = (o["links"] as? [[String: Any]]) ?? [], preview = LocalPreview(o["preview"] as? [String: Any]) != nil
        let bare = all.filter { !(($0["url"] as? String)?.hasPrefix("http") ?? false) }.compactMap { $0["where"] as? String }
        let figma = bare.filter { $0.localizedCaseInsensitiveContains("figma") }
        if !figma.isEmpty { return "These changes in Figma have no link to the exact frame: \(figma.joined(separator: "; ")). Add it, and give the whole structured result again." }
        guard !all.isEmpty || o["done"] as? Bool == true, links.isEmpty, all.count == bare.count, !preview, (o["message"] as? [String: Any]) == nil else { return nil }
        return "The result has no link, so \(Config.me) cannot look at what you did. Add the exact address to \"changes\" or \"links\". For a prototype or code on this Mac, fill in \"preview\". If there is really nothing to open, say so in \"summary\". Then give the whole structured result again."
    }
}

/// A prototype on this Mac. Its server stops with the work, so the app starts it again when the person wants to see it.
struct LocalPreview: Hashable {
    var folder: String, command: [String], url: String

    init?(_ o: [String: Any]?) {
        guard let o, let f = o["folder"] as? String, let c = o["command"] as? String, let u = o["url"] as? String else { return nil }
        self.init(folder: f, command: c, url: u)
    }
    /// Only the usual commands that start a page, only in a chosen folder, and only an address on this Mac.
    init?(folder: String, command: String, url: String, folders: [String] = Config.workFolders) {
        let root = URL(fileURLWithPath: folder).standardizedFileURL.resolvingSymlinksInPath().path
        guard folders.map({ URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath().path }).contains(where: { root == $0 || root.hasPrefix($0 + "/") }),
              command.wholeMatch(of: #/(?:(?:npm|pnpm|yarn|bun)(?: run)? (?:dev|start|preview|storybook)(?::[a-z]+)?|npx (?:vite|serve|next dev)|python3 -m http\.server \d{4,5})(?: (?:-- )?(?:--port|-p|--bind|--filter) [\w.@\/-]+)*/#) != nil,
              let h = URL(string: url)?.host(), ["localhost", "127.0.0.1"].contains(h) else { return nil }
        self.folder = root; self.command = command.split(separator: " ").map(String.init); self.url = url
    }

    @MainActor private static var running: [String: Process] = [:]
    /// Starts the server when it does not answer yet, and then opens the page.
    @MainActor func open() async -> Bool {
        guard let u = URL(string: url) else { return false }
        if await !Self.answers(u) {
            Self.running[folder]?.terminate()
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = command
            p.currentDirectoryURL = URL(fileURLWithPath: folder); p.environment = Config.childEnvironment
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            Self.running[folder] = p
            for _ in 0..<60 { try? await Task.sleep(for: .milliseconds(500)); if await Self.answers(u) { break }; if !p.isRunning { return false } }
            guard await Self.answers(u) else { return false }
        }
        NSWorkspace.shared.open(u); return true
    }
    @MainActor static func stopAll() { running.values.forEach { $0.terminate() }; running = [:] }
    private static func answers(_ u: URL) async -> Bool {
        var r = URLRequest(url: u); r.timeoutInterval = 2
        return (try? await URLSession.shared.data(for: r).1 as? HTTPURLResponse).map { $0.statusCode < 500 } ?? false
    }
}

/// The skills of the project itself. Claude Code starts in the folder of the brief, so it does not see them by itself.
struct ProjectSkill: Hashable {
    var name: String, about: String, path: String
    static func all(in folders: [String]) -> [ProjectSkill] {
        folders.flatMap { f -> [ProjectSkill] in
            let root = URL(fileURLWithPath: f).appendingPathComponent(".claude/skills")
            return ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap { d in
                let file = d.appendingPathComponent("SKILL.md")
                return (try? String(contentsOf: file, encoding: .utf8)).map { .init(name: d.lastPathComponent, about: about($0), path: file.path) }
            }
        }
    }
    /// The description from the head of the file, on one line, also when it is folded over more lines.
    static func about(_ t: String) -> String {
        let l = t.components(separatedBy: "\n")
        guard let i = l.firstIndex(where: { $0.hasPrefix("description:") }) else { return "" }
        let more = l[(i + 1)...].prefix { $0.hasPrefix(" ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        let first = l[i].dropFirst("description:".count).trimmingCharacters(in: .whitespaces)
        return String(([first].filter { ![">", ">-", "|", "|-", ""].contains($0) } + more).joined(separator: " ").prefix(220))
    }
}

extension Store {
    /// The comments of a result, all together, after one click. Claude posts them, and the app lets only exactly these texts through.
    func leaveComments(_ job: Job) {
        guard let t = job.task, case .finished(let r) = t.state, !t.running else { return }
        let l = r.changes.filter { $0.comment != nil && $0.figma != nil }
        guard !l.isEmpty else { return }
        t.comments = .posting; t.before = t.state; t.waiting = l.compactMap(\.comment); t.state = .running; t.ended = nil
        job.started = Date(); job.asks = []
        launch(job, prompt: """
        \(Config.me) approved these comments. Post each one now with figma_post_comment of Figma Console (load it with ToolSearch, and figma_enable_toolsets when it is missing): "fileUrl" is the address, "node_id" is the layer from the address, and "message" is exactly the text, without any change.
        \(l.enumerated().map { "\($0.offset + 1). \($0.element.figma!)\n\($0.element.comment!)" }.joined(separator: "\n\n"))
        Do nothing else, and change nothing in the file. Then finish with the structured result: "done" is true when all are posted, "summary" says in one sentence what was posted.
        """, schema: Prompts.workSchema)
    }
    /// The text of a comment in Figma that Claude wants to post.
    nonisolated static func figmaComment(_ tool: String, _ input: [String: Any]) -> String? {
        if tool.hasSuffix("figma_call") { return figmaComment("figma-console__" + (input["tool"] as? String ?? ""), input["arguments"] as? [String: Any] ?? (input["arguments"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:]) }
        return tool.hasSuffix("figma-console__figma_post_comment") && input["reply_to_comment_id"] == nil ? (input["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }
}

/// What was done, every place with its link, and the comments that wait for one click.
struct ChangesView: View {
    var job: Job, result: TaskWork.Result
    @Environment(Store.self) private var store
    @State private var opening = false
    var body: some View {
        let l = result.changes, notes = l.filter { $0.comment != nil && $0.figma != nil }
        VStack(alignment: .leading, spacing: 18) {
            if l.isEmpty { actions(notes) } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) { Text(store.L("What changed and where", "Šta je menjano i gde")).font(F.head(15, .semibold)).foregroundStyle(C.lilac); Spacer(minLength: 0); actions(notes) }.padding(.bottom, 4)
                    ForEach(Array(l.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1) }
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.what).font(F.text(16)).foregroundStyle(C.ink)
                                Text(c.where).font(F.text(14)).foregroundStyle(C.mist)
                                if let t = c.comment, c.figma != nil { HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "text.bubble").font(.system(size: 12)).accessibilityHidden(true); Text(t).font(F.text(14)) }.foregroundStyle(C.soft).padding(.top, 2) }
                            }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            if let u = c.url { Button { store.open(u) } label: { HStack(spacing: 5) { Text(store.L("Open", "Otvori")); Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)) } }.buttonStyle(.link2) }
                        }.padding(.vertical, 12)
                    }
                }
            }
        }
    }

    /// Seeing the result and leaving the comments stand at the top, so nobody has to scroll for them.
    @ViewBuilder private func actions(_ notes: [TaskChange]) -> some View {
        HStack(spacing: 12) {
                if let p = result.preview {
                    Button { opening = true; Task { if await !p.open() { store.say(store.L("The prototype did not start", "Prototip se nije pokrenuo")) }; opening = false } } label: { HStack(spacing: 8) { if opening { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill") }; Text(store.L("Open the prototype", "Otvori prototip")) } }.buttonStyle(.frost).disabled(opening)
                }
                if !notes.isEmpty {
                    switch job.task?.comments ?? .waiting {
                    case .waiting: Button(store.L(notes.count == 1 ? "Leave the comment in Figma" : "Leave \(notes.count) comments in Figma", notes.count == 1 ? "Ostavi komentar u Figmi" : "Ostavi komentare u Figmi: \(notes.count)")) { store.leaveComments(job) }.buttonStyle(.frost)
                    case .posting: EmptyView()
                    case .posted: Label(store.L("The comments are in Figma", "Komentari su u Figmi"), systemImage: "checkmark").font(F.head(15, .semibold)).foregroundStyle(C.mint)
                    case .failed: Text(store.L("Some comments were not posted.", "Neki komentari nisu ostavljeni.")).font(F.text(15)).foregroundStyle(C.amber); Button(store.L("Try again", "Probaj ponovo")) { store.leaveComments(job) }.buttonStyle(.link2)
                    }
                }
            }
    }
}
