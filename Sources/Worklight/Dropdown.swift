import SwiftUI

/// One choice from a short list. Every dropdown in the app is this one, so they all look and work the same.
struct Dropdown: View {
    /// A note stands quietly at the right end. An item with an icon leads to another place, so a thin line keeps it apart from the choices.
    struct Item: Identifiable, Equatable { var id: String, label: String, note: String? = nil, icon: String? = nil }
    /// A field at the end of the list for a value that is not in it. `read` turns the typed text into an id, or gives nothing when it makes no sense.
    /// For a list where more than one can be on. Each click turns one on or off and the list stays open. The first item means all of them, and closes the list.
    struct Several { var on: () -> Set<String>, flip: (String) -> Void }
    struct Own { var hint: String, wrong: String, read: (String) -> String? }

    var title: String, items: [Item], chosen: String
    /// What the button says when the chosen value is not in the list.
    var label: String? = nil
    var look = GlassButton.Look.glass, side: CGFloat = 20
    /// The title stands on the button too, before the value.
    var named = false
    /// A longer value is cut on the button. The list shows it whole.
    var most = 32
    var own: Own? = nil
    var several: Several? = nil
    var pick: (String) -> Void
    @Environment(Store.self) private var store
    @State private var place = CGRect.zero
    @State private var id = UUID()

    var body: some View {
        let open = store.drop?.id == id, text = items.first { $0.id == chosen }?.label ?? label ?? chosen
        Button {
            withAnimation(.smooth(duration: 0.14)) { store.drop = open ? nil : .init(id: id, place: place, title: title, items: items, chosen: chosen, own: own, several: several, pick: pick) }
        } label: {
            HStack(spacing: 10) { if named { Text(title).fontWeight(.medium).foregroundStyle(C.lilac) }; Text(text.count > most ? text.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…" : text).monospacedDigit(); Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(C.mist).rotationEffect(.degrees(open ? 180 : 0)) }
        }
        .buttonStyle(GlassButton(look: look, side: side)).fixedSize()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
        .onDisappear { if store.drop?.id == id { store.drop = nil } }
        .accessibilityLabel(title).accessibilityValue(text).accessibilityHint(store.L("Opens a list", "Otvara listu"))
    }
}

/// The open list. It lies over the whole page, so nothing cuts it off, and a click outside closes it.
struct DropList: View {
    struct Open { var id: UUID, place: CGRect, title: String, items: [Dropdown.Item], chosen: String, own: Dropdown.Own?, several: Dropdown.Several? = nil, pick: (String) -> Void }
    var open: Open, room: CGSize
    @Environment(Store.self) private var store
    @State private var at: Int?
    /// Only the arrow keys scroll the list, never the pointer.
    @State private var keyed = 0
    @State private var typed = ""
    @State private var wrong = false
    @FocusState private var focus: Part?
    private enum Part { case list, own }

    static let row: CGFloat = 44, pad: CGFloat = 8, gap: CGFloat = 8
    /// The whole list when it fits under or over the button. Otherwise it is shorter and scrolls, so the button stays visible.
    /// Half a row at the end shows that there is more.
    static func size(_ o: Open, _ room: CGSize) -> CGSize {
        let foot = 2 * pad + (o.own == nil ? 0 : row + 2 * pad + 1), full = CGFloat(o.items.count) * row + foot
        let space = max(room.height - 16 - gap - o.place.maxY, o.place.minY - gap - 16)
        let rows = max(3.5, ((space - foot) / row - 0.5).rounded(.down) + 0.5)
        return CGSize(width: max(o.items.contains { $0.note != nil } ? o.items.contains { $0.label.count > 24 } ? 440 : 320 : 220, o.place.width), height: full <= space ? full : min(full, rows * row + foot))
    }
    /// Under the button and in line with its right edge, or with its left edge in the left half of the window. Above it when there is no room below, and always inside the window.
    static func spot(_ p: CGRect, _ s: CGSize, _ room: CGSize) -> CGPoint {
        let under = p.maxY + gap, over = p.minY - gap - s.height, y = under + s.height <= room.height - 16 ? under : over >= 16 ? over : room.height - 16 - s.height
        return CGPoint(x: min(max(16, p.midX < room.width / 2 ? p.minX : p.maxX - s.width), room.width - 16 - s.width), y: max(16, y))
    }

    var body: some View {
        let size = Self.size(open, room), spot = Self.spot(open.place, size, room)
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true)
            VStack(spacing: 0) {
                ScrollViewReader { r in
                    ScrollView { VStack(spacing: 0) { ForEach(Array(open.items.enumerated()), id: \.element.id) { i, item in line(i, item).id(i) } }.padding(Self.pad) }
                        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                        .onAppear { if let i = open.items.firstIndex(where: { $0.id == open.chosen }) { r.scrollTo(i, anchor: .center) } }
                        .onChange(of: keyed) { if let at { withAnimation(.smooth(duration: 0.14)) { r.scrollTo(at) } } }
                }
                if let own = open.own {
                    Rectangle().fill(C.line.opacity(0.14)).frame(height: 1)
                    field(own).padding(Self.pad)
                }
            }
            .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).glass(24, .float).shadow(color: .black.opacity(0.35), radius: 24, y: 12)
            .focusable().focusEffectDisabled().focused($focus, equals: .list)
            .onKeyPress(.downArrow) { move(1) }.onKeyPress(.upArrow) { move(-1) }
            .onKeyPress(keys: [.return, .space]) { _ in guard focus == .list, let at else { return .ignored }; choose(open.items[at].id); return .handled }
            .accessibilityElement(children: .contain).accessibilityLabel(open.title).accessibilityAddTraits(.isModal)
            .offset(x: spot.x, y: spot.y)
            Button("", action: close).keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { at = open.items.firstIndex { $0.id == open.chosen }; focus = .list }
        .onChange(of: room) { store.drop = nil }
    }

