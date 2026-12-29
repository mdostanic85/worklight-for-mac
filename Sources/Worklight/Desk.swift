import SwiftUI

/// The measures of the bento grid. A small window gets tighter ones.
struct Measures: Equatable {
    var wide = true, low = false
    /// So little height that the right column has room for one real widget.
    var tight = false
    var gap: CGFloat { wide ? 24 : 18 }
    var pad: CGFloat { wide ? 40 : 30 }
    var rise: CGFloat { wide ? 30 : 28 }
    var side: CGFloat { wide ? 420 : 312 }
    static let edge: CGFloat = 40, bottom: CGFloat = 35, chat: CGFloat = 64, widest: CGFloat = 1760
    /// The window buttons, 24 points of air, and then the ring that rises out of the bar.
    static let dots: CGFloat = 16, bar: CGFloat = 67
    /// Where the cards start: under the bar and the title row. The open chat starts on the same line.
    static let title: CGFloat = 74, top: CGFloat = bar + 64 + 18 + title + 18
    /// The space left and right of the grid.
    static func margin(_ width: CGFloat) -> CGFloat { max(edge, (width - widest) / 2) }
}
extension EnvironmentValues { @Entry var measures = Measures() }

/// The page: the top bar, the title, the work on the left and what belongs to this page on the right.
struct Desk: View {
    @Environment(Store.self) private var store
    @State private var view = Store.ProposalView.all

    var body: some View {
        GeometryReader { g in
            let m = Measures(wide: g.size.width >= 1500, low: g.size.height < 960, tight: g.size.height < 860)
            VStack(spacing: 18) {
                TopBar(wide: m.wide).zIndex(1)
                TitleRow(view: $view)
                if store.page == .settings { Filled { ProblemCard(); SettingsPage() } } else {
                    HStack(alignment: .top, spacing: m.gap) {
                        Filled { page }
                        Filled(chat: true) { Widgets(tab: store.noteTab, view: view) }.frame(width: m.side)
                    }
                }
            }
            .id(store.sr)
            .padding(.top, Measures.bar).padding(.horizontal, Measures.margin(g.size.width))
            .environment(\.measures, m)
        }
    }

    @ViewBuilder private var page: some View {
        if store.loading { Empty(text: store.L("If macOS asks, allow access to your Documents folder. Your brief is there.", "Ako macOS pita, dozvoli pristup Documents folderu. Tamo je tvoj brief.")) }
        ProblemCard()
        UpdateCard()
        if store.en == nil, Config.own, !store.loading { FirstBrief(working: store.reader != nil) } else {
        switch store.page {
        case .today: if store.span == .history { HistoryPage(day: store.shownDay).id(store.shownDay) } else { TodayPage().id(store.week) }
        case .strategy: StrategyPage(view: view).id(view)
        case .context: ContextPage(tab: store.noteTab).id(store.noteTab)
        case .daily: DailyPage()
        case .settings: EmptyView()
        }
        }
    }
}

/// A column that is at least as tall as the window, so both columns end on the same line. It scrolls when there is more.
struct Filled<V: View>: View {
    var chat = false
    @ViewBuilder var content: V
    @Environment(\.measures) private var m
    @State private var below = false
    var body: some View {
        let under = chat ? Measures.bottom + Measures.chat + m.gap : 0
        GeometryReader { g in
            ScrollView {
                if chat { SideColumn(height: g.size.height, gap: m.gap) { content }.frame(maxWidth: .infinity) }
                else { VStack(spacing: m.gap) { content }.frame(maxWidth: .infinity, minHeight: max(0, g.size.height - Measures.bottom), alignment: .top).padding(.bottom, Measures.bottom) }
            }
            .scrollIndicators(.never).scrollClipDisabled()
            .onScrollGeometryChange(for: Bool.self) { s in s.contentSize.height - s.contentOffset.y - s.containerSize.height > 3 } action: { _, now in withAnimation(.smooth(duration: 0.14)) { below = now } }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                    Color.black
                    if chat { LinearGradient(colors: [.black, .black.opacity(below ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 56) }
                }
                .padding(.top, -14).padding(.horizontal, -90).padding(.bottom, chat ? 0 : -90)
            }
        }
        .padding(.bottom, under)
    }
}

// MARK: top bar

