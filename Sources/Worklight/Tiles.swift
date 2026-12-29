import SwiftUI

/// One open card and the others as small tiles under it. A click on a tile lets its glass glide to the open place and grow.
struct Bento<Item: Identifiable, Big: View>: View where Item.ID == String {
    var items: [Item], open: String?, none: String
    /// What stands between the open card and the tiles, like the tabs that choose which tiles show.
    var middle: AnyView? = nil
    var tile: (Item) -> TileText
    var choose: (Item) -> Void
    @ViewBuilder var big: (Item) -> Big
    @Namespace private var glide
    @Environment(\.measures) private var m
    /// The entrance plays once. After that the glass glides instead.
    @State private var settled = false

    var body: some View {
        if let o = items.first(where: { $0.id == open }) {
            big(o).padding(.horizontal, m.pad).padding(.vertical, m.rise).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .tile(36, .panel, dark: true, id: o.id, in: glide).appear(.grow, 0.3, skip: settled).id(o.id).transition(swap)
        } else { VStack(spacing: 14) { if !items.isEmpty { Mark(mark: .done, size: 34) }; Text(none).font(F.head(17)).foregroundStyle(C.mist).multilineTextAlignment(.center).lineSpacing(6) }.frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity).glass(36, dark: true).appear(.grow) }
        if let middle { middle }
        let rest = items.filter { $0.id != open }, rows = stride(from: 0, to: rest.count, by: 3).map { Array(rest[$0..<min($0 + 3, rest.count)]) }
        ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
            HStack(spacing: m.gap) {
                ForEach(Array(row.enumerated()), id: \.element.id) { i, item in
                    let t = tile(item)
                    SmallTile(text: t) { if !t.done || t.opens { choose(item) } }.tile(32, .soft, id: item.id, in: glide).appear(.grow, 0.45 + Double(min(r, 3) * 3 + i) * 0.06, skip: settled).transition(swap)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .task { try? await Task.sleep(for: .seconds(1)); settled = true }
    }
    private var swap: AnyTransition { .asymmetric(insertion: .opacity.animation(.smooth(duration: 0.189).delay(0.049)), removal: .opacity.animation(.smooth(duration: 0.063))) }
}

struct TileText { var title: String, text = "", foot = "", color = C.dim, done = false, undo: (() -> Void)? = nil
    /// A finished tile opens too. That is only so in the history.
    var opens = false
    /// A date, as a small badge at the bottom of the tile, so it does not read as one more line of the text.
    var badge: String? = nil }

struct SmallTile: View {
    var text: TileText
    var tap: () -> Void
    @Environment(Store.self) private var store
    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 12) {
                    if text.done { Mark(mark: .done, size: 22) }
                    Text(text.title).font(F.head(18)).foregroundStyle(text.done && !text.opens ? C.mist : C.ink).fixedSize(horizontal: false, vertical: true)
                }
                if !text.text.isEmpty { Text(text.text).font(F.text(14)).foregroundStyle(C.dim).lineLimit(3) }
                if !text.foot.isEmpty { Text(text.foot).font(F.text(14)).foregroundStyle(text.color).lineLimit(2).contentTransition(.opacity).padding(.trailing, text.undo == nil ? 0 : 70) }
                if let b = text.badge {
                    Spacer(minLength: 4) // the badges of one row stand on the same line
                    Text(b).font(F.text(13)).foregroundStyle(C.dim).lineLimit(1).padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(C.line.opacity(0.1)))
                }
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 30).padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(RoundedRectangle(cornerRadius: 32))
        }
        .buttonStyle(Bare()).accessibilityElement(children: .combine)
        .overlay(alignment: .bottomTrailing) { if let u = text.undo { Button(store.L("Undo", "Vrati"), action: u).buttonStyle(.quiet).padding(.trailing, 17).padding(.bottom, 14) } }
    }
}

/// The glass under a tile. It has its own identity, so it can move from one place to another.
struct Tile: ViewModifier {
    var radius: CGFloat, level: GlassLevel, dark: Bool, id: String, space: Namespace.ID
    @State private var pointer = Pointer()
    func body(content: Content) -> some View {
        content.background { GlassFace(radius: radius, level: level, dark: dark, pointer: pointer).matchedGeometryEffect(id: id, in: space) }
            .onContinuousHover { if case .active(let p) = $0 { pointer.at = p; if !pointer.over { pointer.over = true } } else { pointer.over = false } }
    }
}
extension View { func tile(_ radius: CGFloat, _ level: GlassLevel, dark: Bool = false, id: String, in space: Namespace.ID) -> some View { modifier(Tile(radius: radius, level: level, dark: dark, id: id, space: space)) } }

