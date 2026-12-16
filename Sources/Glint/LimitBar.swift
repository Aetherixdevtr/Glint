import AppKit
import GlintCore

@MainActor
final class LimitBar {
    let track = CALayer()
    private let fill = CALayer()
    private let tide = CAGradientLayer()
    private let ripple = CAShapeLayer()
    private var previous: Assistant?
    private var period: String?
    private var stride: CGFloat = 0

    init() {
        track.backgroundColor = NSColor.white.withAlphaComponent(0.115).cgColor
        track.masksToBounds = true
        fill.backgroundColor = NSColor(srgbRed: 0.29, green: 0.68, blue: 1, alpha: 1).cgColor
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.masksToBounds = true
        track.addSublayer(fill)
        tide.startPoint = CGPoint(x: 0, y: 0.5)
        tide.endPoint = CGPoint(x: 1, y: 0.5)
        fill.addSublayer(tide)
        ripple.contentsScale = 2
        fill.addSublayer(ripple)
    }

    // Three matching periods cover the entire track even while moving one period.
    // Only the texture moves. The clip ends exactly at the remaining percentage.
    private func shapeFlow(size: CGSize) {
        stride = size.width / 2
        let height = size.height
        tide.frame = CGRect(x: 0, y: 0, width: stride * 3, height: height)
        // Modulate luminance only. All providers share the same hue.
        let clear = NSColor.clear.cgColor
        let light = NSColor.white.withAlphaComponent(0.28).cgColor
        let deep = NSColor.black.withAlphaComponent(0.19).cgColor
        let cycle = [clear, deep, clear, light, light, clear]
        tide.colors = cycle + cycle + cycle + [clear]
        ripple.frame = tide.bounds
        ripple.fillColor = NSColor.white.withAlphaComponent(0.18).cgColor
        let wave = CGMutablePath()
        wave.move(to: .zero)
        for index in 0...96 {
            let t = CGFloat(index) / 32
            let y = height * (0.42 + 0.27 * sin(t * 2 * .pi) + 0.085 * sin(t * 4 * .pi))
            wave.addLine(to: CGPoint(x: t * stride, y: y))
        }
        wave.addLine(to: CGPoint(x: stride * 3, y: 0))
        wave.closeSubpath()
        ripple.path = wave
    }

    func setMotion(_ enabled: Bool) {
        let active = enabled && fill.bounds.width > 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        tide.isHidden = !active
        ripple.isHidden = !active
        guard active else {
            tide.removeAnimation(forKey: "flow")
            ripple.removeAnimation(forKey: "flow")
            fill.removeAnimation(forKey: "amount")
            return
        }
        for (layer, seconds) in [(tide as CALayer, 2.45), (ripple as CALayer, 3.6)] {
            guard layer.animation(forKey: "flow") == nil else { continue }
            let flow = CABasicAnimation(keyPath: "transform.translation.x")
            flow.fromValue = -stride
            flow.toValue = 0
            flow.duration = seconds
            flow.repeatCount = .infinity
            flow.timingFunction = CAMediaTimingFunction(name: .linear)
            flow.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            layer.add(flow, forKey: "flow")
        }
    }

    func show(_ quota: Limit, for assistant: Assistant, in rect: CGRect, animate: Bool) {
        let samePeriod = previous == assistant && period == quota.id
        let target = rect.width * quota.remaining / 100
        if samePeriod && track.frame == rect && fill.bounds.width == target {
            setMotion(animate)
            return
        }
        let prior = samePeriod ? (fill.presentation() ?? fill).bounds.width : 0
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.setDisableActions(true)
        if track.bounds.size != rect.size {
            setMotion(false)
            shapeFlow(size: rect.size)
        }
        previous = assistant
        period = quota.id
        track.frame = rect
        track.cornerRadius = rect.height / 2
        fill.cornerRadius = track.cornerRadius
        fill.position = CGPoint(x: 0, y: rect.height / 2)
        fill.bounds = CGRect(x: 0, y: 0, width: target, height: rect.height)
        fill.removeAnimation(forKey: "amount")
        setMotion(animate)
        if animate && abs(prior - target) > 0.1 {
            let move = CABasicAnimation(keyPath: "bounds.size.width")
            move.fromValue = prior
            move.toValue = target
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.6, 0.22, 1)
            move.duration = prior == 0 ? 1.1 : 0.56
            fill.add(move, forKey: "amount")
        }
    }
}
