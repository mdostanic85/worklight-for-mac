import SwiftUI

/// The first start. It is in English only. The app does everything that it can by itself: it installs Claude Code, sees the company, finds what is connected,
/// opens the pages for the rest one after another, sets up Discord in Chrome, and suggests the projects, channels and people. The person clicks, checks and confirms.
/// The main button always stands in the same place, on the left. What happens stands on the right.
struct Setup: View {
    enum Step: Equatable { case open, browser, personal, plan, company, connect, discord, check, chats }
    @Environment(Store.self) private var store
    @State private var step = Step.open
    @State private var profile = Profile.current
    @State private var known = false
    private var claude: ClaudeSetup { .shared }
    private var check: Checkup { .shared }
    private var discord: DiscordSetup { .shared }

    /// What the app asks for. PostHog only counts when the account already has it.
    static let wanted = ["Atlassian", "Google Calendar", "Google Drive", "Granola", "Figma"]
    private var working: [Checkup.Connector] { Checkup.connectors.filter { check.connected?[$0.name] == .connected } }
    private var missing: [String] { Self.wanted.filter { n in check.connected?[n] != .connected } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let l = Logo.image { Image(nsImage: l).resizable().scaledToFit().frame(width: 126).accessibilityLabel("Worklight") }
                Spacer()
                SetupSteps(at: [.open, .browser, .personal, .plan].contains(step) ? 0 : [.company, .connect, .discord].contains(step) ? 1 : 2)
            }.frame(height: 48).padding(.top, 44).appear(.row, 0.1)
            HStack(alignment: .center, spacing: 72) {
                VStack(alignment: .leading, spacing: 18) { left }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 16) { right }.frame(width: 600)
            }
            .id(step).transition(.opacity).frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 40).frame(maxWidth: 1280)
        .task { await begin() }
        .onChange(of: claude.signIn) { if claude.signIn == .done, step == .browser { Task { await enter() } } }
        .onChange(of: claude.current) { if step == .connect, claude.current == nil { Task { await connected() } } }
        .onChange(of: claude.links.map(\.state)) { if claude.links.contains(where: { $0.name == "Atlassian" && $0.state == .connected }) { findProjects() } }
        .onChange(of: discord.step) { if step == .discord, discord.step == .done { go(.check) } }
    }

    // MARK: the way through

    private func go(_ s: Step) { withAnimation(.smooth(duration: 0.3)) { step = s; store.light += 1 } }

    private func begin() async {
        async let i: Void = claude.installIfNeeded()
        if let a = await claude.account() { profile.take(account: a); known = true }
        await i
        if known { await check.run() } else if claude.signIn == .unknown { _ = await claude.account() }
    }
    private func signIn() {
        go(.browser)
        Task { await claude.installIfNeeded(); if claude.install == .done { claude.start() } }
    }
    /// The account is known: a company, a personal account, or a plan on which Claude Code does not run.
    private func enter() async {
        guard let a = await claude.account() else { return }
        profile.take(account: a); profile.save()
        go(profile.tooSmall ? .plan : profile.personal ? .personal : .company)
        await check.run(again: true)
        if check.connected?["Atlassian"] == .connected { findProjects() }
    }
    private func findProjects() { if store.projects.found.isEmpty, store.projectSearch == nil { store.findProjects() } }
    private func connect() { go(.connect); claude.connect(missing) }
    private func connected() async {
        await check.run(again: true)
        profile = Profile.current
        profile.skipped = Checkup.connectors.map(\.name).filter { check.connected?[$0] != .connected }; profile.save()
        guard step == .connect else { return }
        if working.isEmpty { return go(.company) }
        go(.discord); discord.start(company: profile.company)
    }
    private func skipDiscord() {
        discord.stop(); profile = Profile.current
        if !profile.skipped.contains("Discord") { profile.skipped.append("Discord") }
        profile.save(); go(.check)
    }
    private func afterCheck() {
        store.confirmProjects(); profile = Profile.current
        if profile.skipped.contains("Discord") || discord.found.isEmpty { finish() } else { go(.chats) }
    }
    private func finish() {
        profile = Profile.current
        if profile.picked.isEmpty, !profile.skipped.contains("Discord") { profile.skipped.append("Discord"); profile.save() }
        Engine.prepare(); Notifications.ask()
        UserDefaults.standard.set(true, forKey: "ownBrief"); UserDefaults.standard.set(true, forKey: "morning")
        withAnimation(.smooth(duration: 0.35)) { store.setupDone = true }
        store.problem = nil
        store.read(.build)
    }

    // MARK: left: what this is, and the one thing to do

    @ViewBuilder private var left: some View {
        switch step {
        case .open where known:
            title("Hi\(first). Claude already works on this Mac."); text("Go on with the same account, without the browser and without a password.")
            buttons { main("Continue") { Task { await enter() } }; quiet("Another account") { known = false; signIn() } }
        case .open:
            title("Welcome. First, sign in to Claude."); text("Worklight runs on Claude Code on this Mac, with your own plan. No new account and no new password.")
            buttons { main("Open Claude sign-in", action: signIn) }; small("Google, email or company sign-in: you choose on the Claude page.")
        case .browser:
            title("Confirm in your browser"); text("The Claude page is open. Choose your work account and confirm. This screen moves on by itself.")
            if case .failed(let why) = claude.signIn { Alert(kind: .warning, title: "The sign-in did not finish", text: why) { EmptyView() } }
            buttons { frost("Open the page again") { claude.openAgain() }; quiet("Back") { claude.cancel(); go(.open) } }
        case .personal:
            title("This is your personal Claude account"); text("With it, Worklight can’t see your company. If you have a work account, use that one.")
            buttons { main("Sign in with work account", action: signIn); quiet("Stay with personal") { go(.company) } }
        case .plan:
            title("You need a seat in your company’s Claude plan"); text("Your account is on the free plan, and Claude Code can’t run on it. Send this to the person who manages Claude in your company.")
            buttons { main("Copy the message") { store.copy(Self.seat(profile.email)); store.say("Copied") }; frost("Check again") { Task { await enter() } } }
        case .company:
            title(profile.company.map { "Hi\(first). You’re with \($0.replacingOccurrences(of: " ", with: "\u{00A0}"))." } ?? "Hi\(first). Let’s connect your tools.")
            text(check.connected == nil ? "Worklight checks which of your tools are connected to Claude." : missing.isEmpty ? "All your sources already work." : working.isEmpty ? "Your tools need your OK, one click for each." : "\(working.count) \(working.count == 1 ? "source works" : "sources work") already. The others need your OK, one click for each.")
            buttons {
                main(missing.isEmpty ? "Continue" : "Connect the other \(missing.count)") { missing.isEmpty ? Task { go(.connect); await connected() } : Task { connect() } }.disabled(check.connected == nil)
                if !working.isEmpty, !missing.isEmpty { quiet("Without them") { Task { go(.connect); await connected() } } }
            }
            if let e = profile.email { small(e + (profile.plan.map { ", Claude \($0.capitalized)" } ?? "")) }
        case .connect:
            title(claude.current.map { "Click “Allow” for \(name($0))" } ?? "Everything is connected")
            text("The page is open in your browser. When you confirm, the next one opens by itself.")
            buttons { frost("Open the page again") { claude.openPageAgain() }; quiet("Skip\(claude.current.map { " " + name($0) } ?? "")") { claude.skip() } }
        case .discord: discordLeft
        case .check:
            title(store.projectSearch != nil && store.projects.found.isEmpty ? "Finding your projects" : "Is this right?")
            text(store.projectSearch != nil && store.projects.found.isEmpty ? "Worklight reads Jira, Confluence and your calendar. It takes about two minutes." : "Everything comes from your own sources. Change what is wrong, and add what is missing.")
            if store.problem != nil { ProblemCard() }
            buttons {
                main("Yes, this is right", action: afterCheck).disabled(store.projectSearch != nil || store.projects.open)
            }
            small(store.projects.open ? "Answer the open question first." : "You can change all of this later in Settings.")
        case .chats:
            title("Which chats may Claude read?"); text("Worklight suggests these from your projects and the people you work with. Tick or untick, and add what is missing.")
            buttons { main("Make my first brief", action: finish); quiet("No Discord") { skipDiscord(); finish() } }
            small("Only names were read so far. Claude never opens a chat that is not ticked.")
        }
    }

    @ViewBuilder private var discordLeft: some View {
        switch discord.step {
        case .noChrome: title("Discord needs Google Chrome"); text("Worklight reads Discord in Chrome, and it isn’t on this Mac yet. One click, and Worklight does the rest."); buttons { main("Install Chrome") { discord.installChrome(company: profile.company) }; quiet("Skip Discord", action: skipDiscord) }; small("It comes straight from Google. Your default browser stays the same.")
        case .installing: title("Installing Chrome"); text("It comes straight from Google. This takes a minute or two."); buttons { quiet("Skip Discord", action: skipDiscord) }
        case .extensionNeeded: title("Add Claude to Chrome"); text("Chrome shows the Claude extension. Click “Add to Chrome” or “Enable extension”, and sign in there with the same Claude account. This screen moves on by itself."); buttons { frost("Open the extension page") { discord.openStore() }; quiet("Skip Discord", action: skipDiscord) }
        case .signIn: title("Sign in to Discord"); text("Discord is open in Chrome, but you’re signed out there. Sign in once, and Chrome remembers you. This screen moves on by itself."); buttons { frost("Show Chrome") { Browser.show() }; quiet("Skip Discord", action: skipDiscord) }
        case .failed(let why): title("Discord did not open"); text(why + " Try again, or go on without it. You can add it later in Settings."); buttons { main("Try again") { discord.retry(company: profile.company) }; quiet("Skip Discord", action: skipDiscord) }
        default: title("Connecting Discord"); text("Worklight opens Discord in Chrome and lists your channels and people. It opens no chat."); buttons { quiet("Skip Discord", action: skipDiscord) }
        }
    }

    // MARK: right: what happens now

    @ViewBuilder private var right: some View {
        switch step {
        case .open:
            panel(known ? nil : "Meanwhile, on your Mac") {
                if known { row(.done, profile.email ?? "Your account", [profile.company, profile.plan.map { "Claude \($0.capitalized)" }].compactMap { $0 }.joined(separator: ", ")); line }
                installRow; line
                row(Browser.chrome == nil ? .waiting : .done, Browser.chrome == nil ? "Google Chrome is not here" : "Google Chrome is here", "Worklight uses it only for Discord.")
            }
        case .browser:
            panel { row(.reading, "Waiting for you to confirm", "You type your password only on the Claude page. Worklight never sees it."); line; installRow }
            note("What Worklight gets from the account", "Only your email, company name and Claude plan.")
        case .personal:
            panel { row(.failed, profile.email ?? "Personal account", "Claude \((profile.plan ?? "").capitalized), no company"); line; row(nil, "What changes with the work account", "Claude Code on this Mac switches to it. You can switch back later.") }
            note("Do you work on your own?", "Stay with your personal account. Worklight works the same.")
        case .plan:
            panel("The message") { Text(Self.seat(profile.email)).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12) }
        case .company:
            if check.connected == nil { panel { row(.reading, "Checking your sources", "It takes a few seconds.") } } else {
                if !working.isEmpty { panel("Already connected in your Claude account") { ForEach(Array(working.enumerated()), id: \.element.name) { i, c in if i > 0 { line }; row(.done, name(c.name), Self.about(c.name)) } } }
                panel(missing.isEmpty ? "After this" : "Needs your OK") {
                    ForEach(Array(missing.enumerated()), id: \.element) { i, n in if i > 0 { line }; row(.waiting, name(n), Self.about(n)) }
                    if !missing.isEmpty { line }
                    row(.waiting, "Discord", "Worklight sets up Chrome for it")
                }
            }
        case .connect:
            panel("Connected \(claude.linked) of \(claude.links.count)") { ForEach(Array(claude.links.enumerated()), id: \.element.name) { i, l in if i > 0 { line }; linkRow(l.name, l.state) } }
            meanwhile
        case .discord:
            let s = discord.step, open = ![.noChrome, .installing].contains(s), ready = ![.noChrome, .installing, .extensionNeeded, .idle].contains(s)
            panel("Connecting Discord") {
                row(open ? .done : s == .installing ? .reading : .failed, "Google Chrome", open ? "Ready" : s == .installing ? "Installing" : "Not on this Mac"); line
                row(s == .extensionNeeded ? .reading : ready ? .done : .waiting, "Claude extension", s == .extensionNeeded ? "Waiting for your click in Chrome" : ready ? "Ready" : "Next"); line
                row(s == .signIn || s == .opening || s == .listing ? .reading : s == .done ? .done : .waiting, "Discord", s == .signIn ? "Waiting for you to sign in" : s == .listing ? "Listing your channels and people" : s == .opening ? "Opening in Chrome" : "Next")
            }
            meanwhile
        case .check:
            panel("Your projects") { ScrollView { ProjectList() }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never).frame(maxHeight: 400).fixedSize(horizontal: false, vertical: true) }
            panel("Your day") { RoleRow(); line; MorningRow(); line; FolderRow() }
        case .chats: panel { ChatPicker(small: false).padding(.vertical, 8) }
        }
    }

    @ViewBuilder private var installRow: some View {
        switch claude.install {
        case .done: row(.done, "Claude Code is installed", "Ready to read your sources.")
        case .failed(let why): row(.failed, "Claude Code was not installed", why)
        default: row(.reading, "Claude Code is installing", "In the background. No Terminal and no Mac password.")
        }
    }
    private var meanwhile: some View {
        let p = store.projects.found, s = store.projectSearch
        return panel("What Worklight does meanwhile") { row(s != nil ? .reading : p.isEmpty ? .waiting : .done, "Your projects and your team", s != nil ? (s?.now.map { "Looking in \($0.title)" } ?? "Putting the list together") : p.isEmpty ? "Starts when Jira is connected" : p.map(\.name).joined(separator: ", ")) }
    }
    private func linkRow(_ n: String, _ s: ClaudeSetup.Link) -> some View {
        switch s {
        case .connected: row(.done, name(n), "Connected")
        case .opening: row(.reading, name(n), "Opening its page")
        case .inBrowser: row(.reading, name(n), "Waiting for your click in the browser")
        case .skipped, .notAllowed: row(nil, name(n), "Skipped. You can add it later in Settings.")
        case .waiting: row(.waiting, name(n), "Next")
        }
    }

    // MARK: pieces

    private var first: String { profile.name?.split(separator: " ").first.map { " \($0)" } ?? "" }
    private func name(_ n: String) -> String { n == "Atlassian" ? "Jira and Confluence" : n }
    static func about(_ n: String) -> String { switch n { case "Atlassian": "Tasks and documents"; case "Google Calendar": "Meetings and who is away"; case "Google Drive": "Meeting notes"; case "Granola": "Notes from your meetings"; case "Figma": "Designs and comments"; default: "Numbers about the product" } }
    static func seat(_ email: String?) -> String { "Hi, I need a seat in our Claude plan so I can use Worklight." + (email.map { " My account is \($0)." } ?? "") + " Could you add me? Thanks!" }

    private func title(_ t: String) -> some View { Words(text: t, size: 40, delay: 0.1) }
    private func text(_ t: String) -> some View { Text(t).font(F.text(17)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 460, alignment: .leading) }
    private func small(_ t: String) -> some View { Text(t).font(F.text(14)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 460, alignment: .leading) }
    private func buttons<V: View>(@ViewBuilder _ v: () -> V) -> some View { HStack(spacing: 12) { v() }.padding(.top, 10) }
    private func main(_ t: String, action: @escaping () -> Void) -> some View { Button(t, action: action).buttonStyle(GlassButton(look: .ice, height: 52, side: 28)).keyboardShortcut(.defaultAction) }
    private func frost(_ t: String, action: @escaping () -> Void) -> some View { Button(t, action: action).buttonStyle(.frost) }
    private func quiet(_ t: String, action: @escaping () -> Void) -> some View { Button(t, action: action).buttonStyle(.quiet) }
    private var line: some View { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1) }
    private func row(_ m: Job.Mark?, _ t: String, _ d: String) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) { Text(t).font(F.head(17, .semibold)).foregroundStyle(C.ink); Text(d).font(F.text(14)).foregroundStyle(C.mist) }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let m { if m == .failed { Image(systemName: "exclamationmark.circle.fill").font(.system(size: 22)).symbolRenderingMode(.palette).foregroundStyle(C.dark, C.amber) } else { Mark(mark: m, size: 24) } }
        }.frame(minHeight: 70).accessibilityElement(children: .combine)
    }
    private func panel<V: View>(_ t: String? = nil, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let t { Text(t).font(F.head(16, .semibold)).foregroundStyle(C.lilac).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) { v() }
        }.padding(.horizontal, 28).padding(.top, t == nil ? 8 : 20).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading).glass(36).appear(.grow, 0.12)
    }
    private func note(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(t).font(F.head(16, .semibold)).foregroundStyle(C.lilac); Text(d).font(F.text(16)).foregroundStyle(C.ink) }
            .fixedSize(horizontal: false, vertical: true).padding(20).frame(maxWidth: .infinity, alignment: .leading).glass(20, .well).appear(.grow, 0.2)
    }
}

