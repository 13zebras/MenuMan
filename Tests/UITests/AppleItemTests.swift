import AppKit
import XCTest

/// Only the real menu bar shows whether macOS obeys what MenuMan sets for Apple's items, and whether a press on one
/// opens it. A VM can show them all, so one that doesn't appear is a failure, and no reason to skip.
final class AppleItemTests: XCTestCase {
    private struct SettingFailed: Error {}

    /// One of macOS's settings, or MenuMan's.
    private struct Setting {
        var domain = "com.apple.controlcenter"
        let key: String
        /// Whether each Mac has its own.
        var isByHost = true
        /// The app that reads it only at its launch.
        var reader: String?

        private var host: CFString { isByHost ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost }

        func value() throws -> NSObject? {
            guard CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, host) else {
                throw SettingFailed()
            }
            return CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, host)
                as? NSObject
        }

        func set(_ value: NSObject?) throws {
            CFPreferencesSetValue(key as CFString, value, domain as CFString, kCFPreferencesCurrentUser, host)
            guard try self.value() == value else { throw SettingFailed() }
            // macOS starts it again.
            guard let reader else { return }
            NSRunningApplication.runningApplications(withBundleIdentifier: reader).forEach { $0.forceTerminate() }
        }

        /// Changes it until the end of the test. Whatever happens to MenuMan, this Mac gets its setting back, and a
        /// failure of that fails the test.
        func set(_ value: NSObject?, during test: XCTestCase) throws {
            nonisolated(unsafe) let original = try self.value()
            test.addTeardownBlock { try set(original) }
            try set(value)
        }
    }

    private let spotlight = "com.apple.campo"
    @MainActor private let menuBar = XCUIApplication(bundleIdentifier: "com.apple.MenuBarAgent")

    /// - Parameter old: The module's setting before MenuMan hides it. Macs have other values than MenuMan's own.
    @MainActor
    private func checkModule(_ key: String, _ id: String, _ name: String, old: Int = 18) throws {
        let id = "com.apple.menuextra.\(id)"
        let item = menuBar.statusItems[id]
        let setting = Setting(key: key)
        try setting.set(18 as NSNumber, during: self)
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(name) can be in the menu bar")
        try setting.set(old as NSNumber)
        try checkHiding(id, name, item, through: setting, values: (hidden: 8 as NSNumber, old: old as NSNumber))
    }

    /// The test may not read the switches, so MenuMan's own note of the records that it added has to do. MenuMan
    /// changes it back only after a read shows that the record is gone.
    @MainActor
    private func checkApp(_ id: String, _ name: String, _ item: XCUIElement) throws {
        let added = Setting(domain: "com.13zebras.MenuMan.dev", key: "appleRecordsAdded", isByHost: false)
        try checkHiding(id, name, item, through: added, values: (hidden: [id] as NSArray, old: [] as NSArray))
    }

    /// - Parameter closing: What closes the bar. Normally, only a pick that opened something.
    @MainActor
    private func launchMenuMan(
        hiding ids: String..., alwaysHiding alwaysHidden: [String] = [],
        closing: String = "<key>pick</key><true/><key>clickElsewhere</key><false/>",
    ) -> XCUIApplication {
        // Runs before the blocks that put the settings back, which were added earlier.
        addTeardownBlock { @MainActor in try self.clearNotes() }
        return launch(hiding: ids, alwaysHiding: alwaysHidden, closing: closing)
    }

    @MainActor
    private func launch(hiding ids: [String], alwaysHiding: [String] = [], closing: String) -> XCUIApplication {
        let app = XCUIApplication()
        let list = { (ids: [String]) in "(\(ids.map { "\"\($0)\"" }.joined(separator: ",")))" }
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES",
            "-hiddenApps", list(ids), "-alwaysHiddenApps", list(alwaysHiding),
            "-hiddenBarClosing", "<dict>\(closing)<key>timer</key><false/></dict>",
        ]
        app.launch()
        XCTAssertTrue(app.statusItems["DEV MenuMan"].waitForExistence(timeout: 10))
        return app
    }

    /// A MenuMan that crashed still has notes of what to put back. At its next launch, it would write the test's values
    /// over this Mac's own.
    @MainActor
    private func clearNotes() throws {
        guard try hasNotes() else { return }
        quit(launch(hiding: [], closing: ""))
        XCTAssertFalse(try hasNotes(), "MenuMan has put everything back")
    }

    private func hasNotes() throws -> Bool {
        let menuMan = "com.13zebras.MenuMan.dev"
        let modules = try Setting(domain: menuMan, key: "appleModuleValues", isByHost: false).value() as? NSDictionary
        let records = try Setting(domain: menuMan, key: "appleRecordsAdded", isByHost: false).value() as? NSArray
        return (modules?.count ?? 0) + (records?.count ?? 0) > 0
    }

    @MainActor
    private func quit(_ app: XCUIApplication) {
        let icon = app.statusItems["DEV MenuMan"]
        icon.rightClick()
        icon.menuItems["Quit DEV MenuMan"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }

    /// Hides an item that is in the menu bar, picks it from the hidden bar, and quits.
    @MainActor
    private func checkHiding(
        _ id: String, _ name: String, _ item: XCUIElement, through setting: Setting,
        values: (hidden: NSObject, old: NSObject),
    ) throws {
        // Time Machine's icon appears about 16 seconds after SystemUIServer starts.
        XCTAssertTrue(item.waitForExistence(timeout: 30), "\(name) is in the menu bar")
        let app = launchMenuMan(hiding: id)
        defer { app.terminate() }
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "MenuMan hides \(name)")
        XCTAssertEqual(try setting.value(), values.hidden, "It hides \(name) through its setting")

        app.statusItems["DEV MenuMan"].click()
        let entry = app.buttons[name].firstMatch
        entry.click()
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The pick shows \(name)")
        // Control Center shows its panel to no test, so MenuMan's own reactions to it are the proof that it opened.
        // A press that opens nothing leaves the bar open, and the item in the menu bar for 12 seconds.
        XCTAssertTrue(entry.waitForNonExistence(timeout: 3), "MenuMan hears that \(name) opened, and closes the bar")
        // Spotlight has the keyboard. A key for MenuMan would not reach it.
        let front = id == spotlight ? XCUIApplication(bundleIdentifier: id) : app
        front.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(item.waitForNonExistence(timeout: 3), "\(name) hides again soon after it has closed")

        quit(app)
        XCTAssertEqual(try setting.value(), values.old, "Quitting puts the exact setting back")
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Quitting shows \(name) again")
    }

    @MainActor func testWiFi() throws { try checkModule("WiFi", "wifi", "Wi‑Fi", old: 2) }
    @MainActor func testBluetooth() throws { try checkModule("Bluetooth", "bluetooth", "Bluetooth") }
    @MainActor func testSound() throws { try checkModule("Sound", "sound", "Sound", old: 16) }
    @MainActor func testDisplay() throws { try checkModule("Display", "display", "Display", old: 16) }
    @MainActor func testFocus() throws { try checkModule("FocusModes", "focusmode", "Focus") }
    @MainActor func testScreenMirroring() throws {
        try checkModule("ScreenMirroring", "screen-mirroring", "Screen Mirroring")
    }

    @MainActor func testAirDrop() throws { try checkModule("AirDrop", "airdrop", "AirDrop") }
    @MainActor func testAccessibilityShortcuts() throws {
        try checkModule("AccessibilityShortcuts", "accessibility-shortcuts", "Accessibility Shortcuts")
    }

    @MainActor func testHearing() throws { try checkModule("Hearing", "hearing", "Hearing") }
    @MainActor func testMusicRecognition() throws {
        try checkModule("MusicRecognition", "musicrecognition", "Music Recognition")
    }

    @MainActor func testVoiceControl() throws { try checkModule("VoiceControl", "voice-control", "Voice Control") }
    @MainActor func testFastUserSwitching() throws {
        try checkModule("UserSwitcher", "user", "Fast User Switching", old: 2)
    }

    /// A Mac can also have no setting for a module, or one of its own that hides it.
    @MainActor
    func testQuittingPutsBackSettingsThatHide() throws {
        let sound = Setting(key: "Sound"), user = Setting(key: "UserSwitcher")
        try sound.set(nil, during: self)
        try user.set(24 as NSNumber, during: self)
        let app = launchMenuMan(hiding: "com.apple.menuextra.sound", "com.apple.menuextra.user")
        defer { app.terminate() }
        XCTAssertEqual(try sound.value(), 8 as NSNumber)
        XCTAssertEqual(try user.value(), 8 as NSNumber)
        quit(app)
        XCTAssertNil(try sound.value())
        XCTAssertEqual(try user.value(), 24 as NSNumber)
    }

    /// Only macOS shows whether it reports a change of these settings by another process, as this one is.
    @MainActor
    func testModulesTurnedOnElsewhere() throws {
        let sound = Setting(key: "Sound"), user = Setting(key: "UserSwitcher")
        try sound.set(16 as NSNumber, during: self)
        try user.set(2 as NSNumber, during: self)
        let soundID = "com.apple.menuextra.sound", userID = "com.apple.menuextra.user"
        let app = launchMenuMan(hiding: soundID, alwaysHiding: [userID])
        defer { app.terminate() }
        XCTAssertEqual(try sound.value(), 8 as NSNumber)
        XCTAssertEqual(try user.value(), 8 as NSNumber)

        try sound.set(18 as NSNumber)
        // Not `set`, which checks the value: MenuMan may have changed it by then.
        try? user.set(18 as NSNumber)
        XCTAssertTrue(menuBar.statusItems[soundID].waitForExistence(timeout: 5), "A Hidden module becomes visible")
        XCTAssertTrue(menuBar.statusItems[userID].waitForNonExistence(timeout: 2), "An Always Hidden one hides again")
        XCTAssertEqual(try sound.value(), 18 as NSNumber)
        XCTAssertEqual(try user.value(), 8 as NSNumber)
        quit(app)
        XCTAssertEqual(try sound.value(), 18 as NSNumber)
        XCTAssertEqual(try user.value(), 18 as NSNumber, "Quitting puts back what was set last")
    }

    @MainActor
    func testTextInput() throws {
        try Setting(domain: "com.apple.TextInputMenu", key: "visible", isByHost: false).set(
            true as NSNumber,
            during: self,
        )
        // The VMs' input source.
        try checkApp("com.apple.TextInputMenuAgent", "Text Input", menuBar.buttons["U.S."])
    }

    @MainActor
    func testSpotlight() throws {
        try Setting(key: "Spotlight").set(18 as NSNumber, during: self)
        try Setting(domain: "com.apple.Spotlight", key: "MenuItemHidden").set(false as NSNumber, during: self)
        try checkApp(spotlight, "Spotlight", menuBar.buttons["Spotlight"])
    }

    /// MenuMan opens Spotlight with a click of its own, which is not a click elsewhere.
    @MainActor
    func testPickingSpotlightLeavesTheBarOpen() throws {
        try Setting(key: "Spotlight").set(18 as NSNumber, during: self)
        try Setting(domain: "com.apple.Spotlight", key: "MenuItemHidden").set(false as NSNumber, during: self)
        let app = launchMenuMan(
            hiding: spotlight, closing: "<key>pick</key><false/><key>clickElsewhere</key><true/>",
        )
        defer { app.terminate() }
        app.statusItems["DEV MenuMan"].click()
        let entry = app.buttons["Spotlight"].firstMatch
        entry.click()
        let panel = XCUIApplication(bundleIdentifier: spotlight)
        XCTAssertTrue(panel.searchFields.firstMatch.waitForExistence(timeout: 5), "The pick opens Spotlight")
        XCTAssertFalse(entry.waitForNonExistence(timeout: 2), "The bar stays open")
        // The first Escape is the bar's.
        panel.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(entry.waitForNonExistence(timeout: 3))
        panel.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(menuBar.buttons["Spotlight"].waitForNonExistence(timeout: 3))
        quit(app)
    }

    @MainActor
    func testTimeMachine() throws {
        let extras = "com.apple.systemuiserver"
        // SystemUIServer adds this one itself.
        let visible = Setting(
            domain: extras,
            key: "NSStatusItem VisibleCC com.apple.menuextra.TimeMachine",
            isByHost: false,
        )
        try visible.set(true as NSNumber, during: self)
        try Setting(domain: extras, key: "menuExtras", isByHost: false, reader: extras)
            .set(["/System/Library/CoreServices/Menu Extras/TimeMachine.menu"] as NSArray, during: self)
        // Its icon has no name, and is the only one of this type.
        try checkApp(extras, "Time Machine, VPN, and Other Extras", menuBar.otherElements.firstMatch)
    }
}
