import XCTest

final class MenuBarTests: XCTestCase {
    @MainActor
    func testRightClickOpensTheMenuAndSettings() {
        let app = XCUIApplication()
        // Keeps the test from adding a login item, and the Mac's saved settings from adding an entry to the bar.
        app.launchArguments = ["-startAtLoginWasSetUp", "YES", "-hiddenApps", "()"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)

        let settings = icon.menuItems["Settings…"]
        icon.click()
        // A bar without hidden apps has only this entry.
        let emptyBar = app.buttons["Text Input"].firstMatch
        XCTAssertTrue(emptyBar.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(settings.exists, "A left click opens no menu")
        icon.click()
        XCTAssertTrue(emptyBar.waitForNonExistence(timeout: 5), app.debugDescription)
        icon.rightClick()
        XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(icon.menuItems["Quit DEV MenuMan"].exists)
        settings.click()
        XCTAssertTrue(app.windows["DEV MenuMan Settings"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// A List could accept the first drop and then swallow every subsequent drag.
    @MainActor
    func testRepeatedDragsBetweenSettingsLists() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-startAtLoginWasSetUp", "YES", "-hiddenApps", "()", "-alwaysHiddenApps", "()"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        icon.rightClick()
        icon.menuItems["Settings…"].click()
        let window = app.windows["DEV MenuMan Settings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let lists = window.scrollViews
        let name = "Test Icon"
        try XCTSkipUnless(lists["Visible"].staticTexts[name].isHittable, "Needs the visible test app on VM 1")
        let status = lists["Visible"].menuButtons["Move Test Icon"].value as? String
        try XCTSkipIf(status?.contains("Off in System Settings") == true, "Test Icon is off in System Settings")
        // The list shows five apps, and the VM has more. A drag from a row that is scrolled out of view takes nothing.
        let visible = lists["Visible"], row = visible.staticTexts[name]
        for _ in 0 ..< 10 {
            if visible.frame.contains(row.frame) { break }
            visible.scroll(byDeltaX: 0, deltaY: row.frame.midY > visible.frame.midY ? -40 : 40)
        }
        XCTAssertTrue(visible.frame.contains(row.frame), "Test Icon's row is in view")
        let center = CGVector(dx: 0.5, dy: 0.5)
        for title in ["Hidden", "Always Hidden", "Visible"] {
            let target = lists[title]
            let row = window.staticTexts[name].coordinate(withNormalizedOffset: center)
            row.click(forDuration: 0.4, thenDragTo: target.coordinate(withNormalizedOffset: center))
            XCTAssertTrue(target.menuButtons["Move Test Icon"].waitForExistence(timeout: 3))
        }
    }

    @MainActor
    func testKeyboardPressOpensTheMenu() throws {
        let app = XCUIApplication()
        // With no app to hide, no icon moves while the test counts them.
        app.launchArguments = ["-startAtLoginWasSetUp", "YES", "-hiddenApps", "()", "-alwaysHiddenApps", "()"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        // Space would press a button in the setup window, if it didn't reach the menu bar.
        let closeSetup = app.windows["Set Up DEV MenuMan"].buttons[XCUIIdentifierCloseWindow]
        if closeSetup.exists { closeSetup.click() }

        let settings = icon.menuItems["Settings…"]
        icon.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 0, dy: 300)).hover()
        // Control-F8 puts the keyboard on the leftmost icon, and each Right arrow moves it one icon on. No icon
        // reports that it has the keyboard, so the test counts the ones left of MenuMan's. The menu bar's process
        // lists them all, also the pill that macOS shows while an app uses Accessibility, and that one twice.
        func icons(in element: any XCUIElementSnapshot) -> [CGRect] {
            let isIcon = [.button, .menuBarItem, .statusItem].contains(element.elementType)
            return (isIcon ? [element.frame] : []) + element.children.flatMap(icons)
        }
        let frames = try icons(in: XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").snapshot())
        let own = icon.frame
        let iconsOnTheLeft = Set(frames.filter { $0.minY < own.maxY && $0.midX < own.minX }.map(\.minX)).count
        app.typeKey(.F8, modifierFlags: [.control, .function])
        for _ in 0 ..< iconsOnTheLeft {
            app.typeKey(.rightArrow, modifierFlags: [])
        }
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(settings.isHittable)
        app.typeKey(.escape, modifierFlags: [])
        icon.click()
        XCTAssertFalse(
            settings.wait(for: \.isHittable, toEqual: true, timeout: 2),
            "A left click opens no menu, also after a key press",
        )
    }
}
