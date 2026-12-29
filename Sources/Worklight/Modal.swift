import SwiftUI

/// Every window over the page looks like this: the title on the left, the X in the top right corner, the content,
/// and under a thin line the buttons. Esc, the X and a click outside close it.
struct Modal<Sub: View, V: View, Foot: View>: View {
    var title: String, width: CGFloat = 640
    /// Without a height, the window is as tall as its content.
    var height: CGFloat? = nil
    /// The light on the edge that shows that Claude works.
    var works = false
    /// How dark the page behind gets. A click there closes the window, unless it holds what somebody typed.
    var dim = 0.56, holds = false
    var close: () -> Void
    @ViewBuilder var sub: Sub
    @ViewBuilder var content: V
    @ViewBuilder var foot: Foot
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still

    /// The space that always stays free above and below, so the window buttons are never covered.
    static var air: CGFloat { 112 }
    static var side: CGFloat { 34 }

    var body: some View {
        ZStack {
            Color.black.opacity(dim).contentShape(Rectangle()).onTapGesture { if !holds { close() } }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(F.head(26)).kerning(-0.3).foregroundStyle(C.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        sub
                    }
                    .padding(.top, 4)
                    Spacer(minLength: 0)
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(C.ink).frame(width: 40, height: 40).glass(20, .control).contentShape(Circle()) }
                        .buttonStyle(Bare()).keyboardShortcut(.cancelAction).help(store.L("Close", "Zatvori")).accessibilityLabel(store.L("Close", "Zatvori"))
                }
                .padding(.leading, Self.side).padding(.trailing, Self.side).padding(.top, 24).padding(.bottom, 16)
                content
                if Foot.self != EmptyView.self {
                    Rectangle().fill(C.line.opacity(0.14)).frame(height: 1)
                    HStack(spacing: 10) { foot }.frame(minHeight: 44).padding(.leading, Self.side).padding(.trailing, Self.side).padding(.vertical, 18)
                }
            }
            .frame(width: width, height: height)
            .glass(44, .float)
            .overlay(WorkLight(shape: .edge(44), on: works, still: still).allowsHitTesting(false))
            .appear(.grow).accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A picture as large as the window allows, with what it belongs to under it.
struct PictureModal: View {
    @Environment(Store.self) private var store
    var body: some View {
        if let p = store.picture {
            let v = p.list[p.index], many = p.list.count > 1
            GeometryReader { g in
                let size = fit(v, in: g.size)
                Modal(title: v.label, width: max(size.width + 2 * 34, 620), close: close) { EmptyView() } content: {
                    Picture(name: v.img).frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(C.line.opacity(0.2)))
                        .id(p.index).transition(.opacity).frame(maxWidth: .infinity).padding(.bottom, 24)
                } foot: {
                    if many {
                        arrow("chevron.left", store.L("Previous picture", "Prethodna slika"), .leftArrow, -1)
                        arrow("chevron.right", store.L("Next picture", "Sledeća slika"), .rightArrow, 1)
                        Text(store.L("\(p.index + 1) of \(p.list.count)", "\(p.index + 1) od \(p.list.count)")).font(F.text(14)).foregroundStyle(C.mist).monospacedDigit().padding(.leading, 6)
                    }
                    Spacer(minLength: 12)
                    if let s = v.live { Button(store.L("Open staging", "Otvori staging")) { store.open(s) }.buttonStyle(.frost) }
                    if v.figma != nil { Button(store.L("Open in Figma", "Otvori u Figmi")) { store.open(v.figma) }.buttonStyle(.frost) }
                    if v.proto != nil { Button(store.L("Open the prototype", "Otvori prototip")) { store.open(v.proto) }.buttonStyle(.ice) }
                    if v.figma == nil, v.proto == nil, v.live == nil { Button(store.L("Close", "Zatvori"), action: close).buttonStyle(.frost) }
                }
            }
        }
    }

    private func arrow(_ icon: String, _ name: String, _ key: KeyEquivalent, _ d: Int) -> some View { Button { move(d) } label: { Image(systemName: icon) }.buttonStyle(.frost).keyboardShortcut(key, modifiers: []).help(name).accessibilityLabel(name) }
    /// The whole picture is visible, and the title and the buttons always have their room.
    private func fit(_ v: Visual, in room: CGSize) -> CGSize {
        let s = Picture.image(v.img)?.size ?? CGSize(width: 16, height: 9), w = min(1320, room.width - 160) - 2 * 34, h = room.height - 112 - 96 - 81 - 24
        let k = min(w / max(s.width, 1), h / max(s.height, 1))
        return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }
    private func close() { withAnimation(.smooth(duration: 0.119)) { store.picture = nil } }
    private func move(_ d: Int) { withAnimation(.smooth(duration: 0.175)) { if var p = store.picture { p.index = (p.index + d + p.list.count) % p.list.count; store.picture = p } } }
}

struct Explanation: Equatable { struct Part: Equatable { var title: String, text: String }; var title: String, parts: [Part] }

/// The short story behind a card.
struct ExplainModal: View {
    var e: Explanation
    @Environment(Store.self) private var store
    var body: some View {
        Modal(title: e.title, close: close) { EmptyView() } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(e.parts.enumerated()), id: \.offset) { i, p in
                        VStack(alignment: .leading, spacing: 4) { Text(p.title).font(F.head(16, .semibold)).foregroundStyle(C.lilac); Text(Rich.links(p.text)).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading).appear(.row, 0.1 + Double(i) * 0.06)
                    }
                }.padding(.horizontal, 34).padding(.bottom, 28)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(maxHeight: 520).fixedSize(horizontal: false, vertical: true)
        } foot: {
            Spacer(minLength: 0)
            Button(store.L("Close", "Zatvori"), action: close).buttonStyle(.frost)
        }
    }
    private func close() { withAnimation(.smooth(duration: 0.105)) { store.explain = nil } }
}
