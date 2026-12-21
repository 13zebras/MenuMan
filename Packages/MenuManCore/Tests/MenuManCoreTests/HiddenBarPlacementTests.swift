import CoreGraphics
import MenuManCore
import Testing

struct HiddenBarPlacementTests {
    @Test
    func `the list drops from the icon below the notch even with an auto-hidden menu bar`() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: screen, safeTop: 38, menuBarHeight: 24)
        let frame = placement.frame(for: CGSize(width: 240, height: 180), centeredAt: 900)
        #expect(frame.midX == 900)
        #expect(frame.maxY == 938)
    }

    @Test(arguments: [CGPoint(x: 1512, y: 100), CGPoint(x: -1920, y: 0), CGPoint(x: 0, y: -1080)])
    func `both edges respect the external screen and a Dock on the left`(origin: CGPoint) {
        let screen = CGRect(origin: origin, size: CGSize(width: 1920, height: 1080))
        let visible = CGRect(x: origin.x + 60, y: origin.y, width: 1860, height: 1050)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, menuBarHeight: 24)
        let size = CGSize(width: 280, height: 40)
        let left = placement.frame(for: size, centeredAt: screen.minX)
        let right = placement.frame(for: size, centeredAt: screen.maxX)
        #expect(left.minX == visible.minX + 6)
        #expect(right.maxX == visible.maxX - 6)
        #expect(right.maxY == visible.maxY - 6)
        #expect(visible.contains(left))
        #expect(visible.contains(right))
    }

    @Test
    func `oversized content leaves room for the auto-hidden menu bar and the bottom Dock`() {
        let screen = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let visible = CGRect(x: 0, y: 60, width: 1024, height: 708)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, menuBarHeight: 24)
        let frame = placement.frame(for: CGSize(width: 2000, height: 2000), centeredAt: 900)
        #expect(frame == CGRect(x: 6, y: 66, width: 1012, height: 672))
    }
}
