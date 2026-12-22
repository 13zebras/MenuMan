import XCTest

/// Only a real menu bar shows where a click lands, and which app gets the keys.
final class HiddenBarOpeningTests: XCTestCase {
    /// Control-Option-B.
    private let shortcut = "<dict><key>keyCode</key><integer>11</integer><key>modifiers</key><integer>786432</integer>"
        + "<key>key</key><string>B</string></dict>"

    @MainActor
    func testTextInputOpensAndReopensKeyboardViewer() throws {
        let viewer = XCUIApplication(bundleIdentifier: "com.apple.inputmethod.AssistiveControl")
        try XCTSkipUnless(viewer.state == .notRunning, "Leave an existing accessibility session alone")
        let panel = viewer.windows["Assistive Control Panel"]
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "()", "-alwaysHiddenApps", "()",
            "-showsTextInput", "YES", "-hiddenBarClosing", "<dict><key>pick</key><true/></dict>",
        ]
        func close() {
            // The viewer exposes its buttons to Accessibility as disabled.
            panel.buttons["Close"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        }
        // Runs after MenuMan has quit: a menu that a failed test leaves open would take the click.
        defer { if panel.buttons["Close"].exists { close() } }
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))

        func show() {
            icon.click()
            app.buttons["Text Input"].firstMatch.click()
            app.menuItems["Show Keyboard Viewer"].firstMatch.click()
            XCTAssertTrue(panel.buttons["esc"].waitForExistence(timeout: 6))
        }

        show()
        show()
        XCTAssertFalse(panel.waitForNonExistence(timeout: 1), "A second choice leaves the viewer open")
        close()
        show()
    }

    @MainActor
    func testTheIconAnEmptyClickAndTheShortcutOpenAndCloseTheBar() {
        let app = XCUIApplication()
        // No app is hidden, and the Mac's saved settings may add the Text Input entry. Without it, the bar shows one
        // line of text.
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "()", "-hiddenBarShortcut", shortcut,
            "-showsTextInput", "NO",
        ]
        app.launch()
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.staticTexts["No hidden apps"]

        icon.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "A click on the icon opens the bar")
        icon.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The next one closes it")
        XCTAssertFalse(bar.waitForExistence(timeout: 2), "And leaves it closed")

        // The icons of macOS, of the test itself, and of the VM's test apps are left of MenuMan's. 400 points clear
        // them.
        let corner = icon.coordinate(withNormalizedOffset: .zero)
        let empty = corner.withOffset(CGVector(dx: -400, dy: 5))
        empty.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "A click on the empty part opens the bar")
        empty.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The next one closes it")
        XCTAssertFalse(bar.waitForExistence(timeout: 2), "And leaves it closed")

        let appleMenu = corner.withOffset(CGVector(dx: 20 - icon.frame.minX, dy: 5))
        appleMenu.click()
        XCTAssertFalse(bar.waitForExistence(timeout: 2), "A click on the Apple menu opens no bar")
        app.typeKey(.escape, modifierFlags: [])

        // Every click of a UI test has the event number 0, so the number can't tell two clicks apart.
        icon.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        appleMenu.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "A click on a menu closes the bar")
        app.typeKey(.escape, modifierFlags: [])
        icon.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "The click that closed the bar doesn't hold the next one")
        icon.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))

        // MenuMan is never the app in front here.
        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "The shortcut opens the bar")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The bar has the keyboard, so Escape closes it")
        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The shortcut closes the bar too")
    }

    @MainActor
    func testReturnPicksTheHighlightedEntryAndKeepsTheKeyboardAfterAnError() throws {
        let ids = ["com.apple.calculator", "com.apple.TextEdit"]
        try XCTSkipUnless(ids.allSatisfy { XCUIApplication(bundleIdentifier: $0).state == .notRunning })
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(\(ids.joined(separator: ",")))",
            "-hiddenBarShortcut", shortcut,
        ]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.statusItems["DEV MenuMan"].waitForExistence(timeout: 10))

        app.typeKey("b", modifierFlags: [.control, .option])
        let entry = app.buttons["TextEdit"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(entry.isSelected)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["TextEdit isn’t running."].firstMatch.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(entry.waitForNonExistence(timeout: 5))
    }

    /// The bar gives up the keyboard before a press. SlowPress is a test app whose menu bar icon doesn't answer one.
    @MainActor
    func testTheBarTakesTheKeyboardBackAfterAPressThatFails() throws {
        let slowPress = "com.13zebras.test.SlowPress"
        try XCTSkipUnless(XCUIApplication(bundleIdentifier: "com.apple.TextEdit").state == .notRunning)
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let helper = XCUIApplication(url: products.appendingPathComponent("SlowPress.app"))
        helper.launch()
        defer { helper.terminate() }
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "(\(slowPress),com.apple.TextEdit)",
            "-hiddenBarShortcut", shortcut, "-hiddenBarClosing", "<dict><key>timer</key><false/></dict>",
        ]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.statusItems["DEV MenuMan"].waitForExistence(timeout: 10))

        app.typeKey("b", modifierFlags: [.control, .option])
        let entry = app.buttons["SlowPress"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        XCTAssertTrue(entry.isSelected)
        app.typeKey(.return, modifierFlags: [])
        let message = app.staticTexts["SlowPress didn’t respond to the press."].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertTrue(entry.isSelected, "The bar has its selection again")
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.buttons["TextEdit"].firstMatch.isSelected, "And the arrow keys")
    }
}
