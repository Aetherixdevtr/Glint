import AppKit

/// Crop the glass rim so the provider row has the same borderless finish as the notch.
@MainActor
final class ServiceTray: NSView {
    private let glass: NSView
    private let tint = CAGradientLayer()
    private let selection = CALayer()
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        if #available(macOS 26.0, *) {
            let view = NSGlassEffectView()
            view.style = .clear
            view.contentView = NSView()
            glass = view
        } else {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            view.state = .active
            glass = view
        }
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 21
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        glass.appearance = NSAppearance(named: .darkAqua)
        glass.frame = bounds.insetBy(dx: -22, dy: -22)
        addSubview(glass)
        let content = NSView(frame: bounds)
        content.wantsLayer = true
        addSubview(content)
        tint.frame = bounds
        tint.startPoint = .zero
        tint.endPoint = CGPoint(x: 1, y: 1)
        content.layer?.addSublayer(tint)
        selection.cornerRadius = 16
        selection.cornerCurve = .continuous
        content.layer?.addSublayer(selection)
    }

    required init?(coder: NSCoder) { nil }

    func select(_ rect: CGRect, color: NSColor, animate: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animate || selection.bounds.isEmpty)
        CATransaction.setAnimationDuration(0.26)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.24, 1))
        tint.colors = [color.withAlphaComponent(0.17).cgColor, NSColor.black.withAlphaComponent(0.34).cgColor,
                       color.withAlphaComponent(0.08).cgColor]
        selection.backgroundColor = color.withAlphaComponent(0.4).cgColor
        selection.frame = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
        CATransaction.commit()
    }
}
