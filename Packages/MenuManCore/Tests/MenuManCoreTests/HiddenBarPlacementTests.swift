import CoreGraphics
import MenuManCore
import Testing

struct HiddenBarPlacementTests {
    @Test
    func `the list drops from the icon below a notch taller than the menu bar`() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 958)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 38, hasMenuBar: true)
        let frame = placement.frame(for: CGSize(width: 240, height: 180), centeredAt: 900)
        #expect(frame.midX == 900)
        #expect(frame.maxY == 938)
    }

    @Test(arguments: [32, 38, 56])
    func `the list stays below the notch while the menu bar hides itself`(safeTop: CGFloat) {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: screen, safeTop: safeTop, hasMenuBar: true)
        let frame = placement.frame(for: CGSize(width: 240, height: 2000), centeredAt: 756)
        #expect(frame.maxY == screen.maxY - max(safeTop, 50) - 6)
    }

    @Test(arguments: [CGPoint(x: 1512, y: 100), CGPoint(x: -1920, y: 0), CGPoint(x: 0, y: -1080)])
    func `both edges respect the external screen and a Dock on the left`(origin: CGPoint) {
        let screen = CGRect(origin: origin, size: CGSize(width: 1920, height: 1080))
        let visible = CGRect(x: origin.x + 60, y: origin.y, width: 1860, height: 1050)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, hasMenuBar: true)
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
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, hasMenuBar: true)
        let frame = placement.frame(for: CGSize(width: 2000, height: 2000), centeredAt: 900)
        #expect(frame == CGRect(x: 6, y: 66, width: 1012, height: 646))
    }

    @Test(arguments: [0, 24, 33, 38])
    func `the panel clears the entire menu bar used for hit testing`(inset: CGFloat) {
        let screen = CGRect(x: -1440, y: -900, width: 1440, height: 900)
        let visible = CGRect(x: -1440, y: -900, width: 1440, height: 900 - inset)
        let bar = HiddenBarPlacement.menuBarFrame(screen: screen, visibleFrame: visible, hasMenuBar: true)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, hasMenuBar: true)
        #expect(bar.height == (inset == 0 ? 50 : inset))
        #expect(placement.bounds.maxY == bar.minY - 6)
    }

    /// With "Displays have separate Spaces" off, only one screen has a menu bar.
    @Test
    func `a screen without a menu bar has none to hit, and the panel goes to its top`() {
        let screen = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let bar = HiddenBarPlacement.menuBarFrame(screen: screen, visibleFrame: screen, hasMenuBar: false)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: screen, safeTop: 0, hasMenuBar: false)
        #expect(bar.isEmpty)
        #expect(!bar.contains(CGPoint(x: 2000, y: 1079)))
        #expect(placement.bounds.maxY == screen.maxY - 6)
    }
}