enum Logo { static let image: NSImage? = NSImage(contentsOf: Config.resources.appendingPathComponent("logo.svg")) }

struct TopBar: View {
    var wide: Bool
    @Environment(Store.self) private var store
    @Namespace private var line
    var body: some View {
        HStack(spacing: wide ? 46 : 28) {
            HStack(spacing: 16) { // the logo, a fine line and who this version is for
                if let l = Logo.image { Image(nsImage: l).resizable().scaledToFit().frame(width: 106, height: 37).opacity(Intro.shared.landed ? 1 : 0).accessibilityLabel("Worklight") }
                Rectangle().fill(C.line.opacity(0.3)).frame(width: 1, height: 26).accessibilityHidden(true)
                Text(Config.own ? (Profile.current.role ?? .other).title : store.L(Config.edition.en, Config.edition.sr)).font(F.head(17)).foregroundStyle(C.mist).fixedSize()
            }
            .accessibilityElement(children: .combine).appear(.row, 0.15)
            // The project stands before the pages, because it changes what all of them show.
            if store.page != .settings { ProjectSwitcher(wide: wide).padding(.leading, wide ? -26 : -12).appear(.row, 0.2) }
            Spacer(minLength: 12)
            item(.today, store.L("Tasks", "Zadaci"), 0.25)
            item(.strategy, store.L("Strategy", "Strategija"), 0.32)
            item(.context, store.L("Context", "Kontekst"), 0.39)
            item(.daily, "Daily", 0.46)
            let on = store.page == .settings
            Button { store.showSettings(!on) } label: { Hover { over in Image(systemName: "gearshape").font(.system(size: 17, weight: .medium)).foregroundStyle(on || over ? .white : Color(0xAEB8CA)).rotationEffect(.degrees(on || over ? 40 : 0)).frame(width: 24, height: 64).contentShape(Rectangle()) } }
                .overlay(alignment: .bottom) { if on { Capsule().fill(C.logo).frame(height: 3).shadow(color: Color(0x8282FF, 0.7), radius: 7).matchedGeometryEffect(id: "line", in: line) } }
                .buttonStyle(Bare()).appear(.row, 0.53).help(store.L("Settings", "Podešavanja")).accessibilityLabel(store.L("Settings", "Podešavanja")).accessibilityAddTraits(on ? .isSelected : [])
        }
        .padding(.horizontal, Measures.edge).frame(height: 64).glass(32)
        .overlay { SyncRing(wide: wide).appear(.grow, 0.1) }
    }

    private func item(_ p: Page, _ title: String, _ delay: Double) -> some View {
        let on = store.page == p
        return Button { withAnimation(.morph) { store.page = p; store.light += 1 } } label: {
            word(title, on, 17).overlay(alignment: .bottom) { if on { Capsule().fill(C.logo).frame(height: 3).shadow(color: Color(0x8282FF, 0.7), radius: 7).matchedGeometryEffect(id: "line", in: line) } }
        }
        .buttonStyle(Bare()).accessibilityAddTraits(on ? .isSelected : []).appear(.row, delay)
    }
    private func word(_ t: String, _ on: Bool, _ size: CGFloat) -> some View { Hover { over in Text(t).font(F.head(size, .semibold)).foregroundStyle(on || over ? .white : Color(0xAEB8CA)).fixedSize().frame(height: 64) } }
}

/// Close, minimize and maximize. Quiet dots that get their colours when the pointer comes near.
/// They act one step later, outside of SwiftUI's own update. A window that changes its size inside an animation can stop the app.
struct WindowDots: View {
    @Environment(Store.self) private var store
    @State private var over = false
    var body: some View {
        HStack(spacing: 0) {
            dot(0xFF5F57, "xmark", store.L("Close the window", "Zatvori prozor")) { $0.performClose(nil) }
            dot(0xFEBC2E, "minus", store.L("Minimize the window", "Spusti prozor")) { $0.miniaturize(nil) }
            dot(0x28C840, "plus", store.L("Maximize the window", "Povećaj prozor")) { $0.zoom(nil) }
        }
        .onHover { over = $0 }.animation(.smooth(duration: 0.14), value: over)
        .accessibilityElement(children: .contain).accessibilityLabel(store.L("Window", "Prozor"))
    }
    private func dot(_ color: UInt32, _ icon: String, _ name: String, _ act: @escaping (NSWindow) -> Void) -> some View {
        Button { if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true }) ?? NSApp.keyWindow { DispatchQueue.main.async { act(w) } } } label: {
            Circle().fill(over ? Color(color) : Color(0xD6E2F8, 0.42)).overlay { Image(systemName: icon).font(.system(size: 7, weight: .heavy)).foregroundStyle(.black.opacity(over ? 0.62 : 0)) }
                .frame(width: 12, height: 12).frame(width: 20, height: Measures.dots * 2 + 12).contentShape(Rectangle())
        }
        .buttonStyle(Bare()).help(name).accessibilityLabel(name)
    }
}

