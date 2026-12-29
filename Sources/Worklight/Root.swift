import SwiftUI

struct Root: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("stillLight") private var still = false
    private var intro: Intro { .shared }

    var body: some View {
        ZStack(alignment: .top) {
            LightView(step: store.light, still: still || reduce)
            TopShade()
            if !intro.open { EmptyView() } else if store.setupDone { Desk().transition(.opacity) } else { Setup().frame(maxHeight: .infinity).transition(.opacity) }
            // The open chat gets the attention, like a window on top: the page behind it is dimmed, and a click there puts the chat away.
            if store.setupDone && store.chat.mode == .full { Button { store.chat.show(.min) } label: { Color.black.opacity(0.45).contentShape(Rectangle()) }.buttonStyle(Still()).accessibilityHidden(true).transition(.opacity) }
            // The settings need the whole page, so the small chat button is not there.
            if intro.open, store.setupDone, store.page != .settings || store.chat.mode == .full { GeometryReader { g in ChatDock(room: g.size, width: Measures(wide: g.size.width >= 1500).side).padding(.trailing, Measures.margin(g.size.width)).padding(.bottom, Measures.bottom).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) }.transition(.opacity) }
            if let j = store.openWork { WorkModal(job: j).id(j.id).transition(.opacity) }
            // The list stands left of the widget, and moves up when there is no room below.
            if let t = store.tip { GeometryReader { g in GuestList(tip: t).fixedSize().modifier(LeftOf(place: t.place, room: g.size)) }.allowsHitTesting(false).transition(.opacity) }
            Asking()
            if let e = store.explain { ExplainModal(e: e).transition(.opacity) }
            if store.showAway { AwayModal().transition(.opacity) }
            if store.showChats { ChatsModal().transition(.opacity) }
            if store.picture != nil { PictureModal().transition(.opacity) }
            if let d = store.drop { GeometryReader { g in DropList(open: d, room: g.size).id(d.id) }.transition(.opacity) }
            WindowDots()
            VStack { Spacer(); if let t = store.toast { Text(t).font(F.head(16)).foregroundStyle(C.ink).padding(.horizontal, 24).frame(height: 52).glass(26, .float).transition(.scale(scale: 0.4).combined(with: .opacity)).padding(.bottom, 26) } }.allowsHitTesting(false)
        }
        .overlay { if !intro.over { IntroView(line: store.L("Your working day, made easier.", "Tvoj radni dan, samo lakši."), toBar: store.setupDone, still: reduce).transition(.opacity) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(C.ink).tint(C.ice).preferredColorScheme(.dark)
        .frame(minWidth: 1240, minHeight: 760)
        .ignoresSafeArea()
        .environment(\.openURL, OpenURLAction { store.open($0.absoluteString); return .handled })
    }
}

/// A button that looks the same while it is pressed, for a dimmed background.
struct Still: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label } }

/// The darker top. It fades out, so no line shows where it ends.
struct TopShade: View {
    var body: some View {
        LinearGradient(stops: [(0, 0.5), (0.3, 0.5), (0.45, 0.43), (0.64, 0.25), (0.83, 0.08), (1, 0)].map { .init(color: .black.opacity($0.1), location: $0.0) }, startPoint: .top, endPoint: .bottom)
            .frame(height: 130).allowsHitTesting(false)
    }
}

struct Hover<V: View>: View { @State private var over = false; @ViewBuilder var content: (Bool) -> V; var body: some View { content(over).onHover { over = $0 }.animation(.smooth(duration: 0.14), value: over) } }

