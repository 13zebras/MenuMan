import AppKit
@testable import MenuManCore
import Testing

private let extras = "com.apple.systemuiserver"
private let sound = "com.apple.menuextra.sound"
private let wifi = "com.apple.menuextra.wifi"
private let bluetooth = "com.apple.menuextra.bluetooth"
private let hearing = "com.apple.menuextra.hearing"

/// Apple's own items: an app gets a record that MenuMan adds, and a Control Center module has its own setting.
@MainActor
final class AppleItemsTests {
    private let store = FakeStore(fixture())
    private let modules = FakeModules(["Sound": 18, "WiFi": 2])
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let defaults: UserDefaults

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name would leave a file in ~/Library/Preferences, even after its removal.
        defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// MenuMan as it is after a launch, with what the last one saved. Without a restore before it, that one crashed.
    private func launch() -> MenuBarSwitches {
        let switches = MenuBarSwitches(store: store, defaults: defaults, modules: modules)
        switches.applyLists()
        return switches
    }

    private var stored: [String: Bool] {
        get throws { try TrackedApps(data: store.data).isAllowed }
    }

    private var settings: NSDictionary { modules.values as NSDictionary }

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

/// Control Center's modules.
extension AppleItemsTests {
    @Test
    func `hiding a module writes Control Center's setting, and showing it puts the old value back`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        switches.move(bluetooth, to: .alwaysHidden)
        #expect(settings == ["Sound": 8, "WiFi": 2, "Bluetooth": 8])
        switches.move(sound, to: .visible)
        switches.move(bluetooth, to: .visible)
        #expect(settings == ["Sound": 18, "WiFi": 2])
        #expect(store.writes == 0)
    }

    @Test
    func `quitting restores each module's exact value, also after a crash, and the next launch hides it again`() {
        modules.values["Hearing"] = "odd"
        launch().setLists(hidden: [sound, wifi], alwaysHidden: [bluetooth, hearing])
        let hidden: NSDictionary = ["Sound": 8, "WiFi": 8, "Bluetooth": 8, "Hearing": 8]
        #expect(settings == hidden)
        let relaunched = launch()
        #expect(settings == hidden)
        #expect(relaunched.restore())
        #expect(settings == ["Sound": 18, "WiFi": 2, "Hearing": "odd"])
        #expect(defaults.dictionary(forKey: "appleModuleValues")?.isEmpty == true)
        _ = launch()
        #expect(settings == hidden)
    }

    @Test
    func `a module that can't be restored fails the quit, and keeps its old value for the next launch`() throws {
        let switches = launch()
        switches.move(sound, to: .hidden)
        switches.move(extras, to: .hidden)
        modules.failsWrites = true
        #expect(!switches.restore())
        #expect(switches.problem == .writeFailed)
        #expect(settings == ["Sound": 8, "WiFi": 2])
        // The switches are restored all the same.
        #expect(try text(store.data) == text(fixture()))
        #expect(defaults.dictionary(forKey: "appleModuleValues")?["com.apple.menuextra.sound"] as? [Int] == [18])
        modules.failsWrites = false
        #expect(launch().restore())
        #expect(settings == ["Sound": 18, "WiFi": 2])
        #expect(defaults.dictionary(forKey: "appleModuleValues")?.isEmpty == true)
    }

    @Test
    func `a module that can't be read or written is a problem, and nothing is recorded for it`() {
        let switches = launch()
        modules.failsReads = true
        switches.move(wifi, to: .hidden)
        #expect(switches.problem == .writeFailed)
        #expect(settings == ["Sound": 18, "WiFi": 2])
        modules.failsReads = false
        modules.failsWrites = true
        switches.retry()
        #expect(switches.problem == .writeFailed)
        modules.failsWrites = false
        switches.retry()
        #expect(switches.problem == nil)
        #expect(settings == ["Sound": 18, "WiFi": 8])
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `a module that can't be read doesn't keep a picked app in the menu bar`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(sound, to: .hidden)
        #expect(switches.showForPick(caffeine))
        #expect(try stored[caffeine] == true)
        modules.failsReads = true
        switches.endPick()
        #expect(try stored[caffeine] == false)
        #expect(switches.problem == .writeFailed)
        modules.failsReads = false
        switches.retry()
        #expect(switches.problem == nil)
    }

