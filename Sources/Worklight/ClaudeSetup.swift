import AppKit
import Foundation

/// Installing Claude Code, signing in to it and connecting the sources, without Terminal.
/// Worklight has no sign-in of its own: Claude Code opens its page, and the person signs in there. The app never sees a password.
@MainActor @Observable final class ClaudeSetup {
    static let shared = ClaudeSetup()
    enum Install: Equatable { case unknown, running, done, failed(String) }
    enum SignIn: Equatable { case unknown, out, waiting, done, failed(String) }

    private(set) var install = Install.unknown
    private(set) var signIn = SignIn.unknown
    @ObservationIgnored private var login: Process?
    @ObservationIgnored private var page: URL?

    // MARK: Claude Code

    /// The official installer puts everything in the person's own folder, so no administrator password is needed.
    func installIfNeeded() async {
        guard install != .running else { return }
        if Config.claude != nil { install = .done; return }
        install = .running
        do {
            let (script, answer) = try await URLSession.shared.data(from: URL(string: "https://claude.ai/install.sh")!)
            guard (answer as? HTTPURLResponse)?.statusCode == 200, String(decoding: script.prefix(2), as: UTF8.self) == "#!" else { throw URLError(.badServerResponse) }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("claude-install-\(UUID().uuidString).sh")
            try script.write(to: file); defer { try? FileManager.default.removeItem(at: file) }
            let r = await Shell.run("/bin/bash", [file.path])
            install = r.code == 0 && Config.claude != nil ? .done : .failed(String(r.out.suffix(200)))
        } catch { install = .failed(error.localizedDescription) }
    }

    /// What `claude auth status` says, or nil when nobody is signed in.
    func account() async -> [String: Any]? {
        guard let claude = Config.claude else { return nil }
        let out = await Shell.run(claude, ["auth", "status"]).out
        guard let o = Self.json(out), o["loggedIn"] as? Bool == true else { signIn = signIn == .waiting ? .waiting : .out; return nil }
        signIn = .done
        return o
    }
    /// The answer can have a line of text before or after it.
    nonisolated static func json(_ t: String) -> [String: Any]? {
        guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(t[a...b].utf8)) as? [String: Any]
    }

    /// Starts Claude Code's own sign-in and waits until it is finished in the browser.
    func start() {
        guard let claude = Config.claude else { return }
        cancel(); signIn = .waiting; page = nil
        let p = Process(), out = Pipe(), input = Pipe()
        p.executableURL = URL(fileURLWithPath: claude); p.arguments = ["auth", "login", "--claudeai"]
        p.environment = Config.childEnvironment.merging(Browser.environment) { $1 }
        p.standardInput = input; p.standardOutput = out; p.standardError = out
        var text = ""
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { text += String(decoding: d, as: UTF8.self); if self.page == nil { self.page = Self.link(in: text) } } }
        }
        p.terminationHandler = { [weak self] q in DispatchQueue.main.async { MainActor.assumeIsolated {
            guard let self, self.login === q else { return }
            self.login = nil
            if q.terminationStatus == 0 { Task { _ = await self.account() } } else if self.signIn == .waiting { self.signIn = .failed(String(text.suffix(160))) }
        } } }
        do { try p.run(); login = p } catch { signIn = .failed(error.localizedDescription) }
    }
    func openAgain() { if let page { Browser.open(page) } else { start() } }
    func cancel() { let p = login; login = nil; p?.terminate(); if signIn == .waiting { signIn = .out } }
    nonisolated static func link(in t: String) -> URL? { t.firstMatch(of: #/https:\/\/claude\.(?:ai|com)\/\S+/#).flatMap { URL(string: String($0.output)) } }

    // MARK: the sources

    enum Link: Equatable { case waiting, opening, inBrowser, connected, notAllowed, skipped }
    /// The sources that still need the person, in the order in which their pages open.
    private(set) var links: [(name: String, state: Link)] = []
    var current: String? { links.first { [.opening, .inBrowser, .waiting].contains($0.state) }?.name }
    var linked: Int { links.filter { $0.state == .connected }.count }
    @ObservationIgnored private var linkPage: URL?
    @ObservationIgnored private var run: Task<Void, Never>?

    func set(_ name: String, _ s: Link) { if let i = links.firstIndex(where: { $0.name == name }) { links[i].state = s } }

    /// Opens the page of each source, one after another. The next one comes by itself when the one before is connected or skipped.
    func connect(_ names: [String]) {
        run?.cancel()
        links = names.map { ($0, .waiting) }
        run = Task {
            for n in names where !Task.isCancelled { await connect(n) }
        }
    }
    private func connect(_ name: String) async {
        set(name, .opening); linkPage = nil
        let all = await Servers.ask(in: Config.folder) ?? []
        if Servers.state(of: name, in: all) == .connected { set(name, .connected); return }
        // The name as Claude Code knows it, like "claude.ai Granola". A source that is not in the account yet has none, and then its page on claude.ai opens.
        if let server = all.first(where: { $0.name.hasPrefix("claude.ai") && $0.name.localizedCaseInsensitiveContains(name) })?.name, let claude = Config.claude {
            linkPage = Self.link(in: await Shell.run(claude, ["mcp", "login", server, "--no-browser"]).out)
        }
        let u = linkPage ?? URL(string: "https://claude.ai/settings/connectors")!
        linkPage = u
        guard state(name) == .opening else { return }
        Browser.open(u); set(name, .inBrowser)
        while !Task.isCancelled, state(name) == .inBrowser {
            try? await Task.sleep(for: .seconds(3))
            if let now = await Servers.ask(in: Config.folder), Servers.state(of: name, in: now) == .connected, state(name) == .inBrowser { set(name, .connected) }
        }
    }
    private func state(_ n: String) -> Link? { links.first { $0.name == n }?.state }
    func openPageAgain() { if let linkPage { Browser.open(linkPage) } }
    func skip() { if let c = current { set(c, .skipped) } }
    func stopLinks() { run?.cancel() }
}
