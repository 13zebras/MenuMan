import Foundation
@testable import MenuManCore
import Testing

private let extras = "com.apple.systemuiserver"
private let sound = "com.apple.menuextra.sound"
private let wifi = "com.apple.menuextra.wifi"
private let bluetooth = "com.apple.menuextra.bluetooth"
private let hearing = "com.apple.menuextra.hearing"

/// Control Center's modules: each has its own setting, which MenuMan changes and puts back.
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
    func `a module that fails once when its pick ends is hidden at the second attempt`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        #expect(switches.showForPick(sound))
        modules.failsNextWrite = true
        switches.endPick()
        #expect(settings == ["Sound": 8, "WiFi": 2])
        #expect(switches.problem == nil)
    }

    @Test
    func `a hidden module can be picked while the switches have a problem, but an app can't`() {
        let switches = launch()
        switches.setLists(hidden: [sound, caffeine, extras], alwaysHidden: [])
        store.problem = .noAccess
        #expect(switches.showForPick(sound))
        #expect(settings == ["Sound": 18, "WiFi": 2])
        switches.endPick()
        #expect(settings == ["Sound": 8, "WiFi": 2])
        #expect(!switches.showForPick(caffeine))
        #expect(!switches.showForPick(extras))
    }

    @Test
    func `showing everything stays on when a module fails, and Try Again shows the module`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        modules.failsWrites = true
        switches.setShowingEverything(true)
        #expect(switches.isShowingEverything)
        #expect(switches.problem == .writeFailed)
        #expect(settings == ["Sound": 8, "WiFi": 2])
        modules.failsWrites = false
        switches.retry()
        #expect(switches.isShowingEverything)
        #expect(switches.problem == nil)
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `a module has no rule for the app in front, from a file, a saved setting, or the editor`() throws {
        var front = ShowRules()
        front.frontmost = true
        var both = front
        both.power = .battery
        var power = ShowRules()
        power.power = .battery
        let rules = [sound: front, wifi: both, caffeine: front]
        let switches = launch()
        switches.setLists(hidden: [sound, wifi, caffeine], alwaysHidden: [], rules: rules)
        #expect(switches.showRules == [wifi: power, caffeine: front])
        switches.setRules(front, for: wifi)
        #expect(switches.showRules == [caffeine: front])
        // As an older version saved them.
        try defaults.set(JSONEncoder().encode(rules), forKey: "showRules")
        #expect(launch().showRules == [wifi: power, caffeine: front])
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
