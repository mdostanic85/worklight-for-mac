import SwiftUI

/// While a sync runs, the ring opens to the left and to the right: on the left what Claude does now, on the right how long it takes and how much is read.
/// The ring stays in the middle, above the wings. At the end they close behind it.
struct SyncWings: View {
    var job: Job?
    /// Half of the open width, from the middle of the ring.
    var half: CGFloat
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    static let half: CGFloat = 186, height: CGFloat = 72, ring: CGFloat = 47
    /// With less room than this there are no words, only the ring.
    static let least: CGFloat = 122
    /// The words between the ring and the round end of a wing.
    private var words: CGFloat { max(0, half - Self.ring - 24) }
    private var short: Bool { half < 175 }

    /// How far the wings may open, and if the name beside the logo has to make room for them. `left` and `right` are where the bar's own things end and start.
    static func room(bar: CGFloat, left: CGFloat, name: CGFloat, right: CGFloat, running: Bool) -> (half: CGFloat, hides: Bool) {
        let air: CGFloat = 14, mid = bar / 2, onRight = right - mid - air, withName = mid - left - air, most = min(half, onRight)
        let hides = running && withName < most
        return (max(ring, min(most, hides ? withName + name : withName)), hides)
    }

    var body: some View {
        let open = job != nil
        ZStack {
            Capsule().fill(Color(0x0A0F18)).overlay { Capsule().strokeBorder(Color(0x67F0FF, 0.24), lineWidth: 1.5) }
                .overlay { WingLight(on: open && job?.ask == nil, still: still, way: half - 78) }
                .frame(width: open ? half * 2 : Self.height, height: Self.height).opacity(open ? 1 : 0)
            if let job, half >= Self.least {
                HStack(spacing: (Self.ring + 10) * 2) { left(job).frame(width: words, alignment: .trailing); right(job).frame(width: words, alignment: .leading) }
                    .transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.26).delay(0.16)), removal: .opacity.animation(.smooth(duration: 0.12))))
            }
            RingGlow(on: open, still: still).frame(width: 120, height: 120).allowsHitTesting(false)
        }
        .frame(width: half * 2, height: 94)
    }

    private func left(_ j: Job) -> some View {
        let n = Self.now(j, store)
        return VStack(alignment: .trailing, spacing: 2) { small(n.verb); big(n.what, j.ask == nil ? C.ink : C.amber) }
            .id(n.what).transition(.asymmetric(insertion: .offset(y: 7).combined(with: .opacity).animation(.morph.delay(0.06)), removal: .opacity.animation(.linear(duration: 0.07)))).animation(.morph, value: n.what)
            .help(n.verb + " " + n.what).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func right(_ j: Job) -> some View {
        if j.ask != nil { Button(store.L("Answer", "Odgovori")) { withAnimation(.smooth(duration: 0.119)) { store.openQuestion(j) } }.buttonStyle(.link2) } else {
            let n = j.readCount, all = j.lines.count
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.periodic(from: .now, by: 1)) { t in
                    let s = max(0, Int(t.date.timeIntervalSince(j.started))), time = "\(s / 60):" + String(format: "%02d", s % 60)
                    small(short || s >= 600 ? time : time + " / 5–10 min").monospacedDigit()
                }
                big(short ? store.L("\(n) of \(all)", "\(n) od \(all)") : n == all ? store.L("All \(all) sources", "Svih \(all) izvora") : store.L("\(n) of \(all) sources", "\(n) od \(all) izvora")).monospacedDigit().contentTransition(.numericText())
            }
            .help(store.L("It usually takes 5 to 10 minutes.", "Obično traje 5 do 10 minuta.")).accessibilityElement(children: .combine)
        }
    }
    private func small(_ t: String) -> some View { Text(t).font(F.text(13)).foregroundStyle(C.mist).lineLimit(1) }
    private func big(_ t: String, _ c: Color = C.ink) -> some View { Text(t).font(F.head(16, .semibold)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.8) }

    /// What happens now, in two short lines, and the source it is about. When only a few sources are left, their names say what the sync waits for.
    static func now(_ j: Job, _ s: Store) -> (verb: String, what: String, source: Source?) {
        if j.ask != nil { return (s.L("Claude waits for", "Claude čeka"), s.L("your answer", "tvoj odgovor"), nil) }
        if j.writing { return (s.L("Writing", "Pišem"), j.kind == .build ? s.L("today's brief", "današnji brief") : s.L("what is new", "šta je novo"), nil) }
        if let l = j.lines.last(where: { $0.mark == .reading }) { return (s.L("Reading", "Čitam"), s.sr ? l.titleSr : l.title, Source(rawValue: l.id)) }
        let left = j.lines.filter { $0.mark == .waiting }
        if left.isEmpty { return (s.L("Checking", "Proveravam"), s.L("what is done", "šta je gotovo"), nil) }
        return left.count < 3 ? (s.L("Still to read", "Još da pročitam"), left.map { s.sr ? $0.titleSr : $0.title }.joined(separator: ", "), Source(rawValue: left[0].id)) : (s.L("Reading", "Čitam"), s.L("your sources", "tvoje izvore"), nil)
    }
}

