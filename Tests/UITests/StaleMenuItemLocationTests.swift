import AppKit
import XCTest

final class StaleMenuItemLocationTests: XCTestCase {
    /// Start under home, where macOS registers the executable path. Then run the same bundle
    /// from /Applications, where macOS uses its bundle ID but keeps the old record.
    @MainActor
    func testRepairsAndRestoresTheSwitchWithoutRestartingTheMenuBar() throws {
        let files = FileManager.default
        let applications = URL(filePath: "/Applications")
        try XCTSkipUnless(files.isWritableFile(atPath: applications.path), "Needs a writable VM Applications folder")
        let token = UUID().uuidString
        let bundleID = "com.13zebras.test.StaleLocation.\(token)"
        let directory = applications.appending(path: "MenuMan UITest \(token)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }

        let original = try makeFixture(bundleID: bundleID, token: token)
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
        let live = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first)
        XCTAssertEqual(live.bundleURL?.standardizedFileURL.path, copied.standardizedFileURL.path)

        let app = XCUIApplication()
        app.launchArguments = [
            "-startAtLoginWasSetUp", "YES",
            "-hiddenApps", "(\(bundleID))", "-alwaysHiddenApps", "()",
        ]
        app.launch()
        defer { if app.state != .notRunning { quit(app) } }
        XCTAssertTrue(item.waitForNonExistence(timeout: 10), "MenuMan hides the relocated copy")
        XCTAssertFalse(agent.isTerminated, "The same MenuBarAgent applies the repair")

        quit(app)
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Quitting restores the switch")
        XCTAssertFalse(agent.isTerminated)
    }

    private func makeFixture(bundleID: String, token: String) throws -> URL {
        let files = FileManager.default
        let directory = files.homeDirectoryForCurrentUser.appending(path: ".menuman-uitest-\(token)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let products = Bundle.main.bundleURL.deletingLastPathComponent()
        let fixture = directory.appending(path: "SlowPress.app")
        try files.copyItem(at: products.appending(path: fixture.lastPathComponent), to: fixture)

        // A prior test's repaired location survives quit. Give this fixture a fresh record.
        let info = fixture.appending(path: "Contents/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil)
        var values = try XCTUnwrap(plist as? [String: Any])
        values["CFBundleIdentifier"] = bundleID
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: info)
        let signing = try Process.run(
            URL(filePath: "/usr/bin/codesign"),
            arguments: ["--force", "--sign", "-", fixture.path],
        )
        signing.waitUntilExit()
        return try XCTUnwrap(signing.terminationStatus == 0 ? fixture : nil, "Could not sign the temporary fixture")
    }

    @MainActor
    private func quit(_ app: XCUIApplication) {
        let icon = app.statusItems["DEV MenuMan"]
        icon.rightClick()
        icon.menuItems["Quit DEV MenuMan"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }
}
