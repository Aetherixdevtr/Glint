import AppKit

extension EffectScene {
    private func oscillate(_ layer: CALayer, _ key: String, _ low: CGFloat, _ high: CGFloat,
                           seconds: Double) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = low
        animation.toValue = high
        animation.autoreverses = true
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        motion(layer, animation, seconds: seconds)
    }

    @discardableResult
    private func glow(at center: CGPoint, size: CGSize, opacity: Float) -> CAGradientLayer {
        let light = CAGradientLayer()
        light.type = .radial
        light.bounds.size = size
        light.position = center
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        paint { light.colors = [$0.color.cgColor, $0.clear] }
        light.opacity = opacity
        root.addSublayer(light)
        return light
    }

    func liquid() {
        // Broad, curved internal reflections. No highlight follows the perimeter.
        let pool = glow(at: CGPoint(x: w * 0.45, y: h), size: CGSize(width: w, height: h * 2), opacity: 0.85)
        oscillate(pool, "transform.translation.x", -w * 0.22, w * 0.22, seconds: 3.7)
        for i in 0...1 {
            let pane = CAGradientLayer()
            pane.frame = root.bounds.insetBy(dx: -w * 0.32, dy: 0)
            let width = pane.bounds.width
            pane.startPoint = CGPoint(x: 0.28, y: 0)
            pane.endPoint = CGPoint(x: 0.65, y: 1)
            paint { pane.colors = [$0.clear, $0.color.withAlphaComponent(0.2).cgColor, $0.soft, $0.clear] }
            pane.locations = [0, 0.35, 0.58, 0.86]
            pane.opacity = i == 0 ? 0.55 : 0.36
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: width, y: 0))
            path.addCurve(to: CGPoint(x: 0, y: h * 0.68),
                          control1: CGPoint(x: width * 0.65, y: h * 1.35),
                          control2: CGPoint(x: width * 0.48, y: -h * 0.05))
            path.closeSubpath()
            let shape = CAShapeLayer()
            shape.path = path
            shape.frame = pane.bounds
            pane.mask = shape
            let direction: CGFloat = i == 0 ? 1 : -1
            if i == 1 { pane.transform = CATransform3DMakeRotation(.pi, 0, 0, 1) }
            root.addSublayer(pane)
            oscillate(pane, "position.x", w * (0.5 - direction * 0.23),
                      w * (0.5 + direction * 0.23), seconds: i == 0 ? 4.5 : 3)
        }
    }

    func wave() {
        glow(at: CGPoint(x: w / 2, y: h / 2), size: CGSize(width: w * 0.9, height: h), opacity: 0.28)
        for i in 0..<5 {
            let line = CAShapeLayer()
            line.fillColor = nil
            paint { line.strokeColor = i == 2 ? $0.soft : $0.color.cgColor }
            line.lineWidth = i == 2 ? 1.5 : 0.85
            line.opacity = i == 2 ? 1 : 0.72
            line.contentsScale = 2
            func curve(phase: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for point in 0...80 {
                    let x = CGFloat(point) / 80
                    let envelope = sin(.pi * x)
                    let amplitude = h * 0.33 * envelope * envelope
                    let y = amplitude * sin(x * .pi * 4 + phase + CGFloat(i) * 0.62)
                    let p = CGPoint(x: w * x, y: h / 2 + y)
                    if point == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                return path
            }
            line.path = curve(phase: 0)
            root.addSublayer(line)
            let wave = CAKeyframeAnimation(keyPath: "path")
            wave.values = (0...16).map { curve(phase: .pi * CGFloat($0) / 8) }
            motion(line, wave, seconds: 3.8)
        }
    }

    func particles() {
        glow(at: CGPoint(x: w / 2, y: h / 2), size: CGSize(width: w, height: h * 1.2), opacity: 0.22)
        for i in 0..<26 {
            let dot = CALayer()
            let radius = CGFloat(2 + (i * 7) % 5) / 4
            let y = h * CGFloat(10 + (i * 31) % 80) / 100
            dot.bounds.size = CGSize(width: radius * 2, height: radius * 2)
            dot.cornerRadius = radius
            paint { dot.backgroundColor = i % 3 == 0 ? $0.soft : $0.color.cgColor }
            dot.position = CGPoint(x: w * CGFloat((i * 17) % 26) / 26, y: y)
            dot.opacity = Float(0.36 + 0.1 * Double(i % 7))
            root.addSublayer(dot)
            let trail = CAKeyframeAnimation(keyPath: "position")
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -3, y: y))
            path.addCurve(to: CGPoint(x: w + 3, y: y),
                          control1: CGPoint(x: w * 0.35, y: h - y + 6),
                          control2: CGPoint(x: w * 0.65, y: y - 6))
            trail.path = path
            let duration = 3.7 + Double(i % 6) * 0.86
            trail.timeOffset = duration * Double((i * 17) % 26) / 26
            motion(dot, trail, seconds: duration)
        }
    }

    func neon() {
        // Two colored light trails follow an inset U. No white stroke or closed border.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 13, y: 7))
        path.addArc(tangent1End: CGPoint(x: 13, y: h - 4),
                    tangent2End: CGPoint(x: w / 2, y: h - 4), radius: 12)
        path.addArc(tangent1End: CGPoint(x: w - 13, y: h - 4),
                    tangent2End: CGPoint(x: w - 13, y: 7), radius: 12)
        path.addLine(to: CGPoint(x: w - 13, y: 7))
        for i in 0...1 {
            let tube = CAShapeLayer()
            tube.path = path
            tube.fillColor = nil
            paint { ink in
                tube.strokeColor = ink.color.cgColor
                tube.shadowColor = ink.color.cgColor
            }
            tube.lineCap = .round
            tube.lineWidth = 2
            tube.shadowOffset = .zero
            tube.shadowOpacity = 1
            tube.shadowRadius = 4
            tube.strokeStart = CGFloat(i) * 0.58
            tube.strokeEnd = tube.strokeStart + 0.42
            root.addSublayer(tube)
            let from: CGFloat = i == 0 ? 0 : 0.68
            let to: CGFloat = i == 0 ? 0.18 : 0.5
            oscillate(tube, "strokeStart", from, to, seconds: 2.1)
            oscillate(tube, "strokeEnd", from + 0.32, to + 0.32, seconds: 2.1)
        }
    }

    func breathing() {
        let light = glow(at: CGPoint(x: w / 2, y: h * 0.72),
                         size: CGSize(width: w, height: h * 1.7), opacity: 0.65)
        oscillate(light, "opacity", 0.22, 0.94, seconds: 2.5)
        oscillate(light, "transform.scale", 0.7, 1.2, seconds: 2.5)
    }

    func orb() {
        let center = CGPoint(x: w > 220 ? 34 : w / 2 + offset, y: h / 2)
        let ambient = glow(at: center, size: CGSize(width: 118, height: 45), opacity: 0.6)
        oscillate(ambient, "opacity", 0.28, 0.74, seconds: 2)
        // A luminous corona surrounds the symbol. Its arcs orbit at independent speeds.
        for i in 0..<3 {
            let rotor = CALayer()
            rotor.bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
            rotor.position = center
            let arc = CAShapeLayer()
            let path = CGMutablePath()
            let angle = CGFloat(i) * 2.1
            path.addArc(center: CGPoint(x: 16, y: 16), radius: 13.7 + CGFloat(i) * 1.2,
                        startAngle: angle, endAngle: angle + 4.0, clockwise: false)
            arc.path = path
            paint { ink in
                arc.strokeColor = i == 0 ? ink.soft : ink.palette[i % ink.palette.count]
                arc.shadowColor = ink.color.cgColor
            }
            arc.fillColor = nil
            arc.lineWidth = i == 0 ? 1.8 : 1.1
            arc.lineCap = .round
            arc.shadowOffset = .zero
            arc.shadowRadius = 2
            arc.shadowOpacity = 1
            rotor.addSublayer(arc)
            root.addSublayer(rotor)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = (i == 1 ? -2 : 2) * Double.pi
            motion(rotor, spin, seconds: [3.6, 5.1, 7.2][i])
        }
    }

    func rain() {
        for i in 0..<21 {
            let stream = CAReplicatorLayer()
            let length = 3 + (i * 3) % 5
            stream.instanceCount = length
            stream.instanceTransform = CATransform3DMakeTranslation(0, -4, 0)
            stream.instanceAlphaOffset = -0.92 / Float(length)
            let drop = CALayer()
            drop.frame = CGRect(x: 0, y: 0, width: 1.6, height: 2.8)
            paint { drop.backgroundColor = i % 5 == 0 ? $0.soft : $0.color.cgColor }
            stream.addSublayer(drop)
            stream.position = CGPoint(x: 14 + (w - 28) * CGFloat(i) / 20,
                                      y: h * CGFloat((i * 13) % 21) / 21)
            root.addSublayer(stream)
            let fall = CABasicAnimation(keyPath: "position.y")
            fall.fromValue = -4
            fall.toValue = h + CGFloat(length * 4)
            let duration = 1.4 + Double(i % 7) * 0.22
            fall.timeOffset = duration * Double((i * 13) % 21) / 21
            motion(stream, fall, seconds: duration)
        }
    }
}
