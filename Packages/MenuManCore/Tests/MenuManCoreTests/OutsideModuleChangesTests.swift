import Foundation
@testable import MenuManCore
import Testing

private let sound = "com.apple.menuextra.sound"
private let wifi = "com.apple.menuextra.wifi"

/// What System Settings, or another app, does to Control Center's modules while MenuMan runs. The same rules as for
/// the switches.
extension AppleItemsTests {
    private func notedValue(_ id: String) -> [Int]? {
        defaults.dictionary(forKey: "appleModuleValues")?[id] as? [Int]
    }

    private func showOnExternalPower(_ id: String, in switches: MenuBarSwitches) {
        var rules = ShowRules()
        rules.power = .external
        switches.setRules(rules, for: id)
        switches.updateRules(onPower(.external))
    }

    private func onPower(_ power: ShowRules.Power) -> RuleConditions {
        var conditions = RuleConditions()
        conditions.power = power
        conditions.running = ["com.apple.controlcenter": .distantPast]
        return conditions
    }

    /// 2 shows a module only while it is active.
    @Test(arguments: [18, 2])
    func `a Hidden module turned on elsewhere becomes visible, and keeps that setting`(value: Int) {
        let switches = launch()
        switches.setLists(hidden: [sound, wifi], alwaysHidden: [])
        modules.changeOutside("WiFi", to: value)
        #expect(switches.hidden == [sound])
        #expect(settings == ["Sound": 8, "WiFi": value])
        #expect(notedValue(wifi) == nil)
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": value])
    }

    @Test
    func `an Always Hidden module turned on elsewhere is hidden again, and a quit puts the new setting back`() {
        modules.values["Sound"] = 8
        let switches = launch()
        switches.move(sound, to: .alwaysHidden)
        switches.move(wifi, to: .alwaysHidden)
        for value in [2, 18, 2, 18] {
            modules.changeOutside("Sound", to: value)
            #expect(settings == ["Sound": 8, "WiFi": 8])
            #expect(notedValue(sound) == [value])
        }
        // One for each time it was turned on, and one for Wi‑Fi.
        #expect(modules.writes == 5)
        #expect(switches.alwaysHidden == [sound, wifi])
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `an outside change survives a crash of MenuMan`() {
        launch().move(wifi, to: .alwaysHidden)
        let switches = launch()
        modules.changeOutside("WiFi", to: 18)
        #expect(settings == ["Sound": 18, "WiFi": 8])
        #expect(launch().restore())
        #expect(settings == ["Sound": 18, "WiFi": 18])
        #expect(switches.alwaysHidden == [wifi])
    }

    @Test
    func `a setting that is removed, or that hides in another way, is no reason to leave Hidden`() {
        let switches = launch()
        switches.setLists(hidden: [sound, wifi], alwaysHidden: [])
        modules.changeOutside("Sound", to: nil)
        modules.changeOutside("WiFi", to: 24)
        #expect(switches.hidden == [sound, wifi])
        #expect(settings == ["Sound": 8, "WiFi": 8])
        #expect(switches.restore())
        #expect(settings == ["WiFi": 24])
    }

    @Test
    func `a change that isn't reported yet counts too, for a move, a pick, and a quit`() {
        let switches = launch()
        switches.setLists(hidden: [sound, wifi], alwaysHidden: [])
        modules.values["Sound"] = 2
        switches.move(sound, to: .alwaysHidden)
        #expect(switches.alwaysHidden == [sound])
        modules.values["WiFi"] = 18
        #expect(!switches.showForPick(wifi))
        #expect(switches.hidden == [])
        modules.values["Sound"] = 16
        #expect(switches.restore())
        #expect(settings == ["Sound": 16, "WiFi": 18])
    }

    @Test
    func `changes of MenuMan's own are not taken for the user's`() {
        let switches = launch()
        switches.setLists(hidden: [sound], alwaysHidden: [wifi])
        showOnExternalPower(sound, in: switches)
        modules.onChange?()
        #expect(switches.showForPick(sound))
        modules.onChange?()
        switches.endPick()
        switches.setShowingEverything(true)
        modules.onChange?()
        switches.setShowingEverything(false)
        switches.updateRules(onPower(.battery))
        modules.onChange?()
        #expect(switches.hidden == [sound] && switches.alwaysHidden == [wifi])
        #expect(settings == ["Sound": 8, "WiFi": 8])
        #expect(notedValue(sound) == [18] && notedValue(wifi) == [2])
        let writes = modules.writes
        for _ in 1 ... 3 { modules.onChange?() }
        #expect(modules.writes == writes)
    }

    @Test
    func `a module turned off elsewhere during a pick ends the pick, and stays off`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        #expect(switches.showForPick(sound))
        modules.changeOutside("Sound", to: 8)
        #expect(switches.picked == nil)
        #expect(switches.hidden == [sound])
        #expect(switches.restore())
        #expect(settings == ["Sound": 8, "WiFi": 2])
    }

