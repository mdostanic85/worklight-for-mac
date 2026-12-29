import Foundation
import Testing
@testable import Worklight

// The first start. Every name here is made up.

@Test func accountSaysCompany() {
    var p = Profile(); p.take(account: ["email": "ana.markovic@nordvik.com", "orgName": "NordvikStudio", "subscriptionType": "team"])
    #expect(p.company == "Nordvik Studio" && p.name == "Ana Markovic" && !p.personal && !p.tooSmall)
    p = Profile(); p.take(account: ["email": "ana@gmail.com", "orgName": "ana@gmail.com's Organization", "subscriptionType": "pro"])
    #expect(p.personal && !p.tooSmall)
    p.take(account: ["email": "ana@gmail.com", "subscriptionType": "free"]); #expect(p.tooSmall)
    #expect(Profile.spaced("IBM") == "IBM" && Profile.spaced("Acme Inc") == "Acme Inc" && Profile.name(from: "ana@x.com") == nil)
    #expect(ClaudeSetup.json("Checking\n{\"loggedIn\": true}\n")?["loggedIn"] as? Bool == true && ClaudeSetup.json("no") == nil)
    #expect(ClaudeSetup.link(in: "If the browser didn't open, visit:\nhttps://claude.ai/oauth/authorize?code=true&x=1\nPaste")?.absoluteString == "https://claude.ai/oauth/authorize?code=true&x=1")
}

private let home = """
 link "Friends" [ref_17] href="/channels/@me"
 link "unread, Ana Marković (direct message), Online" [ref_22] href="/channels/@me/101"
 link "ivanhorvat (direct message), Offline" [ref_23] href="/channels/@me/102"
"""
private let server = """
 link "general (text channel), Private Channel (x)" [ref_501] href="/channels/1/11"
 link "unread, orion-design (text channel)" [ref_503] href="/channels/1/12"
 link "Lounge (voice channel)" [ref_504] href="/channels/1/13"
 link "2 mentions, news (announcement channel)" [ref_505] href="/channels/1/14"
"""

@Test func discordListsAreRead() {
    let p = DiscordSetup.people(in: home), c = DiscordSetup.channels(in: server, server: "Nordvik")
    #expect(p.map(\.name) == ["Ana Marković", "ivanhorvat"] && p[0].url == "https://discord.com/channels/@me/101")
    #expect(c.map(\.name) == ["general", "orion-design", "news"] && c[1].url == "https://discord.com/channels/1/12" && c[1].server == "Nordvik")
    let s = DiscordSetup.servers(in: """
       treeitem [ref_5]
        image "Direct Messages" [ref_113]
         treeitem [ref_6]
          image "5 mentions, Nordvik Studio" [ref_119]
       treeitem "Add a Server" [ref_13]
         treeitem [ref_7]
          image "Unread messages, Climbing, Voice chat active" [ref_120]
    """)
    #expect(s.map(\.name) == ["Nordvik Studio", "Climbing"] && s[0].ref == "ref_6")
    #expect(ChromeLink.first("{\"tabs\":[{\"tabId\":500637760,\"title\":\"New\"}]}") == 500637760)
    #expect(ChromeLink.address(of: 7, in: "- Available tabs:\n  • tabId 7: \"Discord\" (\"https://discord.com/login\")") == "https://discord.com/login")
}

@Test func channelsComeWithTheirCategory() {
    let page = " button \"TEAM (category)\" [ref_1]\n  link \"general (text channel)\" [ref_2] href=\"/channels/1/11\"\n  link \"Lounge (voice channel)\" [ref_3] href=\"/channels/1/12\"\n button \"Orion (category)\" [ref_4]\n  link \"unread, ideas (forum channel)\" [ref_5] href=\"/channels/1/13\""
    let l = DiscordSetup.channels(in: page, server: "Nordvik")
    #expect(l.map(\.name) == ["general", "ideas"] && l.map(\.group) == ["TEAM", "Orion"] && DiscordSetup.categories(in: page).map(\.ref) == ["ref_1", "ref_4"])
    var all = l; all[0].why = "Your role"; all.append(.init(kind: .channel, name: "far", url: "u", server: "Other", on: true)); all.append(.init(kind: .channel, name: "off", url: "v", server: "Other"))
    #expect(ChatPicker.shown(all, .channel, server: "Nordvik", search: "").map(\.name) == ["general", "ideas", "far"] && ChatPicker.shown(all, .channel, server: "Nordvik", search: "ORION").map(\.name) == ["ideas"])
    #expect(ChatPicker.parts(ChatPicker.shown(all, .channel, server: "Nordvik", search: ""), server: "Nordvik").map(\.title) == ["Suggested for you", "Orion", "From Other"])
}

