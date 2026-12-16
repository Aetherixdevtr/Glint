import CoreGraphics

public struct PanelMetrics {
    public let size: CGSize
    public let tray: CGRect
    public let count: Int
    public var footer: CGFloat { size.height - 48 }
    public var inset: CGFloat { 27 }
    public var lineWidth: CGFloat { size.width - 2 * inset }

    public init(providers: Int, rows: Int) {
        count = max(0, providers)
        let width = CGFloat(max(296, 244 + 22 * count, 54 * count + 64))
        let height: CGFloat = count == 0 ? 142 : (rows > 1 ? 257 : 204)
        size = CGSize(width: width, height: height)
        let trayWidth = min(width - 46, CGFloat(count * 54 + 8))
        tray = CGRect(x: (width - trayWidth) / 2, y: 2, width: trayWidth, height: 50)
    }

    public func button(at index: Int) -> CGRect {
        let slot = (tray.width - 8) / CGFloat(max(1, count))
        return CGRect(x: (tray.minX + 4 + (CGFloat(index) + 0.5) * slot - 23).rounded(),
                      y: 6, width: 46, height: 42)
    }

    public func track(at index: Int) -> CGRect {
        CGRect(x: inset, y: CGFloat(132 + 53 * index), width: lineWidth, height: 10)
    }
}
