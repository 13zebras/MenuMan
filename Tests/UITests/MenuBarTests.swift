import XCTest

final class MenuBarTests: XCTestCase {
    @MainActor
    func testRightClickOpensTheMenuAndSettings() {
        let app = XCUIApplication()
        // Keeps the test from adding a login item.
        app.launchArguments = ["-startAtLoginWasSetUp", "YES", "-hiddenApps", "()"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)

        let settings = icon.menuItems["Settings…"]
        icon.click()
        let emptyBar = app.staticTexts["No hidden apps"]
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
        let center = CGVector(dx: 0.5, dy: 0.5)
        for title in ["Hidden", "Always Hidden", "Visible"] {
            let target = lists[title]
            let row = window.staticTexts[name].coordinate(withNormalizedOffset: center)
            row.click(forDuration: 0.4, thenDragTo: target.coordinate(withNormalizedOffset: center))
            XCTAssertTrue(target.menuButtons["Move Test Icon"].waitForExistence(timeout: 3))
        }
    }

    /// MenuMan's icon has to be the first one on the left, where macOS puts a new one.
    @MainActor
    func testKeyboardPressOpensTheMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-startAtLoginWasSetUp", "YES"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        // Space would press a button in the setup window, if it didn't reach the menu bar.
        let closeSetup = app.windows["Set Up DEV MenuMan"].buttons[XCUIIdentifierCloseWindow]
        if closeSetup.exists { closeSetup.click() }

        let settings = icon.menuItems["Settings…"]
        icon.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 0, dy: 300)).hover()
        app.typeKey(.F8, modifierFlags: [.control, .function])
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