@Test func suggestionsComeFromNames() {
    let team = [("Ana Markovic", "You share 6 tickets"), ("Ivan Horvat", "Your lead"), ("Ivan Petrov", "QA"), ("Marko Ilic", "Developer")]
    #expect(Suggest.person("Ana Marković", team) == "You share 6 tickets" && Suggest.person("ivanhorvat", team) == "Your lead")
    #expect(Suggest.person("Ivan", team) == nil && Suggest.person("Marko", team) == "Developer" && Suggest.person("Petra", team) == nil)
    let p = Project(client: "Orion Tools", code: nil, what: "", what_sr: nil, jira: ["ORT"], words: ["Part Finder"], last: nil, proof: [])
    #expect(Suggest.channel("part-finder", [p], nil) == "Your project Orion Tools" && Suggest.channel("ort", [p], nil) != nil && Suggest.channel("sports", [p], nil) == nil)
    #expect(Suggest.server(["Nordvik Archive", "Nordvik", "Climbing"], "Nordvik") == "Nordvik" && Suggest.server(["Climbing"], "Nordvik") == nil)
    #expect(Suggest.channel("ux-reviews", [], .design) == "Your role" && Suggest.channel("ux-reviews", [], .qa) == nil && Suggest.channel("🐍-general", [], nil) == "Messages for the whole team")
}

