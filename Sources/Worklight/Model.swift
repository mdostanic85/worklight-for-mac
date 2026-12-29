import AppKit
import Foundation

/// The app always works with Opus: 5.6, or a newer Opus as soon as this Mac's Claude Code offers one. Never another family.
enum Model {
    static let least = "claude-opus-5-6"
    static var current: String { [least, UserDefaults.standard.string(forKey: "newestOpus") ?? least].max { version($0).lexicographicallyPrecedes(version($1)) } ?? least }
    static var name: String { "Opus " + version(current).map(String.init).joined(separator: ".") }

    /// "claude-opus-5-6" is 5.6. A date at the end is not part of the version.
    static func version(_ id: String) -> [Int] {
        guard id.hasPrefix("claude-opus-") else { return [] }
        return id.dropFirst("claude-opus-".count).prefix { $0 != "[" }.split(separator: "-").compactMap { Int($0) }.filter { $0 < 100 }
    }
    /// Claude Code lists its models at every start, so a newer Opus is used from the next run on.
    static func learn(_ offered: [String]) {
        guard let best = offered.filter({ !version($0).isEmpty }).max(by: { version($0).lexicographicallyPrecedes(version($1)) }), version(current).lexicographicallyPrecedes(version(best)) else { return }
        UserDefaults.standard.set(best, forKey: "newestOpus")
    }
}

/// Discord is only readable through Chrome, with the person's own login there.
@MainActor enum Chrome {
    private static var app: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") }
    /// Opens Chrome behind the other windows when it is not running, so Claude can always reach Discord.
    static func ready() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty, let app else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: c)
    }
    static func login() {
        guard let app, let u = URL(string: "https://discord.com/login") else { return }
        NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
