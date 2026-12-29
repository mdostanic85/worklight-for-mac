import SwiftUI

extension Color {
    init(_ hex: UInt32, _ alpha: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: alpha)
    }
}

/// The glass palette. Colour comes from the logo, and means something: lilac is the main task, sky is Claude at work.
enum C {
    static let night = Color(0x030406), graphite = Color(0x090B11), ice = Color(0xE9F0FF), dark = Color(0x0A0D13)
    static let ink = Color(0xF5F7FB), mist = Color(0xC6CEDC), soft = Color(0xDFE5F0)
    static let lilac = Color(0xC0B6FF), sky = Color(0x6CCBFF), mint = Color(0x86E3C0), amber = Color(0xFFD27A), coral = Color(0xFF9E97)
    /// 20% darker than `mist`: what stands under the title of a small tile.
    static let dim = Color(0x9EA5B0)
    static let line = Color(0xD6E2F8), link = Color(0xAFC6FF)
    static let logo = LinearGradient(stops: [.init(color: Color(0xC26BFF), location: 0), .init(color: Color(0x7C73FF), location: 0.38), .init(color: Color(0x42B4FF), location: 0.72), .init(color: Color(0x67F0FF), location: 1)], startPoint: .leading, endPoint: .trailing)

    static func logoAt(_ k: Double) -> Color {
        let s: [(Double, (Double, Double, Double))] = [(0, (194, 107, 255)), (0.38, (124, 115, 255)), (0.72, (66, 180, 255)), (1, (103, 240, 255))]
        let i = max(0, min(s.count - 2, s.lastIndex { $0.0 <= k } ?? 0)), t = (k - s[i].0) / (s[i + 1].0 - s[i].0), a = s[i].1, b = s[i + 1].1
        return Color(.sRGB, red: (a.0 + (b.0 - a.0) * t) / 255, green: (a.1 + (b.1 - a.1) * t) / 255, blue: (a.2 + (b.2 - a.2) * t) / 255)
    }

    /// One fixed colour per person, as on the web page.
    static func person(_ name: String) -> Color {
        let known: [String: UInt32] = ["You": 0xE9F0FF, "Ti": 0xE9F0FF]
        if let h = known[String(name.split(separator: " ").first ?? "")] { return Color(h) }
        let spare: [UInt32] = [0xC9D48A, 0xA6C8FF, 0xE3B7F2, 0xF0C79A, 0x9ADFCB]
        return Color(spare[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % spare.count])
    }
}

/// A font that knows its size, so every text gets the same line height: 150% of the size of its letters.
struct Face {
    static let line: CGFloat = 1.5
    var font: Font, size: CGFloat, own: CGFloat
    /// The air between two lines. A text on one line keeps its height, so it stays in the middle of a button.
    var gap: CGFloat { max(0, size * Self.line - own) }
}
extension View { func font(_ f: Face) -> some View { font(f.font).lineSpacing(f.gap) } }

/// Urbanist for titles, names and buttons. Inter for text. Both come with the app, so nothing has to be installed.
enum F {
    private static var made: [String: Face] = [:]
    private static func load(_ file: String) -> [CTFontDescriptor] { (CTFontManagerCreateFontDescriptorsFromURL(Config.resources.appendingPathComponent("fonts/" + file) as CFURL) as? [CTFontDescriptor]) ?? [] }
    private static let latin = load("urbanist-latin.woff2"), more = load("urbanist-latin-ext.woff2")
    private static let inter = ["Regular", "Medium", "SemiBold"].reduce(into: [String: CTFontDescriptor]()) { $0[$1] = load("Inter_18pt-\($1).ttf").first }