    @Test
    func `switches that can't be read don't keep a picked module in the menu bar, nor its setting at quit`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(sound, to: .hidden)
        #expect(switches.showForPick(sound))
        #expect(settings == ["Sound": 18, "WiFi": 2])
        store.problem = .noAccess
        switches.endPick()
        #expect(settings == ["Sound": 8, "WiFi": 2])
        #expect(switches.problem == .noAccess)
        #expect(!switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 2])
        // What the switches still need is kept for the next launch.
        #expect(defaults.stringArray(forKey: "appsToTurnOn") == [caffeine])
        store.problem = nil
        #expect(launch().restore())
        #expect(try text(store.data) == text(fixture()))
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `a rule shows a hidden module while Control Center runs`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        var rules = ShowRules()
        rules.power = .external
        switches.setRules(rules, for: sound)
        var conditions = RuleConditions()
        conditions.power = .external
        conditions.running = ["com.apple.controlcenter": .distantPast]
        switches.updateRules(conditions)
        #expect(switches.showReason(for: sound) == .external)
        #expect(settings == ["Sound": 18, "WiFi": 2])
        conditions.power = .battery
        switches.updateRules(conditions)
        #expect(switches.showReason(for: sound) == nil)
        #expect(settings == ["Sound": 8, "WiFi": 2])
        conditions.power = .external
        conditions.running = [sound: .distantPast]
        switches.updateRules(conditions)
        #expect(settings == ["Sound": 8, "WiFi": 2])
        // Control Center in front says nothing about one module.
        rules.frontmost = true
        switches.setRules(rules, for: sound)
        conditions.power = .battery
        conditions.running = ["com.apple.controlcenter": .distantPast]
        conditions.frontmost = "com.apple.controlcenter"
        switches.updateRules(conditions)
        #expect(switches.showReason(for: sound) == nil)
        #expect(settings == ["Sound": 8, "WiFi": 2])
    }

    @Test
    func `a pick shows a hidden module for its time only, and Show Everything shows all`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        switches.move(wifi, to: .alwaysHidden)
        #expect(switches.showForPick(sound))
        #expect(settings == ["Sound": 18, "WiFi": 8])
        switches.endPick()
        #expect(settings == ["Sound": 8, "WiFi": 8])
        #expect(!switches.showForPick(wifi))
        switches.setShowingEverything(true)
        #expect(settings == ["Sound": 18, "WiFi": 18])
        switches.setShowingEverything(false)
        #expect(settings == ["Sound": 8, "WiFi": 8])
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `lists Apple's items by name, never as new, and opens a module through Control Center`() async throws {
        let source = FakeSource()
        source.appleItems = AppleItem.all
        source.running = [RunningApp(bundleID: "com.apple.controlcenter", processID: 7, url: URL(filePath: "/CC.app"))]
        defaults.set([caffeine, timer], forKey: "sortedApps")
        let switches = launch()
        let apps = MenuBarApps(switches: switches, source: source, ownBundleID: nil, launchTime: .zero)
        apps.refresh()
        await apps.reading?.value
        #expect(Set(apps.all.map(\.id)).isSuperset(of: AppleItem.all.map(\.id)))
        #expect(!apps.hasNewApps && !apps.all.contains(where: \.isNew))

        switches.move(sound, to: .hidden)
        let entry = try #require(apps.hidden.first)
        #expect(entry.name == "Sound" && entry.isInstalled && entry.isRunning)
        source.events.continuation.yield(.pressing(7))
        source.events.continuation.yield(.opened)
        source.events.continuation.yield(.closed)
        apps.pick(entry) {}
        #expect(modules.values["Sound"] as? Int == 18)
        await apps.picking?.value
        #expect(source.pressed?.processes == [7] && source.pressed?.module == sound)
        #expect(modules.values["Sound"] as? Int == 8)
        #expect(apps.pickMessage == nil)
    }
}