private func cg(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

/// The cyan edge of the wings: two lights go around, one across from the other, so both wings are always alive. Short lines run along the bottom into the ring.
/// Core Animation moves all of it, so a sync of ten minutes costs the app nothing.
private struct WingLight: NSViewRepresentable {
    var on: Bool, still: Bool, way: CGFloat
    func makeNSView(context: Context) -> Lamp { Lamp() }
    func updateNSView(_ v: Lamp, context: Context) { v.set(on: on, still: still, way: way) }

    final class Lamp: NSView {
        private let halo = CALayer(), box = CALayer(), sweep = CAGradientLayer(), edge = CAShapeLayer(), dashes = [0xC26BFF, 0x7C73FF, 0x42B4FF, 0x67F0FF, 0x42B4FF, 0x7C73FF].map { c in let l = CALayer(); l.backgroundColor = cg(UInt32(c)); l.cornerRadius = 1; l.opacity = 0; l.bounds = CGRect(x: 0, y: 0, width: 22, height: 2); return l }
        private var on = false, still = false, way: CGFloat = 0

        init() {
            super.init(frame: .zero)
            wantsLayer = true; layer?.masksToBounds = false; layer?.opacity = 0
            sweep.type = .conic; sweep.startPoint = CGPoint(x: 0.5, y: 0.5); sweep.endPoint = CGPoint(x: 0.5, y: 1)
            // The light head leads and the tail follows, clockwise on screen. The same twice.
            let one: [(CGColor, Double)] = [(cg(0xEAFDFF, 0), 0), (cg(0xEAFDFF), 0.015), (cg(0x67F0FF), 0.05), (cg(0x42B4FF), 0.15), (cg(0x2F6BFF), 0.26), (cg(0x2F6BFF, 0), 0.38), (cg(0xEAFDFF, 0), 0.4999)]
            sweep.colors = (one + one).map(\.0); sweep.locations = (one.map(\.1) + one.map { $0.1 + 0.5 }).map { NSNumber(value: $0) }
            edge.fillColor = nil; edge.strokeColor = .white; edge.lineWidth = 1.6
            box.addSublayer(sweep); box.mask = edge; halo.addSublayer(box)
            halo.shadowColor = cg(0x42C8FF); halo.shadowOffset = .zero; halo.shadowRadius = 5; halo.shadowOpacity = 0.75
            layer?.addSublayer(halo); dashes.forEach { layer?.addSublayer($0) }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            halo.frame = bounds; box.frame = bounds; edge.frame = bounds
            edge.path = Capsule().path(in: bounds.insetBy(dx: 0.8, dy: 0.8)).cgPath
            let side = hypot(bounds.width, bounds.height) + 4
            sweep.bounds = CGRect(x: 0, y: 0, width: side, height: side); sweep.position = CGPoint(x: bounds.midX, y: bounds.midY)
            for (i, d) in dashes.enumerated() { d.position = CGPoint(x: i < 3 ? 27 : bounds.width - 27, y: isFlipped ? bounds.height - 10 : 10) }
            CATransaction.commit()
        }

        func set(on new: Bool, still quiet: Bool, way far: CGFloat) {
            guard new != on || quiet != still || (new && far != way) else { return }
            let faded = new != on
            on = new; still = quiet; way = far
            if faded {
                let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = layer?.presentation()?.opacity ?? layer?.opacity ?? 0; fade.duration = 0.35
                CATransaction.begin(); CATransaction.setDisableActions(true)
                CATransaction.setCompletionBlock { [weak self] in if let self, !self.on { for l in [self.sweep] + self.dashes { l.removeAllAnimations() } } }
                layer?.opacity = on ? 1 : 0; layer?.add(fade, forKey: "fade")
                CATransaction.commit()
            }
            guard on, !still else { if still { for l in [sweep] + dashes { l.removeAllAnimations() } }; return }
            if sweep.animation(forKey: "turn") == nil { sweep.add(turning(3.4), forKey: "turn") }
            for (i, d) in dashes.enumerated() {
                let move = CABasicAnimation(keyPath: "transform.translation.x"); move.fromValue = 0; move.toValue = i < 3 ? way : -way
                let show = CAKeyframeAnimation(keyPath: "opacity"); show.values = [0, 1, 0]; show.keyTimes = [0, 0.25, 1]
                let g = CAAnimationGroup(); g.animations = [move, show]; g.duration = 1.8; g.repeatCount = .infinity; g.isRemovedOnCompletion = false; g.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.8, 0.6)
                g.timeOffset = Double(i % 3) * 0.6 + (i < 3 ? 0 : 0.3); d.add(g, forKey: "run")
            }
        }
    }
}