    private static func name(_ w: Font.Weight) -> String { switch w { case .regular: "Regular"; case .medium: "Medium"; case .bold: "Bold"; default: "SemiBold" } }
    private static func pick(_ list: [CTFontDescriptor], _ weight: String) -> CTFontDescriptor? { list.first { (CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String)?.hasSuffix("-" + weight) == true } }
    private static func font(_ key: String, _ size: CGFloat, _ chain: [CTFontDescriptor?], _ spare: Font) -> Face {
        if let f = made[key] { return f }
        let list = chain.compactMap { $0 }
        guard let first = list.first else { return Face(font: spare, size: size, own: size * 1.2) }
        let d = CTFontDescriptorCreateCopyWithAttributes(first, [kCTFontCascadeListAttribute: Array(list.dropFirst())] as CFDictionary)
        let c = CTFontCreateWithFontDescriptor(d, size, nil), f = Face(font: Font(c), size: size, own: CTFontGetAscent(c).rounded() + CTFontGetDescent(c).rounded() + CTFontGetLeading(c)); made[key] = f; return f
    }

    /// Urbanist for Core Text, where a layer draws the words itself.
    static func core(_ size: CGFloat, _ weight: String = "Medium") -> CTFont {
        guard let first = pick(latin, weight) else { return CTFontCreateWithName("Helvetica" as CFString, size, nil) }
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(first, [kCTFontCascadeListAttribute: [pick(more, weight), inter[weight]].compactMap { $0 }] as CFDictionary), size, nil)
    }

    static func head(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Face {
        let n = name(weight)
        return font("h\(size)\(n)", size, [pick(latin, n), pick(more, n), inter[n] ?? inter["SemiBold"]], .system(size: size, weight: weight))
    }
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Face { let n = name(weight); return font("t\(size)\(n)", size, [inter[n] ?? inter["SemiBold"]], .system(size: size, weight: weight)) }
}

extension Animation {
    static let grow = Animation.spring(response: 0.336, dampingFraction: 0.76)
    static let morph = Animation.spring(response: 0.259, dampingFraction: 0.84)
    static let pop = Animation.spring(response: 0.217, dampingFraction: 0.64)
}

// MARK: glass

/// A panel lies on the light, a well and a control lie on a panel. A float lies over other cards, so it blurs them.
/// A soft one is a quiet tile: its edge shows only while the pointer is over it.
/// Only an outer frame is glass. Everything inside a frame, a control or a well, is flat: one even fill, no edge and no light.
enum GlassLevel { case panel, well, control, float, soft }

/// Where the pointer is over one piece of glass. Only the light reads it, so the card itself is not drawn again.
@Observable final class Pointer { var at = CGPoint.zero; var over = false }

struct Glass: ViewModifier {
    var radius: CGFloat, level: GlassLevel, bright = false, dark = false
    @State private var pointer = Pointer()

    func body(content: Content) -> some View {
        content.background { GlassFace(radius: radius, level: level, bright: bright, dark: dark, pointer: pointer) }
            .onContinuousHover { if case .active(let p) = $0 { pointer.at = p; if !pointer.over { pointer.over = true } } else { pointer.over = false } }
    }
}