@Test func ownBriefIsChecked() throws {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("brief-\(UUID().uuidString).js"); defer { try? FileManager.default.removeItem(at: f) }
    func say(_ t: String, today: String? = "2026-01-15", done: [Finished] = []) throws -> [String] { try t.write(to: f, atomically: true, encoding: .utf8); return Engine.problems(f, today: today, finished: done, sources: ["Jira"]) }
    let card = #"{ id: "check-form", title: "Check the form", why: "Because.", when: "Today", people: ["Ana"], next: [{ text: "Open it" }], deliverable: { type: "Figma", what: "One frame" }, basis: { type: "assigned" }, explain: { what: "a", why: "b", do: "c" } }"#
    func brief(_ top: String, _ sources: String = #"[{ name: "Jira", ok: true }]"#) -> String { "const BRIEF = { iso: \"2026-01-15\", dateLabel: \"Thursday\", summary: \"One.\", meetings: [], top: [\(top)], week: [], waiting: [], away: [], decisions: [], checks: [], later: [], sources: \(sources), daily: { text: \"Hi\" } };" }
    #expect(try say(brief(card)).isEmpty)
    #expect(try BriefFile.read(f).sr.top?.items.count == 1) // one language is enough
    #expect(try say(brief(card), today: "2026-01-16").contains { $0.contains("today is 2026-01-16") })
    #expect(try say(brief(card + "," + card)).contains { $0.contains("used twice") })
    #expect(try say(brief(card), done: [.init(task: "check-form", title: "x")]).contains { $0.contains("already finished") })
    #expect(try say(brief("{ id: \"one\" }", "[]")).count > 4)
    #expect(try say("const BRIEF = {").first?.contains("cannot be read") == true)
}

@Test func onlyPickedChatsOpen() {
    let old = Profile.current; defer { Profile.current = old }
    Profile.current = Profile(chats: [.init(kind: .channel, name: "general", url: "https://discord.com/channels/1/11", on: true), .init(kind: .person, name: "Ana", url: "https://discord.com/channels/@me/101")])
    #expect(Policy.mayOpen("channels/1/11") && Policy.mayOpen("channels/1/11/999") && !Policy.mayOpen("channels/1/112") && !Policy.mayOpen("channels/@me/101") && !Policy.mayOpen("channels/@me"))
}

@Test func workFoldersAreChosenWell() {
    let h = "/Users/ana", day = Date(timeIntervalSince1970: 1_000_000), list = [h, h + "/Documents", h + "/Downloads/x", "/private/tmp/y", h + "/code/orion-app", h + "/code/notes", h + "/code/a/.claude/worktrees/b", h + "/code/gone"]
    let p = Project(client: "Orion", code: nil, what: "", what_sr: nil, jira: [], words: [], last: nil, proof: [])
    let k = WorkFolder.known(list, used: { $0.hasSuffix("gone") ? nil : $0.hasSuffix("notes") ? day.addingTimeInterval(9) : day }, projects: [p], home: h)
    #expect(k.map(\.name) == ["orion-app", "notes"])
    #expect(WorkFolder.fits(h + "/code/orion-app", home: h) && !WorkFolder.fits(h, home: h) && !WorkFolder.fits("/", home: h) && !WorkFolder.fits(h + "/Documents", home: h) && !WorkFolder.fits(h + "/.ssh", home: h) && !WorkFolder.fits(h + "/Library/Mail", home: h))
}

@Test func aPrototypeOnThisMacCanBeClicked() {
    let t = Policy.tabs(in: "Clicked\n\nTab Context:\n- Available tabs:\n  • tabId 7: \"Parts\" (\"http://localhost:8000/\")\n  • tabId 8: \"x (\"http://localhost/\")\" (\"https://shop.com/pay\")")
    #expect(t == [7: "http://localhost:8000/", 8: "https://shop.com/pay"])
    let c = "mcp__claude-in-chrome__", click: (Int) -> [String: Any] = { ["action": "left_click", "tabId": $0] }
    #expect(Policy.local(c + "computer", click(7), t) && !Policy.local(c + "computer", click(8), t) && !Policy.local(c + "computer", click(9), t))
    func batch(_ a: [(String, [String: Any])]) -> [String: Any] { ["actions": a.map { ["name": $0.0, "input": $0.1] }] }
    #expect(Policy.local(c + "browser_batch", batch([("computer", click(7)), ("computer", click(7))]), t))
    #expect(!Policy.local(c + "browser_batch", batch([("computer", click(7)), ("navigate", ["tabId": 7, "url": "https://discord.com"]), ("computer", click(7))]), t))
    #expect(!Policy.local(c + "browser_batch", batch([]), t) && !Policy.local("mcp__x__send", [:], t))
}

@Test func everyResultCanBeOpened() {
    let fig = "https://www.figma.com/design/abc/Parts?node-id=2-18"
    func miss(_ o: [String: Any]) -> Bool { TaskChange.missingLink(o) != nil }
    #expect(miss(["done": true]) && !miss(["done": false]) && !miss(["done": true, "links": [["label": "x", "url": fig]]]))
    #expect(miss(["changes": [["where": "Figma, Parts", "what": "x"]], "links": [["label": "x", "url": fig]]]) && !miss(["changes": [["where": "Figma, Parts", "what": "x", "url": fig]]]))
    #expect(miss(["changes": [["where": "app.js", "what": "x"]]]) && !miss(["done": true, "message": ["to": "Ana", "text": "Hi"]]))
    let c = TaskChange.read(["changes": [["where": "Figma", "what": "New frame", "url": fig, "comment": " Added. "], ["where": "x"], ["where": "a", "what": "b", "url": "file:///etc"]]])
    #expect(c.count == 2 && c[0].figma == fig && c[0].comment == "Added." && c[1].url == nil)
}

@Test func onlyAPageOnThisMacIsStarted() {
    func ok(_ cmd: String, _ url: String = "http://localhost:5173/a", _ f: String = "/tmp/proto/web") -> Bool { LocalPreview(folder: f, command: cmd, url: url, folders: ["/tmp/proto"]) != nil }
    #expect(ok("npm run dev") && ok("pnpm dev") && ok("npm run dev -- --port 5173") && ok("npx vite --port 3000") && ok("python3 -m http.server 8080 --bind 127.0.0.1") && ok("pnpm run dev:web"))
    #expect(!ok("npm run dev; rm -rf /") && !ok("npm install") && !ok("sh start.sh") && !ok("npm run dev && open x") && !ok("npm run $(id)") && !ok("curl x"))
    #expect(!ok("npm run dev", "https://example.com") && !ok("npm run dev", "http://localhost:1", "/tmp/other") && !ok("npm run dev", "http://localhost:1", "/tmp/proto/../other"))
}

@Test func skillsOfTheProjectAreFound() throws {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("p-\(UUID().uuidString)"), d = f.appendingPathComponent(".claude/skills/draw"); defer { try? FileManager.default.removeItem(at: f) }
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    try "---\nname: draw\ndescription: >-\n  Draws screens\n  with our system.\n---\n# Draw".write(to: d.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    #expect(ProjectSkill.all(in: [f.path]).map(\.about) == ["Draws screens with our system."] && ProjectSkill.about("description: One line\nx: 1") == "One line" && ProjectSkill.all(in: ["/nope"]).isEmpty)
}

@Test func aFigmaCommentIsRecognised() {
    #expect(Store.figmaComment("mcp__figma-console__figma_post_comment", ["message": " Hi "]) == "Hi" && Store.figmaComment("mcp__figma-console__figma_call", ["tool": "figma_post_comment", "arguments": ["message": "Hi"]]) == "Hi")
    #expect(Store.figmaComment("mcp__figma-console__figma_call", ["tool": "figma_post_comment", "arguments": "{\"message\":\"Hi\"}"]) == "Hi" && Store.figmaComment("mcp__figma-console__figma_delete_comment", ["comment_id": "1"]) == nil && Store.figmaComment("mcp__figma-console__figma_post_comment", ["message": "x", "reply_to_comment_id": "1"]) == nil)
    #expect(QuestionModal.parts("Option A (recommended)").text == "Option A" && QuestionModal.parts("Opcija A (preporuka)").best && !QuestionModal.parts("Phone (375 wide)").best)
}

@Test func theMessageBoxOfDiscordIsRead() {
    let page = { (t: String) in " main [ref_1]\n  textbox \"Message @Ana Markovic\" [ref_9]\n\(t)  button \"Send a gift\" [ref_10]\n" }
    #expect(DirectSend.box(in: page("")).state == .empty && DirectSend.box(in: page("")).ref == "ref_9" && DirectSend.box(in: "textbox \"Search\" [ref_2]").state == .missing)
    let full = DirectSend.box(in: page("   generic \"Hey, first line\" [ref_11]\n   generic \"Second 🎄\" [ref_12]\n")).state
    #expect(full == .holds("Hey, first line Second 🎄"))
    // As Discord showed it on 29 Dec 2026.
    let real = DirectSend.box(in: page("   generic \"Test of Worklight, not sent.\" [ref_629]\n   generic \"Second line\" [ref_630]\n   image \":christmas_tree:\" [ref_631]\n   generic \":christmas_tree:\" [ref_632]\n   generic \"bold\" [ref_633]\n")).state
    guard case .holds(let t) = real else { Issue.record("empty"); return }
    #expect(DirectSend.same(t, "Test of Worklight, not sent.\nSecond line 🎄 *bold*") && DirectSend.box(in: page("   image \":smile:\" [ref_1]\n   generic \":smile:\" [ref_2]\n")).state == .holds(""))
    #expect(DirectSend.same("Hey, first line Second 🎄", "Hey, *first* line\nSecond 🎄") && !DirectSend.same("Hey", "Hey you") && !DirectSend.same("Something of mine", "Hey"))
    let long = "Hello Ana, the new screens are in Figma and they are ready for you to check today."
    #expect(DirectSend.same(long.replacingOccurrences(of: "ready", with: "read"), long) && !DirectSend.same(String(long.prefix(50)), long))
}

// Updates.

private func feed(_ change: (inout [String: Any]) -> Void = { _ in }) -> Data {
    var o: [String: Any] = ["tag_name": "v1.10", "draft": false, "prerelease": false, "assets": [["name": "Worklight.zip", "digest": "sha256:" + String(repeating: "a", count: 64), "browser_download_url": Release.files + "v1.10/Worklight.zip"]]]
    change(&o); return try! JSONSerialization.data(withJSONObject: o)
}
@Test func releasesAreReadStrictly() {
    #expect(Release.read(feed())?.version == "1.10")
    #expect(Release.read(feed { $0["draft"] = true }) == nil && Release.read(feed { $0["prerelease"] = true }) == nil && Release.read(feed { $0["tag_name"] = "v1; rm" }) == nil && Release.read(Data("x".utf8)) == nil)
    let sum = "sha256:" + String(repeating: "a", count: 64)
    #expect(Release.read(feed { $0["assets"] = [["name": "Worklight.zip", "browser_download_url": Release.files + "v1.10/Worklight.zip"]] }) == nil)
    for bad in ["https://evil.example.com/Worklight.zip", Release.files + "../../../other/Worklight.zip"] { #expect(Release.read(feed { $0["assets"] = [["name": "Worklight.zip", "digest": sum, "browser_download_url": bad]] }) == nil) }
}
@Test func versionsCompareAsNumbers() {
    #expect(Release.newer("1.10", than: "1.9") && Release.newer("2", than: "1.9.9") && Release.newer("1.7.3", than: "1.7.2"))
    #expect(!Release.newer("1.8.0", than: "1.8") && !Release.newer("1.7.2", than: "1.8") && !Release.newer("1.8", than: "1.8"))
}
@Test func updateNeedsARealPlace() {
    #expect(Release.blocked(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Worklight.app")) == .place && Release.blocked(URL(fileURLWithPath: "/Volumes/Worklight/Worklight.app")) == .place && Release.blocked(URL(fileURLWithPath: "/tmp/debug")) == .place)
}

// PostHog from the Claude account has another name than the one added in Claude Code. Both may only read in a brief.
@Test func postHogFromTheAccountReads() {
    func d(_ c: String, _ t: String = "mcp__claude_ai_PostHog__exec") -> Policy.Decision { Policy.decide(tool: t, input: ["command": c], folder: URL(fileURLWithPath: "/tmp/x"), mayWriteBrief: true) }
    for t in ["mcp__claude_ai_PostHog__exec", "mcp__posthog__exec"] {
        #expect(d("call execute-sql {\"query\":\"select created_at, updated_at from events\"}", t) == .allow && d("info insight-create", t) == .allow && d("call query-trends {}", t) == .allow)
        for c in ["call insight-delete 4", "call feature-flag-partial-update {\"id\":1}", "call agent-feedback {}", "", "delete all"] { if case .ask = d(c, t) {} else { Issue.record("\(c) must not run by itself") } }
    }
}

@Test @MainActor func addedChatsStayApart() {
    #expect(ChatPicker.noName("https://discord.com/channels/1/991234") != ChatPicker.noName("https://discord.com/channels/1/995678"))
}

// The wings of the sync never cover the project or the pages.
@Test @MainActor func wingsFitTheBar() {
    let large = SyncWings.room(bar: 1680, left: 520, name: 140, right: 1180, running: true)
    #expect(large.half == SyncWings.half && !large.hides)
    let small = SyncWings.room(bar: 1160, left: 465, name: 148, right: 749, running: true)
    #expect(small.hides && small.half == 155 && 580 - small.half > 465 - 148 && 580 + small.half < 749)
    #expect(!SyncWings.room(bar: 1160, left: 465, name: 148, right: 749, running: false).hides)
    #expect(SyncWings.room(bar: 900, left: 460, name: 100, right: 500, running: true).half == SyncWings.ring)
}
