#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: runs commands from a file, so a test can use the app without the mouse. Not in the finished app.
@MainActor enum TestRemote {
    static func start() {
        guard Config.env["WORKLIGHT_TEST"] == "1" else { return }
        let file = Config.support.appendingPathComponent("cmd")
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
            try? FileManager.default.removeItem(at: file)
            MainActor.assumeIsolated { for l in text.split(separator: "\n") { run(l.split(separator: " ", maxSplits: 1).map(String.init)) } }
        }
    }

    private static func workLog(_ s: Store) -> String {
        var out = "jobs=\(s.jobs.count) own=\(s.ownFinished) checks=\(s.local.checks)\n"
        for (id, j) in s.works {
            guard let t = j.task else { continue }
            out += "\(id) session=\(t.session ?? "-")\nstate=\(t.state)\n"
            if let a = j.ask { out += "asks \(a.index + 1)/\(a.questions.count): \(a.current.text) \(a.answers["what"] ?? "")\n"; for o in a.current.options { out += "   [\(o.label)] \(o.detail)\n" } }
            for b in t.beats { out += "\(b.kind)\n"; for a in b.acts { out += "   \(a.en) = \(a.mark)\n" } }
        }
        return out
    }

    private static func run(_ c: [String]) {
        let s = Store.shared, v = c.count > 1 ? c[1] : ""
        withAnimation(.morph) {
            switch c[0] {
            case "page": s.page = Page(rawValue: v) ?? .today
            case "week": s.week = v == "on"; s.openCard = s.openCards(week: s.week).first?.id
            case "history": s.page = .today; s.span = .history; if !v.isEmpty { s.pastDay = v }
            case "open": s.pastCard = v; s.openCard = v; s.openNote = v; s.openProposal = v
            case "sr": s.sr = v == "on"
            case "steps": s.openSteps = v.isEmpty ? nil : v
            case "setup": s.setupDone = v != "on"
            case "changes": s.changes = [.init(title: "A test change", titleSr: "Test promena", detail: "From the test", detailSr: "Iz testa", card: nil)]; s.showChanges = true
            case "banner": s.banner = .init(title: "Sync is finished", text: "3 changes from 8 sources")
            case "problem": s.problem = .init(kind: v == "limit" ? .limit : .source, title: v == "limit" ? "Your plan limit is reached" : "Discord was not read", text: "Chrome is closed. Everything else is up to date.")
            case "picture": // the pictures of a card or of a proposal, or a list made of all of them
                let all = ((s.brief?.top?.items ?? []) + (s.brief?.week?.items ?? [])).compactMap(\.visuals) + s.notes(.checks).compactMap(\.visuals) + s.proposals(.all).compactMap(\.visuals), found = all.filter { !$0.isEmpty }
                s.picture = v == "off" || found.isEmpty ? nil : (v == "all" ? found.flatMap { $0 } : found[0], 0)
            default: break
            }
        }
        switch c[0] {
        case "chat": s.chat.show(v == "full" ? .full : .min)
        case "ask": s.chat.ask(v)
        case "ref": s.openCard(from: v)
        case "change": if let c = s.brief?.card(v) { s.change(c) } // the click on "Change the ticket"
        case "savetask": if let m = s.chat.messages.last(where: { $0.task != nil }) { s.chat.add(m) }
        case "away": s.showAway = v != "off"
        case "allow": s.chat.decide(v == "yes")
        case "halt": s.chat.stop()
        case "reset": s.chat.reset()
        case "hear": s.chat.voice.pretend(v) // speaks with a sound file
        case "voice": switch v { case "stop": s.chat.voice.stop(); case "cancel": s.chat.voice.cancel(); case "denied": s.chat.voice.problem = .denied; case "missing": s.chat.voice.problem = .missing; case "failed": s.chat.voice.problem = .failed; default: try? "\(s.chat.voice.state) draft=\(s.chat.draft)".write(to: Config.support.appendingPathComponent("voice.txt"), atomically: true, encoding: .utf8) }
        case "restore": s.chat.restore()
        case "explain": if let c = s.brief?.card(v) { s.explain(c.title, c.explain, c.deliverable.map { ("What you hand over", "\($0.type). \($0.what)") }) } else { s.explain = nil }
        case "chatlog": try? (s.chat.messages.map { "\($0.me ? "ME" : "CLAUDE") \($0.text)\n   next=\($0.next ?? "-") cards=\($0.cards) places=\($0.places) done=\($0.done) moves=\($0.moves) copy=\($0.copy) failed=\($0.failed)" }.joined(separator: "\n") + "\nworking=\(s.chat.working) unread=\(s.chat.unread) looking=\(s.chat.looking?.rawValue ?? "-") permission=\(s.chat.permission?.what ?? "-") live=\(s.chat.live.count)").write(to: Config.support.appendingPathComponent("chat.txt"), atomically: true, encoding: .utf8)
        case "work": s.work(on: v)
        case "workoff": s.showWork(nil)
        case "tab": s.settingsTab = SettingsPage.Tab(rawValue: v) ?? .general
        case "check": s.check(v, proposal: s.brief?.card(v) == nil)
        case "findprojects": s.findProjects()
        case "look": s.look(at: v.isEmpty ? nil : v.lowercased())
        case "lookalso": s.lookAlso(at: v.lowercased())
        case "only": s.choose { b in b.chosen = v.isEmpty ? nil : v.lowercased().components(separatedBy: ", ") }
        case "sendtest": // sends a text to the test page on this Mac, with a real run
            if let u = Config.env["WORKLIGHT_SENDTEST"] { let o = s.outgoing("test", to: "Test", url: u, text: v.replacingOccurrences(of: "|", with: "\n")); o.done = { try? "sent".write(to: Config.support.appendingPathComponent("sent.txt"), atomically: true, encoding: .utf8) }; s.send(o) }
        case "sendlog": if let o = s.outbox["test"] { try? "\(o.state) clip=\(NSPasteboard.general.string(forType: .string) ?? "-")".write(to: Config.support.appendingPathComponent("sendlog.txt"), atomically: true, encoding: .utf8) }
        case "outstate": // the message of the open task in one of its states: draft, waiting, sending, sent, failed or unclear
            for o in s.outbox.values { o.state = switch v { case "waiting": .waiting; case "sending": .sending; case "sent": .sent(Date()); case "failed": .failed("Chrome is not connected. Open Chrome and try again."); case "unclear": .unclear; default: .draft } }
        case "pretendcheck": // "run id", "yes id" or "no id": the check of one card, without Claude
            let p = v.split(separator: " ", maxSplits: 1).map(String.init)
            if p.count == 2 { s.pretendCheck(p[0], p[1]) }
        case "pretendreport": // an address in Figma, | and a comment: a finished task with one change, without Claude
            let p = v.components(separatedBy: "|")
            if p.count == 2, let c = s.en?.top?.items.first {
                let job = Job(.work(c.id), lines: []), t = TaskWork(title: c.title); job.task = t; s.works[c.id] = job
                t.said("I am changing the button."); t.close(.finished(.init(done: true, summary: "The button is ready.", links: [], message: nil, changes: [.init(where: "Figma, Worklight test 2, page System, component Button", what: "The new button of the parts screens.", url: p[0], comment: p[1])]))); s.showWork(job)
            }
        case "openpreview": if let t = s.openWork?.task, case .finished(let r) = t.state { Task { let ok = await r.preview?.open(); try? "\(String(describing: ok)) \(String(describing: r.preview))".write(to: Config.support.appendingPathComponent("preview.txt"), atomically: true, encoding: .utf8) } }
        case "trypreview": // folder|command|address
            let p = v.components(separatedBy: "|"), l = p.count == 3 ? LocalPreview(folder: p[0], command: p[1], url: p[2]) : nil
            Task { let ok = await l?.open(); try? "\(String(describing: ok))".write(to: Config.support.appendingPathComponent("preview.txt"), atomically: true, encoding: .utf8) }
        case "update": // "look", "install", "later" or one of the states, without GitHub
            let u = Updater.shared
            switch v { case "look": Task { await u.look(asked: true) }; case "install": u.install(); case "later": u.postpone()
            case "ready": u.found = .init(version: "9.9", file: URL(string: Release.page)!, sha256: ""); u.step = .idle
            case "loading": u.step = .loading; case "waiting": u.step = .waiting; case "failed": u.step = .failed(.noRight); default: u.found = nil; u.step = .newest }
        case "chats": s.showChats = v != "off"
        case "leavecomments": if let j = s.openWork { s.leaveComments(j) }
        case "commentlog": if let t = s.openWork?.task { try? "\(t.comments) \(t.waiting) \(t.state)".write(to: Config.support.appendingPathComponent("comments.txt"), atomically: true, encoding: .utf8) }
        case "workstop": if let j = s.openWork { s.stop(j) }
        case "goon": if let j = s.openWork { s.goOn(j, v) }
        case "workdone": if let j = s.openWork { s.finishWork(j) }
        case "pretendwork": s.pretendWork(v)
        case "pretendfix": // "run Jira", "done Jira" or "left Jira": the repair of a source, without Claude
            let p = v.split(separator: " ", maxSplits: 1).map(String.init)
            if p.count == 2 { s.pretendFix(p[0], p[1]) }
        case "worklog":
            try? workLog(s).write(to: Config.support.appendingPathComponent("work.txt"), atomically: true, encoding: .utf8)
        case "sync": s.read(.sync)
        case "pretend": s.pretendSync()
        case "stopsync": if let j = s.reader { s.stopSync(j) }
        case "asksync": if let j = s.reader { j.asks = [.init(request: "t", input: [:], questions: [Question(text: "Test?", options: [])], permission: false)] }
        case "writesync": if let j = s.reader { withAnimation(.morph) { j.writing = true } }
        case "hold": let j = Job(.sync, lines: Source.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, titleSr: $0.rawValue, mark: .waiting) }); j.mark("Jira", .done); j.mark("Granola", .reading); withAnimation(.smooth) { s.jobs.append(j) }
        case "click": // a click at a point from the top left, sent to the window itself, so the pointer does not move
            let p = v.split(separator: " ").compactMap { Double($0) }
            if p.count == 2, let w = NSApp.windows.first(where: { $0.title == "Worklight" }) {
                DispatchQueue.main.async { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: p[0], y: w.frame.height - p[1]), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) } } }
            }
        case "key": // one key press, sent to the window itself: tab, space, down, up, return, esc, or the letters as they are
            if let w = NSApp.windows.first(where: { $0.title == "Worklight" }) {
                let named: [String: (String, UInt16)] = ["down": ("\u{F701}", 125), "up": ("\u{F700}", 126), "return": ("\r", 36), "esc": ("\u{1B}", 53)]
                let keys: [(String, UInt16)] = named[v].map { [$0] } ?? (v == "tab" ? [("\t", 48)] : v == "space" ? [(" ", 49)] : v.map { (String($0), 0) })
                DispatchQueue.main.async { for (c, code) in keys { for t in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { w.sendEvent(e) } } } }
            }
        case "hover": // the pointer over a point from the top left, told to the window's own views
            let p = v.split(separator: " ").compactMap { Double($0) }
            if p.count == 2, let w = NSApp.windows.first(where: { $0.title == "Worklight" }), let view = w.contentView, let e = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: p[0], y: w.frame.height - p[1]), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                func all(_ x: NSView) -> [NSView] { [x] + x.subviews.flatMap(all) }
                DispatchQueue.main.async { for x in [w.contentView!.superview!] + all(view) { for t in x.trackingAreas {
                    guard let o = t.owner as? NSResponder else { continue }
                    if let n = NSEvent.enterExitEvent(with: .mouseEntered, location: e.locationInWindow, modifierFlags: [], timestamp: e.timestamp, windowNumber: w.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(t, to: Int.self), userData: nil) { o.mouseEntered(with: n) }
                    o.mouseMoved(with: e)
                } } }
            }
        case "float": NSApp.windows.first { $0.title == "Worklight" }?.level = v == "off" ? .normal : .floating // never covered, so nothing waits behind other windows
        case "seen": if let w = NSApp.windows.first(where: { $0.title == "Worklight" }) { try? "visible=\(w.occlusionState.contains(.visible)) page=\(s.page)".write(to: Config.support.appendingPathComponent("seen.txt"), atomically: true, encoding: .utf8) }
        case "front": NSApp.activate(ignoringOtherApps: true); NSApp.windows.first { $0.title == "Worklight" }?.orderFrontRegardless()
        case "permit": // the question that a sync asks when it wants more than reading
            if let j = s.reader { s.permissionForTest(j) }
        case "guests": if let m = s.brief?.meetings?.items.first(where: { $0.title.contains(v) }) { withAnimation { s.tip = .init(meeting: m, place: CGRect(x: 1322, y: 285, width: 355, height: 44)) } } else { s.tip = nil }
        case "stop": s.jobs.forEach { s.stop($0) }
        case "answer": if let j = s.questions.first { s.answer(j, v == "1" ? j.ask!.current.options[0].label : v) }
        case "done": s.finish(v)
        case "undo": s.undo(v)
        case "settings": s.showSettings(v != "off")
        case "menubar": // the same view as in the menu bar, in a window that a test can picture
            let p = NSPanel(contentRect: .init(x: 200, y: 300, width: 390, height: 460), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            p.title = "Panel"; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.contentView = NSHostingView(rootView: MenuBarPanel().environment(s)); p.orderFrontRegardless()
        case "size": let n = v.split(separator: " ").compactMap { Double($0) }; if n.count == 2 { DispatchQueue.main.async { NSApp.windows.first { $0.title == "Worklight" }?.setContentSize(.init(width: n[0], height: n[1])) } }
        case "frame": // x, y, width and height, also on another screen
            let n = v.split(separator: " ").compactMap { Double($0) }
            if n.count == 4 { DispatchQueue.main.async { NSApp.windows.first { $0.title == "Worklight" }?.setFrame(.init(x: n[0], y: n[1], width: n[2], height: n[3]), display: true) } }
        case "zoom": DispatchQueue.main.async { NSApp.windows.first { $0.title == "Worklight" }?.zoom(nil) }
        case "log": let state = s.jobs.map { j in "\(j.kind) " + j.lines.map { "\($0.id)=\($0.mark)" }.joined(separator: " ") + " ask=\(j.ask?.current.text ?? "-") what=\(j.ask?.answers["what"] ?? "")" }.joined(separator: "\n"); try? (state + "\nproblem=\(s.problem.map { "\($0.title): \($0.text)" } ?? "-") checks=\(s.local.checks) changes=\(s.changes.map(\.title)) finished=\(s.finished.count) own=\(s.ownFinished) light=\(s.light) window=\(s.openWork?.task?.title ?? "-") away=\(s.putAway.sorted().joined(separator: ",")) tip=\(s.tip.map { "\($0.meeting.title) \($0.place)" } ?? "-")").write(to: Config.support.appendingPathComponent("log"), atomically: true, encoding: .utf8)
        default: break
        }
    }
}
extension Store {
    func pretendFix(_ state: String, _ name: String) {
        let id = Self.fixID(name), job = works[id] ?? Job(.work(id), lines: [])
        if job.task == nil { job.task = TaskWork(title: title(of: id) ?? ""); works[id] = job; jobs.append(job) }
        if state != "run" { worked(job, .done(["done": state == "done", "summary": "Test", "how": "Use the test tool."], text: "")) }
    }
    func pretendCheck(_ state: String, _ id: String) {
        let job = checking(id) ?? Job(.check(id), lines: Self.checkLines("https://discord.com/x"))
        if checking(id) == nil { withAnimation(.morph) { jobs.append(job) } }
        if state != "run" { checked(job, id, .done(["done": state == "yes", "short": state == "yes" ? "The message to Ana with the prototype link is in #team-leads." : "The prototype is ready, but the message in #team-leads is not sent yet.", "short_sr": state == "yes" ? "Poruka za Anu sa linkom je u #team-leads." : "Prototip je spreman, ali poruka u #team-leads još nije poslata.", "note": "Seen in #team-leads."], text: "")) }
    }
    /// Shows the window of a task without Claude, in one of its states.
    func pretendWork(_ v: String) {
        guard let c = en?.top?.items.first else { return }
        let job = Job(.work(c.id), lines: []), t = TaskWork(title: title(of: c.id) ?? "")
        job.task = t; works[c.id] = job; jobs.append(job)
        t.said(L("I read the ticket and the last comments first.", "Prvo čitam tiket i poslednje komentare."))
        for (i, x) in [("mcp__claude_ai_Atlassian_MCP__getJiraIssue", ["issueIdOrKey": "ABC-12"]), ("mcp__claude_ai_Granola__search_meetings", ["query": "x"]), ("mcp__claude-in-chrome__navigate", ["url": "https://discord.com/channels/1/2"])].enumerated() { t.began("\(i)", x.0, x.1); t.ended("\(i)", failed: i == 1) }
        t.said(L("Now I look at the design in Figma.", "Sada gledam dizajn u Figmi."))
        t.began("9", "mcp__claude_ai_Figma__get_design_context", [:])
        let qs = [Question(text: L("The ticket names two options, and the comment from 22 Dec asks for a decision before the build. Which option do we design?", "Tiket navodi dve opcije, a komentar od 22. decembra traži odluku pre razvoja. Koju opciju dizajniramo?"), options: [.init(label: L("Option A, one list (Recommended)", "Opcija A, jedna lista (Recommended)"), detail: L("I draw it in Figma and link it in the ticket", "Crtam u Figmi i dajem link u tiketu")), .init(label: L("Option B, two tabs", "Opcija B, dva taba"), detail: L("I draw both tabs in Figma", "Crtam oba taba u Figmi")), .init(label: L("Ask the team first", "Prvo pitaj tim"), detail: L("I write a message, you send it", "Pišem poruku, ti šalješ"))]), Question(text: L("Which screens belong to it?", "Koji ekrani pripadaju ovome?"), options: [.init(label: "Desktop", detail: ""), .init(label: "Phone", detail: "375 wide")], many: true)]
        if v == "ask" { t.ended("9", failed: false); job.asks = [.init(request: "r", input: [:], questions: qs, permission: false)] }
        if v == "send" { t.ended("9", failed: false); sendForTest(job) }
        if v == "file" { t.ended("9", failed: false); permissionForTest(job) }
        if v == "done" || v == "open" {
            t.ended("9", failed: false); t.answered(qs[0].headline, qs[0].options[0].label); jobs.removeAll { $0.id == job.id }
            t.close(.finished(.init(done: v == "done", summary: L("I drew option A in Figma with all four states. The link is in the ticket. The team still has to confirm the empty state.", "Opcija A je nacrtana u Figmi, sa sva četiri stanja. Link je u tiketu. Tim još treba da potvrdi prazno stanje."), links: [.init(label: "Option A in Figma", url: "https://figma.com/x")], message: v == "done" ? nil : .init(to: "Ana", text: "Hey Ana\n\nOption A is in Figma, all four states. Can you check the empty state when you have a minute?", url: "https://discord.com/channels/@me/1"))))
        }
        if v == "stopped" { jobs.removeAll { $0.id == job.id }; t.close(.stopped) }
        if v == "failed" { jobs.removeAll { $0.id == job.id }; t.close(.failed(Self.explain("limit", Date(), self))) }
        showWork(job)
    }
}
#endif