/// Sign in, Sources, Check. The lit one is now, the green ones are behind.
private struct SetupSteps: View {
    var at: Int
    var body: some View {
        HStack(spacing: 24) {
            ForEach(Array(["Sign in", "Sources", "Check"].enumerated()), id: \.offset) { i, t in
                HStack(spacing: 8) { Capsule().fill(i < at ? C.mint : i == at ? C.lilac : C.line.opacity(0.25)).frame(width: 28, height: 4); Text(t).font(F.head(15, i == at ? .semibold : .medium)).foregroundStyle(i == at ? C.ink : C.mist) }
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Step \(at + 1) of 3")
    }
}

/// What the person does. It decides what the brief looks for first.
struct RoleRow: View {
    @State private var role = Profile.current.role
    @Environment(Store.self) private var store
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) { Text("Role").font(F.head(17, .semibold)); Text(role == nil ? "Choose what fits best." : "From your tasks in Jira").font(F.text(14)).foregroundStyle(C.mist) }
            Spacer(minLength: 0)
            Dropdown(title: "Role", items: Profile.Role.allCases.map { .init(id: $0.rawValue, label: $0.rawValue) }, chosen: role?.rawValue ?? "", label: "Choose") { id in role = .init(rawValue: id); Profile.current.role = role; Profile.current.save() }
        }.frame(minHeight: 70).onChange(of: store.projects.at) { role = Profile.current.role }
    }
}
private struct MorningRow: View {
    @AppStorage("morningAt") private var at = 510
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) { Text("Brief ready from").font(F.head(17, .semibold)); Text("Monday to Friday, while Worklight is open").font(F.text(14)).foregroundStyle(C.mist) }
            Spacer(minLength: 0); TimeDropdown(title: "Time", minutes: $at)
        }.frame(minHeight: 70)
    }
}

