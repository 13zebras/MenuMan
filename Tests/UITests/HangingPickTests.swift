import AppKit
import XCTest

final class HangingPickTests: XCTestCase {
    @MainActor
    func testPickWhileAnIconActionHangs() throws {
        let pickMenu = "com.13zebras.test.PickMenu"
        try XCTSkipIf(NSWorkspace.shared.urlForApplication(withBundleIdentifier: pickMenu) == nil,
                      "Needs build/test-apps/PickMenu.app on the VM")
        let menu = XCUIApplication(bundleIdentifier: pickMenu)
        let startMenu = menu.state == .notRunning
        if startMenu { menu.launch() }
        defer { if startMenu { menu.terminate() } }

        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let helper = XCUIApplication(url: products.appendingPathComponent("PickHang.app"))
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        helper.launchEnvironment["PICK_HANG_MARKER"] = marker.path
        helper.launch()
        defer {
            helper.terminate()
            try? FileManager.default.removeItem(at: marker)
        }
        // The app's own Accessibility tree keeps the icon even while it's hidden.
        let realIcon = XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").buttons["PH"]
        XCTAssertTrue(realIcon.waitForExistence(timeout: 5))

        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(com.13zebras.test.PickHang,\(pickMenu))",
            "-alwaysHiddenApps", "()", "-hiddenBarClosing", "<dict><key>pick</key><true/></dict>",
        ]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        icon.click()
        let entry = app.buttons["PickHang"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(realIcon.waitForNonExistence(timeout: 3))
        entry.click()

        let message = app.staticTexts["PickHang didn’t respond to the press."].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 7), app.debugDescription)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "The press reached PickHang")
        // A snapshot while the icon is visible would wait for the blocked app to answer.
        sleep(1)
        XCTAssertFalse(realIcon.exists)

        app.buttons["PickMenu"].firstMatch.click()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 4))
        XCTAssertGreaterThan(menu.menuItems["Pick Menu Entry"].frame.width, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "PickMenu opened while PickHang was blocked")
        app.typeKey(.escape, modifierFlags: [])
        icon.click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertFalse(message.exists)
    }
}
