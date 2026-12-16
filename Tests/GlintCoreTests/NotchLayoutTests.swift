import CoreGraphics
import Testing
import GlintCore

struct NotchLayoutTests {
    @Test func wrapsActualCameraGapOnOffsetScreen() {
        let screen = CGRect(x: -1512, y: 180, width: 1512, height: 982)
        let left = CGRect(x: -1512, y: 1130, width: 650, height: 32)
        let right = CGRect(x: -665, y: 1130, width: 665, height: 32)
        let layout = NotchLayout(screen: screen, safeTop: 32, leftArea: left, rightArea: right)
        #expect(layout.wrapsCamera)
        #expect(layout.frame.maxY == screen.maxY)
        #expect(layout.frame.minX + NotchLayout.wing == left.maxX)
        #expect(layout.frame.maxX - NotchLayout.wing == right.minX)
        #expect(layout.frame.minY <= left.minY)
    }

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 1920, height: 1080),
        CGRect(x: 1200, y: -900, width: 1600, height: 900),
        CGRect(x: -1441, y: 250, width: 1441, height: 900)
    ])
    func touchesDisplayEdgeOnExternalScreens(screen: CGRect) {
        let layout = NotchLayout(screen: screen, safeTop: 0, leftArea: nil, rightArea: nil)
        #expect(!layout.wrapsCamera)
        #expect(abs(layout.frame.midX - screen.midX) <= 0.5)
        #expect(layout.frame.maxY == screen.maxY)
        #expect(screen.contains(layout.frame))
    }

    @Test func missingOrOverlappingAreasFallBackToCenteredNotch() {
        let screen = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let area = CGRect(x: 0, y: 738, width: 550, height: 30)
        for right in [nil, area] {
            let layout = NotchLayout(screen: screen, safeTop: 30, leftArea: area, rightArea: right)
            #expect(!layout.wrapsCamera)
            #expect(layout.frame.maxY == screen.maxY)
            #expect(layout.frame.midX == screen.midX)
        }
    }
}
