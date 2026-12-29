import AppKit
import CryptoKit

/// A published version of Worklight on GitHub, and putting it in the place of the one that runs.
/// It takes files only from this repo, and only when they are exactly the file that GitHub describes.
struct Release: Equatable, Sendable {
    var version: String, file: URL, sha256: String

    static let feed = URL(string: "https://api.github.com/repos/mdostanic85/worklight-for-mac/releases/latest")!
    static let files = "https://github.com/mdostanic85/worklight-for-mac/releases/download/"
    static let page = "https://github.com/mdostanic85/worklight-for-mac/releases/latest"

    enum Trouble: Error, Equatable { case offline, noRelease, changed, notWorklight, oldMac(String), place, noRight }

    // MARK: finding

    static func latest(from feed: URL = feed, files: String = files) async throws -> Release {
        var r = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("Worklight", forHTTPHeaderField: "User-Agent"); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, answer) = try? await URLSession.shared.data(for: r) else { throw Trouble.offline }
        if let h = answer as? HTTPURLResponse, h.statusCode != 200 { throw Trouble.noRelease }
        guard let found = read(data, files: files) else { throw Trouble.noRelease }
        return found
    }

    /// Nothing without a checksum, from another place, or that is still a draft.
    static func read(_ data: Data, files: String = files) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["draft"] as? Bool != true, o["prerelease"] as? Bool != true, let tag = o["tag_name"] as? String,
              let a = (o["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Worklight.zip" }),
              let link = a["browser_download_url"] as? String, link.hasPrefix(files), !link.contains(".."), let file = URL(string: link),
              let sum = a["digest"] as? String, sum.hasPrefix("sha256:"), sum.count == 71 else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !v.isEmpty, v.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." }) else { return nil }
        return Release(version: v, file: file, sha256: String(sum.dropFirst(7)).lowercased())
    }

    /// 1.10 is newer than 1.9, and 1.8.0 is the same as 1.8.
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }
        return false
    }

    // MARK: installing

    /// Why this copy of the app cannot replace itself, or nil when it can.
    static func blocked(_ app: URL) -> Trouble? {
        if app.pathExtension != "app" || app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") { return .place }
        let fm = FileManager.default
        return fm.isWritableFile(atPath: app.deletingLastPathComponent().path) && fm.isWritableFile(atPath: app.path) ? nil : .noRight
    }

    /// Downloads the file, checks it, and puts the new app where the old one is. Until the last step nothing changes, and that step is all or nothing.
    func install(over app: URL, id: String) async throws {
        if let b = Self.blocked(app) { throw b }
        guard let (zip, answer) = try? await URLSession.shared.download(from: file) else { throw Trouble.offline }
        defer { try? FileManager.default.removeItem(at: zip) }
        if let h = answer as? HTTPURLResponse, h.statusCode != 200 { throw Trouble.offline }
        try await Task.detached { try put(zip, over: app, id: id) }.value
    }

    func put(_ zip: URL, over app: URL, id: String) throws {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: zip, options: .mappedIfSafe), SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256 else { throw Trouble.changed }
        // A folder on the same disk as the app, so the last step is a simple exchange.
        guard let room = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Trouble.noRight }
        defer { try? fm.removeItem(at: room) }
        guard Self.tool("/usr/bin/ditto", ["-x", "-k", zip.path, room.path]) else { throw Trouble.changed }
        let new = room.appendingPathComponent("Worklight.app")
        guard let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist")), info["CFBundleIdentifier"] as? String == id, info["CFBundleShortVersionString"] as? String == version,
              Self.tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path]) else { throw Trouble.notWorklight }
        if let need = info["LSMinimumSystemVersion"] as? String { let v = ProcessInfo.processInfo.operatingSystemVersion; if Self.newer(need, than: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)") { throw Trouble.oldMac(need) } }
        do { _ = try fm.replaceItemAt(app, withItemAt: new) } catch { throw Trouble.noRight }
    }

    private static func tool(_ path: String, _ args: [String]) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }

    /// A small helper waits until this app is closed, and then opens the new one. It gives up after a minute.
    static func reopen(_ app: URL) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null; do n=$((n+1)); [ $n -gt 300 ] && exit 1; sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        try? p.run()
    }
}