/// The Discord channels and people that Claude may read. The app suggests, the person decides. The same list stands in the settings.
struct ChatPicker: View {
    var small: Bool
    @Environment(Store.self) private var store
    @State private var list: [Profile.Chat] = []
    @State private var kind = Profile.Chat.Kind.channel
    @State private var all = false
    @State private var link = ""
    @State private var wrong = false
    private var discord: DiscordSetup { .shared }

    var body: some View {
        let mine = list.filter { $0.kind == kind }, first = mine.filter { $0.why != nil || $0.on || $0.added == true }, shown = all || first.count < 4 ? mine : first
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Segments(items: [(.channel, "Channels", count(.channel)), (.person, "One to one", count(.person))], selection: $kind)
                Spacer(minLength: 0)
                if kind == .channel, discord.servers.count > 1 { Dropdown(title: "Server", items: discord.servers.map { .init(id: $0, label: $0) }, chosen: discord.server ?? "", label: "Choose a server", most: 18) { discord.look(at: $0) } }
            }
            if discord.step == .listing { HStack(spacing: 10) { Spinner(size: 18); Text("Listing the channels").font(F.text(15)).foregroundStyle(C.mist) }.frame(minHeight: 44) }
            ScrollView {
                VStack(spacing: 0) { ForEach(Array(shown.enumerated()), id: \.element.id) { i, c in if i > 0 { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1) }; line(c) } }
            }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never).frame(maxHeight: small ? 260 : 340).fixedSize(horizontal: false, vertical: true)
            if mine.isEmpty, discord.step != .listing { Text(kind == .channel ? "No channels yet. Paste the link to one." : "Nobody yet. Paste the link to a chat.").font(F.text(15)).foregroundStyle(C.mist) }
            HStack(spacing: 12) {
                if mine.count > first.count, first.count > 3 { Button(all ? "Show only suggestions" : "Show all \(mine.count)") { withAnimation(.morph) { all.toggle() } }.buttonStyle(.link2) }
                if small { Button(discord.step == .opening || discord.step == .listing ? "Reading Discord" : "Refresh the list") { discord.start(company: Profile.current.company) }.buttonStyle(.link2) }
            }
            HStack(spacing: 12) {
                TextField("Paste a Discord link to add a chat", text: $link).textFieldStyle(.plain).font(F.text(15)).padding(.horizontal, 18).frame(height: 44).background(Capsule().fill(.white.opacity(0.06))).onSubmit(add)
                Button("Add", action: add).buttonStyle(.frost).disabled(link.isEmpty)
            }
            if wrong { Text("In Discord, right-click the chat and choose Copy Link. It starts with https://discord.com/channels/").font(F.text(14)).foregroundStyle(C.amber).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear(perform: load).onChange(of: discord.found) { load() }
    }

    private func count(_ k: Profile.Chat.Kind) -> String? { let n = list.filter { $0.kind == k && $0.on }.count; return n > 0 ? "\(n)" : nil }
    private func line(_ c: Profile.Chat) -> some View {
        Button { set(c) } label: {
            HStack(spacing: 14) {
                Tick(on: c.on, size: 24)
                VStack(alignment: .leading, spacing: 2) { Text((c.kind == .channel ? "#" : "") + c.name).font(F.head(16, .semibold)).foregroundStyle(C.ink); if let w = c.why ?? (c.added == true ? "Added by you" : nil), !w.isEmpty { Text(w).font(F.text(14)).foregroundStyle(C.mist) } }
                Spacer(minLength: 0)
            }.frame(minHeight: 54)
        }.buttonStyle(Bare()).accessibilityAddTraits(c.on ? .isSelected : [])
    }
    private func set(_ c: Profile.Chat) { if let i = list.firstIndex(where: { $0.id == c.id }) { withAnimation(.pop) { list[i].on.toggle() }; keep() } }
    private func add() {
        guard let m = link.firstMatch(of: #/^\s*https:\/\/(?:ptb\.|canary\.)?discord\.com\/channels\/(@me|\d+)\/(\d+)/#) else { wrong = true; return }
        let url = "https://discord.com/channels/\(m.output.1)/\(m.output.2)", k: Profile.Chat.Kind = m.output.1 == "@me" ? .person : .channel
        wrong = false; link = ""
        withAnimation(.morph) { kind = k; if let i = list.firstIndex(where: { $0.url == url }) { list[i].on = true } else { list.insert(.init(kind: k, name: k == .channel ? "channel" : "Chat", url: url, on: true, added: true), at: 0) } }
        keep()
    }
    /// The picks stay. What is new in Discord comes with a suggestion from the names alone.
    private func load() {
        let p = Profile.current, old = Dictionary(p.chats.map { ($0.url, $0) }) { a, _ in a }, people = (p.mates ?? []).map { ($0.name, $0.why) }
        let new = discord.found.map { c in
            var c = c; c.why = c.kind == .person ? Suggest.person(c.name, people) : Suggest.channel(c.name, store.projects.mine, p.role)
            c.on = old[c.url]?.on ?? (c.why != nil); return c
        }
        let rest = p.chats.filter { c in !new.contains { $0.url == c.url } }
        withAnimation(.morph) { list = (rest + new).enumerated().sorted { a, b in let x = a.element, y = b.element; let i = x.why != nil || x.on, j = y.why != nil || y.on; return i == j ? a.offset < b.offset : i }.map(\.element) }
        if !discord.found.isEmpty { keep() }
    }
    private func keep() {
        Profile.current.chats = list
        if list.contains(where: \.on) { Profile.current.skipped.removeAll { $0 == "Discord" } }
        Profile.current.save()
    }
}
