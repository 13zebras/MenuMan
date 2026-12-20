import XCTest

final class MenuBarTests: XCTestCase {
    @MainActor
    func testRightClickOpensTheMenuAndSettings() {
        let app = XCUIApplication()
        // Keeps the test from adding a login item.
        app.launchArguments = ["-startAtLoginWasSetUp", "YES"]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)

        let settings = icon.menuItems["Settings…"]
        icon.click()
        XCTAssertFalse(settings.waitForExistence(timeout: 2), "A left click opens no menu")
        icon.rightClick()
        XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(icon.menuItems["Quit DEV MenuMan"].exists)
        settings.click()
        XCTAssertTrue(app.windows["DEV MenuMan Settings"].waitForExistence(timeout: 5), app.debugDescription)
    }
}
