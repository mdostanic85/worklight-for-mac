import Foundation

/// Sorts what Claude wants to do: reading (`allow`), everything that sends or changes something (`ask`), and what never runs (`deny`).
/// What goes to other people (`leaves`) always waits for the person, whatever the settings say. Every other `ask` becomes a question only when
/// "Ask me first" is on (`Config.asksFirst`). Otherwise Claude just does it.
enum Policy {
    enum Decision: Equatable { case allow, ask(String), deny(String) }

    static func decide(tool: String, input: [String: Any], folder: URL, mayWriteBrief: Bool) -> Decision {
        if tool.hasSuffix("figma-console__figma_export_assets"), mayWriteBrief, let to = input["outputDir"] as? String, isBriefFile(to + "/x.jpg", folder), input["overwrite"] as? Bool != true, ["JPG", "PNG"].contains(input["format"] as? String ?? "") { return .allow }
        if tool.hasPrefix(pages) { return page(String(tool.dropFirst(pages.count)), input) }
        if tool.hasPrefix("mcp__") { return mcp(tool, input) }
        switch tool {
        case "Read", "Grep", "Glob":
            let path = (input["file_path"] as? String) ?? (input["path"] as? String) ?? folder.path
            return mayRead(path, folder) ? .allow : .ask("Read \(path)")
        case "ToolSearch", "Skill", "WebSearch", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "TodoWrite", "StructuredOutput", "ListMcpResourcesTool", "ReadMcpResourceTool":
            return .allow
        case "Write", "Edit":
            let path = (input["file_path"] as? String) ?? ""
            if mayWriteBrief && isBriefFile(path, folder) { return .allow }
            return .ask("Change the file \((path as NSString).lastPathComponent)")
        case "Bash":
            let command = (input["command"] as? String) ?? ""
            return bash(command, folder: folder, mayWriteBrief: mayWriteBrief) ? .allow : .ask("Run a command: \(command.prefix(220))")
        case "Artifact", "ArtifactData", "ArtifactComments": return artifact(tool, input)
        case "Task", "Agent":
            return .deny("The Worklight app does not start other agents. Do the reading yourself.")
        default:
            return .ask("Use the tool \(tool)")
        }
    }

    /// What the app does with a request. With the questions off, everything that stays with the person goes on by itself.
    static func settle(_ d: Decision, leaves: Bool, asksFirst: Bool = Config.asksFirst) -> Decision {
        if case .ask = d, !asksFirst, !leaves { return .allow }
        return d
    }

    // MARK: what goes to other people

    /// A message, a mail, a comment, an invitation, a ticket, a share: the person sees it first, always. Asked only about things that `decide` does not already allow.
    /// A connector that is not known here counts as one that sends. Free are files on this Mac, drawing in Figma, and drafts that only the person sees.
    static func leaves(_ tool: String, _ input: [String: Any]) -> Bool {
        let name = tool.components(separatedBy: "__").last ?? tool
        if tool.hasPrefix(pages) || tool == "Artifact" { return (input["shared_live"] as? String).map { $0 != "owner" } ?? false || talks(name) || talks(input["action"] as? String ?? "") }
        if tool == "Bash" { return sends(input["command"] as? String ?? "") }
        if tool.contains("claude-in-chrome") { return touches(name, input) }
        guard tool.hasPrefix("mcp__") else { return ["ArtifactComments", "SendMessage", "PushNotification", "RemoteTrigger", "CronCreate"].contains(tool) }
        if tool.lowercased().contains("figma") { return talks(name == "figma_call" ? input["tool"] as? String ?? "" : name) }
        return !isDraft(name, input)
    }
    private static func talks(_ name: String) -> Bool { let n = name.lowercased(); return ["comment", "feedback", "send", "share", "publish_library", "invite"].contains { n.contains($0) } }

