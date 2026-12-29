import Foundation

/// Discord hides its login from new tabs once one of its tabs has finished loading. So all chats must be opened together,
/// right after each other. This gate looks at every tool call of every run and sends the wrong order back to Claude.
struct DiscordGate {
    static let together = "Open all Discord chats together: make the tabs first, then navigate all of them right after each other in one message, with no wait and no screenshot in between. Read them after that."
    private var owner = "", tabs = Set<String>(), last = Date.distantPast

    /// Gives a reason when this call would make Discord show its login page.
    mutating func refuse(_ who: String, tool: String, input: [String: Any], now: Date = Date()) -> String? {
        guard tool.contains("claude-in-chrome") else { return nil }
        let name = tool.components(separatedBy: "__").last ?? tool
        let steps: [(name: String, input: [String: Any])] = name == "browser_batch"
            ? ((input["actions"] as? [[String: Any]]) ?? []).map { (($0["name"] as? String ?? "").components(separatedBy: "__").last ?? "", $0["input"] as? [String: Any] ?? [:]) } : [(name, input)]
        func opens(_ s: (name: String, input: [String: Any])) -> Bool { s.name == "navigate" && (s.input["url"] as? String ?? "").contains("discord.com") }
        func tab(_ s: (name: String, input: [String: Any])) -> String { "\(s.input["tabId"] ?? "")" }

        var open = owner == who ? tabs : [], time = owner == who ? last : .distantPast
        if steps.contains(where: opens), owner != who, !tabs.isEmpty, now.timeIntervalSince(last) < 180 { return "Another job in Worklight reads Discord right now. Wait 10 seconds and try again." }
        var opened = false, paused = false
        for s in steps {
            if s.name == "tabs_close_mcp" { open.remove(tab(s)); if open.isEmpty { time = .distantPast; opened = false; paused = false } }
            else if opens(s) {
                if open.contains(tab(s)) { return "This tab already shows Discord. " + Self.together + " Close your Discord tabs first." }
                if paused { return Self.together }
                if !open.isEmpty, !opened, now.timeIntervalSince(time) > 6 { return "Your other Discord tabs are already loaded. Close all of them first, but keep one empty tab. " + Self.together }
                open.insert(tab(s)); time = now; opened = true
            }
            else if opened { paused = true }
        }
        if owner == who || steps.contains(where: opens) { owner = who; tabs = open; last = time }
        return nil
    }

    /// A job has Discord tabs open, or opened one only a moment ago.
    var busy: Bool { !tabs.isEmpty && Date().timeIntervalSince(last) < 180 }
    var opening: Bool { !tabs.isEmpty && Date().timeIntervalSince(last) < 8 }

    mutating func leave(_ who: String) { if owner == who { tabs = []; owner = "" } }
    @MainActor static var shared = DiscordGate()
}