    @Test
    func `a module turned off elsewhere stays off until its rule matches again`() {
        let switches = launch()
        switches.move(sound, to: .hidden)
        showOnExternalPower(sound, in: switches)
        #expect(settings == ["Sound": 18, "WiFi": 2])
        modules.changeOutside("Sound", to: 8)
        switches.updateRules(onPower(.external))
        #expect(settings == ["Sound": 8, "WiFi": 2])
        switches.updateRules(onPower(.battery))
        switches.updateRules(onPower(.external))
        #expect(settings == ["Sound": 18, "WiFi": 2])
    }

    @Test
    func `a module turned off elsewhere is shown again by Show Everything, and turned off at quit`() {
        let switches = launch()
        switches.move(sound, to: .alwaysHidden)
        switches.setShowingEverything(true)
        modules.changeOutside("Sound", to: 8)
        #expect(settings == ["Sound": 18, "WiFi": 2])
        #expect(switches.restore())
        #expect(settings == ["Sound": 8, "WiFi": 2])
    }

    @Test
    func `the lists win over what changes a module during sleep, and MenuMan watches again after it`() {
        let switches = launch()
        switches.setLists(hidden: [sound, wifi], alwaysHidden: [])
        switches.pause()
        #expect(modules.onChange == nil)
        modules.changeOutside("WiFi", to: 18)
        switches.applyLists()
        #expect(switches.hidden == [sound, wifi])
        #expect(settings == ["Sound": 8, "WiFi": 8])
        #expect(notedValue(wifi) == [2])
        modules.changeOutside("Sound", to: 18)
        #expect(switches.hidden == [wifi])
    }

    @Test
    func `watches the modules without access to the switches, and stops before a quit restores them`() {
        let switches = launch()
        switches.setLists(hidden: [sound], alwaysHidden: [wifi])
        store.problem = .noAccess
        switches.applyLists()
        modules.changeOutside("WiFi", to: 18)
        #expect(settings == ["Sound": 8, "WiFi": 8])
        modules.changeOutside("Sound", to: 2)
        #expect(switches.hidden == [])
        #expect(switches.problem == .noAccess)
        _ = switches.restore()
        #expect(modules.onChange == nil)
        #expect(settings == ["Sound": 2, "WiFi": 18])
    }

    @Test
    func `a hide that fails after an outside change is not tried at every report, and keeps the new setting`() {
        let switches = launch()
        switches.move(wifi, to: .alwaysHidden)
        modules.failsWrites = true
        modules.changeOutside("WiFi", to: 18)
        #expect(switches.problem == .writeFailed)
        modules.failsWrites = false
        let writes = modules.writes
        modules.onChange?()
        #expect(modules.writes == writes)
        switches.retry()
        #expect(switches.problem == nil)
        #expect(settings == ["Sound": 18, "WiFi": 8])
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 18])
    }

    @Test
    func `a restore that failed doesn't overwrite what the user sets later`() {
        let switches = launch()
        switches.move(wifi, to: .hidden)
        modules.failsWrites = true
        switches.move(wifi, to: .visible)
        #expect(settings == ["Sound": 18, "WiFi": 8])
        modules.failsWrites = false
        modules.changeOutside("WiFi", to: 18)
        #expect(switches.problem == nil)
        #expect(switches.restore())
        #expect(settings == ["Sound": 18, "WiFi": 18])
    }
}
