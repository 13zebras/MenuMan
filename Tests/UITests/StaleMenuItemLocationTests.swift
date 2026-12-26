import AppKit
import XCTest

final class StaleMenuItemLocationTests: XCTestCase {
    /// Start in the build folder under home, where macOS registers the executable path. Then run the same bundle
    /// from /Applications, where macOS uses its bundle ID but keeps the old record.
    @MainActor
    func testRepairsAndRestoresTheSwitchWithoutRestartingTheMenuBar() throws {
        let files = FileManager.default
        let applications = URL(filePath: "/Applications")
        try XCTSkipUnless(files.isWritableFile(atPath: applications.path), "Needs a writable VM Applications folder")
        let directory = applications.appending(path: "MenuMan UITest \(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }

        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let original = products.appending(path: "SlowPress.app")
        let copied = directory.appending(path: original.lastPathComponent)
        try files.copyItem(at: original, to: copied)

        let agentID = "com.apple.MenuBarAgent"
        let agent = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: agentID).first)
        let item = XCUIApplication(bundleIdentifier: agentID).buttons["SP"]
        let home = XCUIApplication(url: original)
        home.launch()
        XCTAssertTrue(item.waitForExistence(timeout: 10), "The original copy registers its icon")
        home.terminate()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))

        let relocated = XCUIApplication(url: copied)
        relocated.launch()
        defer { relocated.terminate() }
        XCTAssertTrue(item.waitForExistence(timeout: 10), "The relocated copy shows its icon")
        let live = try XCTUnwrap(NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.13zebras.test.SlowPress").first)
        XCTAssertEqual(live.bundleURL?.standardizedFileURL.path, copied.standardizedFileURL.path)

        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES",
            "-hiddenApps", "(com.13zebras.test.SlowPress)", "-alwaysHiddenApps", "()",
        ]
        app.launch()
        defer { if app.state != .notRunning { quit(app) } }
        XCTAssertTrue(item.waitForNonExistence(timeout: 10), "MenuMan hides the relocated copy")
        XCTAssertFalse(agent.isTerminated, "The same MenuBarAgent applies the repair")

        quit(app)
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Quitting restores the switch")
        XCTAssertFalse(agent.isTerminated)
    }

    @MainActor
    private func quit(_ app: XCUIApplication) {
        let icon = app.statusItems["DEV MenuMan"]
        icon.rightClick()
        icon.menuItems["Quit DEV MenuMan"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }
}
