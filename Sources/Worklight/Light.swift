import CoreImage.CIFilterBuiltins
import SwiftUI

/// The light behind the glass. Two ribbons are drawn once, and then Core Animation moves them, so the drift costs almost nothing.
/// They drift very slowly all the time, and turn a little further with every step that Claude finishes.
struct LightView: NSViewRepresentable {
    var step: Int, still: Bool
    func makeNSView(context: Context) -> Backdrop { let v = Backdrop(); v.still = still; return v }
    func updateNSView(_ v: Backdrop, context: Context) { v.still = still; v.turn(to: step) }

    final class Backdrop: NSView {
        private let ground = CAGradientLayer(), turning = CALayer(), a = CALayer(), b = CALayer()
        private var step = 0
        var still = false { didSet { if still != oldValue { drift() } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = CGColor(srgbRed: 3 / 255, green: 4 / 255, blue: 6 / 255, alpha: 1)
            layer?.masksToBounds = true
            ground.type = .radial
            ground.colors = [CGColor(srgbRed: 16 / 255, green: 20 / 255, blue: 31 / 255, alpha: 1), CGColor(srgbRed: 7 / 255, green: 9 / 255, blue: 16 / 255, alpha: 1)]
            ground.locations = [0, 0.62]; ground.startPoint = CGPoint(x: 0.6, y: 0); ground.endPoint = CGPoint(x: 1.9, y: 1)
            turning.opacity = 0.49
            layer?.addSublayer(ground); layer?.addSublayer(turning)
            for l in [a, b] { l.contentsGravity = .resize; l.opacity = 0; turning.addSublayer(l) }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let first = Ribbon.first.image(), second = Ribbon.second.image()
                DispatchQueue.main.async { self?.show(first, second) }
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            ground.frame = bounds
            let side = max(bounds.width * 1.6, 1700)
            turning.bounds = CGRect(x: 0, y: 0, width: side, height: side); turning.position = CGPoint(x: bounds.midX, y: bounds.midY)
            for l in [a, b] { l.bounds = turning.bounds; l.position = CGPoint(x: side / 2, y: side / 2) }
            CATransaction.commit()
        }

        private func show(_ first: CGImage?, _ second: CGImage?) {
            a.contents = first; b.contents = second
            for l in [a, b] {
                l.opacity = 1
                let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0; fade.duration = 1.1; l.add(fade, forKey: "in")
            }
            if !still {
                let sweep = CABasicAnimation(keyPath: "transform.rotation.z"); sweep.fromValue = 1.15; sweep.toValue = 0; sweep.duration = 2.9
                sweep.isAdditive = true; sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.7, 0.2, 1); turning.add(sweep, forKey: "sweep")
            }
            drift()
        }

        /// Turning, sliding and growing have their own times, so the path never looks like a loop.
        private func drift() {
            func add(_ l: CALayer, _ key: String, _ values: [Double], _ times: [NSNumber], _ seconds: Double) {
                let k = CAKeyframeAnimation(keyPath: key); k.values = values; k.keyTimes = times; k.duration = seconds; k.autoreverses = true; k.repeatCount = .infinity
                k.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1); k.isRemovedOnCompletion = false; k.isAdditive = key != "opacity" && key != "transform.scale"
                l.add(k, forKey: "drift " + key)
            }
            let side = max(bounds.width * 1.6, 1700), deg = Double.pi / 180
            for l in [a, b] { for k in l.animationKeys() ?? [] where k.hasPrefix("drift") { l.removeAnimation(forKey: k) } }
            guard !still else { return }
            add(a, "transform.rotation.z", [5, -2, 2, -9, -5].map { $0 * deg }, [0, 0.22, 0.47, 0.78, 1], 26)
            add(a, "transform.translation.x", [-0.014, 0.018, 0.004, 0.022].map { $0 * side }, [0, 0.31, 0.64, 1], 19)
            add(a, "transform.translation.y", [-0.008, -0.016, 0.019, 0.004].map { $0 * side }, [0, 0.31, 0.64, 1], 19)
            add(a, "transform.scale", [1, 1.07, 0.98, 1.05], [0, 0.4, 0.7, 1], 33)
            add(b, "transform.rotation.z", [-6, 1, -4, 8, 4].map { $0 * deg }, [0, 0.28, 0.55, 0.81, 1], 36)
            add(b, "transform.translation.x", [0.012, -0.017, -0.003, -0.021].map { $0 * side }, [0, 0.37, 0.69, 1], 23)
            add(b, "transform.translation.y", [-0.01, 0.006, -0.02, -0.009].map { $0 * side }, [0, 0.37, 0.69, 1], 23)
            add(b, "transform.scale", [1.04, 0.97, 1.08], [0, 0.45, 1], 29)
        }