    private func line(_ i: Int, _ item: Dropdown.Item) -> some View {
        let many = open.several?.on(), box = many != nil && i > 0 && item.icon == nil, on = many.map { i == 0 ? $0.isEmpty : $0.contains(item.id) } ?? (item.id == open.chosen)
        return Button { choose(item.id) } label: {
            HStack(spacing: 12) {
                if box {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? C.lilac : .clear).strokeBorder(C.line.opacity(on ? 0 : 0.45), lineWidth: 1.5).frame(width: 20, height: 20)
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(C.dark) } }.accessibilityHidden(true)
                }
                if let i = item.icon { Image(systemName: i).font(.system(size: 14, weight: .medium)).foregroundStyle(C.mist).accessibilityHidden(true) }
                Text(item.label).font(F.head(16, on ? .semibold : .medium)).monospacedDigit().foregroundStyle(on || at == i ? C.ink : C.soft).lineLimit(1)
                Spacer(minLength: 12)
                if let n = item.note { Text(n).font(F.text(13)).monospacedDigit().foregroundStyle(C.mist).fixedSize() }
                if on, !box { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(C.mint) }
            }
            .padding(.horizontal, 14).frame(height: Self.row).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(C.line.opacity(at == i ? 0.13 : 0))).contentShape(Rectangle())
                .overlay(alignment: .top) { if item.icon != nil { Rectangle().fill(C.line.opacity(0.14)).frame(height: 1).padding(.horizontal, 14) } }
        }
        .buttonStyle(Bare()).onHover { if $0 { at = i } }.accessibilityAddTraits(on ? .isSelected : [])
    }

    private func field(_ own: Dropdown.Own) -> some View {
        HStack(spacing: 8) {
            TextField("", text: $typed).textFieldStyle(.plain).font(F.text(15)).monospacedDigit().focused($focus, equals: .own).onSubmit(send).onChange(of: typed) { wrong = false }
                .background(alignment: .leading) { if typed.isEmpty { Text(own.hint).font(F.text(15)).foregroundStyle(C.mist).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) } }
                .accessibilityLabel(own.hint).accessibilityHint(wrong ? own.wrong : "")
            if !typed.isEmpty { Button(action: send) { Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(C.dark).frame(width: 28, height: 28).background(Circle().fill(C.ice)) }.buttonStyle(Bare()).accessibilityLabel(store.L("Use this", "Koristi ovo")) }
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: Self.row)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(C.line.opacity(focus == .own ? 0.1 : 0))).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(C.coral.opacity(wrong ? 0.8 : 0))).help(wrong ? own.wrong : "")
        .onHover { if $0 { at = nil } }
    }

    private func move(_ d: Int) -> KeyPress.Result {
        guard !open.items.isEmpty else { return .ignored }
        focus = .list; at = at.map { ($0 + d + open.items.count) % open.items.count } ?? (d > 0 ? 0 : open.items.count - 1); keyed += 1; return .handled
    }
    private func send() { guard let v = open.own?.read(typed) else { wrong = !typed.isEmpty; return }; choose(v) }
    private func choose(_ v: String) {
        if let s = open.several, v != open.items.first?.id, open.items.first(where: { $0.id == v })?.icon == nil { return s.flip(v) }
        close(); open.pick(v)
    }
    private func close() { withAnimation(.smooth(duration: 0.119)) { store.drop = nil } }
}

/// A time of the day as minutes since midnight.
enum DayTime {
    static let morning = Array(stride(from: 7 * 60, through: 11 * 60, by: 30))
    static func text(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
    /// "8", "8:15", "8.15", "815" and "0815" are all times that somebody types.
    static func read(_ t: String) -> Int? {
        let p = t.trimmingCharacters(in: .whitespaces).split(whereSeparator: { ":.,h ".contains($0) }).map(String.init)
        guard (1...2).contains(p.count), p.allSatisfy({ !$0.isEmpty && $0.count <= 4 && $0.allSatisfy { $0.isASCII && $0.isNumber } }), var h = Int(p[0]) else { return nil }
        var m = 0
        if p.count == 2 { guard p[0].count <= 2, p[1].count == 2, let n = Int(p[1]) else { return nil }; m = n } else if p[0].count > 2 { m = h % 100; h /= 100 }
        return h < 24 && m < 60 ? h * 60 + m : nil
    }
}

/// The time of the morning brief: ready suggestions, and a field for any other time.
struct TimeDropdown: View {
    var title: String
    @Binding var minutes: Int
    @Environment(Store.self) private var store
    var body: some View {
        let all = Array(Set(DayTime.morning + [minutes])).sorted()
        Dropdown(title: title, items: all.map { .init(id: "\($0)", label: DayTime.text($0)) }, chosen: "\(minutes)",
                 own: .init(hint: store.L("Other time, like 8:15", "Drugo vreme, npr. 8:15"), wrong: store.L("Write a time like 8:15", "Napiši vreme, npr. 8:15"), read: { DayTime.read($0).map(String.init) })) { if let m = Int($0) { minutes = m } }
    }
}
