import AppKit

@MainActor
class PanelCanvas: NSView {
    override var isFlipped: Bool { true }

    @discardableResult
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
             color: NSColor, radius: CGFloat = 14) -> PanelCanvas {
        let box = PanelCanvas(frame: CGRect(x: x, y: y, width: w, height: h))
        box.wantsLayer = true
        box.layer?.backgroundColor = color.cgColor
        box.layer?.cornerRadius = radius
        box.layer?.cornerCurve = .continuous
        addSubview(box)
        return box
    }

    func rule(_ y: CGFloat, inset: CGFloat = 0) {
        box(inset, y, bounds.width - inset, 1, color: PanelTheme.line, radius: 0)
    }

    func symbol(_ name: String, in rect: CGRect, size: CGFloat, color: NSColor) {
        let view = NSImageView(frame: rect)
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.symbolConfiguration = .init(pointSize: size, weight: .medium)
        view.contentTintColor = color
        view.setAccessibilityElement(false)
        addSubview(view)
    }

    @discardableResult
    func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
              _ weight: NSFont.Weight = .regular, _ color: NSColor = .white) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.sizeToFit()
        label.setFrameOrigin(CGPoint(x: x, y: y))
        addSubview(label)
        return label
    }
}

@MainActor
enum PanelTheme {
    static let size = CGSize(width: 1000, height: 624)
    static let contentX: CGFloat = 186
    static let inset: CGFloat = 10
    static let gap: CGFloat = 8
    static let accent = color(0x62F4DA)
    static let secondary = color(0xC2D3EB)
    static let muted = color(0x93A8C4)
    static let background = color(0x030F20)
    static let surface = color(0x0C1D33)
    static let control = color(0x1B334F)
    static let selection = color(0x0B504F)
    static let line = color(0x8CAECF).withAlphaComponent(0.16)

    static func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    static func icon(_ symbol: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
    }
}

@MainActor
final class PanelBackground: PanelCanvas {
    override func draw(_ dirtyRect: NSRect) {
        let colors = [PanelTheme.background, PanelTheme.color(0x081B32), PanelTheme.color(0x041329)]
        NSGradient(colors: colors)?.draw(in: bounds, angle: 25)
        let sidebar = CGRect(x: 0, y: 0, width: PanelTheme.contentX - 8, height: bounds.height)
        NSGradient(starting: PanelTheme.color(0x050F1F), ending: PanelTheme.color(0x031025))?
            .draw(in: sidebar, angle: 90)
    }
}
