import ServiceManagement
import SwiftUI

/// Everything that is set once and then left alone, and everything from the first start. It is a page, not a window.
/// It opens from the gear, from the menu bar and with Cmd+comma. The gear goes back.
/// Five tabs in the title row, each with two columns.
struct SettingsPage: View {
    enum Tab: String, CaseIterable {
        case general, projects, sources, brief, claude
        var icon: String { switch self { case .general: "slider.horizontal.3"; case .projects: "folder"; case .sources: "link"; case .brief: "sun.max"; case .claude: "sparkles" } }
        @MainActor func name(_ s: Store) -> String { switch self { case .general: s.L("General", "Opšte"); case .projects: s.L("Projects", "Projekti"); case .sources: s.L("Sources", "Izvori"); case .brief: "Brief"; case .claude: "Claude" } }
    }
    @Environment(Store.self) var store
    @Environment(\.measures) private var m
    @AppStorage("folder") private var folder = Config.defaultFolder
    @AppStorage("notifyAsk") private var notifyAsk = true
    @AppStorage("notifyDone") private var notifyDone = true
    @AppStorage("morning") private var morning = false
    @AppStorage("morningAt") private var morningAt = 510
    @AppStorage("stillLight") private var still = false
    @AppStorage("askFirst") private var askFirst = false
    @State private var login = SMAppService.mainApp.status == .enabled
    private var check: Checkup { .shared }

    var body: some View {
        HStack(alignment: .top, spacing: m.gap) {
            VStack(spacing: m.gap) {
                switch store.settingsTab { case .general: general; case .projects: projectsTab; case .sources: sources; case .brief: brief; case .claude: claude }
            }.frame(maxWidth: .infinity)
            VStack(spacing: m.gap) {
                switch store.settingsTab { case .general: notices; case .projects: projectsSide; case .sources: onThisMac; case .brief: morningTime; case .claude: rights }
            }.frame(maxWidth: .infinity)
        }
        .id(store.settingsTab)
        .task { await check.run() }
        .task { await check.watchChrome() }
    }

    private var claude: some View {
        group("Claude", 0.1) {
            row(Config.claude != nil, "Claude Code", Config.claude == nil ? store.L("Worklight needs it to read your sources.", "Worklight ga koristi da čita tvoje izvore.") : check.version.map { store.L("Installed on this Mac, version \($0)", "Instaliran na ovom Macu, verzija \($0)") } ?? store.L("Installed on this Mac", "Instaliran na ovom Macu")) {
                Button(Config.claude == nil ? store.L("How to install it", "Kako se instalira") : store.L("Instructions", "Uputstvo")) { store.open("https://code.claude.com/docs/en/setup") }.buttonStyle(.frost)
            }
            line
            row(check.loginKnown ? check.plan != nil : nil, store.L("Claude account", "Claude nalog"), check.account(store)) { Button(check.plan == nil ? store.L("Sign in", "Prijavi se") : store.L("Change account", "Promeni nalog")) { store.signIn() }.buttonStyle(.frost) }
            line
            row("Model", store.L("Always Opus. A newer Opus is used as soon as it comes out.", "Uvek Opus. Noviji Opus se koristi čim izađe.")) { value(Model.name) }
        }
    }

    @ViewBuilder private var rights: some View {
        if Config.own { group(store.L("Where Claude may work", "Gde Claude sme da radi"), 0.14) { FolderRow() } }
        group(store.L("What Claude may do", "Šta Claude sme"), 0.18) {
            toggle(store.L("Ask me first", "Prvo pitaj mene"), store.L("When this is off, Claude changes files and draws in Figma without asking. Messages, mails, comments and tickets always wait for your check.", "Kad je isključeno, Claude bez pitanja menja fajlove i crta u Figmi. Poruke, mejlovi, komentari i tiketi uvek čekaju tvoju proveru."), $askFirst)
        }
    }

    private var sources: some View {
        group(store.L("Work sources", "Izvori za posao"), 0.18, extra: {
            Button { Task { await check.run(again: true) } } label: { HStack(spacing: 7) { if check.checking { Spinner(size: 14) }; Text(check.checking ? store.L("Checking", "Proveravam") : store.L("Check again", "Proveri ponovo")) } }.buttonStyle(.link2).disabled(check.checking)
        }) {
            ForEach(Checkup.connectors, id: \.name) { c in
                let state = check.connected?[c.name], ok = state.map { $0 == .connected }
                if c.name != Checkup.connectors[0].name { line }
                row(ok, c.title(store), check.about(c, store)) {
                    Button(ok == false ? store.L("Connect", "Poveži") : store.L("Change", "Izmeni")) { store.open(c.manage) }.buttonStyle(.frost)
                }
            }
        }
    }