/// The glass itself, without anything on it. A tile moves it from one place to another.
struct GlassFace: View {
    var radius: CGFloat, level: GlassLevel, bright = false, dark = false, pointer: Pointer
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous), big = level == .panel || level == .float, soft = level == .soft, flat = level == .control || level == .well
            ZStack {
                if big {
                    if solid { shape.fill(C.graphite) } else if level == .float { shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark); shape.fill(Color(0x080A11, 0.72)) } else { shape.fill(Color(0x070910, 0.2)) }
                    if dark { shape.fill(.black.opacity(0.3)).transition(.opacity) } // the open card
                    shape.fill(LinearGradient(stops: [.init(color: Color(0xC8D7FF, 0.03), location: 0), .init(color: Color(0xC8D7FF, 0.006), location: 0.38), .init(color: Color(0xC8D7FF, 0.02), location: 1)], startPoint: .top, endPoint: .bottom))
                    Color.clear.overlay(alignment: .topLeading) { shine(920, 250, 0.075).offset(x: -300, y: -155) }.clipShape(shape)
                } else if soft {
                    shape.fill(Color(0xC8D7FF, pointer.over ? 0.075 : 0.045)).animation(.easeOut(duration: 0.21), value: pointer.over)
                } else if flat {
                    shape.fill(Color(0xC8D7FF, level == .well ? 0.06 : bright ? 0.16 : 0.09))
                }
                if !flat {
                    shape.strokeBorder(LinearGradient(stops: [.init(color: Color(0xE1EBFF, 0.5), location: 0), .init(color: Color(0xE1EBFF, 0.13), location: 0.3), .init(color: Color(0xE1EBFF, 0.08), location: 0.62), .init(color: Color(0xE1EBFF, 0.28), location: 1)], startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1)), lineWidth: 1).opacity(!soft || pointer.over ? 1 : 0).animation(.easeOut(duration: 0.21), value: pointer.over)
                    Gloss(shape: shape, inside: big, pointer: pointer)
                }
            }
            .allowsHitTesting(false)
    }

    private func shine(_ w: CGFloat, _ h: CGFloat, _ alpha: Double) -> some View { EllipticalGradient(colors: [Color(0xDCE6FF, alpha), .clear], startRadiusFraction: 0, endRadiusFraction: 0.5).frame(width: w, height: h) }

    /// A light that follows the pointer along the edge.
    struct Gloss: View {
        var shape: RoundedRectangle, inside: Bool, pointer: Pointer
        var body: some View {
            GeometryReader { g in
                let at = UnitPoint(x: pointer.at.x / max(g.size.width, 1), y: pointer.at.y / max(g.size.height, 1))
                ZStack {
                    if inside { shape.fill(RadialGradient(colors: [Color(0x96A5FF, 0.06), .clear], center: at, startRadius: 0, endRadius: 400)) }
                    shape.strokeBorder(RadialGradient(stops: [.init(color: .white, location: 0), .init(color: Color(0xD6BEFF), location: 0.18), .init(color: Color(0x7C96FF, 0.9), location: 0.42), .init(color: Color(0x67F0FF, 0.4), location: 0.62), .init(color: .clear, location: 0.78)], center: at, startRadius: 0, endRadius: 250), lineWidth: 1.5)
                }
            }
            .opacity(pointer.over ? 1 : 0).animation(.easeOut(duration: 0.315), value: pointer.over)
        }
    }
}

extension View {
    func glass(_ radius: CGFloat, _ level: GlassLevel = .panel, bright: Bool = false, dark: Bool = false) -> some View { modifier(Glass(radius: radius, level: level, bright: bright, dark: dark)) }

    /// Scrolled cards fade out before they reach what stands above them.
    func fadeTop(_ height: CGFloat) -> some View {
        mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: height); Color.black }.padding(.top, -height).padding(.horizontal, -90).padding(.bottom, -90) }
    }
}

// MARK: transitions

/// The four entrances: glass grows, words rise, rows follow, buttons pop.
struct Appear: ViewModifier {
    enum Kind { case grow, word, row, pop }
    var kind: Kind, delay: Double, skip = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let from: (scale: CGFloat, y: CGFloat, anchor: UnitPoint, spring: Animation) = switch kind {
        case .grow: (0.74, 40, .center, .grow)
        case .word: (0.74, 18, .bottomLeading, .spring(response: 0.231, dampingFraction: 0.72))
        case .row: (1, 15, .center, .smooth(duration: 0.259))
        case .pop: (0.2, 0, .center, .pop)
        }
        let shown = shown || skip
        content
            .scaleEffect(shown || still ? 1 : from.scale, anchor: from.anchor)
            .offset(y: shown || still ? 0 : from.y)
            .opacity(shown ? 1 : 0)
            .onAppear { if skip { self.shown = true } else { withAnimation(still ? .linear(duration: 0.105) : from.spring.delay(delay * 0.47)) { self.shown = true } } }
    }
}

extension View {
    func appear(_ kind: Appear.Kind, _ delay: Double = 0, skip: Bool = false) -> some View { modifier(Appear(kind: kind, delay: delay, skip: skip)) }
}

