import XCTest

/// Only the real menu bar shows whether Control Center obeys its setting, and whether a press on its item opens it.
final class AppleItemTests: XCTestCase {
    /// Control Center's setting for Sound on this Mac. Nil if it has none.
    private nonisolated static func sound() -> NSObject? {
        let domain = "com.apple.controlcenter" as CFString
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return CFPreferencesCopyValue("Sound" as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            as? NSObject
    }

    private nonisolated static func setSound(_ value: NSObject?) {
        let domain = "com.apple.controlcenter" as CFString
        CFPreferencesSetValue("Sound" as CFString, value, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    @MainActor
    func testAHiddenModuleOpensFromTheBarAndComesBackAtQuit() {
        nonisolated(unsafe) let original = Self.sound()
        // Whatever happens to MenuMan, this Mac gets its setting back.
        addTeardownBlock { Self.setSound(original) }
        let item = XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent").statusItems["com.apple.menuextra.sound"]
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(com.apple.menuextra.sound)", "-alwaysHiddenApps", "()",
            // Only a pick that opened something closes the bar.
            "-hiddenBarClosing",
            "<dict><key>pick</key><true/><key>clickElsewhere</key><false/><key>timer</key><false/></dict>",
        ]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "MenuMan hides Sound")
        XCTAssertEqual(Self.sound() as? Int, 8, "It hides Sound through Control Center's own setting")

        icon.click()
        let entry = app.buttons["Sound"].firstMatch
        entry.click()
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The pick shows Sound")
        // Control Center shows its panel to no test, so MenuMan's own reactions to it are the proof that it opened.
        // A press that opens nothing leaves the bar open, and Sound in the menu bar for 12 seconds.
        XCTAssertTrue(entry.waitForNonExistence(timeout: 3), "MenuMan hears that the panel opened, and closes the bar")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(item.waitForNonExistence(timeout: 3), "Sound hides again soon after its panel has closed")

        icon.rightClick()
        icon.menuItems["Quit DEV MenuMan"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        XCTAssertEqual(Self.sound(), original, "Quitting puts the exact setting back")
    }
}
