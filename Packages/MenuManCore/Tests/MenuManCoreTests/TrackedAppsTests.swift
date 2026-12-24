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

    /// A number is no switch either: a write would turn it into a Boolean.
    @Test(arguments: ["maybe", "0", "1"])
    func `leaves a record whose switch is no Boolean, and adds no second one for its app`(odd: String) throws {
        let value = (Int(odd) as Any?) ?? odd
        let records: [Any] = [["bundle": ["_0": "com.apple.systemuiserver"]], ["isAllowed": value]]
        let data = try binary(records + [["bundle": ["_0": caffeine]], ["isAllowed": true]])
        var apps = try TrackedApps(data: data)
        #expect(apps.isAllowed == [caffeine: true])
        let added = apps.add("com.apple.systemuiserver")
        #expect(!added)
        apps.setAllowed(false, for: "com.apple.systemuiserver")
        apps.setAllowed(true, for: "com.apple.systemuiserver")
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
        let adHoc = ["adhocBinary": ["_0": ["relative": "file:///tmp/tool"]]]
        for data in try [
            binary(["odd"]), binary(["key", "value"]), binary(["app": "value"]), Data("nonsense".utf8),
            binary([adHoc, ["isAllowed": 1]]), binary([["adhocBinary": "tool"], ["isAllowed": true]]),
        ] {
            #expect(throws: SwitchProblem.unreadable) { try TrackedApps(data: data) }
        }
    }

    @Test
    func `reads a list with only a program without a bundle, as a removal can leave it`() throws {
        let adHoc = try adHocRecord()
        var apps = try TrackedApps(data: binary(adHoc))
        #expect(apps.isAllowed.isEmpty)
        // The macro can't call what changes `apps`.
        let added = apps.add("com.apple.systemuiserver")
        #expect(added)
        apps.remove("com.apple.systemuiserver")
        #expect(try text(apps.data()) == text(binary(adHoc)))
        #expect(try TrackedApps(data: apps.data()).isAllowed.isEmpty)
    }
}
