import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// The intro at the start of the app. The sources become one light in the exact middle of the window, the light opens the logo to both sides,
/// and then the line under it is typed. After that the logo flies to its place in the top bar and the page comes in.
/// It plays once for each start. A window that is closed and opened again does not play it.
@MainActor @Observable final class Intro {
    static let shared = Intro()
    enum Stage: Int { case playing, open, landed, over }
    private(set) var stage: Stage
    /// The page is there: before that it is not built, so its own entrance starts together with it.
    var open: Bool { stage.rawValue >= Stage.open.rawValue }
    /// The logo is in the top bar. Until then the flying one is the only one.
    var landed: Bool { stage.rawValue >= Stage.landed.rawValue }
    var over: Bool { stage == .over }

    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var keys: Any?
    /// Debug builds: "WORKLIGHT_INTRO=2.8" stops the picture at that second, so a test can look at it.
    static let frozen: Double? = {
        #if DEBUG
        Config.env["WORKLIGHT_INTRO"].flatMap(Double.init)
        #else
        nil
        #endif
    }()

    private init() {
        var skip = false
        #if DEBUG
        skip = Config.env["WORKLIGHT_TEST"] == "1" && Config.env["WORKLIGHT_INTRO"] == nil // the tests want the page at once
        #endif
        stage = skip ? .over : .playing
    }

    /// Called when the picture starts to move.
    func start(still: Bool) {
        guard run == nil, stage == .playing, Self.frozen == nil else { return }
        // Any key goes on to the app. A shortcut also does what it always does.
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated { Intro.shared.skip() }
            return e.modifierFlags.contains(.command) ? e : nil
        }
        let times = still ? IntroTimes.still : IntroTimes.full
        run = Task { [weak self] in
            for (at, next) in times { try? await Task.sleep(until: at, clock: .continuous); if Task.isCancelled { return }; self?.go(next) }
        }
    }

    func skip() {
        guard stage != .over else { return }
        run?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { go(.over) }
    }

    private func go(_ s: Stage) {
        stage = s
        if s == .over, let k = keys { NSEvent.removeMonitor(k); keys = nil }
    }
}

enum IntroTimes {
    static let end = 5.7, stillEnd = 1.6
    static var full: [(ContinuousClock.Instant, Intro.Stage)] { let n = ContinuousClock.now; return [(n + .seconds(4.72), .open), (n + .seconds(5.45), .landed), (n + .seconds(end), .over)] }
    static var still: [(ContinuousClock.Instant, Intro.Stage)] { let n = ContinuousClock.now; return [(n + .seconds(1.2), .open), (n + .seconds(1.3), .landed), (n + .seconds(stillEnd), .over)] }
}

struct IntroView: NSViewRepresentable {
    /// Without a page to fly to (the first setup), the logo fades out in its place.
    var line: String, toBar: Bool, still: Bool
    func makeNSView(context: Context) -> IntroStage { IntroStage(line: line, toBar: toBar, still: still) }
    func updateNSView(_ v: IntroStage, context: Context) {}
}

/// Everything is drawn once, and then Core Animation moves it. So it stays smooth also while the page behind it is being built.
/// The measures are those of the design: a frame of 1750 by 1000, which grows and shrinks with the window around its middle.
final class IntroStage: NSView {
    private static let middle = CGPoint(x: 875, y: 500)
    /// The place and size that the person set on the canvas (28 Dec). They are optical, so they are not in the exact middle.
    private static let logo = CGRect(x: 535, y: 356, width: 720, height: 720 * 41.2602 / 117.519), textTop = 631.0, textLine = 74.0, textSize = 36.0, textAir = 4.0
    private static let unit = 720 / 117.519, dot = CGRect(x: 73.85, y: 7.5, width: 3.9, height: 4.95)