        func turn(to new: Int) {
            guard new != step else { return }
            step = new
            let angle = -Double(new) * .pi / 20
            if still { return }
            let from = turning.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            let last = turning.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            let move = CABasicAnimation(keyPath: "transform.rotation.z")
            // Keep turning the same way, also past half a turn.
            var delta = angle - last; while delta > .pi { delta -= 2 * .pi }; while delta < -.pi { delta += 2 * .pi }
            var start = from; while start - last > .pi { start -= 2 * .pi }; while start - last < -.pi { start += 2 * .pi }
            move.fromValue = start; move.toValue = last + delta; move.duration = 1.8; move.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.05, 0.2, 1)
            CATransaction.begin(); CATransaction.setDisableActions(true); turning.setValue(angle, forKeyPath: "transform.rotation.z"); CATransaction.commit()
            turning.add(move, forKey: "turn")
        }
    }
}

/// One ribbon: a wide glow, a softer body and a fine bright edge along the same curve, in muted logo colours.
struct Ribbon {
    struct Stroke { var width: CGFloat, alpha: CGFloat, blur: CGFloat, shift: CGPoint, edge: Bool }
    var curve: @Sendable (CGMutablePath) -> Void, strokes: [Stroke]

    static let first = Ribbon(curve: { p in
        p.move(to: .init(x: 20, y: 640))
        p.addCurve(to: .init(x: 620, y: 330), control1: .init(x: 160, y: 300), control2: .init(x: 420, y: 200))
        p.addCurve(to: .init(x: 550, y: 710), control1: .init(x: 820, y: 460), control2: .init(x: 760, y: 710))
        p.addCurve(to: .init(x: 560, y: 420), control1: .init(x: 340, y: 710), control2: .init(x: 360, y: 480))
        p.addCurve(to: .init(x: 990, y: 330), control1: .init(x: 760, y: 360), control2: .init(x: 890, y: 420))
    }, strokes: [.init(width: 86, alpha: 0.22, blur: 42, shift: .init(x: -10, y: 20), edge: false), .init(width: 40, alpha: 0.32, blur: 24, shift: .init(x: -4, y: 8), edge: false), .init(width: 16, alpha: 0.5, blur: 13, shift: .zero, edge: true)])

    static let second = Ribbon(curve: { p in
        p.move(to: .init(x: 120, y: 40))
        p.addCurve(to: .init(x: 420, y: 790), control1: .init(x: 300, y: 260), control2: .init(x: 230, y: 610))
        p.addCurve(to: .init(x: 960, y: 780), control1: .init(x: 610, y: 970), control2: .init(x: 800, y: 880))
    }, strokes: [.init(width: 70, alpha: 0.18, blur: 42, shift: .init(x: -14, y: 10), edge: false), .init(width: 32, alpha: 0.28, blur: 24, shift: .init(x: -4, y: 3), edge: false), .init(width: 13, alpha: 0.36, blur: 13, shift: .zero, edge: true)])

    func image(side: Int = 900) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, k = CGFloat(side) / 1000, rect = CGRect(x: 0, y: 0, width: side, height: side)
        func color(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
        let body = CGGradient(colorsSpace: space, colors: [color(0xA34FB8), color(0x7A63D6), color(0x4A80CC), color(0x3FA9C4)] as CFArray, locations: [0, 0.3, 0.62, 1])!
        let edge = CGGradient(colorsSpace: space, colors: [color(0xF2A6F4, 0.25), color(0xD9B8FF), color(0xB3B4FF, 0.25), color(0xA6D0FF, 0.95), color(0x9AEEFA, 0.35)] as CFArray, locations: [0, 0.26, 0.5, 0.74, 1])!
        let context = CIContext()
        var sum = CIImage.empty()
        for s in strokes {
            guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.translateBy(x: 0, y: CGFloat(side)); c.scaleBy(x: k, y: -k); c.translateBy(x: s.shift.x, y: s.shift.y)
            let p = CGMutablePath(); curve(p)
            c.addPath(p); c.setLineWidth(s.width); c.setLineCap(.round); c.replacePathWithStrokedPath(); c.clip()
            c.drawLinearGradient(s.edge ? edge : body, start: .init(x: 20, y: 640), end: .init(x: 990, y: 330), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            guard let drawn = c.makeImage() else { return nil }
            let blur = CIFilter.gaussianBlur(); blur.inputImage = CIImage(cgImage: drawn).clampedToExtent(); blur.radius = Float(s.blur * k)
            let fade = CIFilter.colorMatrix(); fade.inputImage = blur.outputImage
            fade.rVector = .init(x: 1, y: 0, z: 0, w: 0); fade.aVector = .init(x: 0, y: 0, z: 0, w: s.alpha)
            guard let out = fade.outputImage?.cropped(to: rect) else { return nil }
            sum = out.composited(over: sum)
        }
        return context.createCGImage(sum, from: rect)
    }
}
