import AppKit
import XCTest

/// Only a real menu bar shows which clicks and keys reach the bar, and where the pointer is.
final class HiddenBarClosingTests: XCTestCase {
    /// Control-Option-B. A click takes the test seconds, and a key press doesn't.
    private let shortcut = "<dict><key>keyCode</key><integer>11</integer><key>modifiers</key><integer>786432</integer>"
        + "<key>key</key><string>B</string></dict>"

    /// - Parameter hidden: Without a hidden app, the bar has only the Text Input entry.
    @MainActor
    private func launch(closing: String, hidden: String = "()") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES", "-hiddenApps", hidden, "-hiddenBarShortcut", shortcut,
            "-hiddenBarClosing", "<dict>\(closing)</dict>",
        ]
        app.launch()
        return app
    }

    @MainActor
    func testOnlyTheUserClosesTheBar() throws {
        // The time is on too, and must not count.
        let app = launch(closing: "<key>timer</key><true/><key>seconds</key><integer>2</integer>"
            + "<key>onlyByUser</key><true/>")
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        let bar = app.buttons["Text Input"].firstMatch
        let corner = icon.coordinate(withNormalizedOffset: .zero)
        let empty = try MenuBar.emptySpot(leftOf: icon)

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
        let bar = app.buttons["Text Input"].firstMatch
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

    /// Needs a running app whose menu bar icon opens a menu on a press. The VMs have `build/test-apps/PickMenu.app`.
    @MainActor
    func testTheBarStaysOpenAfterAPickAndItsTimeWaits() throws {
        let pickMenu = "com.13zebras.test.PickMenu"
        // XCUIApplication raises an exception if the helper isn't installed on this Mac.
        try XCTSkipUnless(
            NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == pickMenu },
            "PickMenu isn't running",
        )
        let picked = XCUIApplication(bundleIdentifier: pickMenu)
        try XCTSkipUnless(XCUIApplication(bundleIdentifier: "com.apple.TextEdit").state == .notRunning)
        let app = launch(
            closing: "<key>pick</key><false/><key>clickElsewhere</key><false/><key>timer</key><true/>"
                + "<key>seconds</key><integer>5</integer>",
            hidden: "(\(pickMenu),com.apple.TextEdit)",
        )
        defer { app.terminate() }
        let icon = app.statusItems["DEV MenuMan"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
        let elsewhere = icon.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: -200, dy: 300))
        elsewhere.hover()
        let entry = app.buttons["PickMenu"].firstMatch
        // A closed menu's entries stay in the Accessibility tree, without a size.
        let menuEntry = picked.menuItems["Pick Menu Entry"]

        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        let message = app.staticTexts["TextEdit isn’t running."].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 3))
        XCTAssertFalse(message.waitForNonExistence(timeout: 3), "The time starts in full at the message")
        XCTAssertTrue(message.waitForNonExistence(timeout: 5), "And closes the bar under a message that ends a pick")

        app.typeKey("b", modifierFlags: [.control, .option])
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        app.typeKey(.return, modifierFlags: [])
        sleep(8)
        XCTAssertGreaterThan(menuEntry.frame.width, 0, "Return opens the menu, and the time doesn't close it")
        XCTAssertTrue(entry.exists, "The bar stays open after the pick, and while the menu is open")
        // The test's Escape returns only after 10 seconds. The pointer keeps the time from running meanwhile.
        entry.hover()
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(entry.exists, "The first Escape isn't for the bar")
        XCTAssertEqual(menuEntry.frame.width, 0, "It closes the menu")
        elsewhere.hover()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 8), "The time runs again after the pick")
    }

    /// MenuMan's icon and Escape close the bar whatever the closing settings are.
    @MainActor
    func testTheIconAndEscapeAlwaysCloseTheBar() {
        let settings = [
            "pick on, click elsewhere on, time on": "<key>pick</key><true/><key>clickElsewhere</key><true/>"
                + "<key>timer</key><true/><key>seconds</key><integer>30</integer>",
            "pick on, click elsewhere off, time on": "<key>pick</key><true/><key>clickElsewhere</key><false/>"
                + "<key>timer</key><true/><key>seconds</key><integer>30</integer>",
            "pick off, click elsewhere on, time on": "<key>pick</key><false/><key>clickElsewhere</key><true/>"
                + "<key>timer</key><true/><key>seconds</key><integer>30</integer>",
            "pick on only": "<key>pick</key><true/><key>clickElsewhere</key><false/><key>timer</key><false/>",
            "time on only": "<key>pick</key><false/><key>clickElsewhere</key><false/>"
                + "<key>timer</key><true/><key>seconds</key><integer>30</integer>",
            "click elsewhere on only": "<key>pick</key><false/><key>clickElsewhere</key><true/>"
                + "<key>timer</key><false/>",
            "only by the user": "<key>onlyByUser</key><true/>",
        ]
        let runs = settings.sorted { $0.key < $1.key }.flatMap { setting in [false, true].map { (setting, $0) } }
        for ((setting, closing), settingsInFront) in runs {
            let app = launch(closing: closing)
            let icon = app.statusItems["DEV MenuMan"]
            XCTAssertTrue(icon.waitForExistence(timeout: 10), app.debugDescription)
            let bar = app.buttons["Text Input"].firstMatch
            if settingsInFront {
                // MenuMan is then the active app.
                icon.rightClick()
                icon.menuItems["Settings…"].click()
                XCTAssertTrue(app.windows["DEV MenuMan Settings"].waitForExistence(timeout: 5))
            }
            let name = settingsInFront ? "\(setting), Settings in front" : setting
            for round in 1 ... 2 {
                MenuBar.realClick(icon)
                XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(name), round \(round): the icon opens the bar")
                sleep(1)
                MenuBar.realClick(icon)
                XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "\(name), round \(round): the icon closes the bar")
            }
            MenuBar.realClick(icon)
            XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(name): the icon opens the bar")
            sleep(1)
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "\(name): Escape closes the bar")
            app.typeKey("b", modifierFlags: [.control, .option])
            XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(name): the shortcut opens the bar")
            MenuBar.realClick(icon)
            XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "\(name): the icon closes the bar the shortcut opened")
            app.terminate()
        }
    }
}
