import AppKit
import GlintCore
import ImageIO

extension Assistant {
    @MainActor func icon(size: CGFloat) -> NSImage {
        let workspace = NSWorkspace.shared
        var url = workspace.urlForApplication(withBundleIdentifier: bundleID)
        if self == .chatGPT || self == .codex {
            let shared = workspace.urlForApplication(withBundleIdentifier: Assistant.codex.bundleID)
            let name = self == .chatGPT ? "icon-chatgpt" : "icon-codex-dark-color"
            // Decode at Retina display size instead of retaining a 1024px source per view.
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                             kCGImageSourceThumbnailMaxPixelSize: Int(size * 2)]
            if let app = shared, let resource = Bundle(url: app)?.url(forResource: name, withExtension: "png"),
               let source = CGImageSourceCreateWithURL(resource as CFURL, nil),
               let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: thumbnail, size: NSSize(width: size, height: size))
            }
            url = url ?? shared
        }
        if let url {
            let image = workspace.icon(forFile: url.path)
            image.size = NSSize(width: size, height: size)
            return image
        }
        let fallback = String(rawValue.prefix(1)).lowercased() + ".circle.fill"
        return NSImage(systemSymbolName: fallback, accessibilityDescription: rawValue) ?? NSImage()
    }

    var bundleID: String {
        switch self {
        case .claude: "com.anthropic.claudefordesktop"
        case .chatGPT: "com.openai.chat"
        case .codex: "com.openai.codex"
        case .antigravity: "com.google.antigravity"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .grok: "com.anysphere.sand"
        }
    }

    var tint: NSColor {
        switch self {
        case .claude: .init(srgbRed: 0.91, green: 0.48, blue: 0.33, alpha: 1)
        case .chatGPT: .init(srgbRed: 0.07, green: 0.76, blue: 0.58, alpha: 1)
        case .codex: .init(srgbRed: 0.32, green: 0.49, blue: 1, alpha: 1)
        case .antigravity: .init(srgbRed: 0.26, green: 0.61, blue: 1, alpha: 1)
        case .cursor: .init(srgbRed: 0.72, green: 0.74, blue: 0.76, alpha: 1)
        case .grok: .init(srgbRed: 0.87, green: 0.87, blue: 0.87, alpha: 1)
        }
    }

    var palette: [NSColor] {
        if self == .antigravity {
            return [.systemRed, .systemYellow, .systemGreen, tint]
        }
        let base = tint.usingColorSpace(.sRGB) ?? tint
        func shift(_ delta: CGFloat) -> NSColor {
            NSColor(hue: (base.hueComponent + delta + 1).truncatingRemainder(dividingBy: 1),
                    saturation: base.saturationComponent, brightness: base.brightnessComponent, alpha: 1)
        }
        let spread: CGFloat = self == .codex ? 0.06 : 0.026
        return [shift(-spread), tint, shift(spread)]
    }
}

@MainActor
final class NotchButton: NSButton {
    let effects = EffectView(frame: .zero)
    var effect = NotchEffect.load() { didSet { refresh() } }
    private var useEdge: Bool { effect == .edge || expanded }
    private let edge = EdgeLight()
    let overlay = CALayer()
    let compactOverlay = CALayer()
    private var activity: Activity = .idle
    private(set) var focused: Assistant?
    private var percentage: Int?
    private var showsLimit = false
    var wrapsCamera = false { didSet { needsLayout = true } }
    var glassPanel = false { didSet { refresh() } }
    private var glass: NSView?
    private let panelMask = CAShapeLayer()
    private final class GlassHost: NSView {
        override var isFlipped: Bool { true }
    }
    private let glassHost = GlassHost()
    var panelBackground: NSView { glassHost }
    var displayed: Assistant? { activity == .idle ? preview ?? focused : focused }
    var preview: Assistant? { didSet { refresh() } }
    var headerHeight: CGFloat = 34
    var expanded = false { didSet { refresh() } }
    var alternateAction: (() -> Void)?
    override func rightMouseDown(with event: NSEvent) { alternateAction?() }

    var status: String {
        if activity == .idle, let preview { return "Önizleme · " + preview.groupName }
        if let focused {
            let amount = percentage.map { " · %\($0) kaldı" } ?? ""
            let state = activity == .idle ? "" : " · " + activity.rawValue
            return focused.groupName + state + (showsLimit ? amount : "")
        }
        return "Glint"
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        glassHost.wantsLayer = true
        glassHost.layer?.mask = panelMask
        glassHost.isHidden = true
        wantsLayer = true
        layer?.addSublayer(edge.body)
        layer?.addSublayer(overlay)
        compactOverlay.opacity = 0
        layer?.addSublayer(compactOverlay)
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !useEdge { effects.frame = frame }
        edge.layout(in: bounds)
        if expanded && glassPanel {
            glassHost.frame = frame
            panelMask.frame = bounds
            panelMask.path = EdgeLight.outline(in: bounds)
            glass?.frame = bounds.insetBy(dx: -32, dy: -32)
        }
        overlay.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        updateMotion()
        renderSymbols()
        CATransaction.commit()
    }

    func present(_ service: Assistant?, percentage: Int?, withLimit: Bool, activity: Activity = .idle) {
        guard focused != service || self.percentage != percentage || showsLimit != withLimit || self.activity != activity else { return }
        self.activity = activity
        focused = service
        self.percentage = percentage
        showsLimit = withLimit
        refresh()
    }

