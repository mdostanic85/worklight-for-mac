import SwiftUI

/// The moving light while Claude works. Core Animation turns it, so a long sync costs almost nothing.
struct WorkLight: NSViewRepresentable {
    enum Shape: Equatable { case edge(CGFloat), ring }
    var shape: Shape, on: Bool, still = false, lit = 0
    func makeNSView(context: Context) -> Lamp { Lamp(shape) }
    func updateNSView(_ v: Lamp, context: Context) { v.set(on: on, still: still); v.lit = lit }

    final class Lamp: NSView {
        private let shape: Shape, sweep = CAGradientLayer(), box = CALayer(), edge = CAShapeLayer(), glow = CALayer(), arc = CAShapeLayer(), marks = (0..<6).map { _ in CALayer() }
        /// The six marks after the lit ones belong to the source that is being read now. They pulse.
        var lit = 0 { didSet { if lit != oldValue { placeMarks() } } }
        private var on = false, still = false

        init(_ s: Shape) {
            shape = s
            super.init(frame: .zero)
            wantsLayer = true; layer?.masksToBounds = false; layer?.opacity = 0
            func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
            if case .edge = s {
                sweep.type = .conic; sweep.startPoint = CGPoint(x: 0.5, y: 0.5); sweep.endPoint = CGPoint(x: 0.5, y: 1)
                // The light head leads and the tail follows, clockwise on screen.
                sweep.colors = [c(0xC26BFF, 0), c(0xFFFFFF, 0), c(0xFFFFFF), c(0x7C9BFF), c(0xC26BFF, 0.9), c(0xC26BFF, 0), c(0xC26BFF, 0)]; sweep.locations = [0, 0.08, 0.12, 0.22, 0.34, 0.48, 1]
                edge.fillColor = nil; edge.strokeColor = .white; edge.lineWidth = 1.5
                box.addSublayer(sweep); box.mask = edge; layer?.addSublayer(box)
            } else {
                glow.contents = Self.aura; glow.opacity = 0.42
                arc.fillColor = nil; arc.strokeColor = c(0xC9D6FF); arc.lineWidth = 2; arc.lineCap = .round
                layer?.addSublayer(glow); layer?.addSublayer(arc)
                for m in marks { m.backgroundColor = .white; m.cornerRadius = 0.9; m.bounds = CGRect(x: 0, y: 0, width: 1.8, height: 11); layer?.addSublayer(m) }
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }

        /// The five logo colours in a soft circle, drawn once.
        private static let aura: CGImage? = MainActor.assumeIsolated {
            let r = ImageRenderer(content: Circle().fill(AngularGradient(colors: [Color(0xC26BFF), Color(0x7C73FF), Color(0x42B4FF), Color(0x67F0FF), Color(0xFF5AF7), Color(0xC26BFF)], center: .center)).frame(width: 140, height: 140).blur(radius: 26).frame(width: 260, height: 260))
            return r.cgImage
        }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let mid = CGPoint(x: bounds.midX, y: bounds.midY)
            if case .edge(let radius) = shape {
                box.frame = bounds; edge.frame = bounds
                edge.path = RoundedRectangle(cornerRadius: max(0, radius - 0.75), style: .continuous).path(in: bounds.insetBy(dx: 0.75, dy: 0.75)).cgPath
                let side = hypot(bounds.width, bounds.height) + 4
                sweep.bounds = CGRect(x: 0, y: 0, width: side, height: side); sweep.position = mid
            } else {
                let k = Ring.scale(bounds.width)
                glow.bounds = CGRect(x: 0, y: 0, width: 260 * k, height: 260 * k); glow.position = mid
                arc.bounds = bounds; arc.position = mid
                let p = CGMutablePath(); p.addArc(center: CGPoint(x: bounds.width / 2, y: bounds.height / 2), radius: 81 * k, startAngle: 0, endAngle: 1.6, clockwise: false); arc.path = p
                placeMarks()
            }
            CATransaction.commit()
        }

        private func placeMarks() {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let k = Ring.scale(bounds.width), away = Ring.away(k)
            for (i, m) in marks.enumerated() {
                m.bounds = CGRect(x: 0, y: 0, width: 1.8, height: Ring.length(k))
                let a = Double(lit * 6 + i) * 7.5 * .pi / 180
                m.isHidden = lit > 7; m.position = CGPoint(x: bounds.midX + away * sin(a), y: bounds.midY + away * cos(a)); m.setAffineTransform(CGAffineTransform(rotationAngle: -a))
            }
            CATransaction.commit()
        }

        func set(on new: Bool, still quiet: Bool) {
            guard new != on || quiet != still else { return }
            on = new; still = quiet
            let from = layer?.presentation()?.opacity ?? layer?.opacity ?? 0
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = from; fade.duration = 0.8
            CATransaction.begin(); CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in if let self, !self.on { for l in [self.sweep, self.glow, self.arc] + self.marks { l.removeAllAnimations() } } }
            layer?.opacity = on ? 1 : 0; layer?.add(fade, forKey: "fade")
            CATransaction.commit()
            guard on, !still else { return }
            func turn(_ l: CALayer, _ seconds: Double) { let r = CABasicAnimation(keyPath: "transform.rotation.z"); r.fromValue = 0; r.toValue = -2 * Double.pi; r.duration = seconds; r.repeatCount = .infinity; r.isRemovedOnCompletion = false; l.add(r, forKey: "turn") }
            if case .edge = shape { turn(sweep, 2.6) } else {
                turn(glow, 5); turn(arc, 1.5)
                let b = CABasicAnimation(keyPath: "opacity"); b.fromValue = 0.42; b.toValue = 0.7; b.duration = 1.9; b.autoreverses = true; b.repeatCount = .infinity; b.isRemovedOnCompletion = false; glow.add(b, forKey: "breathe")
                for (i, m) in marks.enumerated() { let p = CABasicAnimation(keyPath: "opacity"); p.fromValue = 0.05; p.toValue = 1; p.duration = 0.48; p.autoreverses = true; p.repeatCount = .infinity; p.beginTime = CACurrentMediaTime() + Double(i) * 0.09; p.fillMode = .backwards; p.isRemovedOnCompletion = false; m.add(p, forKey: "pulse") }
            }
        }
    }
}

/// 48 marks, 6 for each of the 8 sources. They light up in the logo's colours while Claude reads, and stay lit after that.
struct Ring: View {
    var lit: Int, working: Bool, size: CGFloat = 168
    static func scale(_ width: CGFloat) -> CGFloat { width / 168 }
    static func away(_ k: CGFloat) -> CGFloat { k < 1 ? 33 : 64 }
    static func length(_ k: CGFloat) -> CGFloat { k < 1 ? 7 : 11 }
    var body: some View {
        ZStack {
            ForEach(0..<48, id: \.self) { i in
                let on = i < lit * 6
                Capsule().fill(on ? C.logoAt(Double(i) / 47) : Color(0xDFE8FB, 0.2)).frame(width: size < 168 ? (on ? 2.2 : 1.4) : (on ? 2.8 : 1.6), height: Self.length(size / 168))
                    .offset(y: -Self.away(size / 168)).rotationEffect(.degrees(Double(i) * 7.5))
                    .animation(.easeOut(duration: 0.315).delay(Double(i % 6) * 0.021), value: on)
            }
        }
        .accessibilityHidden(true)
    }
}

struct Banner: Equatable { var title: String, text: String }