// MARK: inside the open card

/// Controls stand in a narrow column on the left, all text starts on one line.
struct Gutter<Lead: View, V: View>: View {
    var align: VerticalAlignment = .top
    @ViewBuilder var lead: Lead
    @ViewBuilder var content: V
    @Environment(\.hasGutter) private var on
    var body: some View { HStack(alignment: align, spacing: 16) { if on { ZStack { Color.clear.frame(width: 28, height: 0); lead }.frame(width: 28) }; content.frame(maxWidth: .infinity, alignment: .leading) } }
}
/// A card with no sign beside its title has no empty column there either.
extension EnvironmentValues { @Entry var hasGutter = true }
extension Gutter where Lead == EmptyView { init(@ViewBuilder content: () -> V) { self.init(lead: { EmptyView() }, content: content) } }

/// A flat layer for the text that explains something. It is a little lighter than the card, with no outline and no gradient.
struct Layer<V: View>: View {
    @ViewBuilder var content: V
    var body: some View { VStack(alignment: .leading, spacing: 8) { content }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(C.line.opacity(0.09))) }
}

struct Description: View {
    var strong: String?
    var text: String
    /// The longer story behind the text. The link stands with the text that it explains, not between the buttons that do something.
    var explain: (() -> Void)? = nil
    @Environment(Store.self) private var store
    var body: some View {
        Layer {
            if let strong { Text(strong).font(F.head(18, .semibold)).foregroundStyle(C.ink) }
            if !text.isEmpty { Text(Rich.links(text)).font(F.text(16)).foregroundStyle(C.ink).textSelection(.enabled) }
            if let explain { Button(store.L("Explain it more simply", "Objasni jednostavnije"), action: explain).buttonStyle(.link2).padding(.top, 2) }
        }
        .fixedSize(horizontal: false, vertical: true).appear(.row, 0.1)
    }
}

/// A link that says what it opens.
struct LinkStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Hover { over in c.label.font(F.head(15, .semibold)).foregroundStyle(over ? .white : C.link).underline(over).contentShape(Rectangle()).opacity(c.isPressed ? 0.7 : 1) } }
}
extension ButtonStyle where Self == LinkStyle { static var link2: LinkStyle { .init() } }

struct OpenLink: View {
    var label: String, url: String?, lines = 1, arrow = true
    var before: () -> Void = {}
    @Environment(Store.self) private var store
    var body: some View { Button { before(); store.open(url) } label: { HStack(spacing: 5) { Text(label).lineLimit(lines).multilineTextAlignment(.leading); if url != nil, arrow { Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)) } }.frame(minHeight: arrow ? 28 : 20) }.buttonStyle(.link2).disabled(url == nil).help(label) }
}

/// Text, and right after it the link that belongs to it. The link goes to the next line when there is no room.
struct Trail: Layout {
    var space: CGFloat = 20
    /// The distance between the text and a link that goes to the next line.
    var drop: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize { place(s, proposal.width ?? .infinity).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews s: Subviews, cache: inout ()) {
        for (v, r) in zip(s, place(s, b.width).rects) { v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: .init(r.size)) }
    }
    private func place(_ s: Subviews, _ width: CGFloat) -> (rects: [CGRect], size: CGSize) {
        guard let first = s.first else { return ([], .zero) }
        let one = first.sizeThatFits(.unspecified), more = s.dropFirst().map { $0.sizeThatFits(.unspecified) }, wide = more.reduce(one.width) { $0 + space + $1.width }
        if wide <= width {
            let tall = max(one.height, more.map(\.height).max() ?? 0); var x: CGFloat = 0
            let r = ([one] + more).map { z in defer { x += z.width + space }; return CGRect(x: x, y: (tall - z.height) / 2, width: z.width, height: z.height) }
            return (r, CGSize(width: wide, height: tall))
        }
        let t = first.sizeThatFits(.init(width: width, height: nil)); var r = [CGRect(origin: .zero, size: t)], y = t.height + drop
        for z in s.dropFirst().map({ $0.sizeThatFits(.init(width: width, height: nil)) }) { r.append(CGRect(x: 0, y: y, width: min(z.width, width), height: z.height)); y += z.height }
        return (r, CGSize(width: width, height: s.count > 1 ? y : t.height))
    }
}

