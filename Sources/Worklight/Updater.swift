import SwiftUI

/// Looks for a new version of Worklight a few times a day. One click downloads it, puts it in place and opens the app again.
@MainActor @Observable final class Updater {
    static let shared = Updater()
    enum Step: Equatable { case idle, looking, newest, loading, waiting, failed(Release.Trouble) }
    var step = Step.idle
    /// Newer than this app and not installed yet.
    var found: Release?
    /// "Later" closes the message for this version. The settings still offer it.
    private(set) var later = UserDefaults.standard.string(forKey: "updateLater")
    @ObservationIgnored private var timer: Timer?

    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    var busy: Bool { [.looking, .loading, .waiting].contains(step) }
    /// The message above the cards: a new version, its download, or what went wrong with it.
    var shows: Bool { found != nil && (found?.version != later || step == .loading || step == .waiting) }

    func start() {
        greet()
        Task { try? await Task.sleep(for: .seconds(6)); await look() }
        timer = Timer.scheduledTimer(withTimeInterval: 4 * 3600, repeats: true) { _ in Task { @MainActor in await Updater.shared.look() } }
    }

    /// After an update: say that it worked.
    private func greet() {
        let d = UserDefaults.standard, before = d.string(forKey: "lastVersion"), now = Self.current
        d.set(now, forKey: "lastVersion")
        guard let before, Release.newer(now, than: before) else { return }
        Task { try? await Task.sleep(for: .seconds(5)); let s = Store.shared; s.say(s.L("Worklight is updated to version \(now)", "Worklight je sada verzija \(now)")) }
    }

    /// By itself it stays quiet when there is no internet. When the person asked, it says so.
    func look(asked: Bool = false) async {
        guard !busy else { return }
        if asked { withAnimation(.morph) { step = .looking } }
        do {
            let r = try await Release.latest()
            guard step != .loading, step != .waiting else { return }
            withAnimation(.morph) { found = Release.newer(r.version, than: Self.current) ? r : nil; step = found == nil && asked ? .newest : .idle }
        } catch { if asked { withAnimation(.morph) { step = .failed(error as? Release.Trouble ?? .offline) } } }
    }

    func postpone() { later = found?.version; UserDefaults.standard.set(later, forKey: "updateLater") ; if case .failed = step { step = .idle } }

    /// Work of Claude is never cut off: the update waits for it.
    func install() {
        guard let r = found, step != .loading, step != .waiting else { return }
        let app = Bundle.main.bundleURL, id = Bundle.main.bundleIdentifier ?? "", s = Store.shared
        Task {
            while !s.jobs.isEmpty || s.chat.working { if step != .waiting { withAnimation(.morph) { step = .waiting } }; try? await Task.sleep(for: .seconds(1)) }
            withAnimation(.morph) { step = .loading }
            do {
                try await r.install(over: app, id: id)
                // Something may have started during the download.
                while !s.jobs.isEmpty || s.chat.working { if step != .waiting { withAnimation(.morph) { step = .waiting } }; try? await Task.sleep(for: .seconds(1)) }
                #if DEBUG
                if Config.env["WORKLIGHT_TEST"] == "1" { try? "installed \(r.version)".write(to: Config.support.appendingPathComponent("update.txt"), atomically: true, encoding: .utf8); return }
                #endif
                Release.reopen(app); NSApp.terminate(nil)
            } catch { withAnimation(.morph) { step = .failed(error as? Release.Trouble ?? .offline) } }
        }
    }

    func words(_ t: Release.Trouble, _ s: Store) -> String {
        switch t {
        case .offline: s.L("There is no connection to GitHub. Try again later.", "Nema veze sa GitHub-om. Probaj ponovo kasnije.")
        case .noRelease: s.L("GitHub did not give the newest version. Try again later.", "GitHub nije dao najnoviju verziju. Probaj ponovo kasnije.")
        case .changed: s.L("The download was not complete. Nothing changed on your Mac.", "Preuzimanje nije potpuno. Na tvom Macu se ništa nije promenilo.")
        case .notWorklight: s.L("The file did not pass the check. Nothing changed on your Mac.", "Fajl nije prošao proveru. Na tvom Macu se ništa nije promenilo.")
        case .oldMac(let v): s.L("The new version needs macOS \(v) or newer.", "Nova verzija traži macOS \(v) ili noviji.")
        case .place: s.L("Move Worklight to your Applications folder first, and open it from there.", "Prvo premesti Worklight u folder Applications i otvori ga odatle.")
        case .noRight: s.L("Your Mac did not let Worklight replace itself. Download the new version instead.", "Mac nije dozvolio da se Worklight sam zameni. Preuzmi novu verziju ručno.")
        }
    }
}