/// Puts words on lines, so each word can move by itself and the title still wraps.
struct WordFlow: Layout {
    var space: CGFloat, leading: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, proposal.width ?? .infinity).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, b.width).points) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: v.sizeThatFits(.unspecified).width > b.width ? .init(width: b.width, height: nil) : .unspecified) }
    }
    private func place(_ s: Subviews, _ width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for v in s {
            var z = v.sizeThatFits(.unspecified)
            if z.width > width { z = v.sizeThatFits(.init(width: width, height: nil)) } // a very long word breaks
            if x > 0, x + z.width > width { x = 0; y += line + leading; line = 0 }
            points.append(CGPoint(x: x, y: y)); x += z.width; widest = max(widest, x); x += space; line = max(line, z.height)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}

struct Words: View {
    var text: String, size: CGFloat, delay = 0.1, step = 0.05
    /// A long title gets smaller letters, so it is always shown whole.
    static func fit(_ t: String) -> CGFloat { t.count > 100 ? 24 : t.count > 60 ? 27 : 30 }
    var body: some View {
        WordFlow(space: size * 0.26, leading: F.head(size).gap) {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { i, w in Text(String(w)).font(F.head(size)).kerning(-size * 0.012).fixedSize(horizontal: false, vertical: true).appear(.word, delay + Double(i) * step) }
        }
        .id(text)
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
    }
}

// MARK: controls

struct GlassButton: ButtonStyle {
    /// Framed is flat with a thin line around it. It stays apart from the tabs, which are filled.
    /// Danger is for what takes something away: red, and never beside the main button. `dangerOn` is the last click before it happens.
    enum Look { case ice, glass, quiet, framed, framedOn, danger, dangerOn }
    var look: Look = .glass, height: CGFloat = 44, side: CGFloat = 20
    @Environment(\.isEnabled) private var on

    func makeBody(configuration: Configuration) -> some View { Face(c: configuration, look: look, height: height, side: side, on: on) }

    private struct Face: View {
        let c: ButtonStyleConfiguration, look: Look, height: CGFloat, side: CGFloat, on: Bool
        @State private var over = false
        var body: some View {
            c.label.font(F.head(15, .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(look == .ice || look == .dangerOn ? C.dark : look == .danger ? C.coral : look == .quiet && !over ? C.mist : C.ink)
                .padding(.horizontal, side).frame(height: height)
                .background { if look == .ice { Capsule().fill(over ? Color.white : C.ice) } else if look == .dangerOn { Capsule().fill(C.coral.opacity(over ? 1 : 0.9)) } else if look == .danger { Capsule().fill(C.coral.opacity(over ? 0.14 : 0)) } else if look == .quiet { Capsule().fill(.white.opacity(over ? 0.07 : 0)) } else if look != .glass { Capsule().fill(.white.opacity(over ? 0.08 : 0)).overlay { Capsule().strokeBorder(look == .framedOn ? C.lilac : C.line.opacity(0.36)) } } }
                .modifier(OptionalGlass(on: look == .glass, radius: height / 2, bright: over))
                .contentShape(Capsule())
                .opacity(on ? 1 : 0.45).scaleEffect(c.isPressed ? 0.95 : 1)
                .animation(.spring(response: 0.21, dampingFraction: 0.6), value: c.isPressed).animation(.smooth(duration: 0.14), value: over)
                .onHover { over = $0 && on }
        }
    }
    struct OptionalGlass: ViewModifier { var on: Bool, radius: CGFloat, bright: Bool; func body(content: Content) -> some View { if on { content.glass(radius, .control, bright: bright) } else { content } } }
}

extension ButtonStyle where Self == GlassButton {
    static var ice: GlassButton { .init(look: .ice) }
    static var frost: GlassButton { .init(look: .glass) }
    static var quiet: GlassButton { .init(look: .quiet, side: 13) }
    static var danger: GlassButton { .init(look: .danger, side: 13) }
}

/// A plain area that can be clicked, with no look of its own.
struct Bare: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.7 : 1) } }