    private let line: String, toBar: Bool, still: Bool
    private let stage = CALayer(), cover = CALayer(), frameLayer = CALayer(), ribbons = CALayer(), wave = IntroStage.glow([(0, 0xA99BFF, 0.5), (0.45, 0x5D7BFF, 0.2), (1, 0x42B4FF, 0)])
    private let logoLayer = CALayer(), letters = CALayer(), dotLayer = CALayer(), opening = CAGradientLayer()
    private let left = IntroStage.light(), right = IntroStage.light(), point = IntroStage.light()
    private let text = CALayer(), typed = CALayer(), caret = CALayer()
    private var icons: [CALayer] = [], stops: [Double] = [0], keyTimes: [Double] = [], textStart = 0.0, base = 0.0
    private var started = false

    init(line: String, toBar: Bool, still: Bool) {
        self.line = line; self.toBar = toBar; self.still = still
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        stage.isGeometryFlipped = true; stage.fillMode = .both
        layer?.addSublayer(stage)
        draw()
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Worklight. " + line)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { Intro.shared.skip() }

    override func layout() {
        super.layout()
        guard window != nil, bounds.width > 100 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        place()
        if !started {
            started = true
            if let t = Intro.frozen { stage.speed = 0; stage.timeOffset = t } else { stage.beginTime = CACurrentMediaTime() }
            Intro.shared.start(still: still)
        }
        CATransaction.commit()
    }

    // MARK: the parts

    private static func color(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
    private static func glow(_ s: [(Double, UInt32, Double)]) -> CAGradientLayer {
        let g = CAGradientLayer(); g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
        g.locations = s.map { NSNumber(value: $0.0) }; g.colors = s.map { color($0.1, $0.2) }; return g
    }
    private static func light() -> CAGradientLayer { glow([(0, 0xFFFFFF, 1), (0.14, 0xE4DCFF, 0.95), (0.4, 0x8E7BFF, 0.35), (1, 0x7C73FF, 0)]) }

    private static func bitmap(_ w: Double, _ h: Double, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        paint(c)
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }

    private func draw() {
        // The dark ground with the two ribbons, 35% quieter than in the first design.
        cover.backgroundColor = Self.color(0x030406)
        ribbons.contents = Self.ribbonImage(); ribbons.contentsGravity = .resize
        cover.addSublayer(ribbons); cover.addSublayer(wave)
        stage.addSublayer(cover); stage.addSublayer(frameLayer)
        frameLayer.bounds = CGRect(x: 0, y: 0, width: 1750, height: 1000)

        for name in ["jira", "confluence", "discord", "figma", "googlecalendar", "posthog"] {
            let l = CALayer(), mark = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: 88, height: 88); l.cornerRadius = 44; l.backgroundColor = Self.color(0x141826); l.borderWidth = 1.8; l.borderColor = Self.color(0x39415C)
            mark.frame = CGRect(x: 23.5, y: 23.5, width: 41, height: 41); mark.minificationFilter = .trilinear
            if let i = NSImage(contentsOf: Config.resources.appendingPathComponent("icons/\(name).svg")) {
                mark.contents = Self.bitmap(164, 164) { c in let r = CGRect(x: 0, y: 0, width: 164, height: 164); i.draw(in: r); c.setBlendMode(.sourceIn); c.setFillColor(Self.color(0xE9F0FF)); c.fill(r) }
            }
            l.addSublayer(mark); frameLayer.addSublayer(l); icons.append(l)
        }

        // The logo, with the dot of the "i" as its own part.
        let r = Self.logo, big = 3.0, u = Self.unit, d = Self.dot
        logoLayer.anchorPoint = .zero; logoLayer.bounds = CGRect(origin: .zero, size: r.size)
        letters.frame = logoLayer.bounds; dotLayer.frame = CGRect(x: d.minX * u, y: d.minY * u, width: d.width * u, height: d.height * u)
        if let i = Logo.image {
            let w = r.width * big, h = r.height * big, cut = CGRect(x: d.minX * u * big, y: h - d.maxY * u * big, width: d.width * u * big, height: d.height * u * big)
            letters.contents = Self.bitmap(w, h) { c in i.draw(in: CGRect(x: 0, y: 0, width: w, height: h)); c.clear(cut) }
            dotLayer.contents = Self.bitmap(cut.width, cut.height) { _ in i.draw(in: CGRect(x: -cut.minX, y: -cut.minY, width: w, height: h)) }
        }
        for l in [letters, dotLayer] { l.contentsGravity = .resize; l.minificationFilter = .trilinear; logoLayer.addSublayer(l) }
        opening.startPoint = CGPoint(x: 0, y: 0.5); opening.endPoint = CGPoint(x: 1, y: 0.5)
        opening.colors = [Self.color(0xFFFFFF, 0), Self.color(0xFFFFFF), Self.color(0xFFFFFF), Self.color(0xFFFFFF, 0)]
        opening.locations = [0, 0.05, 0.95, 1] // without a start value the movement is ignored
        opening.frame = CGRect(x: -20 * u, y: 0, width: 160 * u, height: r.height)
        letters.mask = opening
        frameLayer.addSublayer(logoLayer)

        // The line. Its mask grows letter by letter, so the letters stand where they stand in the full text.
        let font = F.core(Self.textSize), words = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): Self.textAir, .init(kCTForegroundColorAttributeName as String): Self.color(0xF5F7FB)]))
        let width = CTLineGetTypographicBounds(words, nil, nil, nil), up = CTFontGetAscent(font), down = CTFontGetDescent(font), count = (line as NSString).length
        textStart = Self.middle.x - width / 2; base = Self.textTop + (Self.textLine - up - down) / 2 + up
        stops = (0...count).map { CTLineGetOffsetForStringIndex(words, $0, nil) }
        text.frame = CGRect(x: textStart - 8, y: base - 40, width: width + 16, height: 56)
        text.contents = Self.bitmap((width + 16) * big, 56 * big) { c in c.scaleBy(x: big, y: big); c.textPosition = CGPoint(x: 8, y: 16); CTLineDraw(words, c) }
        text.contentsGravity = .resize; text.minificationFilter = .trilinear
        typed.backgroundColor = .white; typed.anchorPoint = .zero; typed.position = .zero; typed.bounds = CGRect(x: 0, y: 0, width: 0, height: 56)
        text.mask = typed
        caret.bounds = CGRect(x: 0, y: 0, width: 3, height: 36); caret.cornerRadius = 1.5; caret.backgroundColor = Self.color(0x8FD8FF)
        frameLayer.addSublayer(text); frameLayer.addSublayer(caret)
        for l in [left, right, point] { l.bounds = CGRect(x: 0, y: 0, width: 100, height: 100); frameLayer.addSublayer(l) }
        wave.bounds = CGRect(x: 0, y: 0, width: 3190, height: 3190)

        // A person does not type evenly, and waits a little after a comma.
        var at = 2.0
        for (i, c) in line.utf16.enumerated() { keyTimes.append(at); at += 0.043 + [0, 0.012, -0.008, 0.006, -0.004][i % 5] + (c == 44 ? 0.13 : c == 32 ? 0.018 : 0) }
    }

    private static func ribbonImage() -> CGImage? {
        // 680 by 400 is the frame of the design, drawn at 1.5.
        let k = 1.5, rect = CGRect(x: 0, y: 0, width: 680 * k, height: 400 * k)
        func stroke(_ c: CGContext, _ p: CGPath, _ w: CGFloat) {
            c.saveGState(); c.addPath(p); c.setLineWidth(w); c.setLineCap(.round); c.replacePathWithStrokedPath(); c.clip()
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [color(0xA34FB8), color(0x6A6BD6), color(0x3FA9C4)] as CFArray, locations: [0, 0.5, 1])!, b = p.boundingBoxOfPath
            c.drawLinearGradient(g, start: CGPoint(x: b.minX, y: 0), end: CGPoint(x: b.maxX, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
        }
        // With room around it, so the blur has no edge inside the picture.
        let room = 100.0
        guard let sharp = bitmap(rect.width + room * 2, rect.height + room * 2, { c in
            c.translateBy(x: room, y: rect.height + room); c.scaleBy(x: k, y: -k); c.translateBy(x: 0, y: 10)
            let a = CGMutablePath(); a.move(to: .init(x: -40, y: 260))
            a.addCurve(to: .init(x: 380, y: 170), control1: .init(x: 120, y: 90), control2: .init(x: 260, y: 60)); a.addCurve(to: .init(x: 720, y: 150), control1: .init(x: 500, y: 280), control2: .init(x: 560, y: 380))
            let b = CGMutablePath(); b.move(to: .init(x: 60, y: -30)); b.addCurve(to: .init(x: 330, y: 400), control1: .init(x: 140, y: 120), control2: .init(x: 120, y: 330))
            stroke(c, a, 44); stroke(c, b, 30)
        }) else { return nil }
        let blur = CIFilter.gaussianBlur(); blur.inputImage = CIImage(cgImage: sharp); blur.radius = Float(20 * k)
        return blur.outputImage.flatMap { CIContext().createCGImage($0, from: rect.offsetBy(dx: room, dy: room)) }
    }

    // MARK: the movement

    private static func part(_ t: Double, _ a: Double, _ b: Double) -> Double { max(0, min(1, (t - a) / (b - a))) }
    private static func both(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private static func out(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    private static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    /// One property over the whole intro, 60 values for each second.
    private func track(_ l: CALayer, _ key: String, _ value: (Double) -> Any) {
        let end = still ? IntroTimes.stillEnd : IntroTimes.end, n = Int(end * 60), k = CAKeyframeAnimation(keyPath: key)
        k.values = (0...n).map { value(end * Double($0) / Double(n)) }
        k.duration = end; k.beginTime = 0.000001; k.fillMode = .both; k.isRemovedOnCompletion = false
        l.add(k, forKey: key)
    }
    private func scale(_ v: Double) -> CATransform3D { CATransform3DMakeScale(max(v, 0.0001), max(v, 0.0001), 1) }

    /// Puts everything in place for the size of the window. A new size gives new movements, at the same moment of the intro.
    private func place() {
        let w = bounds.width, h = bounds.height, k = min(w / 1750, h / 1000), m = Self.middle, r = Self.logo, u = Self.unit
        stage.frame = bounds; cover.frame = bounds
        frameLayer.position = CGPoint(x: w / 2, y: h / 2); frameLayer.transform = CATransform3DMakeScale(k, k, 1)
        let wide = max(w / 1750, h / 1029); ribbons.frame = CGRect(x: w / 2 - 875 * wide, y: h / 2 - 514.5 * wide, width: 1750 * wide, height: 1029 * wide)
        wave.position = CGPoint(x: w / 2, y: h / 2)
        // The logo's place in the top bar, in the measures of the frame.
        let barWidth = 37 * 117.519 / 41.2602, bar = CGPoint(x: (Measures.margin(w) + Measures.edge + (106 - barWidth) / 2 - w / 2) / k + m.x, y: (Measures.bar + 13.5 - h / 2) / k + m.y), small = barWidth / k / r.width

        let last = keyTimes.last ?? 2, part = Self.part, both = Self.both, out = Self.out, mix = Self.mix
        if still { stillFrames(part); return }
        let toBar = toBar, fly = { (t: Double) in toBar ? both(part(t, 4.54, 5.12)) : 0 }

        track(cover, "opacity") { 1 - both(part($0, 4.6, 5.3)) }
        track(ribbons, "opacity") { 0.065 * part($0, 0.48, 0.7) + 0.234 * out(part($0, 1.5, 2.4)) }
        track(wave, "transform") { self.scale(wide / 1 * out(part($0, 1.5, 2.6))) }
        track(wave, "opacity") { $0 < 1.5 ? 0 : 0.65 * (1 - 0.45 * part($0, 2.1, 3.1) - 0.55 * part($0, 4.5, 5.4)) }

        // The sources come in, and fall into the middle on a curve.
        for (i, l) in icons.enumerated() {
            let a = [CGPoint(x: 247, y: 191), .init(x: 772, y: 114), .init(x: 1441, y: 212), .init(x: 1518, y: 685), .init(x: 849, y: 814), .init(x: 206, y: 701)][i], n = Double(i)
            let bend = CGPoint(x: (a.x + m.x) / 2 + (a.y - m.y) * 0.35, y: (a.y + m.y) / 2 - (a.x - m.x) * 0.2)
            let fall = { (t: Double) in pow(part(t, 0.24 + n * 0.03, 0.62 + n * 0.03), 2.2) }, come = { (t: Double) in out(part(t, n * 0.025, 0.24 + n * 0.025)) }
            track(l, "position") { let q = fall($0), p = 1 - q; return NSValue(point: CGPoint(x: p * p * a.x + 2 * p * q * bend.x + q * q * m.x, y: p * p * a.y + 2 * p * q * bend.y + q * q * m.y)) }
            track(l, "transform") { self.scale((0.6 + 0.4 * come($0)) * (1 - 0.85 * fall($0))) }
            track(l, "opacity") { fall($0) >= 1 ? 0 : come($0) }
        }

        // One light becomes two. They run to the left and to the right, and the logo opens between them.
        let c = (m.x - r.minX) / u, open = { (t: Double) in both(part(t, 0.68, 1.56)) }
        let from = { (t: Double) in c - open(t) * (c + 7) }, to = { (t: Double) in c + open(t) * (127 - c) }
        track(opening, "locations") { t in [from(t) - 5, min(from(t) + 1, c), max(to(t) - 1, c), to(t) + 5].map { NSNumber(value: ($0 + 20) / 160) } }
        for (l, edge) in [(left, from), (right, to)] {
            track(l, "position") { NSValue(point: CGPoint(x: r.minX + edge($0) * u, y: mix(m.y, r.minY + 18 * u, open($0)))) }
            track(l, "transform") { let q = open($0); return CATransform3DMakeScale(mix(0.93, 0.67, q), 0.93 + sin(.pi * q) * 2.26, 1) }
            track(l, "opacity") { part($0, 0.7, 0.86) * (1 - part($0, 1.4, 1.6)) }
        }
        // First it is the light in the middle, later the spark that turns on the dot of the "i".
        track(point, "position") { NSValue(point: $0 < 1.5 ? m : CGPoint(x: r.minX + 75.6 * u, y: r.minY + 10.2 * u)) }
        track(point, "transform") { self.scale($0 < 1.5 ? 1.34 * part($0, 0.48, 0.7) : 1.34 * sin(.pi * part($0, 1.52, 1.95))) }
        track(point, "opacity") { $0 < 1.5 ? part($0, 0.48, 0.7) * (1 - part($0, 0.7, 0.86)) : 1 - pow(part($0, 1.52, 1.95), 2) }
        track(dotLayer, "opacity") { out(part($0, 1.54, 1.72)) }

        track(logoLayer, "position") { NSValue(point: CGPoint(x: mix(r.minX, bar.x, fly($0)), y: mix(r.minY, bar.y, fly($0)))) }
        track(logoLayer, "transform") { self.scale(mix(1, small, fly($0))) }
        track(logoLayer, "opacity") { part($0, 0.68, 0.8) * (toBar ? 1 : 1 - part($0, 4.5, 4.9)) }

        // The line is typed only when the whole logo is there.
        let shown = { (t: Double) in self.stops[min(self.keyTimes.filter { t >= $0 }.count, self.stops.count - 1)] }, gone = { (t: Double) in 1 - both(part(t, 4.4, 4.62)) }
        track(typed, "bounds.size.width") { let x = shown($0); return x > 0 ? x + 8 - 1 : 0 }
        track(text, "opacity") { gone($0) }
        track(caret, "position") { NSValue(point: CGPoint(x: self.textStart + shown($0) + 2, y: self.base - 11)) }
        track(caret, "opacity") { t in t < 1.75 ? 0 : (t < last + 0.12 || Int((t - last - 0.12) / 0.28) % 2 == 1 ? 1 : 0) * gone(t) }
    }

    /// For a person who asked for less motion: the logo and the line stand there for a moment, and fade.
    private func stillFrames(_ part: @escaping (Double, Double, Double) -> Double) {
        for l in icons + [left, right, point, caret, wave] { l.opacity = 0 }
        ribbons.opacity = 0.3; letters.mask = nil; text.mask = nil; logoLayer.position = Self.logo.origin
        for l in [logoLayer, text] { track(l, "opacity") { part($0, 0, 0.25) * (1 - part($0, 1.1, 1.35)) } }
        track(cover, "opacity") { 1 - part($0, 1.2, 1.6) }
    }
}