/// The sync, as a small ring in the middle of the bar. A click starts or stops it.
struct SyncRing: View {
    var wide: Bool
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var over = false

    var body: some View {
        let job = store.reader, n = job?.readCount ?? 0, all = max(1, job?.lines.count ?? 8), lit = n * 8 / all, fresh = store.showChanges && job == nil, ready = store.banner != nil && job == nil
        Button { if let job { store.stop(job) } else { store.sync() } } label: {
            ZStack {
                Circle().fill(Color(0x070910)).frame(width: 94, height: 94).overlay { Circle().strokeBorder(LinearGradient(colors: [Color(0xE1EBFF, 0.36), Color(0xE1EBFF, 0.1)], startPoint: .top, endPoint: .bottom)) }
                WorkLight(shape: .ring, on: job != nil && job?.ask == nil, still: still, lit: lit).frame(width: 84, height: 84)
                Ring(lit: job == nil ? 8 : lit, working: job != nil, size: 76).rotationEffect(.degrees(over && !still ? 30 : 0))
                Group {
                    if ready { Mark(mark: .done, size: 30).transition(.scale(scale: 0.2).combined(with: .opacity)) }
                    else if job?.ask != nil { Image(systemName: "questionmark").font(.system(size: 22, weight: .semibold)).foregroundStyle(C.amber) }
                    else {
                        // The number, and under it what a click does. Under the pointer the number turns into the sign for it.
                        VStack(spacing: -2) {
                            ZStack {
                                Text(job != nil ? "\(n)/\(all)" : fresh ? "\(store.changes.count)" : stamp).font(F.head(stamp.count > 5 && job == nil && !fresh ? 13 : 16, .semibold)).monospacedDigit().contentTransition(.numericText()).opacity(over ? 0 : 1).scaleEffect(over ? 0.6 : 1)
                                Image(systemName: job == nil ? "arrow.clockwise" : "stop.fill").font(.system(size: job == nil ? 16 : 13, weight: .semibold)).opacity(over ? 1 : 0).scaleEffect(over ? 1 : 0.5)
                            }.frame(height: 22)
                            Text(job == nil ? "Sync" : "Stop").font(F.head(12, .semibold)).foregroundStyle(over ? C.ink : C.lilac)
                        }
                    }
                }
            }
            .foregroundStyle(C.ink).frame(width: 94, height: 94).contentShape(Circle())
        }
        .buttonStyle(Bare()).keyboardShortcut("r", modifiers: job == nil ? .command : [.command, .option])
        .onHover { h in withAnimation(.morph) { over = h } }
        .help(job != nil ? store.L("Stop the sync", "Zaustavi sinhronizaciju") : store.L("Last sync: \(stamp). Click to read your sources again.", "Poslednja sinhronizacija: \(stamp). Klikni da se izvori ponovo pročitaju."))
        .accessibilityLabel(job != nil ? store.L("Stop the sync", "Zaustavi sinhronizaciju") : store.isOld ? store.L("Make today's brief", "Napravi brief") : store.L("Sync now", "Sinhronizuj sada")).accessibilityValue(store.L("Last sync \(stamp)", "Poslednji put \(stamp)"))
        .overlay(alignment: .leading) { hint(job, fresh, ready).fixedSize(horizontal: false, vertical: true).frame(width: wide ? 230 : 116, alignment: .leading).offset(x: 108).allowsHitTesting(false) }
        // The progress stands in the right column, so it never covers a task. The settings have no such column, and there only a question or the end shows here.
        .overlay(alignment: .top) { if store.page == .settings { SyncCard(job: job?.ask == nil ? nil : job).fixedSize().offset(y: 104) } }
        .task(id: store.banner) {
            guard let b = store.banner else { return }
            AccessibilityNotification.Announcement(b.title + ". " + b.text).post()
            try? await Task.sleep(for: .seconds(6.2))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.21)) { store.banner = nil } }
        }
    }

    /// Two short lines beside the ring, only for an old brief and for news. What a click does stands in the ring itself.
    @ViewBuilder private func hint(_ job: Job?, _ fresh: Bool, _ ready: Bool) -> some View {
        if job != nil || ready { EmptyView() }
        else if store.isOld { lines(store.L("This brief is from an earlier day", "Ovaj brief je od ranije"), store.L("Make today's brief", "Napravi brief")) }
        else if fresh { lines(store.L("Since the last sync", "Od poslednjeg puta"), store.changes.count == 1 ? store.L("1 change", "1 promena") : store.L("\(store.changes.count) changes", "Promena: \(store.changes.count)")) }
    }
    private func lines(_ a: String, _ b: String, _ color: Color = C.ink) -> some View { VStack(alignment: .leading, spacing: 4) { Text(a).font(F.text(12)).foregroundStyle(C.mist).monospacedDigit(); Text(b).font(F.head(15, .semibold)).foregroundStyle(color) }.lineLimit(1).contentTransition(.identity).transition(.opacity) }

    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private var last: Date? { store.local.lastSync ?? (try? FileManager.default.attributesOfItem(atPath: Config.folder.appendingPathComponent("data.js").path)[.modificationDate] as? Date) }
    private var stamp: String { guard let d = last else { return "–" }; return Calendar.current.isDateInToday(d) ? Self.clock.string(from: d) : d.formatted(.dateTime.day().month(.abbreviated)) }
}

