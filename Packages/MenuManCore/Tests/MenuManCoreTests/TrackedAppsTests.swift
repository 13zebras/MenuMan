import Foundation
@testable import MenuManCore
import Testing

struct TrackedAppsTests {
    @Test
    func `reads each app's switch, and skips what it doesn't know`() throws {
        #expect(try TrackedApps(data: fixture(timer: false)).isAllowed == [caffeine: true, timer: false])
    }

    @Test(arguments: [caffeine, timer])
    func `changes only the switch of the one app`(bundleID: String) throws {
        var apps = try TrackedApps(data: fixture())
        apps.setAllowed(false, for: bundleID)
        let expected = fixture(caffeine: bundleID != caffeine, timer: bundleID != timer)
        #expect(try text(apps.data()) == text(expected))
        apps.setAllowed(true, for: bundleID)
        #expect(try text(apps.data()) == text(fixture()))
    }

    @Test
    func `leaves the list as it is for an app without a record`() throws {
        var apps = try TrackedApps(data: fixture())
        apps.setAllowed(false, for: "com.example.unknown")
        #expect(try text(apps.data()) == text(fixture()))
    }

    @Test
    func `accepts an empty list`() throws {
        #expect(try TrackedApps(data: binary([String]())).isAllowed.isEmpty)
    }

    @Test
    func `refuses a layout it doesn't know`() throws {
        for data in try [binary(["odd"]), binary(["key", "value"]), binary(["app": "value"]), Data("nonsense".utf8)] {
            #expect(throws: SwitchProblem.unreadable) { try TrackedApps(data: data) }
        }
    }

    private func binary(_ plist: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }
}