    /// A mail that is only saved, a Confluence page that is still a draft, a new file in the person's own Drive.
    private static func isDraft(_ name: String, _ input: [String: Any]) -> Bool {
        let n = name.lowercased(), inner = input["inputs"] as? [String: Any] ?? input
        if n.contains("draft") { return !n.contains("send") }
        if n == "create_file" { return !input.keys.contains { $0.lowercased().contains("parent") } }
        let real = (n == "executewrite" ? input["name"] as? String ?? "" : name).lowercased()
        return real.hasPrefix("createconfluence") && !real.contains("comment") && (inner["status"] as? String)?.lowercased() == "draft"
    }

    /// A click, a key or typed text can send, and nobody can tell from outside. Looking and opening a page cannot.
    private static func touches(_ name: String, _ input: [String: Any]) -> Bool {
        if name == "browser_batch" { return ((input["actions"] as? [[String: Any]]) ?? []).contains { touches(($0["name"] as? String ?? "").components(separatedBy: "__").last ?? "", $0["input"] as? [String: Any] ?? [:]) } }
        return name == "computer" ? !looks.contains(input["action"] as? String ?? "") : name.contains("shortcut")
    }
    /// `• tabId 7: "Parts" ("http://localhost:8000/")`. The page writes its own title, so only the address at the very end of the line counts.
    static func tabs(in text: String) -> [Int: String] {
        guard text.contains("tabId") else { return [:] }
        return Dictionary(text.matches(of: #/(?m)^\s*[•-] tabId (\d+): .*\("(https?:\/\/[^"\s]+)"\)\s*$/#).compactMap { m in Int(m.output.1).map { ($0, String(m.output.2)) } }) { _, b in b }
    }
    /// Clicks and typing in a page that runs on this Mac, like a prototype that Claude is testing. Every action has to be in such a tab.
    static func local(_ tool: String, _ input: [String: Any], _ tabs: [Int: String]) -> Bool {
        guard tool.contains("claude-in-chrome") else { return false }
        func here(_ u: String?) -> Bool { u.flatMap { URL(string: $0)?.host() }.map { ["localhost", "127.0.0.1"].contains($0) } ?? false }
        func one(_ name: String, _ i: [String: Any]) -> Bool {
            let tab = here((i["tabId"] as? Int).flatMap { tabs[$0] })
            return name == "navigate" ? tab && here(i["url"] as? String) : name == "computer" ? tab : safeNames.contains(name)
        }
        let name = tool.components(separatedBy: "__").last ?? tool
        guard name == "browser_batch" else { return name == "computer" && one(name, input) }
        let all = (input["actions"] as? [[String: Any]]) ?? []
        return !all.isEmpty && all.allSatisfy { one(($0["name"] as? String ?? "").components(separatedBy: "__").last ?? "", $0["input"] as? [String: Any] ?? [:]) }
    }
    private static let looks = ["screenshot", "wait", "scroll", "zoom", "scroll_to", "hover"]

    /// Commands that can reach the network or another app. It goes by the words in the command, so a script that hides them is not found.
    static func sends(_ command: String) -> Bool {
        let c = command.lowercased()
        return c.contains(#/https?:\/\/|mailto:|\b(curl|wget|gh|osascript|shortcuts|mail|mailx|sendmail|ssh|scp|sftp|rsync|nc|vercel|wrangler|netlify)\b|\bgit\b.*\bpush\b|\b(npm|pnpm|yarn)\b.*\b(publish|deploy)\b|\b(smtplib|urllib|requests|webhook)\b|\bfetch\(/#)
    }

    /// Where it would go, so the person can open the place before the answer.
    /// The ticket that a request is for. Its text can name others, or things like "AC-1" that only look like one.
    static func issue(_ input: [String: Any]) -> String? {
        for k in ["issueIdOrKey", "issueKey", "key"] { if let v = (input[k] ?? (input["inputs"] as? [String: Any])?[k]) as? String, let r = Record.refs(in: [v]).first { return r } }
        return nil
    }
    static func place(_ input: [String: Any]) -> String? {
        let all = (try? JSONSerialization.data(withJSONObject: input, options: .withoutEscapingSlashes)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        if let r = issue(input) { return Config.jira + r }
        return all.firstMatch(of: #/https:\/\/[^\s"\\<>)]+/#).map { String($0.output) }
    }
    /// The part of a request that people will read, so the person can change it before it goes out. Not in Chrome, where a changed text would not fit the clicks around it, and not in HTML.
    static func textKey(_ tool: String, _ input: [String: Any]) -> [String]? {
        guard tool.hasPrefix("mcp__"), !tool.contains("claude-in-chrome") else { return nil }
        for (path, d) in [([String](), input), (["inputs"], input["inputs"] as? [String: Any] ?? [:])] where ((d["contentFormat"] ?? d["content_format"]) as? String)?.lowercased() != "html" {
            for k in ["commentBody", "body", "comment", "message", "content", "text", "description"] { if let t = d[k] as? String, !t.isEmpty, !t.hasPrefix("<") { return path + [k] } }
        }
        return nil
    }
    static func text(_ input: [String: Any], _ key: [String]) -> String? { (key.count > 1 ? input[key[0]] as? [String: Any] : input)?[key.last ?? ""] as? String }
    static func with(_ input: [String: Any], _ key: [String], _ text: String) -> [String: Any] {
        var i = input
        if key.count > 1 { var d = i[key[0]] as? [String: Any] ?? [:]; d[key[1]] = text; i[key[0]] = d } else if let k = key.first { i[k] = text }
        return i
    }
    static func no(_ leaves: Bool) -> String { leaves ? "\(Config.me) did not approve it, so nothing was sent. Leave it as a draft, and say where it is." : "\(Config.me) did not allow this. Go on without it." }

    // MARK: artifacts

    /// Looking is free. Everything that makes, changes or deletes asks. The chat remembers which ones it may go on with (`goesOn`).
    static func artifact(_ tool: String, _ input: [String: Any]) -> Decision {
        let action = input["action"] as? String ?? "publish", title = input["title"] as? String ?? input["label"] as? String ?? ""
        if tool != "Artifact" { return ["read", "list", "get", "query"].contains(action) ? .allow : .ask("Change an Artifact") }
        switch action {
        case "list", "quickstart": return .allow
        case "read": return input["out_dir"] == nil ? .allow : .ask("Save a part of an Artifact on this Mac")
        case "publish" where input["url"] == nil: return .ask("Make a private Artifact" + (title.isEmpty ? "" : ": \(title)"))
        case "publish": return .ask("Change an Artifact")
        default: return .ask("Artifact: \(action)")
        }
    }
    static func makesArtifact(_ tool: String, _ input: [String: Any]) -> Bool {
        tool == "Artifact" && (input["action"] as? String ?? "publish") == "publish" && input["url"] == nil || tool == pages + "create_from_type" || [pages + "publish_files", pages + "publish_version"].contains(tool) && input["slug"] == nil
    }

    /// Claude Code's own server for Artifacts. Its tools do the same as the Artifact tool, under their own names.
    static let pages = "mcp__claude-artifacts__"
    static let fills: Set<String> = ["publish_files", "publish_version", "edit_version", "upload_asset", "copy_file", "copy_asset", "db_write", "db_write_files", "db_str_replace"]
    static func page(_ name: String, _ input: [String: Any]) -> Decision {
        let verb = String(name.prefix { $0 != "_" })
        if ["guide", "describe", "get", "list", "read"].contains(verb) || ["db_get", "db_list", "db_query", "db_usage", "db_profiles", "db_whoami", "db_rules_get"].contains(name) { return .allow }
        let title = input["title"] as? String ?? ""
        return .ask(makesArtifact(pages + name, input) ? "Make a private Artifact" + (title.isEmpty ? "" : ": \(title)") : "Artifact: \(name.replacingOccurrences(of: "_", with: " "))")
    }

    /// the person allowed this Artifact in this chat, so its next versions need no new question. Not when it would delete something, overwrite somebody's version, or get access to connectors.
    static func goesOn(_ tool: String, _ input: [String: Any], mine: Set<String>, folder: URL = Config.folder) -> Bool {
        if tool.hasPrefix(pages) {
            guard fills.contains(String(tool.dropFirst(pages.count))), let slug = input["slug"] as? String, mine.contains(slug) || artifacts(in: slug).contains(where: mine.contains), input["shared_live"] == nil else { return false }
            // Only files that Claude may read anyway can go into it.
            return ((input["files"] as? [[String: Any]]) ?? []).allSatisfy { f in (f["path"] as? String).map { $0.hasPrefix("/") && mayRead($0, folder) } ?? true }
        }
        guard ["Artifact", "ArtifactData"].contains(tool), let url = input["url"] as? String, let id = artifacts(in: url).first, mine.contains(id) else { return false }
        if tool == "ArtifactData" { return !(input["action"] as? String ?? "").contains("delete") }
        return (input["action"] as? String ?? "publish") == "publish" && input["force"] as? Bool != true && input["capabilities"] == nil && input["from_url"] == nil
    }
    /// The ids in all addresses of Artifacts in a text.
    static func artifacts(in text: String) -> [String] {
        text.matches(of: #/claude\.ai\/(?:code\/)?artifact\/([A-Za-z0-9-]{8,})/#).map { String($0.output.1) } + text.matches(of: #/"slug"\s*:\s*"([0-9a-f-]{36})"/#).map { String($0.output.1) }
    }

    /// Claude's own temporary folder. What it writes there touches nothing of the person.
    static func isScratch(_ tool: String, _ input: [String: Any]) -> Bool {
        guard ["Write", "Edit"].contains(tool), let path = input["file_path"] as? String, path.hasPrefix("/"), !path.contains("/../") else { return false }
        let p = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        return p.wholeMatch(of: #/(\/private)?\/tmp\/claude-\d+\/.+\/scratchpad\/.+/#) != nil
    }

    // MARK: files

    /// Only the brief data and its pictures. The scripts, the template and the finished record stay out of reach.
    static func isBriefFile(_ path: String, _ folder: URL) -> Bool {
        guard path.hasPrefix("/"), !path.contains("/../") else { return false }
        let p = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        let root = folder.standardizedFileURL.resolvingSymlinksInPath().path
        return p == root + "/data.js" || (p.hasPrefix(root + "/out/img/") && ["jpg", "jpeg", "png"].contains((p as NSString).pathExtension.lowercased()))
    }

    /// A file of the prototype itself. Hidden folders stay out, because settings and permissions live there.
    static func isPrototypeEdit(_ tool: String, _ input: [String: Any], in folders: [String] = Config.workFolders) -> Bool {
        guard ["Edit", "Write"].contains(tool), let path = input["file_path"] as? String, path.hasPrefix("/") else { return false }
        let p = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path, roots = folders.map { URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath().path }
        return roots.contains { root in p.hasPrefix(root + "/") && !p.dropFirst(root.count).contains("/.") }
    }

    /// Somebody who starts new chose the folders for the work. A file anywhere else is refused, so nothing has to be asked.
    static func outside(_ tool: String, _ input: [String: Any]) -> Bool { Config.own && ["Edit", "Write", "NotebookEdit"].contains(tool) && !isPrototypeEdit(tool, input) && !isScratch(tool, input) }

    /// The brief, the skills, the prototype and Claude's own temporary files. Everything else on the Mac needs a yes.
    static func mayRead(_ path: String, _ folder: URL) -> Bool {
        let full = path.hasPrefix("~/") ? NSHomeDirectory() + path.dropFirst() : path.hasPrefix("/") ? path : folder.path + "/" + path
        let p = URL(fileURLWithPath: full).standardizedFileURL.resolvingSymlinksInPath().path
        let home = NSHomeDirectory(), roots = [folder.standardizedFileURL.resolvingSymlinksInPath().path, home + "/.claude/skills", home + "/.claude/plugins", home + "/.claude/projects", "/tmp/claude", "/private/tmp/claude"] + Config.workFolders
        return roots.contains { p == $0 || p.hasPrefix($0 + "/") || ($0.contains("tmp/claude") && p.hasPrefix($0)) }
    }

    // MARK: commands

    static func bash(_ command: String, folder: URL, mayWriteBrief: Bool) -> Bool {
        guard let parts = split(command), !parts.isEmpty else { return false }
        return parts.enumerated().allSatisfy { i, words in
            if i == 0, parts.count > 1, words.count == 2, words[0] == "cd" { return words[1] == folder.path }
            let line = words.joined(separator: " ")
            if ["python3 -I finished.py list", "pwd"].contains(line) { return true }
            if mayWriteBrief, ["python3 -I build.py", "python3 -I build.py --page"].contains(line) { return true }
            if mayWriteBrief, picture(words, folder) { return true }
            return reads(words, folder)
        }
    }

    /// "sips -s format jpeg -Z 1520 <picture> --out <a picture in out/img>", with nothing more.
    private static func picture(_ w: [String], _ folder: URL) -> Bool {
        guard w.count == 9, Array(w[0...4]) == ["sips", "-s", "format", "jpeg", "-Z"], Int(w[5]) != nil, w[7] == "--out" else { return false }
        let to = w[8].hasPrefix("/") ? w[8] : folder.path + "/" + w[8]
        return isBriefFile(to, folder) && to.hasPrefix(folder.path + "/out/img/") && ["png", "jpg", "jpeg"].contains((w[6] as NSString).pathExtension.lowercased())
    }

    /// Commands that can only print. Every path they name must be one that Claude may read.
    private static func reads(_ w: [String], _ folder: URL) -> Bool {
        guard let tool = w.first else { return false }
        var args = Array(w.dropFirst())
        switch tool {
        case "sleep": return args.count == 1 && (Int(args[0]).map { (1...30).contains($0) } ?? false) // Chrome needs a moment to connect
        case "open": // Figma itself or one of its files, always behind the other windows
            guard args.first == "-g" else { return false }
            return args.dropFirst() == ["-a", "Figma"] || (args.count == 2 && args[1].wholeMatch(of: #/figma:\/\/file\/[A-Za-z0-9]+/#) != nil)
        case "date": return args.allSatisfy { $0.hasPrefix("+") || $0 == "-u" }
        case "sed": // only "sed -n 10,20p file"
            guard args.count >= 2, args[0] == "-n", args[1].wholeMatch(of: #/\d+(,\d+)?p/#) != nil else { return false }
            args.removeFirst(2)
            guard !args.contains(where: { $0.hasPrefix("-") }) else { return false }
        case "grep": // the first word that is not an option is the pattern, not a path
            if let i = args.firstIndex(where: { !$0.hasPrefix("-") }) { args.remove(at: i) }
        case "head", "tail", "cat", "ls", "wc", "echo": break
        default: return false
        }
        return args.allSatisfy { $0.hasPrefix("-") || $0.allSatisfy(\.isNumber) || tool == "echo" || mayRead($0, folder) }
    }

    /// Splits a line into commands and words. Gives nil for anything that could write, run or expand something.
    static func split(_ command: String) -> [[String]]? {
        var parts: [[String]] = [], words: [String] = [], word = "", inWord = false, quote: Character?
        func endWord() { if inWord { words.append(word) }; word = ""; inWord = false }
        let c = Array(command.trimmingCharacters(in: .whitespacesAndNewlines))
        var i = 0
        while i < c.count {
            let ch = c[i]
            if let q = quote {
                if ch == q { quote = nil } else if q == "\"" && "$`\\".contains(ch) { return nil } else { word.append(ch) }
            } else if ch == "'" || ch == "\"" { quote = ch; inWord = true }
            else if ch == " " { endWord() }
            else if ch == "|" || ch == ";" || (ch == "&" && i + 1 < c.count && c[i + 1] == "&") {
                if ch == "&" || (ch == "|" && i + 1 < c.count && c[i + 1] == "|") { i += 1 }
                endWord(); guard !words.isEmpty else { return nil }; parts.append(words); words = []
            }
            else if "&<>`$(){}\n\\*?[]~!#".contains(ch) { return nil }
            else { word.append(ch); inWord = true }
            i += 1
        }
        guard quote == nil else { return nil }
        endWord(); if !words.isEmpty { parts.append(words) }
        return parts
    }

    // MARK: connectors

    static let readVerbs = ["get", "list", "search", "read", "find", "fetch", "discover", "whoami", "lookup", "guide"]
    static let safeNames: Set<String> = ["atlassianUserInfo", "executeRead", "create_session", "tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp", "get_page_text", "read_page", "find", "suggest_time"]

    static func mcp(_ tool: String, _ input: [String: Any]) -> Decision {
        let parts = tool.components(separatedBy: "__")
        let name = parts.last ?? tool, server = (parts.count > 1 ? parts[1] : "").replacingOccurrences(of: "claude_ai_", with: "").replacingOccurrences(of: "_", with: " ")
        if tool.contains("claude-in-chrome") { return chrome(name, input) }
        // Added in Claude Code it is "posthog", from the Claude account it is "claude_ai_PostHog".
        if server.lowercased().contains("posthog"), name == "exec" { return posthog((input["command"] as? String) ?? "") }
        if server == "figma-console" { return figma(name, input) }
        if safeNames.contains(name) { return .allow }
        let first = name.prefix { $0.isLowercase }.lowercased()
        return readVerbs.contains(first) ? .allow : .ask("Use \(server): \(name)")
    }

    /// PostHog has one tool, and its command says what it does: `call insight-delete {...}`. Only the name of the tool counts, because a query may have words like created_at in it.
    static func posthog(_ command: String) -> Decision {
        let c = command.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), words = c.prefix { $0 != "{" }.split { !$0.isLetter }.map(String.init)
        guard let first = words.first else { return .ask("Use PostHog") }
        if ["tools", "search", "info", "schema"].contains(first) { return .allow }
        let writes: Set = ["create", "update", "delete", "destroy", "patch", "enable", "disable", "archive", "unarchive", "merge", "send", "launch", "pause", "resume", "feedback", "add", "remove", "set", "reset", "start", "stop", "end", "ship", "run", "invite", "assign", "publish", "submit", "duplicate", "copy", "move", "restore", "cancel", "materialize", "upload", "import"]
        return first == "call" && words.count > 1 && writes.isDisjoint(with: words) ? .allow : .ask("Use PostHog: \(c.prefix(160))")
    }

    /// Figma Console names its tools figma_get_..., figma_set_... and so on. Only looking is free. figma_execute can change a file, so it asks.
    static func figma(_ name: String, _ input: [String: Any]) -> Decision {
        if name == "figma_call" { return figma(input["tool"] as? String ?? "", input["arguments"] as? [String: Any] ?? [:]) }
        let real = name.hasPrefix("figma_") ? String(name.dropFirst(6)) : name
        let looks = ["get", "list", "search", "browse", "capture", "take", "diagnose", "reconnect", "navigate", "enable", "find", "diff"]
        return looks.contains(String(real.prefix { $0 != "_" })) ? .allow : .ask("Use Figma Console: \(real.replacingOccurrences(of: "_", with: " "))")
    }

    static let hosts = ["discord.com", "prototype.example.com", "your-company.atlassian.net", "notes.granola.ai", "docs.google.com", "github.com", "example.com"]

    /// For everybody who picked chats in the first start: only those. A message inside a picked chat has a longer address, so the start decides.
    static func mayOpen(_ place: String) -> Bool { Profile.current.picked.contains { c in c.url.range(of: "channels/").map { let p = String(c.url[$0.lowerBound...]); return place == p || place.hasPrefix(p + "/") } ?? false } }

    /// In Chrome, Claude may open the known sites and look. Clicks and typing need a yes.
    static func chrome(_ name: String, _ input: [String: Any]) -> Decision {
        if name == "browser_batch" {
            for a in (input["actions"] as? [[String: Any]]) ?? [] {
                let d = chrome((a["name"] as? String ?? "").components(separatedBy: "__").last ?? "", a["input"] as? [String: Any] ?? [:])
                if d != .allow { return d }
            }
            return .allow
        }
        if safeNames.contains(name) || name == "list_connected_browsers" { return .allow }
        if name == "navigate" {
            let raw = (input["url"] as? String) ?? ""
            let host = URL(string: raw.contains("://") ? raw : "https://" + raw)?.host()?.lowercased() ?? ""
            if Config.own, host.hasSuffix("discord.com"), let place = raw.firstMatch(of: #/channels\/[^?#\s]+/#), !mayOpen(String(place.output)) { return .deny("\(Config.me) did not pick this Discord chat, so Worklight never opens it. It can be added in Settings, Sources.") }
            // An Artifact page, so Claude can look at what it made. The rest of claude.ai asks.
            if host == "claude.ai", raw.contains(#/^https:\/\/claude\.ai\/(code\/)?artifact\/[A-Za-z0-9-]+([#?].*)?$/#) { return .allow }
            return (hosts + [Config.site.replacingOccurrences(of: "https://", with: "")]).contains { host == $0 || host.hasSuffix("." + $0) } || raw == "back" ? .allow : .ask("Open \(raw.prefix(160)) in Chrome")
        }
        if name == "computer" {
            let action = (input["action"] as? String) ?? ""
            if looks.contains(action) { return .allow }
            let what = (input["action_summary"] as? String) ?? action.replacingOccurrences(of: "_", with: " ")
            return .ask("In Chrome: \(what)")
        }
        if ["javascript_tool", "form_input", "file_upload", "upload_image", "gif_creator"].contains(name) { return .deny("Worklight never allows this. Read the page from a screenshot, or go on without it.") }
        return .ask("Use Chrome: \(name.replacingOccurrences(of: "_", with: " "))")
    }
}

/// The eight sources the Sync ring counts.
enum Source: String, CaseIterable, Codable {
    case jira = "Jira", confluence = "Confluence", calendar = "Calendar", granola = "Granola", drive = "Drive", figma = "Figma", posthog = "PostHog", discord = "Discord"

    /// The sources that this person has. The ring and every sync count only them.
    static var mine: [Source] {
        guard Config.own else { return allCases }
        let off = Set(Profile.current.skipped)
        return allCases.filter { s in !off.contains(s.connector) }
    }
    /// The name of its connector in the Claude account. Discord has none.
    var connector: String { switch self { case .jira, .confluence: "Atlassian"; case .calendar: "Google Calendar"; case .drive: "Google Drive"; default: rawValue } }

    static func of(tool: String, input: [String: Any]) -> Source? {
        let t = tool.lowercased()
        if t.contains("google_calendar") { return .calendar }
        if t.contains("granola") { return .granola }
        if t.contains("google_drive") || t.contains("google_docs") { return .drive }
        if t.contains("figma") { return .figma }
        if t.contains("posthog") { return .posthog }
        if t.contains("claude-in-chrome") {
            let all = (try? JSONSerialization.data(withJSONObject: input)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            return all.contains("discord") ? .discord : nil
        }
        if t.contains("atlassian") {
            let op = (input["name"] as? String ?? "").lowercased() + t
            if op.contains("confluence") || op.contains("cql") { return .confluence }
            if op.contains("jira") || op.contains("jql") { return .jira }
        }
        return nil
    }

    static func of(url: String) -> Source? {
        if url.contains("atlassian.net/browse") { return .jira }
        if url.contains("atlassian.net/wiki") { return .confluence }
        if url.contains("discord.com") { return .discord }
        if url.contains("granola") { return .granola }
        if url.contains("docs.google.com") || url.contains("drive.google.com") { return .drive }
        if url.contains("figma.com") { return .figma }
        if url.contains("posthog") { return .posthog }
        return nil
    }

    static func of(label: String) -> Source? {
        let l = label.lowercased()
        if l.contains("gemini") { return .drive }
        if l.contains("calendar") { return .calendar }
        return allCases.first { l.contains($0.rawValue.lowercased()) }
    }
}
