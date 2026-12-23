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

    @Test
    func `the label of a row's icon sits below the bar, under its icon, and inside the screen`() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let visible = CGRect(x: 0, y: 0, width: 1920, height: 1050)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: visible, safeTop: 0, hasMenuBar: true)
        let bar = placement.frame(for: CGSize(width: 200, height: 40), centeredAt: 1900)
        let size = CGSize(width: 119.2, height: 24)

        let middle = placement.labelFrame(for: size, below: bar, centeredAt: 1800)
        #expect(middle?.midX == 1800)
        #expect(middle?.maxY == bar.minY - 4, "It is outside the bar, so the bar is no taller for it")
        #expect(middle?.size == CGSize(width: 120, height: 24))
        // The last icon of a bar at the right edge: the name is wider than the room under it.
        let last = placement.labelFrame(for: size, below: bar, centeredAt: 1890)
        #expect(last?.maxX == visible.maxX - 6)
        let leftBar = placement.frame(for: CGSize(width: 200, height: 40), centeredAt: 0)
        #expect(placement.labelFrame(for: size, below: leftBar, centeredAt: 20)?.minX == 6)
    }

    /// A row that is wider than the screen scrolls, and the keyboard's choice can scroll out of it.
    @Test
    func `an icon that is scrolled out of the bar gets no label`() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let placement = HiddenBarPlacement(screen: screen, visibleFrame: screen, safeTop: 0, hasMenuBar: true)
        let bar = placement.frame(for: CGSize(width: 200, height: 40), centeredAt: 960)
        let size = CGSize(width: 120, height: 24)
        #expect(placement.labelFrame(for: size, below: bar, centeredAt: bar.minX - 1) == nil)
        #expect(placement.labelFrame(for: size, below: bar, centeredAt: bar.maxX + 1) == nil)
        #expect(placement.labelFrame(for: size, below: bar, centeredAt: bar.minX) != nil)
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