    private func updateGlass() {
        glassHost.isHidden = !(expanded && glassPanel)
        if glassHost.isHidden {
            glass?.removeFromSuperview()
            glass = nil
            return
        }
        guard glass == nil else { return }
        let surface: NSView
        if #available(macOS 26.0, *) {
            let pane = NSGlassEffectView()
            pane.style = .regular
            pane.tintColor = NSColor.black.withAlphaComponent(0.46)
            pane.contentView = NSView()
            surface = pane
        } else {
            let pane = NSVisualEffectView()
            pane.material = .hudWindow
            pane.state = .active
            pane.blendingMode = .behindWindow
            surface = pane
        }
        surface.appearance = NSAppearance(named: .darkAqua)
        glassHost.addSubview(surface)
        glass = surface
        needsLayout = true
    }

    @objc func updateMotion() {
        let moving = !expanded && window?.occlusionState.contains(.visible) == true
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        effects.animate(moving && !useEdge)
        edge.animate(moving && useEdge)
        let state: Activity = expanded ? .idle : activity
        (useEdge ? effects.layer : edge.body)?.removeAnimation(forKey: "permission")
        state.applyMotion(to: useEdge ? edge.body : effects.layer, animate: moving)
    }

    private func refresh() {
        let ink = EffectInk(service: displayed?.brand, state: activity)
        updateGlass()
        effects.isHidden = useEdge
        if !useEdge {
            effects.frame = frame
            effects.configure(effect, ink: ink, offset: showsLimit && displayed != nil ? -23 : 0)
        } else {
            effects.clear()
        }
        edge.body.isHidden = !useEdge || (expanded && glassPanel)
        edge.tint(expanded ? .black : ink.color)
        updateMotion()
        setAccessibilityLabel(status)
        toolTip = status
        renderSymbols()
    }

    private func renderSymbols() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        drawHeader(overlay, width: bounds.width, opened: expanded)
    }

    func prepareCompactHeader(width: CGFloat, movingIcon: Bool) {
        compactOverlay.frame = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: headerHeight)
        drawHeader(compactOverlay, width: width, opened: false, movingIcon: movingIcon)
    }

    var compactIconSize: CGFloat { effect == .orb ? 23 : min(28, headerHeight - 6) }

    func compactIconX(width: CGFloat) -> CGFloat {
        wrapsCamera ? 34 : width / 2 - (showsLimit && displayed != nil ? 23 : 0)
    }

    private func drawHeader(_ overlay: CALayer, width: CGFloat, opened: Bool, movingIcon: Bool = false) {
        let side = compactIconSize
        let icon = opened ? nil : displayed?.brand.compactLogo()
        let size = CGSize(width: width, height: headerHeight)
        let camera = wrapsCamera
        let label = !opened && showsLimit && displayed != nil
            ? (percentage.map { "%\($0)" } ?? "—") : nil
        let center = compactIconX(width: width)
        let symbols = NSImage(size: size, flipped: false) { rect in
            let r = rect.midY
            if let icon, !movingIcon {
                let scale = side / max(1, icon.size.width, icon.size.height)
                let width = (icon.size.width * scale).rounded()
                let height = (icon.size.height * scale).rounded()
                let target = CGRect(x: center - width / 2, y: r - height / 2, width: width, height: height)
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.75)
                shadow.shadowBlurRadius = 4
                NSGraphicsContext.saveGraphicsState()
                shadow.set()
                icon.draw(in: target)
                NSGraphicsContext.restoreGraphicsState()
            } else if !opened && !movingIcon {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 0, y: -9))
                for _ in 0..<4 {
                    path.curve(to: NSPoint(x: 9, y: 0), controlPoint1: NSPoint(x: 1.5, y: -3),
                               controlPoint2: NSPoint(x: 3, y: -1.5))
                    path.transform(using: AffineTransform(rotationByDegrees: -90))
                }
                path.close()
                path.transform(using: AffineTransform(translationByX: center, byY: r))
                NSColor.white.setFill()
                path.fill()
                NSBezierPath(ovalIn: NSRect(x: center + 5, y: r + 5, width: 3, height: 3)).fill()
            }
            if let label {
                let shadow = NSShadow()
                shadow.shadowColor = .black
                shadow.shadowBlurRadius = 4
                let style: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: camera ? 12 : 13, weight: .semibold),
                    .foregroundColor: NSColor.white, .shadow: shadow
                ]
                let text = label as NSString
                let width = text.size(withAttributes: style).width
                text.draw(at: CGPoint(x: camera ? rect.maxX - 30 - width / 2 : center + 21, y: r - 8),
                          withAttributes: style)
            }
            guard opened else { return true }
            let tilt: CGFloat = -1.5
            let x = camera ? rect.maxX - 29 : rect.midX
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: x - 3.5, y: r + tilt))
            arrow.line(to: NSPoint(x: x, y: r - tilt))
            arrow.line(to: NSPoint(x: x + 3.5, y: r + tilt))
            arrow.lineWidth = 1.5
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            NSColor.white.withAlphaComponent(0.78).setStroke()
            arrow.stroke()
            return true
        }
        overlay.contentsScale = window?.backingScaleFactor ?? 2
        overlay.contents = symbols.layerContents(forContentsScale: overlay.contentsScale)
    }
}
