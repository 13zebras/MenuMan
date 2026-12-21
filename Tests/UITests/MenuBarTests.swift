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
