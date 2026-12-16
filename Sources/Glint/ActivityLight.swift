import AppKit
import GlintCore

extension Activity {
    func color(brand: NSColor) -> NSColor {
        switch self {
        case .idle: brand
        case .working: brand.blended(withFraction: 0.16, of: .white) ?? brand
        case .waiting: NSColor(srgbRed: 1, green: 0.48, blue: 0.045, alpha: 1)
        case .done: NSColor(srgbRed: 0.10, green: 0.98, blue: 0.43, alpha: 1)
        case .failed: NSColor(srgbRed: 1, green: 0.13, blue: 0.17, alpha: 1)
        }
    }

    @MainActor func applyMotion(to effect: CALayer?, animate: Bool) {
        guard let effect, let parent = effect.superlayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // Keep the phase of the existing animation when the playback rate changes.
        let speed: Float = self == .working ? 1.85 : self == .idle ? 0.8 : 1.25
        if effect.speed != speed {
            let now = parent.convertTime(CACurrentMediaTime(), from: nil)
            let local = effect.convertTime(now, from: parent)
            effect.beginTime = now
            effect.timeOffset = local
            effect.speed = speed
        }
        guard animate && self == .waiting else {
            effect.removeAnimation(forKey: "permission")
            return
        }
        guard effect.animation(forKey: "permission") == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.53
        pulse.toValue = 1
        pulse.duration = 0.94
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        effect.add(pulse, forKey: "permission")
    }
}

/// All the layers in a scene share one palette, including multicolor effects.
struct EffectInk: Equatable {
    let color: NSColor
    let palette: [CGColor]
    var clear: CGColor { color.withAlphaComponent(0).cgColor }
    var soft: CGColor { (color.blended(withFraction: 0.36, of: .white) ?? color).cgColor }

    init(service: Assistant?, state: Activity) {
        let brand = service?.tint ?? NSColor(srgbRed: 0.57, green: 0.32, blue: 1, alpha: 1)
        let base = state.color(brand: brand)
        color = base
        if let service, state == .idle || state == .working {
            palette = service.palette.map { state.color(brand: $0).cgColor }
        } else {
            palette = [(base.blended(withFraction: 0.2, of: .black) ?? base).cgColor,
                       base.cgColor, (base.blended(withFraction: 0.22, of: .white) ?? base).cgColor]
        }
    }
}