    private var onThisMac: some View {
        group(store.L("On this Mac", "Na ovom Macu"), 0.18) {
            row(check.chrome, "Discord", check.chrome ? store.L("Read in Chrome, in its own tabs. You stay signed in there.", "Čita se u Chrome-u, u posebnim tabovima. Ti tamo ostaješ prijavljen.") : store.L("Chrome is closed. The sync opens it by itself.", "Chrome je zatvoren. Sinhronizacija ga sama otvara.")) { Button(store.L("Open Discord", "Otvori Discord")) { Chrome.login() }.buttonStyle(.frost) }
            if Config.own { line; ChatPicker(small: true).padding(.vertical, 12) }
            if check.figmaConsole { // an extra. Everybody else reads Figma through the connector in the Claude account.
                line
                row("Figma Desktop Bridge", store.L("Only for pictures from Figma. Comments and frames work without it. Run it in Figma under Plugins, Development.", "Samo za slike iz Figme. Komentari i frejmovi rade i bez njega. Pokreni ga u Figmi: Plugins, Development.")) { Button(store.L("Open Figma", "Otvori Figmu")) { FigmaApp.open() }.buttonStyle(.frost) }
            }
        }
    }

    @ViewBuilder private var brief: some View {
        if Config.own { group(store.L("About you", "O tebi"), 0.14) { RoleRow() } } else { group(store.L("Morning brief", "Jutarnji brief"), 0.14) {
            row(store.loading ? nil : store.en != nil, store.L("Brief folder", "Folder sa brief-om"), store.en == nil && store.noAccess ? store.L("Worklight may not read your Documents folder.", "Worklight ne sme da čita Documents folder.") : folder.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                if store.en == nil, store.noAccess { Button(store.L("Open System Settings", "Otvori System Settings")) { Privacy.open() }.buttonStyle(.frost) } else { Button(store.L("Choose", "Izaberi")) { store.chooseFolder() }.buttonStyle(.frost) }
            }
        } }
    }

    private var morningTime: some View {
        group(store.L("Every morning", "Svakog jutra"), 0.18) {
            toggle(store.L("Make the brief every morning", "Napravi brief svakog jutra"), store.L("Monday to Friday, while Worklight is open.\(Config.own ? "" : " The Claude app has its own morning task, so keep only one of them on.")", "Od ponedeljka do petka, dok je Worklight otvoren. Claude app ima svoj jutarnji zadatak, pa uključi samo jedan od njih."), $morning)
            if morning {
                line
                row(store.L("Time", "Vreme"), nil) { TimeDropdown(title: store.L("Time", "Vreme"), minutes: $morningAt) }
            }
        }
    }

