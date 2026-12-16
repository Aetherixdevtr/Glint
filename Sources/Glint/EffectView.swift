import AppKit
import GlintCore

/// Only the chosen effect is mounted. The outer silhouette is a clip, never a stroke.
@MainActor
final class EffectView: NSView {
    private final class Surface: NSView {
        override var isFlipped: Bool { true }
    }

    private let shape = CAShapeLayer()
    private let sky = CAGradientLayer()
    private let surface = Surface()
    private var glass: NSView?
    private var scene: EffectScene?
    private var selection: NotchEffect?
    private var ink = EffectInk(service: nil, state: .idle)
    private var moving = false
    private var offset: CGFloat = 0

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.mask = shape
        layer?.addSublayer(sky)
        surface.wantsLayer = true
        addSubview(surface)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ effect: NotchEffect, ink: EffectInk, offset: CGFloat) {
        guard selection != effect || self.ink != ink || self.offset != offset else { return }
        self.offset = offset
        selection = effect
        self.ink = ink
        needsLayout = true
    }

    func clear() {
        selection = nil
        scene?.root.removeFromSuperlayer()
        scene = nil
        glass?.removeFromSuperview()
        glass = nil
    }

    override func layout() {
        super.layout()
        guard let selection, bounds.width > 0, bounds.height > 0 else { return }
        let usesGlass = selection == .aurora || selection == .glass
        let backdrop = [NSColor.black.cgColor, ink.color.withAlphaComponent(usesGlass ? 0.28 : 0.08).cgColor]
        if let scene, scene.root.frame == bounds, scene.kind == selection, scene.offset == offset {
            guard scene.ink != ink else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(!moving)
            CATransaction.setAnimationDuration(0.32)
            sky.colors = backdrop
            scene.recolor(ink)
            CATransaction.commit()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        shape.frame = bounds
        shape.path = EdgeLight.outline(in: bounds)
        surface.frame = bounds
        sky.frame = bounds
        sky.colors = backdrop
        layer?.backgroundColor = NSColor.black.cgColor
        if #available(macOS 26.0, *), usesGlass {
            if glass == nil {
                let pane = NSGlassEffectView()
                pane.appearance = NSAppearance(named: .darkAqua)
                pane.style = .clear
                pane.contentView = NSView()
                addSubview(pane, positioned: .below, relativeTo: surface)
                glass = pane
            }
            // All four native specular edges sit outside the mask.
            glass?.frame = bounds.insetBy(dx: -32, dy: -32)
        } else {
            glass?.removeFromSuperview()
            glass = nil
        }
        scene?.root.removeFromSuperlayer()
        let next = EffectScene(kind: selection, ink: ink, bounds: bounds, offset: offset)
        surface.layer?.addSublayer(next.root)
        scene = next
        next.animate(moving)
    }

    func animate(_ enabled: Bool) {
        moving = enabled
        scene?.animate(enabled)
    }
}

@MainActor
final class EffectScene {
    let root = CALayer()
    private(set) var ink: EffectInk
    let kind: NotchEffect
    private var painters: [(EffectInk) -> Void] = []
    let offset: CGFloat
    private var motions: [(CALayer, CAAnimation)] = []
    private var playing = false
    var w: CGFloat { root.bounds.width }
    var h: CGFloat { root.bounds.height }

    // Recolor the mounted scene without regenerating smoke textures or restarting motion.
    func paint(_ apply: @escaping (EffectInk) -> Void) {
        painters.append(apply)
        apply(ink)
    }

    func recolor(_ ink: EffectInk) {
        self.ink = ink
        for apply in painters { apply(ink) }
    }

    init(kind: NotchEffect, ink: EffectInk, bounds: CGRect, offset: CGFloat) {
        self.offset = offset
        self.kind = kind
        self.ink = ink
        root.frame = bounds
        switch kind {
        case .aurora: ribbons(smoke: false)
        case .glass: liquid()
        case .wave: wave()
        case .particles: particles()
        case .neon: neon()
        case .breathing: breathing()
        case .orb: orb()
        case .rain: rain()
        case .smoke: ribbons(smoke: true)
        case .edge: break // EdgeLight also provides the expanded panel background.
        }
        // Keep the icon and chevron legible without outlining the notch.
        let shade = CAGradientLayer()
        shade.frame = bounds
        shade.startPoint = CGPoint(x: 0, y: 0.5)
        shade.endPoint = CGPoint(x: 1, y: 0.5)
        let ink = NSColor.black.withAlphaComponent(0.52).cgColor
        let empty = NSColor.black.withAlphaComponent(0).cgColor
        shade.colors = [ink, ink, empty, empty, ink, ink]
        shade.locations = [0, 0.13, 0.3, 0.7, 0.87, 1]
        root.addSublayer(shade)
    }

