import AppKit
import GlintCore

extension Assistant {
    /// Keep the original app tiles in the picker and use a transparent mark over the notch effect.
    @MainActor func compactLogo() -> NSImage {
        if let cached = Self.marks[self] { return cached }
        let icon = icon(size: 128)
        let mark = icon.isTemplate ? icon : extractMark(from: icon) ?? icon
        Self.marks[self] = mark
        return mark
    }

    @MainActor private static var marks: [Assistant: NSImage] = [:]

    @MainActor private func extractMark(from image: NSImage) -> NSImage? {
        let side = 128
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let inset = self == .grok ? 12 : 20
        let roundMark = self != .grok && self != .antigravity
        let white = self == .claude || self == .chatGPT
        var left = side, top = side, right = 0, bottom = 0
        for y in 0..<side {
            for x in 0..<side {
                let p = pixels.advanced(by: (y * side + x) * 4)
                let r = Int(p[0]), g = Int(p[1]), b = Int(p[2])
                let high = max(r, g, b), low = min(r, g, b)
                let alpha: Int
                let dx = x - side / 2, dy = y - side / 2
                if min(x, y, side - 1 - x, side - 1 - y) < inset
                    || (roundMark && dx * dx + dy * dy > 43 * 43) {
                    // Skip the outer bevel and drop shadow of macOS app tiles.
                    alpha = 0
                } else {
                    switch self {
                    case .codex: alpha = (b - 72) * 2
                    case .antigravity: alpha = (202 - low) * 4
                    case .cursor: alpha = (high - 38) * 6
                    case .grok: alpha = (low - 80) * 2
                    case .claude: alpha = (b - 125) * 2
                    case .chatGPT: alpha = (221 - high) * 2
                    }
                }
                let coverage = min(Int(p[3]), max(0, alpha))
                for channel in 0..<3 {
                    p[channel] = white ? UInt8(coverage) : UInt8(Int(p[channel]) * coverage / 255)
                }
                p[3] = UInt8(coverage)
                if coverage > 64 {
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
        }
        guard right > left, bottom > top else { return nil }
        let crop = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        guard let result = context.makeImage()?.cropping(to: crop) else { return nil }
        return NSImage(cgImage: result, size: crop.size)
    }
}