    private var general: some View {
        group(store.L("General", "Opšte"), 0.22) {
            // Somebody who starts new gets English only.
            if !Config.own { row(store.L("Language", "Jezik"), store.L("For the app and the brief. The chat answers in the language of your question.", "Za aplikaciju i brief. Chat odgovara na jeziku tvog pitanja.")) {
                Segments(items: [(false, "English", nil), (true, "Srpski", nil)], selection: Binding(get: { store.sr }, set: { v in withAnimation(.smooth(duration: 0.231)) { store.sr = v } }))
            }
            line }
            toggle(store.L("Open Worklight when I log in", "Otvori Worklight kad se prijavim"), nil, $login)
                .onChange(of: login) { try? login ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); login = SMAppService.mainApp.status == .enabled }
            line
            toggle(store.L("Keep the background light still", "Zaustavi pokretno svetlo u pozadini"), nil, $still)
            line
            row(store.L("Changes are saved at once", "Izmene se čuvaju odmah"), nil) { value(Self.version(store).trimmingCharacters(in: .whitespaces), C.mist) }
        }
    }

    private var notices: some View {
        group(store.L("Notifications", "Obaveštenja"), 0.3) {
            toggle(store.L("Claude needs an answer", "Claude čeka odgovor"), nil, $notifyAsk)
            line
            toggle(store.L("A sync or a task is finished", "Sinhronizacija ili task je gotov"), nil, $notifyDone)
        }
    }

    // MARK: rows

    func group<V: View, E: View>(_ title: String, _ delay: Double, @ViewBuilder extra: () -> E = { EmptyView() }, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) { Text(title).font(F.head(20)).accessibilityAddTraits(.isHeader); Spacer(minLength: 8); extra() }
            VStack(spacing: 0) { content() }
        }
        .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading).glass(32, .soft).appear(.grow, delay)
    }
    /// A row with a mark: it works, it needs you, or it is being checked.
    func row<V: View>(_ ok: Bool?, _ title: String, _ about: String, @ViewBuilder _ control: () -> V) -> some View {
        HStack(spacing: 16) { CheckMark(ok: ok, size: 22); row(title, about, control) }
    }
    func row<V: View>(_ title: String, _ about: String?, @ViewBuilder _ control: () -> V) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(F.text(16)).foregroundStyle(C.ink)
                if let about { Text(about).font(F.text(14)).foregroundStyle(C.mist) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            control().fixedSize()
        }
        .padding(.vertical, 12).frame(minHeight: 60)
    }
    private func toggle(_ title: String, _ about: String?, _ on: Binding<Bool>) -> some View { row(title, about) { Toggle(title, isOn: on).labelsHidden().toggleStyle(Switch()) } }
    private func value(_ t: String, _ color: Color = C.ink) -> some View { Text(t).font(F.head(15, .semibold)).foregroundStyle(color) }
    var line: some View { Rectangle().fill(C.line.opacity(0.12)).frame(height: 1) }

    static func version(_ store: Store) -> String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).map { store.L(" Version \($0)", " Verzija \($0)") } ?? "" }
}

/// Works, needs you, or is being checked.
struct CheckMark: View {
    var ok: Bool?
    var size: CGFloat
    var body: some View { Group { if let ok { if ok { Mark(mark: .done, size: size) } else { Image(systemName: "exclamationmark.triangle").foregroundStyle(C.amber) } } else { Spinner(size: size - 2) } }.frame(width: size + 2) }
}

/// A switch that shows clearly if it is on, also when another app is in front. The system's own turns grey then.
struct Switch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(.pop) { c.isOn.toggle() } } label: {
            Capsule().fill(c.isOn ? AnyShapeStyle(C.lilac) : AnyShapeStyle(.white.opacity(0.12))).overlay(Capsule().strokeBorder(C.line.opacity(c.isOn ? 0 : 0.22)))
                .overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(c.isOn ? C.dark : C.mist).padding(4) }
                .frame(width: 48, height: 28).contentShape(Capsule())
        }
        .buttonStyle(Bare()).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// "Settings" in the app's own menu. The window opens first when it was closed.
struct SettingsCommand: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button(Store.shared.L("Settings…", "Podešavanja…")) { openWindow(id: "main"); Store.shared.showSettings(true) }.keyboardShortcut(",") }
}

extension Store {
    func showSettings(_ on: Bool) { withAnimation(.morph) { page = on ? .settings : pageBefore; light += 1 } }

    /// Claude Code opens its own sign-in page in the browser.
    func signIn() {
        ClaudeSetup.shared.start(); say(L("Sign in on the Claude page in your browser", "Prijavi se na Claude stranici u browseru"))
        Task { while ClaudeSetup.shared.signIn == .waiting { try? await Task.sleep(for: .seconds(1)) }; if ClaudeSetup.shared.signIn == .done { withAnimation(.morph) { if problem?.kind == .signedOut { problem = nil } }; await Checkup.shared.run(again: true) } }
    }

    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.message = L("Choose the folder that holds data.js", "Izaberi folder u kom je data.js")
        guard p.runModal() == .OK, let u = p.url else { return }
        guard FileManager.default.fileExists(atPath: u.appendingPathComponent("data.js").path) else { let a = NSAlert(); a.messageText = L("There is no data.js in this folder", "U ovom folderu nema data.js"); a.informativeText = L("Choose the morning-brief folder.", "Izaberi morning-brief folder."); a.runModal(); return }
        UserDefaults.standard.set(u.path, forKey: "folder"); reload(animated: true)
    }
}

