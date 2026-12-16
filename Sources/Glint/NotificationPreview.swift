import AppKit

/// Static artwork for the notification sample. No display link or background animation.
@MainActor
final class NotificationPreview: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        }
        NSGradient(colors: [color(0.055, 0.05, 0.16), color(0.20, 0.15, 0.48),
                            color(0.36, 0.21, 0.67)])?.draw(in: bounds, angle: 15)
        func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hue: NSColor) {
            let point = CGPoint(x: x * w, y: y * h)
            NSGradient(starting: hue, ending: hue.withAlphaComponent(0))?
                .draw(fromCenter: point, radius: 0, toCenter: point, radius: radius, options: [])
        }
        glow(0.88, 0.05, 220, color(0.84, 0.52, 1))
        glow(0.03, 0.90, 240, color(0.25, 0.42, 0.95))
        // Layer the folds from back to front, tapering the highlight along each crest.
        func fold(_ points: (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat), _ shades: [NSColor], _ angle: CGFloat) {
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 0, y: h * points.0))
            path.curve(to: CGPoint(x: w, y: h * points.5),
                       controlPoint1: CGPoint(x: w * points.1, y: h * points.2),
                       controlPoint2: CGPoint(x: w * points.3, y: h * points.4))
            let crest = NSBezierPath()
            crest.append(path)
            path.line(to: CGPoint(x: w, y: h))
            path.line(to: CGPoint(x: 0, y: h))
            path.close()
            NSGradient(colors: shades)?.draw(in: path, angle: angle)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            for (blur, opacity) in [(30.0, 0.55), (9.0, 0.45), (2.0, 0.35)] {
                let light = NSShadow()
                light.shadowOffset = .zero
                light.shadowColor = color(0.77, 0.74, 1).withAlphaComponent(opacity)
                light.shadowBlurRadius = blur
                light.set()
                crest.lineWidth = blur * 0.32
                color(0.75, 0.72, 1).withAlphaComponent(0.13).setStroke()
                crest.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        fold((0.57, 0.32, -0.62, 0.58, 1.18, 0.17),
             [color(0.57, 0.67, 1), color(0.27, 0.25, 0.68), color(0.08, 0.05, 0.28)], 68)
        fold((0.80, 0.44, 1.57, 0.60, -0.43, 0.10),
             [color(0.14, 0.08, 0.42), color(0.51, 0.32, 0.91), color(0.93, 0.76, 1)], 230)
        fold((0.39, 0.31, -0.09, 0.42, 1.75, 1.21),
             [color(0.075, 0.055, 0.24), color(0.26, 0.27, 0.72), color(0.57, 0.77, 1)], 260)
        fold((1.20, 0.50, 1.08, 0.62, 0.01, 0.48),
             [color(0.62, 0.49, 1), color(0.32, 0.21, 0.71), color(0.09, 0.06, 0.31)], 75)
        fold((0.68, 0.28, 0.27, 0.41, 1.69, 1.25),
             [color(0.35, 0.48, 0.97), color(0.14, 0.17, 0.53), color(0.065, 0.05, 0.23)], 110)
        glow(0.13, 0.37, 110, color(0.41, 0.65, 1).withAlphaComponent(0.46))
        glow(0.88, 0.13, 126, color(0.92, 0.60, 1).withAlphaComponent(0.57))
        glow(0.6, 1.15, 175, color(0.17, 0.07, 0.43).withAlphaComponent(0.76))
    }
}
