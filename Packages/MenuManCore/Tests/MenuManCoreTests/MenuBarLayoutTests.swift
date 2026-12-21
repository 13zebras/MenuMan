import ApplicationServices
@testable import MenuManCore
import Testing

/// The numbers of the first screen are those of a test Mac with macOS 27.3.
struct MenuBarLayoutTests {
    private let screen = MenuBarLayout(
        frame: CGRect(x: 0, y: 0, width: 1671, height: 30),
        icons: [CGRect(x: 1304, y: 0, width: 43, height: 30), CGRect(x: 1250, y: 3, width: 46, height: 24),
                CGRect(x: 1512, y: 0, width: 139, height: 30)],
        notch: nil,
    )
    private let menus = [
        CGRect(x: 10, y: 0, width: 34, height: 30), CGRect(x: 43, y: 0, width: 99, height: 30),
        CGRect(x: 256, y: 0, width: 118, height: 30),
    ]

    func isEmpty(_ place: CGFloat, _ row: CGFloat = 15, bars: [MenuBarLayout]? = nil, menus: [CGRect]? = nil) -> Bool {
        MenuBarLayout.emptyBar(at: CGPoint(x: place, y: row), bars: bars ?? [screen], menus: menus ?? self.menus) != nil
    }

    @Test
    func `a click between the last menu and the first icon is on the empty part, at any height of the bar`() {
        #expect(isEmpty(800))
        #expect(isEmpty(800, 0), "The top row of the screen, which is the easiest to hit")
        #expect(isEmpty(800, 29))
        #expect(isEmpty(379))
        #expect(isEmpty(1245))
    }

    @Test
    func `a click on a menu or an icon, or next to one, is not`() {
        #expect(!isEmpty(27), "The Apple menu")
        #expect(!isEmpty(300), "The last menu")
        #expect(!isEmpty(376), "macOS gives a click next to a menu to that menu")
        #expect(!isEmpty(1248), "And next to an icon")
        #expect(!isEmpty(1270), "An icon of macOS")
        #expect(!isEmpty(1325))
        #expect(!isEmpty(1300), "Between two icons")
        #expect(!isEmpty(1660), "After the last icon")
        #expect(!isEmpty(5), "Before the Apple menu")
    }

    @Test
    func `a click below the menu bar, or on no screen, is not`() {
        #expect(!isEmpty(800, 30))
        #expect(!isEmpty(800, -1))
        #expect(!isEmpty(2000))
    }

    @Test
    func `no click counts while the menus or the icons aren't known`() {
        #expect(!isEmpty(800, menus: []))
        #expect(!isEmpty(800, menus: [CGRect(x: 0, y: 30, width: 0, height: 0)]), "A menu without a place")
        #expect(!isEmpty(800, bars: [MenuBarLayout(frame: screen.frame, icons: [], notch: nil)]))
        #expect(!isEmpty(800, bars: []))
    }

    @Test
    func `no click counts when one menu, icon, or bar couldn't be read`() {
        let place = CGPoint(x: 800, y: 15)
        let withoutLast: [CGRect?] = [menus[0], menus[1], nil]
        let onLastMenu = CGPoint(x: 300, y: 15)
        #expect(
            MenuBarLayout.emptyBar(at: onLastMenu, bars: [screen], menus: withoutLast) == nil,
            "The gap mustn't grow",
        )
        #expect(MenuBarLayout.emptyBar(at: place, bars: [screen], menus: withoutLast) == nil)
        #expect(MenuBarLayout.emptyBar(at: place, bars: [screen], menus: nil) == nil)
        #expect(MenuBarLayout.emptyBar(at: place, bars: [screen, nil], menus: menus) == nil)
        #expect(MenuBarLayout.emptyBar(at: place, bars: nil, menus: menus) == nil)