enum FigmaApp { static func open() { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.figma.Desktop") { NSWorkspace.shared.open(u) } } }

/// What works and what is missing. The first start and the settings show the same checks.
@MainActor @Observable final class Checkup {
    static let shared = Checkup()
    struct Connector { var name: String, en: String, sr: String, manage = "https://claude.ai/settings/connectors"; @MainActor func title(_ s: Store) -> String { s.L(en, sr) } }
    static let connectors: [Connector] = [
        .init(name: "Atlassian", en: "Jira and Confluence", sr: "Jira i Confluence"), .init(name: "Google Calendar", en: "Google Calendar", sr: "Google Calendar"), .init(name: "Granola", en: "Granola", sr: "Granola"),
        .init(name: "Google Drive", en: "Google Drive (Gemini notes)", sr: "Google Drive (Gemini beleške)"), .init(name: "Figma", en: "Figma", sr: "Figma"), .init(name: "PostHog", en: "PostHog", sr: "PostHog"),
    ]
    private(set) var version: String? = nil
    private(set) var plan: String? = nil
    private(set) var email: String? = nil
    private(set) var loginKnown = false
    private(set) var connected: [String: Servers.State]? = nil
    /// Figma Console is on this Mac and works.
    private(set) var figmaConsole = false
    private(set) var chrome = false
    private(set) var checking = false
    @ObservationIgnored private var at = Date.distantPast

    /// Not more than once in five minutes, unless somebody asks for it.
    func run(again: Bool = false) async {
        guard !checking, again || Date().timeIntervalSince(at) > 300, let claude = Config.claude else { if Config.claude == nil { loginKnown = true; connected = [:] }; return }
        checking = true; at = Date()
        async let v = Shell.run(claude, ["--version"]), auth = Shell.run(claude, ["auth", "status"]), servers = Servers.ask(in: Config.folder)
        let number = await v.out.split(separator: " ").first.map(String.init), a = await auth.out
        withAnimation(.smooth(duration: 0.35)) {
            version = number; plan = nil; email = nil
            if let o = try? JSONSerialization.jsonObject(with: Data(a.utf8)) as? [String: Any], o["loggedIn"] as? Bool == true { plan = o["subscriptionType"] as? String ?? "Claude"; email = o["email"] as? String }
            loginKnown = true
        }
        let all = await servers
        // A Claude Code that cannot answer this yet still has its list.
        let found = if let all, !all.isEmpty { Dictionary(uniqueKeysWithValues: Self.connectors.map { ($0.name, Servers.state(of: $0.name, in: all)) }) }
            else { Self.read(await Shell.run(claude, ["mcp", "list"], in: Config.folder).out).mapValues { $0 ? Servers.State.connected : .missing } }
        withAnimation(.smooth(duration: 0.35)) { connected = found; figmaConsole = all?.contains { $0.name == "figma-console" && $0.status == "connected" } == true; checking = false }
    }

    /// "claude.ai Granola: https://... - ✔ Connected". One line that works is enough, because a source can be connected twice.
    nonisolated static func read(_ list: String) -> [String: Bool] {
        let lines = list.split(separator: "\n").filter { $0.contains("Connected") }
        return Dictionary(uniqueKeysWithValues: ["Atlassian", "Google Calendar", "Granola", "Google Drive", "Figma", "PostHog"].map { n in (n, lines.contains { $0.prefix { $0 != "/" }.localizedCaseInsensitiveContains(n) }) })
    }

    /// What the state means, and what to do about it.
    func about(_ c: Connector, _ s: Store) -> String {
        switch connected?[c.name] {
        case nil: s.L("Checking", "Proveravam")
        case .connected: s.L("Connected", "Povezano")
        case .login: s.L("Waits for your sign-in. Click Connect and sign in once.", "Čeka tvoju prijavu. Klikni na Poveži i prijavi se jednom.")
        case .failed: s.L("Did not answer. Click Check again.", "Nije se javio. Klikni na Proveri ponovo.")
        case .missing: s.L("Not in your Claude account yet. Click Connect and add it there.", "Još nije u tvom Claude nalogu. Klikni na Poveži i dodaj ga tamo.")
        }
    }

    func account(_ s: Store) -> String {
        guard loginKnown else { return s.L("Checking", "Proveravam") }
        guard let plan else { return s.L("Not signed in.", "Nisi prijavljen.") }
        return s.L("Signed in with your \(plan.capitalized) plan", "Prijavljen sa planom \(plan.capitalized)") + (email.map { ", " + $0 } ?? "")
    }

    func watchChrome() async {
        while !Task.isCancelled {
            let on = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty
            if on != chrome { withAnimation(.smooth(duration: 0.35)) { chrome = on } }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}