/// The steps of a card or a proposal, in the same layer as the description, with their own title. What is done stays in its place with a green tick.
/// Every step has the same letters and the same height. Only the colour is quieter when it is done.
/// They are behind a button, which says how far you are and what comes next. Only an earlier day shows them at once.
struct StepList: View {
    var id: String, steps: [Step], proposal = false
    /// The ticks of an earlier day. They only show what was done, so nothing can be changed, and they are never behind the button.
    var past: [Bool]? = nil
    /// The steps that were taken off, on an earlier day. Today the store knows them.
    var gone = Set<Int>()
    @Environment(Store.self) private var store
    @State private var draft: Int?
    /// The step under the pointer. Only that one shows the sign to remove it.
    @State private var at: Int?
    static let row: CGFloat = 44

    var body: some View {
        if !steps.isEmpty {
            Gutter {
                let button = past == nil, open = !button || store.openSteps == id
                Layer {
                    if button { self.button(open) } else { Text(name).font(F.head(18, .semibold)).foregroundStyle(C.ink).accessibilityAddTraits(.isHeader) }
                    if open {
                        VStack(alignment: .leading, spacing: 0) { ForEach(shown, id: \.offset) { i, s in row(i, s).appear(.row, Double(i) * 0.03) } }
                            .padding(.vertical, -4) // the rows bring their own air
                        if button, hidden > 0 { back.padding(.leading, 38) }
                    }
                }
            }
            .appear(.row, 0.1)
        }
    }

    private var name: String { store.L("Steps", "Koraci") }
    /// Every step keeps its number from the brief, because the ticks and Claude go by it.
    private var shown: [(offset: Int, element: Step)] { Array(steps.enumerated()).filter { past == nil ? !store.stepGone(id, $0.offset, proposal: proposal) : !gone.contains($0.offset) } }
    private var hidden: Int { steps.count - shown.count }
    private var back: some View {
        Button { store.restoreSteps(id) } label: { Text(store.L("Bring back removed (\(hidden))", "Vrati uklonjeno (\(hidden))")).font(F.text(14)).foregroundStyle(C.mist) }.buttonStyle(Bare())
            .help(store.L("Shows the steps again that you removed from this task", "Ponovo prikazuje korake koje si uklonio sa ovog zadatka"))
    }

    /// The whole closed layer is the button. The next step stands on it, so nothing important is hidden.
    private func button(_ open: Bool) -> some View {
        let all = shown, done = all.filter { ticked($0.offset, $0.element) }.map(\.offset), next = all.map(\.offset).first { !done.contains($0) }
        let count = store.L("\(done.count) of \(all.count)", "\(done.count) od \(all.count)")
        return Button { withAnimation(.morph) { store.openSteps = open ? nil : id } } label: {
            Hover { over in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(name).font(F.head(18, .semibold)).foregroundStyle(C.ink)
                        Text(count).font(F.text(14)).foregroundStyle(C.mist).monospacedDigit()
                        Spacer(minLength: 12)
                        Text(open ? store.L("Hide", "Sakrij") : store.L("Show", "Prikaži")).font(F.head(15, .semibold)).foregroundStyle(over ? .white : C.link)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(over ? .white : C.link).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    if !open { Text(next.map { store.L("Next: ", "Sledeće: ") + steps[$0].text } ?? (all.isEmpty ? store.L("You removed all the steps.", "Svi koraci su uklonjeni.") : store.L("All steps are done.", "Svi koraci su završeni."))).font(F.text(16)).foregroundStyle(C.mist).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(20).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(C.line.opacity(over && !open ? 0.05 : 0))).contentShape(Rectangle())
            }
        }
        .buttonStyle(Bare()).padding(-20) // the click works up to the edge of the layer
        .accessibilityElement(children: .ignore).accessibilityLabel(name + ", " + count).accessibilityValue(open ? store.L("open", "otvoreno") : store.L("closed", "zatvoreno")).accessibilityAddTraits(.isButton)
        .accessibilityAction { withAnimation(.morph) { store.openSteps = open ? nil : id } }
    }

    private func ticked(_ i: Int, _ s: Step) -> Bool { past.map { i < $0.count && $0[i] } ?? store.stepDone(id, i, s, proposal: proposal) }

