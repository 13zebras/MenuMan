import AppKit
@testable import MenuManCore
import Testing

private let extras = "com.apple.systemuiserver"

/// Apple's own items: an app gets a record that MenuMan adds, and a Control Center module has its own setting.
@MainActor
final class AppleItemsTests {
    let store = FakeStore(fixture())
    let modules = FakeModules(["Sound": 18, "WiFi": 2])
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    let defaults: UserDefaults

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name would leave a file in ~/Library/Preferences, even after its removal.
        defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// MenuMan as it is after a launch, with what the last one saved. Without a restore before it, that one crashed.
    func launch() -> MenuBarSwitches {
        let switches = MenuBarSwitches(store: store, defaults: defaults, modules: modules)
        switches.applyLists()
        return switches
    }

    var stored: [String: Bool] {
        get throws { try TrackedApps(data: store.data).isAllowed }
    }

    var settings: NSDictionary { modules.values as NSDictionary }

    @Test
    func `only the listed items of Apple's can be hidden`() {
        for item in AppleItem.all {
            #expect(MenuBarSwitches.canHide(item.id, ownBundleID: nil), "\(item.name)")
        }
        #expect(Set(AppleItem.all.map(\.id)).count == AppleItem.all.count)
        for id in [
            "com.apple.menuextra.clock", "com.apple.menuextra.controlcenter", "com.apple.controlcenter",
            "com.apple.menuextra.Sound", "com.apple.controlcenter.sound",
        ] {
            #expect(!MenuBarSwitches.canHide(id, ownBundleID: nil), "\(id)")
        }
    }

    @Test
    func `every item has a symbol that macOS knows`() {
        for item in AppleItem.all {
            #expect(NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) != nil, "\(item.name)")
        }
    }

    @Test
    func `hiding an Apple app adds a record that is off, and showing it removes the record`() throws {
        let switches = launch()
        switches.move(extras, to: .hidden)
        #expect(try stored == [caffeine: true, timer: true, extras: false])
        switches.move(extras, to: .visible)
        #expect(try text(store.data) == text(fixture()))
        #expect(!switches.isWaitingToShow(extras))
    }

    @Test
    func `quitting removes the added record, also after a crash, and the next launch adds it again`() throws {
        launch().move(extras, to: .alwaysHidden)
        let relaunched = launch()
        #expect(try stored[extras] == false)
        #expect(relaunched.restore())
        #expect(try text(store.data) == text(fixture()))
        #expect(defaults.stringArray(forKey: "appleRecordsAdded") == [])
        #expect(defaults.stringArray(forKey: "appsToTurnOn") == [])
        _ = launch()
        #expect(try stored[extras] == false)
    }

    @Test
    func `a record that macOS had for an Apple app is switched, and never removed`() throws {
        store.data = try tracked([extras, caffeine])
        let switches = launch()
        switches.move(extras, to: .hidden)
        #expect(try stored == [extras: false, caffeine: true])
        #expect(switches.restore())
        #expect(try stored == [extras: true, caffeine: true])
    }

    /// macOS's settings with a record for the old menu extras, which has fields that MenuMan doesn't write.
    private func ownRecord(isOn: Bool) throws -> Data {
        let key = ["bundle": ["_0": extras]]
        let value: [String: Any] = ["isAllowed": isOn, "location": key, "menuItemLocations": [key, key], "future": 7]
        return try binary([key, value, ["bundle": ["_0": caffeine]], ["isAllowed": true]])
    }

    @Test(arguments: [false, true], [false, true])
    func `a record that macOS had is as before after a quit, also if it was lost, replaced, and back`(
        isOn: Bool, relaunch: Bool,
    ) throws {
        store.data = try ownRecord(isOn: isOn)
        let before = try text(store.data)
        let switches = launch()
        switches.move(extras, to: .hidden)
        let hidden = store.data
        try store.changeOutside(tracked([caffeine]))
        #expect(try stored == [caffeine: true, extras: false])
        #expect(defaults.stringArray(forKey: "appleRecordsAdded") ?? [] == [])
        store.changeOutside(hidden)
        #expect((relaunch ? launch() : switches).restore())
        #expect(try text(store.data) == before)
    }