/// Says what happened, what still works and what to do next.
struct ProblemCard: View {
    @Environment(Store.self) private var store
    var body: some View {
        if let p = store.problem {
            Alert(kind: p.kind == .noClaude || p.kind == .noBrief || p.kind == .other ? .error : p.kind == .offline ? .info : .warning, title: p.title, text: p.text, close: { withAnimation(.morph) { store.problem = nil } }) {
                switch p.kind {
                case .signedOut: button("Sign in", "Prijavi se") { store.signIn() }
                case .noClaude: button("Install it", "Instaliraj") { Task { await ClaudeSetup.shared.installIfNeeded(); if ClaudeSetup.shared.install == .done { withAnimation(.morph) { store.problem = nil } } else { store.open("https://code.claude.com/docs/en/setup") } } }
                case .noBrief where store.noAccess: button("Open System Settings", "Otvori System Settings") { Privacy.open() }
                case .noBrief: button("Open Settings", "Otvori podešavanja") { store.showSettings(true) }
                case .source where p.title.contains("Discord") && store.discordLogin:
                    button("Log in to Discord", "Prijavi se na Discord") { Chrome.login() }
                    button("Try again", "Probaj ponovo") { store.read(.sync) }
                case .source where p.title.contains("Discord"): button("Open Chrome and retry", "Otvori Chrome i ponovi") { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") { NSWorkspace.shared.open(u) }; store.read(.sync) }
                default: button("Try again", "Probaj ponovo") { store.sync() }
                }
            }
            .appear(.grow)
        }
    }
    private func button(_ en: String, _ sr: String, _ act: @escaping () -> Void) -> some View { Button(store.L(en, sr), action: act).buttonStyle(.link2) }
}

// MARK: pictures

struct Picture: View {
    var name: String?
    static let cache = NSCache<NSString, NSImage>()
    var body: some View { if let i = Self.image(name) { Image(nsImage: i).resizable() } else { ZStack { Color.white.opacity(0.05); Image(systemName: "photo").foregroundStyle(C.mist) } } }
    static func image(_ name: String?) -> NSImage? {
        guard let name, name.hasPrefix("img/"), !name.contains("..") else { return nil }
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let i = NSImage(contentsOf: Config.folder.appendingPathComponent("out/" + name)) else { return nil }
        cache.setObject(i, forKey: name as NSString); return i
    }
}

/// The text of a card, and beside it its pictures, so they take no height of their own. When there is no room for all, the last one says how many more there are.
struct WithPictures<V: View>: View {
    var pictures: [Visual]
    /// What the text needs next to the pictures.
    var least: CGFloat = 440
    @ViewBuilder var text: V
    var body: some View {
        if pictures.isEmpty { text } else { ViewThatFits(in: .horizontal) { side(3); side(2); side(1) } }
    }
    private func side(_ n: Int) -> some View {
        let n = min(n, pictures.count)
        return HStack(alignment: .top, spacing: 20) { text.frame(minWidth: least, idealWidth: least, maxWidth: .infinity, alignment: .leading); Pictures(list: pictures, show: n).frame(width: Pictures.width(n)) }
    }
}

/// A small picture. With `focus` it shows only the part that the card is about, large enough to recognise.
struct Thumb: View {
    var v: Visual
    var body: some View {
        GeometryReader { g in
            let s = Picture.image(v.img)?.size ?? CGSize(width: 16, height: 9), f = v.focus?.count == 3 ? v.focus! : [0, 0, 100]
            // Never so much that the picture ends before the frame does.
            let wide = max(g.size.width / (min(100, max(10, f[2])) / 100), g.size.height * s.width / max(s.height, 1)), tall = wide * s.height / max(s.width, 1)
            Picture(name: v.img).frame(width: wide, height: tall)
                .offset(x: -min(wide * f[0] / 100, wide - g.size.width), y: -min(tall * f[1] / 100, tall - g.size.height))
        }
    }
}

struct VisualLinks: View {
    var v: Visual
    @Environment(Store.self) private var store
    var body: some View {
        let all = [(store.L("Prototype", "Prototip"), v.proto), ("Figma", v.figma), ("Staging", v.live), (store.L("Open the page", "Otvori stranicu"), v.page)].compactMap { l, u in u.map { (label: l, url: $0) } }
        // The large view has all of them, so a small picture shows as many as fit under it.
        ViewThatFits(in: .horizontal) { ForEach([4, 2, 1], id: \.self) { n in HStack(spacing: 12) { ForEach(all.prefix(n), id: \.label) { OpenLink(label: $0.label, url: $0.url) } }.fixedSize() } }
    }
}

/// Small pictures with their links, about as tall as the closed steps beside them. What a picture shows stands in its large view and in the tooltip.
struct Pictures: View {
    var list: [Visual], show = 3
    @Environment(Store.self) private var store
    static let one: CGFloat = 156, tall: CGFloat = 70
    static func width(_ n: Int) -> CGFloat { CGFloat(n) * (one + 14) - 14 }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(list.prefix(show).enumerated()), id: \.offset) { i, v in
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous), more = i == show - 1 ? list.count - show : 0
                VStack(alignment: .leading, spacing: 4) {
                    Button { withAnimation(.smooth(duration: 0.14)) { store.picture = (list, i) } } label: {
                        if Picture.image(v.img) != nil {
                            Color.clear.frame(height: Self.tall).overlay { Thumb(v: v) }.clipShape(shape).overlay(shape.strokeBorder(C.line.opacity(0.2)))
                                .overlay(alignment: .bottomTrailing) { if more > 0 { Text("+\(more)").font(F.head(13, .semibold)).foregroundStyle(C.ink).padding(.horizontal, 8).frame(height: 24).background(Capsule().fill(Color(0x050608, 0.8))).padding(6) } }
                        } else { Text(v.label).font(F.text(13)).foregroundStyle(C.mist).multilineTextAlignment(.leading).lineLimit(3).frame(minHeight: Self.tall, alignment: .topLeading) }
                    }
                    .buttonStyle(Bare()).help(v.label).disabled(Picture.image(v.img) == nil).accessibilityLabel(store.L("Enlarge ", "Uvećaj ") + v.label).accessibilityValue(more > 0 ? store.L("\(more) more", "još \(more)") : "")
                    // Where to look at the real thing, without opening the picture first.
                    VisualLinks(v: v)
                }
                .frame(width: Self.one, alignment: .leading)
            }
        }
    }
}

enum Privacy { static func open() { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") { NSWorkspace.shared.open(u) } } }

/// Puts a small window left of the place it belongs to, always whole inside the app's window.
struct LeftOf: ViewModifier {
    var place: CGRect, room: CGSize
    @State private var size = CGSize.zero
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .offset(x: max(20, place.minX - size.width - 48), y: max(20, min(place.minY - 18, room.height - size.height - 20)))
    }
}