struct Segments<T: Hashable>: View {
    var items: [(T, String, String?)], selection: Binding<T>
    var icon: ((T) -> String)? = nil
    @Namespace private var pill
    var body: some View {
        HStack(spacing: 3) {
            ForEach(items, id: \.0) { value, title, extra in
                let on = selection.wrappedValue == value
                Button { withAnimation(.spring(response: 0.196, dampingFraction: 0.78)) { selection.wrappedValue = value } } label: {
                    HStack(spacing: 7) { if let icon { Image(systemName: icon(value)).font(.system(size: 14, weight: .medium)).frame(width: 18).accessibilityHidden(true) }; Text(title).font(F.head(15, .semibold)); if let extra { Text(extra).font(F.head(14)).foregroundStyle(C.mist).contentTransition(.numericText()) } }
                        .foregroundStyle(on ? C.ink : C.mist).fixedSize().padding(.horizontal, 18).frame(height: 44)
                        .background { if on { Color.clear.glass(22, .control, bright: true).matchedGeometryEffect(id: "pill", in: pill) } }
                }
                .buttonStyle(Bare()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct Tag: View {
    var text: String, fill: Color? = nil
    var body: some View {
        let t = Text(text).font(F.head(14, fill == nil ? .medium : .semibold)).foregroundStyle(fill == nil ? C.ink : C.dark).padding(.horizontal, 13).frame(height: 28).fixedSize()
        if let fill { t.background(Capsule().fill(fill)) } else { t.glass(14, .control) }
    }
}

struct Person: View {
    var name: String
    var body: some View { HStack(spacing: 7) { Circle().fill(C.person(name)).frame(width: 11, height: 11); Text(name).font(F.text(14)).foregroundStyle(C.soft) }.fixedSize() }
}

struct Tick: View {
    var on: Bool, size: CGFloat = 28
    var body: some View {
        let s = RoundedRectangle(cornerRadius: size * 0.36, style: .continuous)
        ZStack {
            s.fill(on ? C.mint : Color(0x050608, 0.35)); s.strokeBorder(on ? C.mint : C.line.opacity(0.55), lineWidth: 1.5)
            Image(systemName: "checkmark").font(.system(size: size * 0.46, weight: .heavy)).foregroundStyle(C.dark).scaleEffect(on ? 1 : 0.1).opacity(on ? 1 : 0)
        }
        .frame(width: size, height: size).animation(.pop, value: on)
    }
}

struct Spinner: View {
    var size: CGFloat = 20
    @State private var turn = false
    var body: some View {
        Circle().stroke(C.line.opacity(0.28), lineWidth: 2).overlay(Circle().trim(from: 0, to: 0.28).stroke(C.sky, style: .init(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(turn ? 360 : 0)))
            .frame(width: size, height: size).onAppear { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { turn = true } }
    }
}

struct Mark: View {
    var mark: Job.Mark, size: CGFloat = 20
    var body: some View {
        switch mark {
        case .reading: Spinner(size: size)
        case .done: Circle().fill(C.mint).overlay(Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(C.dark)).frame(width: size, height: size).transition(.scale.combined(with: .opacity))
        case .failed: Image(systemName: "exclamationmark.triangle").foregroundStyle(C.coral).frame(width: size, height: size)
        case .waiting: Circle().strokeBorder(C.line.opacity(0.35), lineWidth: 2).frame(width: size, height: size)
        }
    }
}

/// The bar is lit by the logo's own gradient, and only while Claude works.
struct WorkBar: View {
    var value: Double, height: CGFloat = 9
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.1)).overlay(alignment: .leading) { C.logo.frame(width: g.size.width).mask(alignment: .leading) { Capsule().frame(width: max(height, g.size.width * value)) } }
        }
        .frame(height: height).animation(.smooth(duration: 0.63), value: value)
        .accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(value * 100)) %")
    }
}