    @Test
    func `a lost record that couldn't be replaced at once is still turned on at quit`() throws {
        store.data = try ownRecord(isOn: true)
        let switches = launch()
        switches.move(extras, to: .hidden)
        store.ignoresWrites = true
        try store.changeOutside(tracked([caffeine]))
        store.ignoresWrites = false
        switches.retry()
        #expect(try stored[extras] == false)
        #expect(switches.restore())
        #expect(try stored[extras] == true)
        #expect(defaults.stringArray(forKey: "appsToTurnOn") == [])
    }

    @Test
    func `a quit can leave only a program without a bundle, and the next launch reads that`() throws {
        store.data = try tracked([])
        let switches = launch()
        switches.move(extras, to: .hidden)
        let records = try #require(try PropertyListSerialization.propertyList(from: store.data, format: nil) as? [Any])
        try store.changeOutside(binary(records + adHocRecord()))
        #expect(switches.restore())
        #expect(switches.problem == nil)
        #expect(try text(store.data) == text(binary(adHocRecord())))
        #expect(launch().problem == nil)
        #expect(try stored == [extras: false])
    }

    @Test
    func `a removal that had no effect is a failed quit, and the next launch still removes the record`() throws {
        let switches = launch()
        switches.move(extras, to: .hidden)
        store.ignoresWrites = true
        #expect(!switches.restore())
        #expect(switches.problem == .writeFailed)
        #expect(try stored[extras] == false)
        #expect(defaults.stringArray(forKey: "appleRecordsAdded") == [extras])
        store.ignoresWrites = false
        #expect(launch().restore())
        #expect(try text(store.data) == text(fixture()))
    }

    @Test
    func `a removal that had no effect is not tried again at every report`() throws {
        let switches = launch()
        switches.move(extras, to: .hidden)
        store.ignoresWrites = true
        switches.move(extras, to: .visible)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isAllowed[extras] == false)
        let writes = store.writes
        for _ in 1 ... 3 {
            store.reportChange()
        }
        #expect(store.writes == writes)
        store.ignoresWrites = false
        switches.retry()
        #expect(switches.problem == nil)
        #expect(try text(store.data) == text(fixture()))
    }

    @Test
    func `an added record that macOS ignored is not written again at every report`() throws {
        let switches = launch()
        store.ignoresWrites = true
        switches.move(extras, to: .hidden)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isAllowed[extras] == nil)
        let writes = store.writes
        for _ in 1 ... 3 {
            store.reportChange()
        }
        #expect(store.writes == writes)
        store.ignoresWrites = false
        switches.retry()
        #expect(switches.problem == nil)
        #expect(try stored[extras] == false)
    }

    /// A number is no switch either: hiding and quitting would turn it into a Boolean.
    @Test(arguments: ["maybe", "0", "1"])
    func `an Apple app with a record that MenuMan can't read gets no second one, and keeps its own`(
        odd: String,
    ) throws {
        let records: [[String: Any]] = [
            ["bundle": ["_0": extras]], ["isAllowed": (Int(odd) as Any?) ?? odd], ["bundle": ["_0": caffeine]],
            ["isAllowed": true],
        ]
        store.data = try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
        let before = try text(store.data)
        let switches = launch()
        switches.move(extras, to: .hidden)
        #expect(try text(store.data) == before)
        #expect(defaults.stringArray(forKey: "appleRecordsAdded") ?? [] == [])
        #expect(switches.restore())
        #expect(try text(store.data) == before)
    }

    @Test
    func `picking a hidden Apple app turns its record on for the pick only`() throws {
        let switches = launch()
        switches.move(extras, to: .hidden)
        #expect(switches.showForPick(extras))
        #expect(try stored[extras] == true)
        switches.endPick()
        #expect(try stored[extras] == false)
        #expect(switches.showForPick(extras))
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture()))
    }
}