        let icons: [CGRect?] = screen.icons
        #expect(MenuBarLayout(read: screen.frame, icons: icons, notch: nil) == screen)
        #expect(MenuBarLayout(read: screen.frame, icons: icons + [nil], notch: nil) == nil)
        #expect(MenuBarLayout(read: screen.frame, icons: nil, notch: nil) == nil)
        #expect(MenuBarLayout(read: nil, icons: icons, notch: nil) == nil)
    }

    @Test
    func `the hit test must find no icon, and a failed one is no answer`() {
        #expect(MenuBarLayout.isEmpty(hits: [(.notImplemented, nil)]), "What macOS 27.3 answers on an empty part")
        #expect(MenuBarLayout.isEmpty(hits: [(.success, "AXWindow"), (.noValue, nil)]))
        #expect(!MenuBarLayout.isEmpty(hits: [(.success, "AXMenuBarItem")]))
        #expect(!MenuBarLayout.isEmpty(hits: [(.success, "AXButton")]), "The button for the icons that don't fit")
        #expect(!MenuBarLayout.isEmpty(hits: [(.cannotComplete, nil)]), "A timeout")
        #expect(!MenuBarLayout.isEmpty(hits: [(.notImplemented, nil), (.cannotComplete, nil)]))
        #expect(!MenuBarLayout.isEmpty(hits: [(.success, nil)]), "The role couldn't be read")
        #expect(!MenuBarLayout.isEmpty(hits: []))
    }

    @Test
    func `menus that reach the icons leave no empty part`() {
        let many = menus + [CGRect(x: 374, y: 0, width: 900, height: 30)]
        #expect(!isEmpty(1280, menus: many))
        #expect(!isEmpty(800, menus: many))
    }

    @Test
    func `the notch is never empty, and the parts on both sides of it are`() {
        let notch = CGRect(x: 663, y: 0, width: 185, height: 30)
        let macBook = MenuBarLayout(frame: CGRect(x: 0, y: 0, width: 1512, height: 38), icons: [
            CGRect(x: 1200, y: 0, width: 300, height: 38),
        ], notch: notch)
        #expect(isEmpty(500, bars: [macBook]))
        #expect(!isEmpty(700, bars: [macBook]))
        #expect(!isEmpty(661, bars: [macBook]), "Next to the notch")
        #expect(!isEmpty(850, bars: [macBook]))
        #expect(isEmpty(1000, bars: [macBook]))

        let afterNotch = menus + [CGRect(x: 850, y: 0, width: 80, height: 38)]
        #expect(!isEmpty(500, bars: [macBook], menus: afterNotch), "Menus go on after the notch")
        #expect(isEmpty(1000, bars: [macBook], menus: afterNotch))
    }

    @Test
    func `a second screen shows the menus at the same distance from its left edge`() {
        let second = MenuBarLayout(
            frame: CGRect(x: 1671, y: -200, width: 2560, height: 24),
            icons: [CGRect(x: 3900, y: -200, width: 300, height: 24)], notch: nil,
        )
        let bars = [screen, second]
        #expect(MenuBarLayout.emptyBar(at: CGPoint(x: 3000, y: -190), bars: bars, menus: menus) == second)
        #expect(MenuBarLayout.emptyBar(at: CGPoint(x: 800, y: 15), bars: bars, menus: menus) == screen)
        #expect(!isEmpty(1671 + 300, -190, bars: bars), "The last menu, as the second screen shows it")
        #expect(!isEmpty(4000, -190, bars: bars), "An icon of the second screen")
        #expect(!isEmpty(3000, 15, bars: bars), "Not in a menu bar")

        let onSecond = menus.map { $0.offsetBy(dx: 1671, dy: -200) }
        #expect(isEmpty(800, bars: bars, menus: onSecond), "The menus are reported for the other screen")
        #expect(!isEmpty(300, bars: bars, menus: onSecond))
    }

    @Test
    func `on a screen with a notch, menus that another screen reports must end before the notch`() {
        let macBook = MenuBarLayout(
            frame: CGRect(x: -1512, y: 0, width: 1512, height: 38),
            icons: [CGRect(x: -300, y: 0, width: 290, height: 38)],
            notch: CGRect(x: -849, y: 0, width: 185, height: 38),
        )
        let bars = [screen, macBook]
        #expect(isEmpty(-1000, bars: bars), "The menus end at 374 points, before the notch at 663")
        #expect(isEmpty(-500, bars: bars))
        let wide = menus + [CGRect(x: 374, y: 0, width: 300, height: 30)]
        #expect(!isEmpty(-500, bars: bars, menus: wide), "Where they go on after the notch isn't known")
        #expect(isEmpty(800, bars: bars, menus: wide), "Their own screen has no notch")
    }
}
