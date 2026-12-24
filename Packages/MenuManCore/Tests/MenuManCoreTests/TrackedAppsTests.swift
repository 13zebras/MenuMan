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
    func `adds a record with the switch on, and removes it without a trace`() throws {
        var apps = try TrackedApps(data: fixture())
        // The macro can't call what changes `apps`.
        let added = [apps.add("com.apple.systemuiserver"), apps.add(caffeine)]
        #expect(added == [true, false])
        #expect(apps.isAllowed == [caffeine: true, timer: true, "com.apple.systemuiserver": true])
        let records = try #require(try PropertyListSerialization.propertyList(from: apps.data(), format: nil) as? [Any])
        let location = ["bundle": ["_0": "com.apple.systemuiserver"]]
        #expect(records[records.count - 2] as? [String: [String: String]] == location)
        let record = try #require(records.last as? [String: Any])
        #expect(record["location"] as? [String: [String: String]] == location)
        #expect(record["menuItemLocations"] as? [[String: [String: String]]] == [location])

        apps.remove("com.apple.systemuiserver")
        apps.remove("com.example.unknown")
        #expect(try text(apps.data()) == text(fixture()))
    }

    @Test
    func `leaves a record whose switch it can't read, and adds no second one for its app`() throws {
        let records = [["bundle": ["_0": "com.apple.systemuiserver"]], ["isAllowed": "maybe"]]
        let data = try binary(records + [["bundle": ["_0": caffeine]], ["isAllowed": true]])
        var apps = try TrackedApps(data: data)
        let added = apps.add("com.apple.systemuiserver")
        #expect(!added)
        apps.remove("com.apple.systemuiserver")
        #expect(try text(apps.data()) == text(data))
        apps.remove(caffeine)
        #expect(try text(apps.data()) == text(binary(records)))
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
