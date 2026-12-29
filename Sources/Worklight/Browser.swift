import AppKit
import Foundation

/// Which browser opens the sign-in pages. Chrome when it is here: the Claude extension then uses the same sign-in, so the person signs in once.
@MainActor enum Browser {
    static var chrome: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") }
    static var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty }

    static func open(_ u: URL) {
        if let chrome { NSWorkspace.shared.open([u], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration()) } else { NSWorkspace.shared.open(u) }
    }
    static func show() { if let chrome { NSWorkspace.shared.openApplication(at: chrome, configuration: NSWorkspace.OpenConfiguration()) } }

    /// Claude Code opens its sign-in page with the program in BROWSER.
    static var environment: [String: String] {
        guard chrome != nil else { return [:] }
        let f = Config.support.appendingPathComponent("open-in-chrome.sh")
        try? "#!/bin/sh\nexec /usr/bin/open -b com.google.Chrome \"$@\"\n".write(to: f, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        return ["BROWSER": f.path]
    }
}

/// Discord has no connector, so Claude reads it in Chrome with Claude's own extension. This sets that up and lists the chats.
/// It asks Claude Code's part for Chrome directly, without a question to Claude, so it costs nothing.
/// It opens only Discord's start page and the list of channels. It never opens a chat, and it never types.
@MainActor @Observable final class DiscordSetup {
    static let shared = DiscordSetup()
    enum Step: Equatable { case idle, noChrome, installing, extensionNeeded, opening, signIn, listing, done, failed(String) }
    private(set) var step = Step.idle
    private(set) var people: [String] = []
    /// The lists from Discord, before the person picks.
    private(set) var found: [Profile.Chat] = []
    private(set) var servers: [String] = []
    private(set) var server: String?
    /// The closed categories are read after the list is on the screen already.
    private(set) var deeper = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var serverRefs: [(name: String, ref: String)] = []

    private static let turned = "turnedCategory"
    static let extensionID = "fcoeoabgfenejglbffodgkkbkcdhcgfn"
    static let store = URL(string: "https://chromewebstore.google.com/detail/claude/\(extensionID)")!

    func start(company: String?) { work?.cancel(); work = Task { await go(company) } }
    func stop() { work?.cancel(); step = .idle }
    func retry(company: String?) { start(company: company) }

