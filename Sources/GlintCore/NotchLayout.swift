import CoreGraphics

/// In global AppKit points. The menu bar and side Dock never shift the top anchor.
public struct NotchLayout {
    public let frame: CGRect
    public let wrapsCamera: Bool
    public static let wing: CGFloat = 54

    public init(screen: CGRect, safeTop: CGFloat, leftArea: CGRect?, rightArea: CGRect?) {
        if safeTop > 0, let leftArea, let rightArea,
           leftArea.width >= Self.wing, rightArea.width >= Self.wing,
           rightArea.minX > leftArea.maxX,
           leftArea.maxX >= screen.minX + Self.wing,
           rightArea.minX <= screen.maxX - Self.wing {
            let height = max(34, safeTop + 4)
            frame = CGRect(x: leftArea.maxX - Self.wing, y: screen.maxY - height,
                           width: rightArea.minX - leftArea.maxX + 2 * Self.wing,
                           height: height)
            wrapsCamera = true
        } else {
            let width = min(192, screen.width)
            frame = CGRect(x: (screen.midX - width / 2).rounded(.down), y: screen.maxY - 34,
                           width: width, height: 34)
            wrapsCamera = false
        }
    }
}
