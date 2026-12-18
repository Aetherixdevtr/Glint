import AppKit
import GlintCore

/// One moving mark bridges the compact indicator and its actual service button.
@MainActor
final class IslandIcon {
    let service: Assistant
    private let button: NSButton
    private let mark = CALayer()
    private let tile = CALayer()
    private let origin: CGPoint
    private let destination: CGPoint
    private let compactScale: CGFloat
    private let camera: Bool

    init?(notch: NotchButton, dashboard: DashboardView, container: NSView, compactWidth: CGFloat) {
        guard let service = notch.displayed, let button = dashboard.button(for: service),
              let image = button.image, let root = container.layer else { return nil }
        self.service = service
        self.button = button
        camera = notch.wrapsCamera
        origin = CGPoint(x: (container.bounds.width - compactWidth) / 2 + notch.compactIconX(width: compactWidth),
                         y: notch.headerHeight / 2)
        destination = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: container)
        compactScale = notch.compactIconSize / 30
        for (layer, artwork) in [(mark, service.brand.compactLogo()), (tile, image)] {
            layer.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
            layer.contentsScale = notch.window?.backingScaleFactor ?? 2
            layer.contentsGravity = .resizeAspect
            layer.contents = artwork.layerContents(forContentsScale: layer.contentsScale)
            root.addSublayer(layer)
        }
        button.alphaValue = 0
    }

    func move(progress: [CGFloat], duration: CFTimeInterval) {
        // Leave the camera wing vertically before moving across the physical cutout.
        let points = progress.map { t in
            let lateral = max(0, (t - 0.4) / 0.6)
            let x = camera ? lateral * lateral * (3 - 2 * lateral) : t
            let y = camera ? 1 - pow(1 - t, 3) : t
            return CGPoint(x: origin.x + (destination.x - origin.x) * x,
                           y: origin.y + (destination.y - origin.y) * y)
        }
        let mix = progress.map { min(1, max(0, ($0 - 0.5) * 2.5)) }
        func animate(_ layer: CALayer, _ key: String, _ values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.duration = duration
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: key)
        }
        for layer in [mark, tile] {
            animate(layer, "position", points)
            animate(layer, "transform.scale", progress.map { compactScale + (1 - compactScale) * $0 })
        }
        animate(mark, "opacity", mix.map { 1 - $0 })
        animate(tile, "opacity", mix)
    }

    func finish() {
        mark.removeFromSuperlayer()
        tile.removeFromSuperlayer()
        button.alphaValue = 1
    }
}