    private func row(_ i: Int, _ s: Step) -> some View {
        let on = ticked(i, s), open = store.opens(s)
        return VStack(alignment: .leading, spacing: 0) {
                // The dot stands next to the first line, also when the text has more lines or a link under it.
                HStack(alignment: .top, spacing: 14) {
                    StepDot(n: i + 1, text: s.text, on: on) { store.toggleStep(id, i, s, proposal: proposal) }.disabled(past != nil).frame(width: 24, height: Self.row)
                    // A link on its own line stands where the next line of the text would be, so every step keeps the same rhythm.
                    Trail(drop: -4) {
                        Text(on ? AttributedString(s.text) : Rich.links(s.text)).font(F.text(16)).foregroundStyle(on ? C.mist : C.ink).padding(.vertical, 4)
                        if s.draft != nil, past == nil { Button { withAnimation(.morph) { draft = draft == i ? nil : i } } label: { HStack(spacing: 6) { Text(draft == i ? store.L("Hide the message", "Sakrij poruku") : store.L("See the message", "Vidi poruku")); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(draft == i ? 180 : 0)) }.frame(minHeight: 28) }.buttonStyle(.link2) }
                        else if let u = s.url { OpenLink(label: on ? store.L(Rich.label(u, s.tool), Rich.label(u, s.tool).replacingOccurrences(of: "Prototype", with: "Prototip")) : open, url: u).opacity(on ? 0.75 : 1) }
                    }
                    .padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                    // Its place is always kept, so the text does not move when the pointer comes.
                    if past == nil {
                        Button { store.removeStep(id, i, proposal: proposal) } label: { Hover { x in Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(x ? C.ink : C.mist).frame(width: 28, height: Self.row).contentShape(Rectangle()) } }
                            .buttonStyle(Bare()).padding(.trailing, -9).opacity(at == i ? 1 : 0).help(store.L("Remove this step", "Ukloni ovaj korak")).accessibilityLabel(store.L("Remove the step: ", "Ukloni korak: ") + s.text)
                    }
                }
                .contentShape(Rectangle()).onHover { if $0 { at = i } else if at == i { at = nil } }.animation(.smooth(duration: 0.14), value: at)
                // A text on two lines keeps its whole height. Without this the row shrinks to its minimum and lies over the one above.
                .frame(minHeight: Self.row).fixedSize(horizontal: false, vertical: true)
                if draft == i, let d = s.draft {
                    let o = store.outgoing(id + "|\(i)", to: store.person(at: s.url) ?? "", url: s.url, text: d)
                    Layer { DraftView(o: o, main: false) }.onAppear { o.done = { if !store.stepDone(id, i, s, proposal: proposal) { store.toggleStep(id, i, s, proposal: proposal) } } }
                    .padding(.leading, 38).padding(.top, 2).padding(.bottom, 14).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
    }
}

// MARK: what a link opens

extension Store {
    /// Whose Discord chat this is. The brief names it in its links, or in the step itself.
    func person(at url: String?) -> String? {
        guard let url, url.contains("discord.com/channels/@me/"), let b = en else { return nil }
        let cards = (b.top?.items ?? []) + (b.week?.items ?? []), notes = (b.decisions?.items ?? []) + (b.checks?.items ?? []) + (b.later?.items ?? [])
        let links = cards.flatMap { ($0.sources ?? []) + [$0.link].compactMap { $0 } } + notes.compactMap(\.link)
        if let m = links.filter({ $0.url == url }).compactMap({ $0.label.firstMatch(of: #/^Chat with (.+)$/#) }).first { return String(m.output.1) }
        let texts = cards.flatMap { c in c.list.filter { $0.url == url }.map { ($0.text, c.people ?? []) } }
        let known = Set(cards.flatMap { $0.people ?? [] })
        // The name that most steps with this address have in common.
        return known.map { n in (n, texts.filter { $0.0.contains(n) }.count) }.filter { $0.1 > 0 }.max { ($0.1, $1.0) < ($1.1, $0.0) }?.0
    }

    /// "Open the chat with Ana" says more than "Discord".
    func opens(_ s: Step) -> String {
        guard let u = s.url else { return "" }
        if let p = person(at: u) { return L("Open the chat with \(p)", "Otvori chat (\(p))") }
        if u.contains("discord.com") { return s.text.firstMatch(of: #/#[^\s.,]+/#).map { L("Open \($0.output)", "Otvori \($0.output)") } ?? L("Open the chat in Discord", "Otvori chat u Discordu") }
        return opens(Rich.label(u, s.tool))
    }
    func opens(_ name: String) -> String {
        switch name {
        case "Granola": L("Open the meeting notes", "Otvori beleške sa sastanka")
        case "PostHog": L("Open PostHog", "Otvori PostHog")
        case "Prototype": L("Open the prototype", "Otvori prototip")
        case "Confluence": L("Open the page", "Otvori stranicu")
        case "Figma": L("Open it in Figma", "Otvori u Figmi")
        case "Claude": L("Open it in Claude", "Otvori u Claude-u")
        case "Discord": L("Open the chat in Discord", "Otvori chat u Discordu")
        default: L("Open \(name)", "Otvori \(name)")
        }
    }
}
