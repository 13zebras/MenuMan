import XCTest

/// Only a real menu bar shows which clicks and keys reach the bar, and where the pointer is.
final class HiddenBarClosingTests: XCTestCase {
    /// Control-Option-B. A click takes the test seconds, and a key press doesn't.
    private let shortcut = "<dict><key>keyCode</key><integer>11</integer><key>modifiers</key><integer>786432</integer>"
        + "<key>key</key><string>B</string></dict>"

    @MainActor
    private func launch(closing: String) -> XCUIApplication {
        let app = XCUIApplication()
        // No app is hidden, so the bar shows one line of text.
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", "()", "-hiddenBarShortcut", shortcut,
            "-hiddenBarClosing", "<dict>\(closing)</dict>",
        ]
        app.launch()
        return app
    }

    @MainActor
    func testOnlyTheUserClosesTheBar() {
        // The time is on too, and must not count.
        let app = launch(closing: "<key>timer</key><true/><key>seconds</key><integer>2</integer>"
            + "<key>onlyByUser</key><true/>")
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.staticTexts["No hidden apps"]
        let corner = icon.coordinate(withNormalizedOffset: .zero)
        let empty = corner.withOffset(CGVector(dx: -200, dy: 5))

        empty.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        corner.withOffset(CGVector(dx: -200, dy: 300)).click()
        XCTAssertFalse(bar.waitForNonExistence(timeout: 4), "No click elsewhere and no time closes the bar")
        empty.click()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 2), "The click on the empty menu bar that opened it does")

        // The bar has no keyboard after a click, and MenuMan is not the app in front.
        icon.click()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(bar.waitForNonExistence(timeout: 2), "Escape closes the bar after a click too")
    }

    @MainActor
    func testTheTimeClosesTheBarUnlessThePointerIsOverIt() {
        let app = launch(closing: "<key>clickElsewhere</key><false/><key>timer</key><true/>"
            + "<key>seconds</key><integer>10</integer>")
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.staticTexts["No hidden apps"]
        let elsewhere = icon.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: -200, dy: 300))

        elsewhere.hover()
        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertFalse(bar.waitForNonExistence(timeout: 6), "The bar stays for its 10 seconds")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 6), "And closes after them")

        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.hover()
        XCTAssertFalse(bar.waitForNonExistence(timeout: 12), "The time doesn't run with the pointer over the bar")
        elsewhere.hover()
        XCTAssertTrue(bar.exists, "It starts again when the pointer leaves")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 12))
    }
}