    func motion(_ layer: CALayer, _ animation: CAAnimation, seconds: Double) {
        animation.duration = seconds
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
        motions.append((layer, animation))
    }

    func animate(_ enabled: Bool) {
        guard enabled != playing else { return }
        playing = enabled
        for (i, pair) in motions.enumerated() {
            let key = "motion-\(i)"
            if enabled { pair.0.add(pair.1, forKey: key) }
            else { pair.0.removeAnimation(forKey: key) }
        }
    }

    // Keep at most one set of opacity masks across open/close cycles, under 1 MiB.
    private static var lastMasks: (smoke: Bool, images: [CGImage?])?

    private func ribbons(smoke: Bool) {
        if Self.lastMasks?.smoke != smoke {
            Self.lastMasks = (smoke, (0..<3).map { smoke ? Self.cloud($0) : Self.curtain($0) })
        }
        for i in 0..<3 {
            let ribbon = CAGradientLayer()
            ribbon.frame = root.bounds
            ribbon.startPoint = CGPoint(x: 0, y: 0.5)
            ribbon.endPoint = CGPoint(x: 1, y: 0.5)
            paint { ink in
                ribbon.colors = i == 1 ? Array(ink.palette.reversed()) : ink.palette
            }
            ribbon.opacity = smoke ? 0.78 : 1
            let mask = CALayer()
            mask.contents = Self.lastMasks?.images[i]
            mask.frame = root.bounds.insetBy(dx: -w * 0.28, dy: -h * 0.25)
            ribbon.mask = mask
            root.addSublayer(ribbon)
            let direction: CGFloat = i == 1 ? -1 : 1
            let flow = CAKeyframeAnimation(keyPath: "transform")
            flow.values = (0...24).map { step in
                let phase = Double(step) * .pi / 12 + Double(i) * 1.6
                let x = direction * 38 * cos(phase)
                let y = 2.7 * sin(phase)
                return CATransform3DRotate(CATransform3DMakeTranslation(x, y, 0),
                                           0.034 * sin(phase * 2), 0, 0, 1)
            }
            motion(mask, flow, seconds: [13, 10, 8][i])
        }
    }

    private static func cloud(_ index: Int) -> CGImage? {
        let width = SmokeTexture.width, height = SmokeTexture.height
        var rgba = Data(count: width * height * 4)
        for (offset, alpha) in SmokeTexture.pixels(seed: index + 1).enumerated() {
            rgba[4 * offset + 3] = alpha
        }
        return image(rgba, width: width, height: height)
    }

    // Generate just three small opacity maps when Aurora is selected. Each arc has a bright
    // narrow lip, a long luminous falloff above it and a short one below.
    private static func curtain(_ index: Int) -> CGImage? {
        let width = 640, height = 112
        var rgba = Data(count: width * height * 4)
        let falloff: Double = [0.24, 0.16, 0.13][index]
        for col in 0..<width {
            let x = Double(col) / Double(width)
            let phase = x * 10.5 + Double(index) * 2.13
            let y = 0.44 + Double(index) * 0.09 + 0.14 * sin(phase) + 0.043 * cos(phase * 2.2)
            let threads = 0.93 + 0.045 * sin(322 * x) + 0.025 * sin(661 * x)
            let energy = (0.72 + 0.24 * cos(phase * 1.65)) * threads
            for row in 0..<height {
                let d = Double(row) / Double(height) - y
                let veil = exp(-abs(d) / (d < 0 ? falloff : 0.032))
                let lip = exp(-abs(d) / 0.012)
                let alpha = (0.74 * veil + 0.26 * lip) * energy
                rgba[(row * width + col) * 4 + 3] = UInt8(clamping: Int(alpha * 255))
            }
        }
        return image(rgba, width: width, height: height)
    }

    private static func image(_ rgba: Data, width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: rgba as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
