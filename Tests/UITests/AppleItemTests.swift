import XCTest

/// Only the real menu bar shows whether Control Center obeys its setting, and whether a press on its item opens it.
final class AppleItemTests: XCTestCase {
    /// Changes Control Center's Sound setting. A normal quit of MenuMan puts it back, and so does its next launch.
    @MainActor
    func testAHiddenModuleOpensFromTheBarAndComesBackAtQuit() {
        let item = XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").statusItems["com.apple.menuextra.sound"]
        // macOS shows Sound only while it is in use, unless the user chose otherwise.
        let wasShown = item.exists
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(com.apple.menuextra.sound)", "-alwaysHiddenApps", "()",
            "-hiddenBarClosing", "<dict><key>pick</key><true/></dict>",
        ]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "MenuMan hides Sound")

        icon.click()
        app.buttons["Sound"].firstMatch.click()
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The pick shows Sound")
        // A press that opens nothing ends the pick after 4 seconds.
        sleep(6)
        XCTAssertTrue(item.exists, "Sound stays while its panel is open")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(item.waitForNonExistence(timeout: 10), "Sound hides again when its panel has closed")

        icon.rightClick()
        icon.menuItems["Quit DEV MenuMan"].click()
        let isBack = wasShown ? item.waitForExistence(timeout: 10) : item.waitForNonExistence(timeout: 10)
        XCTAssertTrue(isBack, "Quitting leaves Sound as it was")
    }
}