private func turning(_ seconds: Double) -> CABasicAnimation { let r = CABasicAnimation(keyPath: "transform.rotation.z"); r.fromValue = 0; r.toValue = -2 * Double.pi; r.duration = seconds; r.repeatCount = .infinity; r.isRemovedOnCompletion = false; return r }

/// The soft logo colours behind the ring. The picture is drawn once and only turns.
private struct RingGlow: NSViewRepresentable {
    var on: Bool, still: Bool
    func makeNSView(context: Context) -> Lamp { Lamp() }
    func updateNSView(_ v: Lamp, context: Context) { v.set(on: on, still: still) }

    final class Lamp: NSView {
        private let glow = CALayer()
        private var on = false, still = false
        private static let picture: CGImage? = MainActor.assumeIsolated {
            let r = ImageRenderer(content: Circle().fill(AngularGradient(colors: [Color(0xC26BFF), Color(0x7C73FF), Color(0x42B4FF), Color(0x67F0FF), Color(0xFF5AF7), Color(0xC26BFF)], center: .center)).frame(width: 120, height: 120).blur(radius: 17.6).frame(width: 230, height: 230))
            return r.cgImage
        }
        init() { super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = false; glow.contents = Self.picture; glow.opacity = 0; layer?.addSublayer(glow) }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); glow.bounds = CGRect(x: 0, y: 0, width: 230, height: 230); glow.position = CGPoint(x: bounds.midX, y: bounds.midY); CATransaction.commit() }
        func set(on new: Bool, still quiet: Bool) {
            guard new != on || quiet != still else { return }
            on = new; still = quiet
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = glow.presentation()?.opacity ?? glow.opacity; fade.duration = 0.5
            CATransaction.begin(); CATransaction.setDisableActions(true); glow.opacity = on ? 0.4 : 0; glow.add(fade, forKey: "fade"); CATransaction.commit()
            if on, !still { glow.add(turning(5), forKey: "turn") } else { glow.removeAnimation(forKey: "turn") }
        }
    }
}
