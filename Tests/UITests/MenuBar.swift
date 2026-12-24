import AppKit
import XCTest

/// What the tests read from the real menu bar.
@MainActor
enum MenuBar {
    /// The frame of every icon. The menu bar's process lists them all, also the pill that macOS shows while an app
    /// uses Accessibility, and that one twice. Time Machine's icon has the type `other`.
    static func iconFrames() throws -> [CGRect] {
        func icons(in element: any XCUIElementSnapshot) -> [CGRect] {
            let isIcon = [.button, .menuBarItem, .statusItem, .other].contains(element.elementType)
            return (isIcon ? [element.frame] : []) + element.children.flatMap(icons)
        }
        return try icons(in: XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").snapshot())
    }

    /// A click on MenuMan's icon like the mouse's. The clicks of `XCUIElement` all have the event number 0, and a
    /// real mouse's don't. The test runner may not post one, so the DEV app posts it.
    static func realClick(_: XCUIElement) {
        DistributedNotificationCenter.default().postNotificationName(
            .init("com.13zebras.MenuMan.dev.clickIcon"), object: nil, deliverImmediately: true,
        )
        usleep(400_000)
    }

    /// The middle of the part between the last menu and the first icon, on the menu bar that has `icon`.
    static func emptySpot(leftOf icon: XCUIElement) throws -> XCUICoordinate {
        let own = icon.frame
        let owner = try XCTUnwrap(NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier)
        let menus = XCUIApplication(bundleIdentifier: owner).menuBars.firstMatch.menuBarItems.allElementsBoundByIndex
        let lastMenu = try XCTUnwrap(menus.map(\.frame.maxX).max(), "\(owner) has menus")
        let firstIcon = try XCTUnwrap(iconFrames().filter { $0.minY < own.maxY && $0.width > 0 }.map(\.minX).min())
        // Thrown, so that no test clicks on a menu or an icon.
        let middle = try XCTUnwrap(firstIcon - lastMenu > 20 ? (lastMenu + firstIcon) / 2 : nil, "No empty part")
        return icon.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: middle - own.minX, dy: 5))
    }
}