    private func go(_ company: String?) async {
        guard Browser.chrome != nil else { step = .noChrome; return }
        step = .opening
        await Servers.introduceChrome()
        if await !connected() {
            await addExtension()
            step = .extensionNeeded
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); if await connected() { break } }
        }
        guard !Task.isCancelled else { return }
        step = .opening
        guard let c = await ChromeLink.open() else { step = .failed("Chrome did not answer."); return }
        defer { c.close() }
        guard let tab = await c.newTab(), await c.go(tab, "https://discord.com/channels/@me") else { step = .failed("Discord did not open in Chrome."); return }
        // Discord first shows its loading page. A login page that stays means that nobody is signed in there.
        var out = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard let u = await c.address(tab) else { step = .failed("The Discord tab was closed."); return }
            if u.contains("/channels/") { break }
            out += 1
            if out > 2 { step = .signIn }
        }
        guard !Task.isCancelled else { return }
        step = .listing; found = []
        var page = ""
        for _ in 0..<8 { // the lists come a moment after the page
            try? await Task.sleep(for: .seconds(1)); page = await c.page(tab, all: true); if !Self.people(in: page).isEmpty, !Self.servers(in: page).isEmpty { break }
        }
        serverRefs = Self.servers(in: page); servers = serverRefs.map(\.name)
        let mine = company.flatMap { n in Suggest.server(serverRefs.map(\.name), n) }.flatMap { n in serverRefs.first { $0.name == n } } ?? (serverRefs.count == 1 ? serverRefs.first : nil)
        // The people who are on the screen come at once, then the channels, and the rest of the people at the end.
        found = Self.people(in: page)
        if let mine { server = mine.name; _ = await channels(c, tab, mine) }
        guard !Task.isCancelled else { await c.shut(tab); return }
        step = .done
        if let server { await closed(c, tab, server) }
        deeper = true
        if !Task.isCancelled, await c.go(tab, "https://discord.com/channels/@me") { try? await Task.sleep(for: .seconds(2)); _ = await sweep(c, tab) { Self.people(in: $0) } }
        deeper = false
        await c.shut(tab)
    }

    /// The person works on another server than the one the app chose.
    func look(at name: String) {
        guard step == .done, server != name else { return }
        work?.cancel()
        work = Task {
            step = .listing; defer { if step == .listing { step = .done } }
            guard let c = await ChromeLink.open() else { return }
            defer { c.close() }
            guard let tab = await c.newTab(), await c.go(tab, "https://discord.com/channels/@me") else { return }
            var refs: [(name: String, ref: String)] = []
            for _ in 0..<6 { try? await Task.sleep(for: .seconds(1.5)); refs = Self.servers(in: await c.page(tab, all: true)); if !refs.isEmpty { break } }
            if let s = refs.first(where: { $0.name == name }) { server = name; _ = await channels(c, tab, s); step = .done; await closed(c, tab, name) }
            await c.shut(tab)
        }
    }

    /// The name of one chat that the person added by its link. Its page has the list with the name on the left.
    func name(of url: String) async -> String? {
        guard Browser.chrome != nil, Browser.running, let c = await ChromeLink.open() else { return nil }
        defer { c.close() }
        guard await c.here(), let tab = await c.newTab() else { return nil }
        var out: String?
        if await c.go(tab, url) {
            for _ in 0..<8 where out == nil && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let page = await c.page(tab, all: true)
                out = (Self.channels(in: page, server: "") + Self.people(in: page)).first { $0.url == url }?.name
            }
        }
        await c.shut(tab)
        return out
    }

    private func channels(_ c: ChromeLink, _ tab: Int, _ s: (name: String, ref: String)) async -> [Profile.Chat] {
        await c.click(tab, s.ref)
        for _ in 0..<6 {
            try? await Task.sleep(for: .seconds(1))
            if !Self.channels(in: await c.page(tab, all: true), server: s.name).isEmpty { break }
        }
        return await sweep(c, tab) { Self.channels(in: $0, server: s.name) }
    }

    /// Discord keeps only the part of a list in the page that is near the screen. So the list on the left is scrolled from the top to the end, and everything on the way counts.
    private func sweep(_ c: ChromeLink, _ tab: Int, _ read: (String) -> [Profile.Chat]) async -> [Profile.Chat] {
        for _ in 0..<3 { await c.scroll(tab, down: false, 10) }
        var out: [Profile.Chat] = [], same = 0
        for _ in 0..<40 where same < 2 && !Task.isCancelled {
            let new = read(await c.page(tab, all: true)).filter { n in !out.contains { $0.url == n.url } }
            same = new.isEmpty ? same + 1 : 0; out += new
            // Every part shows at once, so nobody waits for the whole list.
            found += new.filter { n in !found.contains { $0.url == n.url } }
            await c.scroll(tab, down: true, 5); try? await Task.sleep(for: .milliseconds(150))
        }
        return out
    }

    /// A closed category hides its channels, except the ones with something new. Each category that shows only a few is opened, read, and put back as it was.
    private func closed(_ c: ChromeLink, _ tab: Int, _ server: String) async {
        deeper = true; defer { deeper = false }
        var names: [String] = []
        for _ in 0..<3 { await c.scroll(tab, down: false, 10) }
        var same = 0
        for _ in 0..<40 where same < 2 && !Task.isCancelled {
            let new = Self.categories(in: await c.page(tab, all: true)).map(\.name).filter { !names.contains($0) }
            same = new.isEmpty ? same + 1 : 0; names += new
            await c.scroll(tab, down: true, 5); try? await Task.sleep(for: .milliseconds(200))
        }
        // The app was closed while a category was turned. It goes back first.
        if let left = UserDefaults.standard.string(forKey: Self.turned), left.hasPrefix(server + "|") { _ = await toggle(c, tab, String(left.dropFirst(server.count + 1))); UserDefaults.standard.removeObject(forKey: Self.turned) }
        for n in names where found.filter({ $0.server == server && $0.group == n }).count < 4 {
            guard !Task.isCancelled else { break }
            UserDefaults.standard.set(server + "|" + n, forKey: Self.turned)
            guard await toggle(c, tab, n) else { UserDefaults.standard.removeObject(forKey: Self.turned); continue }
            var new: [Profile.Chat] = []
            for k in 0..<2 {
                new += Self.channels(in: await c.page(tab, all: true), server: server).filter { x in !new.contains { $0.url == x.url } && !found.contains { $0.url == x.url } }
                if k == 0, !new.isEmpty { await c.scroll(tab, down: true, 3); try? await Task.sleep(for: .milliseconds(200)) } else { break }
            }
            if await toggle(c, tab, n) { UserDefaults.standard.removeObject(forKey: Self.turned) } // also when the work was stopped in between
            if !new.isEmpty { found += new }
        }
    }
    private func toggle(_ c: ChromeLink, _ tab: Int, _ name: String) async -> Bool {
        for k in 0..<12 {
            if let r = Self.categories(in: await c.page(tab, all: true)).first(where: { $0.name == name })?.ref { await c.click(tab, r); try? await Task.sleep(for: .milliseconds(350)); return true }
            await c.scroll(tab, down: k >= 6, k == 5 ? 10 : 6)
        }
        return false
    }

    private func connected() async -> Bool { guard let c = await ChromeLink.open() else { return false }; defer { c.close() }; return await c.here() }

    // MARK: the extension

    /// Chrome adds an extension from the store when it finds this file at its start, and asks the person to enable it.
    /// When Chrome is already open, or the file cannot be written, the extension's page in the store opens instead. So nobody has to restart Chrome.
    private func addExtension() async {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/External Extensions")
        guard !Browser.running else { return Browser.open(Self.store) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try #"{"external_update_url": "https://clients2.google.com/service/update2/crx"}"#.write(to: folder.appendingPathComponent(Self.extensionID + ".json"), atomically: true, encoding: .utf8)
            Browser.show()
        } catch { Browser.open(Self.store) }
    }
    func openStore() { Browser.open(Self.store) }

    // MARK: Chrome itself

    /// Google's own download. It is kept only when it is signed by Google.
    func installChrome(company: String?) {
        guard step == .noChrome else { return }
        step = .installing
        work = Task {
            let dmg = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-\(UUID().uuidString).dmg"), mount = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: dmg) }
            do {
                let (file, answer) = try await URLSession.shared.download(from: URL(string: "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg")!)
                guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                try FileManager.default.moveItem(at: file, to: dmg)
                guard await Shell.run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-mountpoint", mount.path]).code == 0 else { throw URLError(.cannotOpenFile) }
                let app = mount.appendingPathComponent("Google Chrome.app").path
                let real = await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=anchor apple generic and certificate leaf[subject.OU] = EQHXZ8M8AV", app]).code == 0
                let copied = real ? await Shell.run("/usr/bin/ditto", [app, "/Applications/Google Chrome.app"]).code == 0 : false
                _ = await Shell.run("/usr/bin/hdiutil", ["detach", mount.path])
                guard copied else { throw URLError(.cannotCreateFile) }
                await go(company)
            } catch { NSWorkspace.shared.open(URL(string: "https://www.google.com/chrome/")!); step = .noChrome; await waitForChrome(company) }
        }
    }
    private func waitForChrome(_ company: String?) async {
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); if Browser.chrome != nil { return await go(company) } }
    }

    // MARK: reading the lists

    private nonisolated static func unread(_ t: String) -> String { t.replacing(#/^(?:(?i)unread(?: messages)?|\d+ (?:unread )?mentions?|\d+ unread messages?),\s*/#, with: "").trimmingCharacters(in: .whitespaces) }

    /// `link "Ana Marković (direct message), Online" [ref_22] href="/channels/@me/123"`
    nonisolated static func people(in page: String) -> [Profile.Chat] {
        page.matches(of: #/link "([^"\n]+?) \(direct message\)[^"\n]*" \[ref_\d+\] href="(?:https:\/\/discord\.com)?(\/channels\/@me\/\d+)"/#)
            .map { .init(kind: .person, name: unread(String($0.output.1)), url: "https://discord.com" + $0.output.2) }
    }
    /// `button "TEAM (category)" [ref_8]` and under it `link "design (text channel), Private Channel" [ref_9] href="/channels/1/2"`
    nonisolated static func channels(in page: String, server: String) -> [Profile.Chat] {
        var seen = Set<String>(), group: String?, out: [Profile.Chat] = []
        for l in page.components(separatedBy: "\n") {
            if let m = l.firstMatch(of: #/button "([^"]+?) \(category\)/#) { group = String(m.output.1) }
            guard let m = l.firstMatch(of: #/link "([^"]+?) \((?!voice|stage)[a-z ]+ channel\)[^"]*" \[ref_\d+\] href="(?:https:\/\/discord\.com)?(\/channels\/\d+\/\d+)"/#), seen.insert(String(m.output.2)).inserted else { continue }
            out.append(.init(kind: .channel, name: unread(String(m.output.1)), url: "https://discord.com" + m.output.2, server: server, group: group))
        }
        return out
    }
    nonisolated static func categories(in page: String) -> [(name: String, ref: String)] { page.matches(of: #/button "([^"\n]+?) \(category\)[^"\n]*" \[(ref_\d+)\]/#).map { (String($0.output.1), String($0.output.2)) } }
    /// The servers on the left have no address, only a row and, right under it, a name.
    nonisolated static func servers(in page: String) -> [(name: String, ref: String)] {
        let lines = page.components(separatedBy: "\n")
        var out: [(name: String, ref: String)] = []
        for (i, l) in lines.enumerated() {
            guard let r = l.firstMatch(of: #/^\s*treeitem(?: "([^"]+)")? \[(ref_\d+)\]/#) else { continue }
            let own = r.output.1.map(String.init), under = lines[(i + 1)..<min(i + 4, lines.count)].prefix { !$0.contains("treeitem") }.lazy.compactMap { $0.firstMatch(of: #/"([^"]+)"/#).map { String($0.output.1) } }.first
            guard let n = (own ?? under).map({ unread($0).replacing(#/,\s*(?i)(?:voice|video|stage|screen)\b.*$/#, with: "") }), !n.isEmpty, !["Direct Messages", "Add a Server", "Discover", "Download Apps"].contains(n), !out.contains(where: { $0.name == n }) else { continue }
            out.append((n, String(r.output.2)))
        }
        return out
    }
}

/// Talks to the part of Claude Code that controls Chrome (`--claude-in-chrome-mcp`, the server that Claude itself uses). It is not in the documentation, so every answer can be missing.
final class ChromeLink: @unchecked Sendable {
    private let p = Process(), input = Pipe(), output = Pipe(), queue = DispatchQueue(label: "worklight.chrome")
    private var buffer = Data(), waiting: [Int: CheckedContinuation<String?, Never>] = [:], last = 0

    static func open() async -> ChromeLink? {
        guard let claude = Config.claude else { return nil }
        let c = ChromeLink()
        guard c.launch(claude) else { return nil }
        guard await c.send("initialize", ["protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "Worklight", "version": "1"]]) != nil else { c.close(); return nil }
        c.write(["jsonrpc": "2.0", "method": "notifications/initialized"])
        return c
    }
    private func launch(_ claude: String) -> Bool {
        p.executableURL = URL(fileURLWithPath: claude); p.arguments = ["--claude-in-chrome-mcp"]; p.environment = Config.childEnvironment
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] h in let d = h.availableData; self?.queue.async { d.isEmpty ? self?.end() : self?.take(d) } }
        do { try p.run(); return true } catch { return false }
    }
    func close() { queue.async { [self] in end(); output.fileHandleForReading.readabilityHandler = nil; if p.isRunning { p.terminate() } } }
    private func end() { let w = waiting; waiting = [:]; w.values.forEach { $0.resume(returning: nil) } }
    private func write(_ o: [String: Any]) { if let d = try? JSONSerialization.data(withJSONObject: o) { try? input.fileHandleForWriting.write(contentsOf: d + Data([10])) } }
    private func take(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer.subdata(in: buffer.startIndex..<nl); buffer.removeSubrange(buffer.startIndex...nl)
            guard let m = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let id = m["id"] as? Int, let w = waiting.removeValue(forKey: id) else { continue }
            let r = m["result"] as? [String: Any]
            w.resume(returning: r.map { r in ((r["content"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n") })
        }
    }
    private func send(_ method: String, _ params: [String: Any], wait: Double = 25) async -> String? {
        await withCheckedContinuation { c in queue.async { [self] in
            guard p.isRunning else { return c.resume(returning: nil) }
            last += 1; let id = last; waiting[id] = c
            write(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
            queue.asyncAfter(deadline: .now() + wait) { [self] in waiting.removeValue(forKey: id)?.resume(returning: nil) }
        } }
    }
    private func tool(_ name: String, _ args: [String: Any]) async -> String? { await send("tools/call", ["name": name, "arguments": args]) }

    /// The extension of this Mac's Chrome is connected.
    func here() async -> Bool { (await tool("list_connected_browsers", [:]))?.contains(#/"isLocal"\s*:\s*true/#) == true }
    func newTab() async -> Int? {
        // The group belongs to this connection, so its first tab is empty and nobody else's.
        (await tool("tabs_context_mcp", ["createIfEmpty": true])).flatMap(Self.first)
    }
    nonisolated static func first(_ t: String) -> Int? { t.firstMatch(of: #/(?i)tabId"?:?\s*(\d+)/#).flatMap { Int($0.output.1) } }
    func go(_ tab: Int, _ url: String) async -> Bool { await tool("navigate", ["tabId": tab, "url": url]) != nil }
    /// The address that the tab shows now, or nil when the tab is gone.
    func address(_ tab: Int) async -> String? {
        guard let t = await tool("tabs_context_mcp", [:]) else { return nil }
        return Self.address(of: tab, in: t)
    }
    nonisolated static func address(of tab: Int, in t: String) -> String? { t.components(separatedBy: "\n").first { $0.contains("\(tab)") && $0.contains("http") }.flatMap { $0.matches(of: #/https?:\/\/[^\s")]+/#).last.map { String($0.output) } } }
    func page(_ tab: Int, all: Bool) async -> String { await tool("read_page", ["tabId": tab, "filter": all ? "all" : "interactive", "max_chars": 300_000, "depth": 90]) ?? "" }
    /// The list on the left side of Discord.
    func scroll(_ tab: Int, down: Bool, _ n: Int) async { _ = await tool("computer", ["action": "scroll", "coordinate": [140, 400], "scroll_direction": down ? "down" : "up", "scroll_amount": n, "tabId": tab]) }
    func key(_ tab: Int, _ k: String) async { _ = await tool("computer", ["action": "key", "text": k, "tabId": tab]) }
    func click(_ tab: Int, _ ref: String) async { _ = await tool("computer", ["action": "left_click", "tabId": tab, "ref": ref]) }
    func shut(_ tab: Int) async { _ = await tool("tabs_close_mcp", ["tabId": tab]) }
}