/// While a sync runs: what Claude does now, which sources are read, and how long it takes. It is the first thing in the right column, small and still.
/// It has the ring's colours: every source that is read lights up like the marks in the ring. In the settings it is a card under the ring.
struct SyncCard: View {
    var job: Job?
    var aside = false
    @Environment(\.measures) private var m
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack(alignment: .top) {
            if let job {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    let s = max(0, Int(t.date.timeIntervalSince(job.started)))
                    card {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(now(job)).font(F.head(17, .semibold)).foregroundStyle(job.ask == nil ? C.ink : C.amber).lineLimit(1).contentTransition(.opacity)
                            Spacer(minLength: 0)
                            Text("\(s / 60):" + String(format: "%02d", s % 60)).font(F.text(14)).foregroundStyle(C.mist).monospacedDigit()
                        }
                        HStack(spacing: 0) { ForEach(Array(job.lines.enumerated()), id: \.element.id) { i, l in if i > 0 { Spacer(minLength: 0) }; dot(l, Double(i) / 7) } }
                        if job.ask != nil { Button(store.L("Answer", "Odgovori")) { withAnimation(.smooth(duration: 0.119)) { store.openQuestion(job) } }.buttonStyle(.link2) }
                        else { Text(s < 600 ? store.L("It usually takes 5 to 10 minutes.", "Obično traje 5 do 10 minuta.") : store.L("It takes a bit longer than usual. Claude is still collecting your data.", "Traje malo duže nego obično. Claude još prikuplja podatke.")).font(F.text(13)).foregroundStyle(C.mist).fixedSize(horizontal: false, vertical: true) }
                    }
                }
                .overlay { if !aside { WorkLight(shape: .edge(28), on: job.ask == nil, still: still).allowsHitTesting(false) } }
                .transition(.scale(scale: 0.7, anchor: .top).combined(with: .opacity))
            } else if let b = store.banner {
                card { HStack(spacing: 12) { Mark(mark: .done, size: 24); VStack(alignment: .leading, spacing: 4) { Text(b.title).font(F.head(17, .semibold)).foregroundStyle(C.ink); Text(b.text).font(F.text(13)).foregroundStyle(C.mist) }; Spacer(minLength: 0) } }
                    .transition(.scale(scale: 0.7, anchor: .top).combined(with: .opacity))
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func card<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        let v = VStack(alignment: .leading, spacing: 13) { content() }
        if aside { v.padding(.horizontal, m.wide ? 32 : 24).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading).glass(32, .soft) }
        else { v.padding(.horizontal, 22).padding(.vertical, 17).frame(width: m.wide ? 370 : 340, alignment: .leading).glass(28, .float) }
    }

    /// What happens now, in a few words. When only a few sources are left, their names say what the sync waits for.
    private func now(_ j: Job) -> String {
        if j.ask != nil { return store.L("Claude waits for your answer", "Claude čeka tvoj odgovor") }
        if j.writing { return j.kind == .build ? store.L("Writing today's brief", "Pišem današnji brief") : store.L("Writing down what is new", "Upisujem šta je novo") }
        if let l = j.lines.last(where: { $0.mark == .reading }) { return store.L("Reading \(l.title)", "Čitam: \(l.titleSr)") }
        let left = j.lines.filter { $0.mark == .waiting }
        if left.isEmpty { return store.L("Checking what is done", "Proveravam šta je završeno") }
        return left.count < 3 ? store.L("Still to read: ", "Još da pročitam: ") + left.map { store.sr ? $0.titleSr : $0.title }.joined(separator: ", ") : store.L("Reading your sources", "Čitam tvoje izvore")
    }

    private func dot(_ l: Job.Line, _ k: Double) -> some View {
        let done = l.mark == .done, on = done || l.mark == .reading, color = l.mark == .failed ? C.coral : C.logoAt(k)
        return ZStack {
            Circle().fill(done ? color.opacity(0.42) : .white.opacity(0.06))
            if l.mark == .failed { Circle().strokeBorder(color, lineWidth: 1.5) }
            if l.mark == .reading { Spinner(size: 31) }
            (Source(rawValue: l.id)?.icon ?? Image(systemName: "link")).resizable().scaledToFit().frame(width: 14, height: 14).foregroundStyle(on ? C.ink : C.mist.opacity(0.5))
        }
        .frame(width: 32, height: 32).animation(.smooth(duration: 0.28), value: l.mark)
        .help(l.title + ": " + (done ? store.L("read", "pročitano") : l.mark == .reading ? store.L("reading now", "čita se") : l.mark == .failed ? store.L("could not be read", "nije moglo da se pročita") : store.L("not read yet", "još nije pročitano")))
    }
}

