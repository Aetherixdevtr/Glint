import AppKit

/// A narrow specular highlight rides the bottom edge. Only its transform animates.
@MainActor
final class EdgeLight {
    let body = CALayer()
    private let silhouette = CAShapeLayer()
    private let rim = CAGradientLayer()
    private let glint = CAGradientLayer()
    private let reflection = CAGradientLayer()
    private let light = CALayer()

    init() {
        body.backgroundColor = NSColor.black.cgColor
        body.mask = silhouette
        body.addSublayer(rim)
        body.addSublayer(light)
        light.addSublayer(reflection)
        light.addSublayer(glint)
        for band in [rim, glint] {
            band.startPoint = CGPoint(x: 0, y: 0.5)
            band.endPoint = CGPoint(x: 1, y: 0.5)
        }
        reflection.type = .radial
        reflection.startPoint = CGPoint(x: 0.5, y: 1)
        reflection.endPoint = CGPoint(x: 1, y: 0)
    }

    func tint(_ color: NSColor) {
        let clear = color.withAlphaComponent(0).cgColor
        let lit = color.cgColor
        let core = color.cgColor
        rim.colors = [clear, lit, lit, clear]
        rim.locations = [0, 0.22, 0.78, 1]
        rim.opacity = 0.65
        glint.colors = [clear, lit, core, lit, clear]
        glint.locations = [0, 0.37, 0.5, 0.63, 1]
        reflection.colors = [color.withAlphaComponent(0.46).cgColor, clear]
    }

    static func outline(in bounds: CGRect) -> CGPath {
        let w = bounds.width, h = bounds.height
        // Concave shoulders run flush into the bezel, with rounded lower corners.
        let outline = CGMutablePath()
        outline.move(to: .zero)
        outline.addLine(to: CGPoint(x: w, y: 0))
        outline.addCurve(to: CGPoint(x: w - 9, y: 10), control1: CGPoint(x: w - 7, y: 0),
                         control2: CGPoint(x: w - 9, y: 3))
        outline.addArc(tangent1End: CGPoint(x: w - 9, y: h),
                       tangent2End: CGPoint(x: w / 2, y: h), radius: 15)
        outline.addArc(tangent1End: CGPoint(x: 9, y: h), tangent2End: CGPoint(x: 9, y: 10), radius: 15)
        outline.addLine(to: CGPoint(x: 9, y: 10))
        outline.addCurve(to: .zero, control1: CGPoint(x: 9, y: 3), control2: CGPoint(x: 7, y: 0))
        outline.closeSubpath()
        return outline
    }

    func layout(in bounds: CGRect) {
        guard bounds.width > 0 else { return }
        body.frame = bounds
        silhouette.frame = bounds
        let w = bounds.width, h = bounds.height
        silhouette.path = Self.outline(in: bounds)
        rim.frame = CGRect(x: 10, y: h - 3.5, width: w - 20, height: 1.5)
        light.frame = CGRect(x: (w - 112) / 2, y: h - 20, width: 112, height: 18)
        reflection.frame = light.bounds
        glint.frame = CGRect(x: 8, y: 16, width: 96, height: 2)
    }

    func animate(_ enabled: Bool) {
        let span = max(0, body.bounds.width / 2 - 39)
        guard enabled && span > 0 else {
            light.removeAnimation(forKey: "sweep")
            return
        }
        if let prior = light.animation(forKey: "sweep") as? CABasicAnimation,
           prior.toValue as? CGFloat == span { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = -span
        animation.toValue = span
        animation.duration = 2.7
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
        light.add(animation, forKey: "sweep")
    }
}
