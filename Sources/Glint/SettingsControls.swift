import AppKit

/// Unbordered controls retain AppKit's keyboard, accessibility and pressed states.
@MainActor
final class SettingsButton: NSButton {
    private var hoverArea: NSTrackingArea?
    var fill: NSColor = .clear { didSet { updateFill() } }
    private var hovered = false { didSet { updateFill() } }

    var linkIcon: String?
    var isSelectedLink = false
    var accentIcon = false

    override func draw(_ dirtyRect: NSRect) {
        guard let linkIcon else { super.draw(dirtyRect); return }
        if isSelectedLink {
            let path = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
            NSGradient(starting: PanelTheme.color(0x136E64), ending: PanelTheme.color(0x052A3E))?
                .draw(in: path, angle: 0)
        }
        let tint: NSColor = isSelectedLink || accentIcon || hovered ? PanelTheme.accent : .white
        if let icon = PanelTheme.icon(linkIcon, size: 15) {
            let rect = CGRect(x: 20 - icon.size.width / 2, y: (bounds.height - icon.size.height) / 2,
                              width: icon.size.width, height: icon.size.height)
            NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            icon.draw(in: rect)
            tint.setFill()
            rect.fill(using: .sourceAtop)
            NSGraphicsContext.current?.cgContext.endTransparencyLayer()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: isSelectedLink ? .semibold : .regular),
            .foregroundColor: isHighlighted ? PanelTheme.accent : NSColor.white
        ]
        let height = (title as NSString).size(withAttributes: attrs).height
        (title as NSString).draw(at: NSPoint(x: 42, y: floor((bounds.height - height) / 2)), withAttributes: attrs)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                  owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    private func updateFill() {
        needsDisplay = true
        let highlight = NSColor.white.withAlphaComponent(0.07)
        layer?.backgroundColor = (hovered && isEnabled ? highlight : fill).cgColor
    }
}

/// A still landscape behind the live notch. Drawing scales with the preview bounds.
@MainActor
final class SettingsLandscape: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        let sky = [0x042341, 0x0E6382, 0x59D6CA].map(PanelTheme.color)
        NSGradient(colors: sky)?.draw(in: bounds, angle: 90)
        for i in 0..<80 {
            let x = CGFloat((i * 91 + i*i * 13) % 541) / 541
            let y = CGFloat((i * 37) % 83) / 150
            let d: CGFloat = i % 7 == 0 ? 1.7 : 1
            NSColor.white.withAlphaComponent(0.18 + CGFloat(i % 5) / 10).setFill()
            NSBezierPath(ovalIn: CGRect(x: w * x, y: h * y, width: d, height: d)).fill()
        }
        let moon = CGPoint(x: w * 0.835, y: h * 0.33)
        NSGradient(starting: NSColor.white.withAlphaComponent(0.32), ending: .clear)?
            .draw(fromCenter: moon, radius: 2, toCenter: moon, radius: 44, options: [])
        NSColor(white: 1, alpha: 0.92).setFill()
        NSBezierPath(ovalIn: CGRect(x: moon.x - 8, y: moon.y - 8, width: 16, height: 16)).fill()
        for i in 0..<4 {
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 0, y: h))
            for j in 0...160 {
                let x = CGFloat(j) / 160
                let step = CGFloat(i)
                let slope = sin(x * 7 + step * 2) * 0.095 + cos(x * 16 + step) * 0.04
                let ridge = sin(x * 53 + step) * 0.012 + cos(x * 119 + step) * 0.005
                path.line(to: CGPoint(x: x * w, y: h * (0.62 + step * 0.078 + slope + ridge)))
            }
            path.line(to: CGPoint(x: w, y: h))
            path.close()
            PanelTheme.background.withAlphaComponent(0.33 + CGFloat(i) * 0.19).setFill()
            path.fill()
        }
    }
}