// MARK: title

/// On Tasks it greets the person and says in one line what is left. The date stands quietly on the right.
struct TitleRow: View {
    @Binding var view: Store.ProposalView
    @Environment(Store.self) private var store
    @Environment(\.measures) private var m
    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Words(text: title, size: 32, delay: 0.35, step: 0.08)
                if greets {
                    // Without room for the meeting only the first sentence stays.
                    let l = store.dayLine(now: Date())
                    ViewThatFits(in: .horizontal) { if let n = l.next { Text(l.left + " " + n).fixedSize() }; Text(l.left).fixedSize() }
                        .font(F.text(16)).foregroundStyle(l.old ? C.amber : C.mist).contentTransition(.opacity).appear(.row, 0.45)
                }
            }.padding(.leading, m.pad)
            Spacer(minLength: 12)
            if greets { Text(History.long(store.localDay(), sr: store.sr, now: store.localDay())).font(F.text(14)).foregroundStyle(C.mist).fixedSize().padding(.trailing, 4).appear(.row, 0.5) }
            switch store.page {
            case .today: Segments(items: [(Store.Span.today, store.L("Today", "Danas"), "\(store.openCards(week: false).count)"), (.week, store.L("Week", "Nedelja"), "\(store.openCards(week: true).count)"), (.history, store.L("History", "Istorija"), nil)], selection: Binding(get: { store.span }, set: { store.span = $0; if $0 != .history { store.openCard = store.openCards(week: store.week).first?.id } })).appear(.grow, 0.45)
            case .strategy: Segments(items: [Store.ProposalView.all, .progress, .proposed, .done].map { ($0, name($0), "\(store.proposals($0).count)") }, selection: $view).appear(.grow, 0.1)
            case .context: Segments(items: Store.NoteTab.allCases.map { t in (t, name(t), "\(store.notes(t).filter { !store.isFinished($0.id) }.count)") }, selection: Binding(get: { store.noteTab }, set: { store.noteTab = $0 })).appear(.grow, 0.1)
            case .daily: EmptyView()
            case .settings: Segments(items: SettingsPage.Tab.allCases.map { ($0, $0.name(store), nil) }, selection: Binding(get: { store.settingsTab }, set: { store.settingsTab = $0 }), icon: \.icon).appear(.grow, 0.1)
            }
        }
        .frame(height: Measures.title)
    }
    private var greets: Bool { store.page == .today && store.span != .history }
    private var title: String {
        switch store.page {
        case .today where store.span == .history: store.shownDay.map { History.long($0, sr: store.sr, now: store.localDay()) } ?? store.L("Earlier days", "Raniji dani")
        case .today: Greeting.text(hour: Calendar.current.component(.hour, from: Date()), name: store.projects.who ?? NSFullUserName(), sr: store.sr)
        case .strategy: store.L("Where design can lead", "Gde dizajn može da vodi")
        case .context: store.L("Context for today", "Kontekst za danas")
        case .daily: store.L("What to say", "Šta da kažeš")
        case .settings: store.L("Settings", "Podešavanja")
        }
    }
    private func name(_ v: Store.ProposalView) -> String { switch v { case .progress: store.L("Open", "U toku"); case .proposed: store.L("Proposed", "Predlozi"); case .done: store.L("Finished", "Završeno"); case .all: store.L("All", "Sve") } }
    private func name(_ t: Store.NoteTab) -> String { switch t { case .decisions: store.L("Decisions", "Odluke"); case .checks: store.L("Checks", "Provere"); case .later: store.L("Later", "Kasnije") } }
}

