import AppKit
import XCTest

final class HangingPickTests: XCTestCase {
    private let pickMenu = "com.13zebras.test.PickMenu"

    @MainActor
    private func launchPickMenu() throws -> XCUIApplication {
        try XCTSkipIf(NSWorkspace.shared.urlForApplication(withBundleIdentifier: pickMenu) == nil,
                      "Needs build/test-apps/PickMenu.app on the VM")
        let menu = XCUIApplication(bundleIdentifier: pickMenu)
        if menu.state == .notRunning {
            menu.launch()
            addTeardownBlock { @MainActor in menu.terminate() }
        }
        return menu
    }

    /// A PickHang left from an earlier run adds a second "PH" icon, and can take the press without this run's marker.
    @MainActor
    private func quitEarlierPickHang() -> Bool {
        var earlier: [NSRunningApplication] {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.13zebras.test.PickHang")
        }
        // Forced, since it can't answer a normal quit while its action blocks it.
        earlier.forEach { $0.forceTerminate() }
        let deadline = ContinuousClock.now + .seconds(5)
        while !earlier.isEmpty, ContinuousClock.now < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        return earlier.isEmpty
    }

    @MainActor
    private func launchPickHang(marker: URL) {
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let helper = XCUIApplication(url: products.appendingPathComponent("PickHang.app"))
        helper.launchEnvironment["PICK_HANG_MARKER"] = marker.path
        helper.launch()
        addTeardownBlock { @MainActor in
            helper.terminate()
            try? FileManager.default.removeItem(at: marker)
        }
    }

    @MainActor
    func testPickWhileAnIconActionHangs() throws {
        let menu = try launchPickMenu()
        guard quitEarlierPickHang() else {
            return XCTFail("A PickHang from an earlier run is still running. Quit it with: pkill -9 -x PickHang")
        }
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        launchPickHang(marker: marker)
        // The app's own Accessibility tree keeps the icon even while it's hidden.
        let realIcon = XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").buttons["PH"]
        XCTAssertTrue(realIcon.waitForExistence(timeout: 5))

        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(com.13zebras.test.PickHang,\(pickMenu))",
            "-alwaysHiddenApps", "()", "-hiddenBarClosing", "<dict><key>pick</key><true/></dict>",
        ]
        app.launch()
        addTeardownBlock { @MainActor in app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        icon.click()
        let entry = app.buttons["PickHang"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(realIcon.waitForNonExistence(timeout: 3))
        entry.click()

        var hanging: Bool { FileManager.default.fileExists(atPath: marker.path) }
        let deadline = ContinuousClock.now + .seconds(4)
        while !hanging, ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard hanging else { return XCTFail("The press didn't reach PickHang") }

        let started = ContinuousClock.now
        let otherEntry = app.buttons["PickMenu"].firstMatch
        let message = app.staticTexts["PickHang didn’t respond to the press."].firstMatch
        XCTAssertTrue(otherEntry.exists)
        XCTAssertFalse(message.exists)
        XCTAssertLessThan(ContinuousClock.now - started, .milliseconds(1500), "MenuMan stalled during the press")
        XCTAssertTrue(message.waitForExistence(timeout: 7), app.debugDescription)
        // A snapshot while the icon is visible would wait for the blocked app to answer.
        sleep(2)
        XCTAssertFalse(realIcon.exists)

        otherEntry.click()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 4))
        XCTAssertGreaterThan(menu.menuItems["Pick Menu Entry"].frame.width, 0)
        XCTAssertTrue(hanging, "PickMenu opened while PickHang was blocked")
        app.typeKey(.escape, modifierFlags: [])
        icon.click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertFalse(message.exists)
        XCTAssertTrue(hanging, "The bar reopened while PickHang was blocked")
    }
}
