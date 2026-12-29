import Foundation

/// Who uses this app, and what the first start found out. No name, company or role is written in the code.
struct Profile: Codable, Equatable {
    /// A Discord chat that the person picked: a channel, or a person for a one-to-one chat. Nothing else is ever opened.
    struct Chat: Codable, Hashable, Identifiable {
        enum Kind: String, Codable { case channel, person }
        var kind: Kind, name: String, url: String, server: String? = nil, on = false
        /// The category of a channel, as Discord shows it.
        var group: String? = nil
        /// Why the app suggests it. Empty when it only stands in the list.
        var why: String? = nil
        /// The person added it by hand.
        var added: Bool? = nil
        var id: String { url }
    }
    enum Role: String, Codable, CaseIterable, Identifiable {
        case design = "Product design", development = "Development", product = "Product management", project = "Project management", qa = "QA", lead = "Team lead", other = "Other"
        var id: String { rawValue }
        /// Beside the logo. A role that fits nothing has no name there.
        var title: String { self == .other ? "My day" : rawValue }
        /// "a product designer", for the prompts.
        var words: String { switch self { case .design: "a product designer"; case .development: "a developer"; case .product: "a product manager"; case .project: "a project manager"; case .qa: "a QA engineer"; case .lead: "a team lead"; case .other: "a team member" } }
    }
    var name: String?, email: String?, company: String?, plan: String?
    var role: Role?
    /// The Jira and Confluence site, like "https://company.atlassian.net".
    var site: String?
    var chats: [Chat] = []
    /// Sources that the person skipped, by the name of the connector.
    var skipped: [String] = []
    /// The people this person works with, as the search for projects saw them.
    struct Mate: Codable, Hashable { var name: String, why: String }
    var mates: [Mate]?
    /// Where Claude may change files.
    var folders: [WorkFolder]?

    static var file: URL { Config.support.appendingPathComponent("profile.json") }
    /// Read once. It changes only through `save`.
    nonisolated(unsafe) static var current = load()
    static func load() -> Profile { (try? JSONDecoder().decode(Profile.self, from: Data(contentsOf: file))) ?? .init() }
    func save() { Self.current = self; if let d = try? JSONEncoder().encode(self) { try? d.write(to: Self.file, options: .atomic) } }

    var picked: [Chat] { chats.filter(\.on) }

    /// What the account of Claude Code says. A company shows only on a Team or Enterprise plan: a personal account has an organisation too, but it is named after the person.
    mutating func take(account o: [String: Any]) {
        email = o["email"] as? String
        plan = o["subscriptionType"] as? String
        company = ["team", "enterprise"].contains(plan ?? "") ? (o["orgName"] as? String).map(Self.spaced) : nil
        if name == nil, let e = email { name = Self.name(from: e) ?? NSFullUserName() }
    }
    /// "AcmeStudio" is written as "Acme Studio". A name with a space or in capitals stays.
    static func spaced(_ t: String) -> String { t.contains(" ") ? t : t.replacing(#/([a-z])([A-Z])/#) { "\($0.output.1) \($0.output.2)" } }
    /// "ana.markovic@company.com" is Ana Markovic. One word alone says nothing certain, so then the name from the Mac is used.
    static func name(from email: String) -> String? {
        let parts = (email.components(separatedBy: "@").first ?? "").components(separatedBy: ".").filter { $0.count > 1 && $0.allSatisfy(\.isLetter) }
        return parts.count == 2 ? parts.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ") : nil
    }
    var personal: Bool { company == nil }
    /// Claude Code does not run on the free plan.
    var tooSmall: Bool { ["free", "none"].contains(plan ?? "") }
}

/// Which channels and people the app suggests. It looks only at names: no chat is opened before the person picked it.
enum Suggest {
    static func plain(_ t: String) -> String { t.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber } }

    /// `people` are the teammates from Jira, the calendar and the meetings, with the reason.
    static func person(_ name: String, _ people: [(name: String, why: String)]) -> String? {
        let words = Set(name.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }.map(String.init)), whole = plain(name)
        guard !words.isEmpty else { return nil }
        // First the whole name, then the same first and last name in any order, then a nickname like "ivanpavaolozancic".
        for p in people {
            let w = p.name.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }.map(String.init)
            guard let first = w.first, let last = w.last else { continue }
            if plain(p.name) == whole || (w.count > 1 && words.contains(first) && words.contains(last)) || (w.count > 1 && whole.contains(first) && whole.contains(last)) { return p.why }
            // Only a first name on Discord counts when nobody else in the team has it.
            if words.count == 1, words.first == first, people.filter({ $0.name.lowercased().hasPrefix(first) }).count == 1 { return p.why }
        }
        return nil
    }

    /// Which suggestions are ticked from the start: the person's own project and role, the channel for everybody, and the people from their work. The rest is only offered.
    static func sure(_ why: String?, _ kind: Profile.Chat.Kind) -> Bool { why.map { kind == .person || $0.hasPrefix("Your ") || $0 == "Messages for the whole team" } ?? false }

    /// The company's own server. A company can have more than one, so the closest name wins.
    static func server(_ names: [String], _ company: String) -> String? {
        let c = plain(company)
        return c.isEmpty ? nil : names.filter { plain($0).contains(c) }.min { plain($0).count < plain($1).count }
    }

    static func channel(_ name: String, _ projects: [Project], _ role: Profile.Role?) -> String? {
        let n = plain(name), parts = Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        for p in projects {
            let names = [p.client, p.code].compactMap { $0 } + p.words + p.jira
            if names.contains(where: { let w = plain($0); return w.count > 2 && (w.count > 4 ? n.contains(w) : parts.contains(w)) }) { return "Your project \(p.name)" }
        }
        let mine: [String] = switch role { case .design: ["design", "ux", "ui", "figma"]; case .development: ["dev", "engineering", "backend", "frontend", "development"]; case .product, .project: ["product", "pm", "planning", "roadmap"]; case .qa: ["qa", "testing", "bugs"]; case .lead: ["leads", "management"]; default: [] }
        if !parts.isDisjoint(with: mine) || mine.contains(where: { $0.count > 3 && n.contains($0) }) { return "Your role" }
        if parts.contains("general") || n == "general" || n.hasSuffix("general") { return "Messages for the whole team" }
        if parts.contains("team"), !parts.contains("building") { return "Messages for the team" }
        return parts.contains("announcements") || parts.contains("announcement") ? "News for the whole team" : nil
    }
}