/// "Good morning, the person". Serbian calls a person in another form of the name, so only a name whose form is certain is used there.
enum Greeting {
    private static let called = ["milos": "Miloše", "miloš": "Miloše", "marko": "Marko", "lucas": "Lucase", "ivan": "Ivane", "jovan": "Jovane", "stefan": "Stefane", "david": "Davide", "filip": "Filipe", "bojan": "Bojane", "dejan": "Dejane"]
    static func text(hour: Int, name: String, sr: Bool) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? "", part = 5..<12 ~= hour ? 0 : 12..<18 ~= hour ? 1 : 2
        // A name that ends in a vowel mostly stays as it is: Ana, Nikola.
        let who = !sr ? first : called[first.lowercased()] ?? (first.last.map { "aeio".contains($0) } == true ? first : "")
        return (sr ? ["Dobro jutro", "Dobar dan", "Dobro veče"] : ["Good morning", "Good afternoon", "Good evening"])[part] + (who.isEmpty ? "" : ", " + who)
    }
    /// "Ostalo ti je 6 zadataka za danas." Serbian has three forms for a number.
    static func left(_ n: Int, week: Bool, sr: Bool) -> String {
        if !sr { return n == 0 ? "Everything for \(week ? "this week" : "today") is finished." : "You have \(n) \(n == 1 ? "task" : "tasks") left \(week ? "this week" : "today")." }
        let when = week ? "ovu nedelju" : "danas"
        if n == 0 { return "Sve za \(when) je završeno." }
        if n % 10 == 1, n % 100 != 11 { return "Ostao ti je \(n) zadatak za \(when)." }
        return 2...4 ~= n % 10 && !(12...14 ~= n % 100) ? "Ostala su ti \(n) zadatka za \(when)." : "Ostalo ti je \(n) zadataka za \(when)."
    }
}
extension Store {
    /// The line under the greeting: what is left, and the next meeting. An older brief says so first, because its meetings are over.
    func dayLine(now: Date) -> (left: String, next: String?, old: Bool) {
        if en == nil, Config.own { return (reader == nil ? "Your first brief is not made yet." : "Worklight reads your sources for the first time.", nil, false) }
        if isOld, let iso = en?.iso { return (L("This is the brief of \(History.short(iso, sr: false)). Sync to see today.", "Ovo je brief za \(History.short(iso, sr: true)). Sinhronizuj da vidiš današnji."), nil, true) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now), at = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        let m = week ? nil : brief?.meetings?.items.filter { $0.time.count == 5 && $0.time > at }.min { $0.time < $1.time }
        return (Greeting.left(openCards(week: week).count, week: week, sr: sr), m.map { L("Next meeting: \($0.title) at \($0.time).", "Sledeći sastanak: \($0.title) u \($0.time).") }, false)
    }
}
