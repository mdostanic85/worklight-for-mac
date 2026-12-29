import SwiftUI

/// Where something was done or found. The icon says it before the text does.
struct Place {
    var name: String
    private var file: String? = nil
    private var symbol = "link"

    init(url: String?, note: String? = nil) {
        let u = (url ?? "").lowercased()
        let known: [(String, String, String)] = [
            ("discord.com", "Discord", "discord"), ("atlassian.net/browse", "Jira", "jira"), ("atlassian.net/jira", "Jira", "jira"), ("atlassian.net/wiki", "Confluence", "confluence"),
            ("github.com", "GitHub", "github"), ("figma.com", "Figma", "figma"), ("posthog.com", "PostHog", "posthog"), ("claude.ai", "Claude", "claude"),
            ("docs.google.com/presentation", "Google Slides", "googleslides"), ("docs.google.com/document", "Google Docs", "googledocs"), ("google.com/calendar", "Google Calendar", "googlecalendar"), ("calendar.google.com", "Google Calendar", "googlecalendar"), ("google.com", "Google Drive", "googledrive"), ("loom.com", "Loom", "loom"),
        ]
        if let k = known.first(where: { u.contains($0.0) }) { name = k.1; file = k.2 }
        else if u.contains("granola") { name = "Granola"; symbol = "waveform" }
        else if u.contains("workers.dev") { name = "Prototype"; symbol = "macwindow" }
        else if u.contains("staging.example.com") { name = "Staging"; symbol = "macwindow" }
        else if u.isEmpty { let onMac = note?.lowercased().hasPrefix("file") == true; name = onMac ? "File" : "Note"; symbol = onMac ? "doc.text" : "checkmark.circle" }
        else { name = URL(string: url ?? "")?.host() ?? "Link" }
    }

    /// The icon of one of the eight sources.
    init(source: Source) {
        self.init(url: [.jira: "atlassian.net/browse", .confluence: "atlassian.net/wiki", .calendar: "calendar.google.com", .granola: "granola", .drive: "drive.google.com", .figma: "figma.com", .posthog: "posthog.com", .discord: "discord.com"][source])
    }

    private static var loaded: [String: NSImage] = [:]
    var image: Image {
        guard let file else { return Image(systemName: symbol) }
        if let i = Self.loaded[file] { return Image(nsImage: i) }
        guard let i = NSImage(contentsOf: Config.resources.appendingPathComponent("icons/\(file).svg")) else { return Image(systemName: "link") }
        i.isTemplate = true; Self.loaded[file] = i
        return Image(nsImage: i)
    }
}

extension Source { var icon: Image { Place(source: self).image } }
