import AppKit

enum PanelScene: CaseIterable {
    case aurora, summit, coast

    var title: String {
        switch self {
        case .aurora: "Kayıtlı düzenler"
        case .summit: "Çoklu ekran"
        case .coast: "Otomatik yerleşim"
        }
    }

    var icon: String {
        switch self {
        case .aurora: "square.stack.3d.up"
        case .summit: "display.2"
        case .coast: "rectangle.3.group"
        }
    }
}

/// Static illustrations of planned layouts. No window enumeration or screen capture.
@MainActor
final class PanelArtwork: PanelCanvas {
    var scene: PanelScene = .aurora
    private let artboard = CGRect(x: 0, y: 0, width: 260, height: 162)

    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).addClip()
        let key = scene.title as NSString
        if let image = Self.previews.object(forKey: key) ?? makePreview() {
            image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            NSGraphicsContext.current?.cgContext.scaleBy(x: bounds.width / artboard.width, y: bounds.height / artboard.height)
            paint()
        }
    }

    // One 2x rendition per static scene, reclaimable under memory pressure.
    private static let previews: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = PanelScene.allCases.count
        cache.totalCostLimit = 2 * 1024 * 1024
        return cache
    }()

    private func makePreview() -> NSImage? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: Int(artboard.width) * 2, pixelsHigh: Int(artboard.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = artboard.size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.translateBy(x: 0, y: artboard.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: artboard.size)
        image.addRepresentation(bitmap)
        Self.previews.setObject(image, forKey: scene.title as NSString, cost: bitmap.bytesPerRow * bitmap.pixelsHigh)
        return image
    }

    private func paint() {
        landscape(scene)
        switch scene {
        case .aurora:
            windowIllustration(CGRect(x: 11, y: 47, width: 130, height: 103), sidebar: true) { editor in
                code(in: editor, colors: [0xF49EC9, 0xDBE8FF, 0x80CFFB, 0xFAB180])
            }
            windowIllustration(CGRect(x: 150, y: 72, width: 69, height: 76)) { terminal in
                code(in: terminal, colors: [0xDEEDFF, 0x71E5B5, 0x659CDD])
            }
        case .summit:
            windowIllustration(CGRect(x: 10, y: 48, width: 158, height: 101), sidebar: true) { editor in
                gradient(editor, [0x112B4B, 0x0C8592], radius: 4)
                let wave = NSBezierPath()
                wave.move(to: CGPoint(x: editor.minX, y: 105))
                wave.curve(to: CGPoint(x: 104, y: 101), controlPoint1: CGPoint(x: 71, y: 78), controlPoint2: CGPoint(x: 82, y: 121))
                wave.curve(to: CGPoint(x: editor.maxX, y: 91), controlPoint1: CGPoint(x: 126, y: 75), controlPoint2: CGPoint(x: 135, y: 78))
                wave.line(to: CGPoint(x: editor.maxX, y: 117))
                wave.line(to: CGPoint(x: editor.minX, y: 117))
                wave.close()
                NSGradient(starting: PanelTheme.accent, ending: PanelTheme.color(0x00707D))?.draw(in: wave, angle: -30)
                for (i, shade) in [0x0ECFAF, 0x009ACA, 0x2C65CB].enumerated() {
                    gradient(CGRect(x: editor.minX + CGFloat(i * 34), y: 123, width: 30, height: 16), [shade, 0x12366A], radius: 3)
                }
            }
            windowIllustration(CGRect(x: 180, y: 73, width: 66, height: 75)) { rect in
                for i in 0..<4 {
                    let rail = CGRect(x: rect.minX, y: rect.minY + CGFloat(12 * i), width: rect.width, height: 5)
                    gradient(rail, [0x34506A, 0x21364F], radius: 2)
                    gradient(CGRect(x: rail.minX, y: rail.minY, width: 12 + CGFloat(i * 8), height: 5),
                             [0x7BC9F4, i == 2 ? 0x49FCDC : 0x547C9E], radius: 2)
                }
            }
        case .coast:
            windowIllustration(CGRect(x: 15, y: 44, width: 141, height: 81)) { picture(.summit, in: $0) }
            windowIllustration(CGRect(x: 109, y: 80, width: 134, height: 71)) { picture(.aurora, in: $0) }
        }
    }

    private func gradient(_ rect: CGRect, _ colors: [Int], radius: CGFloat = 0) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGradient(colors: colors.map(PanelTheme.color))?.draw(in: path, angle: 90)
    }

    private func glow(_ center: CGPoint, radius: CGFloat, color: NSColor) {
        NSGradient(starting: color, ending: color.withAlphaComponent(0))?.draw(
            fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
    }

    private func polygon(_ points: [CGPoint], _ color: Int) {
        let path = NSBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() { path.line(to: point) }
        path.close()
        PanelTheme.color(color).setFill()
        path.fill()
    }

    private func landscape(_ style: PanelScene) {
        gradient(artboard, [0x001D3E, 0x1264A0, 0x063260, 0x001E3C])
        for i in 0..<155 {
            let x = CGFloat((i * 83) % 257), y = CGFloat((i * i * 43 + 9) % 79)
            let size: CGFloat = i % 7 == 0 ? 1 : 0.5
            NSColor.white.withAlphaComponent(CGFloat(2 + i % 6) / 12).setFill()
            CGRect(x: x, y: y, width: size, height: size).fill()
        }
        if style == .coast { coastline(); return }
        if style == .aurora {
            let green = PanelTheme.color(0x05F7C8)
            let curtain = NSGradient(colors: [green.withAlphaComponent(0), green.withAlphaComponent(0.11),
                                              green.withAlphaComponent(0.7), green.withAlphaComponent(0)])
            // Vary the ray lengths above a continuous luminous edge.
            for i in 0..<260 {
                let x = CGFloat(i)
                let edge = 0.2 * x + 6 * sin(x / 44) + 4
                let height = 31 + 8 * cos(x / 16) + 2 * sin(x / 2.8)
                let y = edge - height * 0.72
                curtain?.draw(in: CGRect(x: x, y: y, width: 1, height: height), angle: 90)
                let upper = y - 39 + x * 0.09
                curtain?.draw(in: CGRect(x: x, y: upper, width: 1, height: height), angle: 90)
            }
            glow(CGPoint(x: 151, y: 20), radius: 49, color: green.withAlphaComponent(0.48))
        }
        for level in 0...2 {
            let altitude = CGFloat((style == .aurora ? 54 : 32) + level * 24)
            let phase = CGFloat(level * 4)
            var ridge: [CGPoint] = []
            for i in 0...130 {
                let x = CGFloat(i * 2)
                let summit = 11 * cos(x / 42 + phase) + 7 * sin(x / 10 + phase)
                let detail = 3 * cos(x / 3) + 1.5 * sin(x * 23)
                ridge.append(CGPoint(x: x, y: altitude + summit + detail))
            }
            let shadow = [0x12395D, 0x082F54, 0x031E39][level]
            polygon(ridge + [CGPoint(x: 260, y: 162), CGPoint(x: 0, y: 162)], shadow)
            for i in 1..<ridge.count where ridge[i - 1].y < ridge[i].y {
                let point = ridge[i]
                let base = CGPoint(x: point.x + CGFloat(i % 21), y: point.y + CGFloat(7 + i % 19))
                polygon([ridge[i-1], point, base], [0x70AAD0, 0x14568B, 0x0B3B67][level])
            }
        }
        if style == .summit {
            glow(CGPoint(x: 182, y: 68), radius: 64, color: PanelTheme.color(0x89BBD8).withAlphaComponent(0.67))
        } else {
            for i in 0..<48 {
                let x = CGFloat(i * 13 % 266), y = CGFloat(65 + i * 37 % 66)
                for j in 0...4 {
                    let width = CGFloat(j + 2), top = y + CGFloat(j * 4)
                    polygon([CGPoint(x: x, y: top), CGPoint(x: x + width, y: top + 10),
                             CGPoint(x: x - width, y: top + 10)], 0x00142A)
                }
            }
        }
    }

    private func coastline() {
        let moon = CGPoint(x: 88, y: 22)
        glow(moon, radius: 30, color: PanelTheme.color(0x95D2FF))
        NSColor.white.withAlphaComponent(0.82).setFill()
        NSBezierPath(ovalIn: CGRect(x: moon.x - 7, y: moon.y - 7, width: 14, height: 14)).fill()
        gradient(CGRect(x: 0, y: 72, width: 260, height: 90), [0x4C93BC, 0x064F80, 0x022143])
        for i in 0..<260 {
            let x = CGFloat(i * 67 % 257), y = CGFloat(73 + i * i * 11 % 83)
            NSColor.white.withAlphaComponent(abs(x - moon.x) < 20 ? 0.32 : 0.09).setFill()
            CGRect(x: x, y: y, width: CGFloat(i % 17), height: 0.5).fill()
        }
        var cliff = [CGPoint(x: 148, y: 83)]
        for i in 0...56 {
            let x = CGFloat(i * 2)
            cliff.append(CGPoint(x: x + 148, y: 83 - x * 0.4 + 6 * sin(x / 10) + 1.8 * cos(x * 9)))
        }
        polygon(cliff + [CGPoint(x: 260, y: 87)], 0x021C36)
        gradient(CGRect(x: 224, y: 33, width: 5, height: 30), [0xBCD4EE, 0x06213B])
        let beam = CGPoint(x: 226, y: 32)
        glow(beam, radius: 17, color: PanelTheme.color(0xFFAB54))
        gradient(CGRect(x: 223, y: 31, width: 7, height: 3), [0xFFFBDF, 0xFEC56D])
    }

    private func picture(_ style: PanelScene, in rect: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).addClip()
        NSGraphicsContext.current?.cgContext.translateBy(x: rect.minX, y: rect.minY)
        NSGraphicsContext.current?.cgContext.scaleBy(x: rect.width / artboard.width, y: rect.height / artboard.height)
        landscape(style)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func windowIllustration(_ rect: CGRect, sidebar: Bool = false, content: (CGRect) -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = CGSize(width: 0, height: -4)
        shadow.shadowColor = .black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 8
        shadow.set()
        PanelTheme.background.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        NSGraphicsContext.restoreGraphicsState()
        gradient(rect, [0x2A475E, 0x192C40, 0x0A1525], radius: 6)
        let body = rect.insetBy(dx: 1, dy: 1).divided(atDistance: 13, from: .minYEdge).remainder
        gradient(body, [0x0A1D30, 0x081424], radius: 5)
        for (index, color) in [0xFF7267, 0xFFCA64, 0x53D791].enumerated() {
            PanelTheme.color(color).setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.minX + 5 + CGFloat(index * 6), y: rect.minY + 5, width: 4, height: 4)).fill()
        }
        if sidebar {
            gradient(CGRect(x: body.minX, y: body.minY, width: 38, height: body.height), [0x253A50, 0x112132], radius: 4)
            for i in 0...6 {
                let y = body.minY + 7 + CGFloat(i * 9)
                gradient(CGRect(x: body.minX + 5, y: y, width: 5, height: 4), [0x68AECF, 0x2867A5], radius: 1)
                gradient(CGRect(x: body.minX + 12, y: y, width: CGFloat(11 + (i * 7) % 11), height: 3),
                         [0x5C7491, 0x3D5473], radius: 1)
            }
        }
        let left = body.minX + (sidebar ? 45 : 5)
        content(CGRect(x: left, y: body.minY + 5, width: body.maxX - left - 5, height: body.height - 10))
    }

    private func code(in rect: CGRect, colors: [Int]) {
        for i in 0..<Int(rect.height / 8) {
            let shade = colors[i % colors.count]
            let x = rect.minX + CGFloat((i % 4) * 3)
            let y = rect.minY + CGFloat(i * 8) + 3
            gradient(CGRect(x: x, y: y, width: 10, height: 2), [shade, shade], radius: 1)
            gradient(CGRect(x: x + 13, y: y, width: CGFloat(7 + i * 13 % 26), height: 2),
                     [0xB4CCE2, 0x769CBE], radius: 1)
        }
    }
}