/// Above the cards: a new version is ready.
struct UpdateCard: View {
    @Environment(Store.self) private var store
    private var u: Updater { .shared }
    var body: some View {
        if u.shows, let r = u.found {
            switch u.step {
            case .loading: Alert(kind: .info, title: store.L("Installing Worklight \(r.version)", "Instaliram Worklight \(r.version)"), text: store.L("The app closes and opens again by itself.", "Aplikacija će se sama zatvoriti i ponovo otvoriti.")) { Spinner(size: 18) }
            case .waiting: Alert(kind: .info, title: store.L("Worklight \(r.version) is next", "Sledi Worklight \(r.version)"), text: store.L("It installs as soon as Claude finishes the work.", "Instalira se čim Claude završi posao.")) { Spinner(size: 18) }
            case .failed(let t): Alert(kind: .warning, title: store.L("The update did not finish", "Ažuriranje nije završeno"), text: u.words(t, store), close: later) { UpdateButton(look: .link) }
            default: Alert(kind: .info, title: store.L("Worklight \(r.version) is ready", "Stigao je Worklight \(r.version)"), text: store.L("You have \(Updater.current).", "Imaš \(Updater.current)."), close: later) { UpdateButton(look: .link) }
            }
        }
    }
    private func later() { withAnimation(.morph) { u.postpone() } }
}

/// Update, try again, or the page to download it when the app cannot replace itself.
struct UpdateButton: View {
    enum Look { case link, frost }
    var look: Look
    @Environment(Store.self) private var store
    private var u: Updater { .shared }
    var body: some View {
        if look == .link { button.buttonStyle(.link2) } else { button.buttonStyle(.frost) }
    }
    private var button: some View {
        Button(title) { if byHand { store.open(Release.page) } else { u.install() } }
    }
    private var byHand: Bool { switch u.step { case .failed(.noRight), .failed(.notWorklight): true; default: false } }
    private var title: String { if byHand { store.L("Download", "Preuzmi") } else if case .failed = u.step { store.L("Try again", "Probaj ponovo") } else { store.L("Update", "Ažuriraj") } }
}

/// In the settings: the version, and if there is a newer one.
struct VersionRow: View {
    @Environment(Store.self) private var store
    private var u: Updater { .shared }
    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.L("Worklight \(Updater.current)", "Worklight \(Updater.current)")).font(F.text(16)).foregroundStyle(C.ink)
                Text(about).font(F.text(14)).foregroundStyle(C.mist)
            }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if u.busy { Spinner(size: 20) }
                else if u.found != nil { UpdateButton(look: .frost) }
                else { Button(store.L("Check for updates", "Proveri da li ima nove")) { Task { await u.look(asked: true) } }.buttonStyle(.frost) }
            }.fixedSize()
        }
        .padding(.vertical, 12).frame(minHeight: 60)
    }
    private var about: String {
        switch u.step {
        case .looking: store.L("Looking for a new version", "Tražim novu verziju")
        case .loading: store.L("Installing. The app closes and opens again by itself.", "Instaliram. Aplikacija će se sama zatvoriti i ponovo otvoriti.")
        case .waiting: store.L("It installs as soon as Claude finishes the work.", "Instalira se čim Claude završi posao.")
        case .failed(let t): u.words(t, store)
        case .newest: store.L("You have the newest version.", "Imaš najnoviju verziju.")
        case .idle: u.found.map { store.L("Version \($0.version) is ready.", "Verzija \($0.version) je spremna.") } ?? store.L("Worklight looks for a new version by itself.", "Worklight sam traži novu verziju.")
        }
    }
}
