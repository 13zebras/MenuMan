import Foundation
@testable import MenuManCore
import Testing

extension SettingsFileTests {
    private var running: RuleConditions {
        var state = RuleConditions()
        state.running[caffeine] = .distantPast
        return state
    }

    private var front: RuleConditions {
        var state = running
        state.frontmost = caffeine
        return state
    }

    private func hideWithFrontRule(_ switches: MenuBarSwitches) {
        switches.move(caffeine, to: .hidden)
        var rule = ShowRules()
        rule.frontmost = true
        switches.setRules(rule, for: caffeine)
    }

    @Test
    func `one reveal lasts until both the launch interval and the companion end`() throws {
        let install = try install(), switches = install.switches
        switches.move(caffeine, to: .hidden)
        var rule = ShowRules()
        rule.launchSeconds = 10
        rule.companion = timer
        switches.setRules(rule, for: caffeine)
        let start = Date.now
        var state = running
        switches.updateRules(state)
        #expect(switches.showReason(for: caffeine) == nil)
        state.running[caffeine] = start
        switches.updateRules(state, now: start)
        #expect(switches.showReason(for: caffeine) == .launched)
        let end = start.addingTimeInterval(10)
        #expect(state.nextExpiry(for: switches.showRules, now: start) == end)
        state.running[timer] = .distantPast
        switches.updateRules(state, now: end)
        #expect(switches.showReason(for: caffeine) == .companion(timer))
        #expect(state.nextExpiry(for: switches.showRules, now: end) == nil)
        #expect(install.store.writes == 2)
        state.running[timer] = nil
        switches.updateRules(state, now: end)
        try install.expectStored(caffeine: false, timer: true)
        state.running[caffeine] = end
        switches.updateRules(state, now: end)
        #expect(switches.showReason(for: caffeine) == .launched)
        switches.updateRules(RuleConditions(), now: end)
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test
    func `power changes including sleep and a Mac without a battery`() throws {
        let install = try install(), switches = install.switches
        var battery = ShowRules(), external = ShowRules()
        battery.power = .battery
        external.power = .external
        switches.setLists(hidden: [caffeine, timer], alwaysHidden: [], rules: [caffeine: battery, timer: external])
        var state = running
        state.running[timer] = .distantPast
        switches.updateRules(state)
        try install.expectStored(caffeine: false, timer: false)
        state.power = .external
        switches.updateRules(state)
        try install.expectStored(caffeine: false, timer: true)
        switches.pause()
        state.power = .battery
        switches.updateRules(state, resuming: true)
        try install.expectStored(caffeine: true, timer: false)
        state.power = .external
        switches.updateRules(state)
        try install.expectStored(caffeine: false, timer: true)
    }

    /// - Parameter dismissed: Whether the user turned the switch off before the sleep.
    @Test(arguments: [false, true])
    func `a reveal comes back after a sleep in which macOS turned its switch off`(dismissed: Bool) throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        switches.updateRules(front)
        try install.expectStored(caffeine: true, timer: true)
        if dismissed { install.store.changeOutside(fixture(caffeine: false)) }
        switches.pause()
        install.store.data = fixture(caffeine: false)
        switches.updateRules(front, resuming: true)
        try install.expectStored(caffeine: !dismissed, timer: true)
        #expect(switches.showReason(for: caffeine) == (dismissed ? nil : .frontmost))
    }

    @Test
    func `a switch turned on elsewhere at the last read before a write that gives up stays on`() throws {
        let install = try install(), switches = install.switches, store = install.store
        var rule = ShowRules()
        rule.frontmost = true
        switches.setLists(hidden: [timer, caffeine], alwaysHidden: [], rules: [caffeine: rule])
        var reads = 0
        // The stored data differs at each read. Only the last one that a write compares has the user's switch-on.
        store.afterRead = {
            reads += 1
            store.data = fixture(caffeine: false, timer: reads == 4) + Data(repeating: 10, count: reads)
            return reads < 4
        }
        switches.updateRules(front)
        #expect(switches.problem == nil)
        #expect(switches.group(of: timer) == .visible)
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a front app stays shown through an open menu and a pick`() throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        switches.updateRules(front)
        #expect(switches.showReason(for: caffeine) == .frontmost)
        var state = running
        state.openMenus = [caffeine]
        switches.updateRules(state)
        #expect(switches.showReason(for: caffeine) == .menuOpen)
        try install.expectStored(caffeine: true, timer: true)
        switches.updateRules(running)
        try install.expectStored(caffeine: false, timer: true)
        switches.updateRules(front)
        #expect(switches.showForPick(caffeine))
        switches.updateRules(running)
        try install.expectStored(caffeine: true, timer: true)
        switches.endPick()
        try install.expectStored(caffeine: false, timer: true)
        switches.setShowingEverything(true)
        switches.updateRules(front)
        switches.setShowingEverything(false)
        try install.expectStored(caffeine: true, timer: true)
        switches.setShowingEverything(true)
        switches.updateRules(running)
        try install.expectStored(caffeine: true, timer: true)
        switches.setShowingEverything(false)
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test(arguments: [true, false], [true, false])
    func `a switch-off dismisses a rule through refreshes and a pick`(reported: Bool, picking: Bool) throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        switches.updateRules(front)
        install.store.data = fixture(caffeine: false)
        if reported { install.store.reportChange() }
        switches.applyLists()
        switches.updateRules(front)
        #expect(switches.showReason(for: caffeine) == nil)
        try install.expectStored(caffeine: false, timer: true)
        #expect(switches.showForPick(caffeine))
        switches.endPick()
        try install.expectStored(caffeine: false, timer: true)
        // The dismissal ends even if the app leaves the front and comes back during a pick.
        if picking { #expect(switches.showForPick(caffeine)) }
        switches.updateRules(running)
        switches.updateRules(front)
        if picking { switches.endPick() }
        try install.expectStored(caffeine: true, timer: true)
        #expect(switches.restore())
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test
    func `a switch-on wins over a deferred rule when the same read ends a pick`() throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        switches.move(timer, to: .hidden)
        #expect(switches.showForPick(timer))
        switches.updateRules(front)
        try install.expectStored(caffeine: false, timer: true)

        install.store.data = fixture(timer: false)
        install.store.reportChange()
        #expect(switches.picked == nil)
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.showRules[caffeine] == nil)
        switches.updateRules(running)
        try install.expectStored(caffeine: true, timer: false)
    }

    @Test(arguments: [true, false])
    func `unreported outside changes win at either end of a rule`(starting: Bool) throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        if !starting { switches.updateRules(front) }
        install.store.data = fixture(caffeine: starting)
        switches.updateRules(starting ? front : running)
        #expect(switches.hidden == (starting ? [] : [caffeine]))
        #expect(switches.showRules.isEmpty == starting)
        #expect(switches.restore())
        try install.expectStored(caffeine: starting, timer: true)
    }

    @Test(arguments: [true, false], [true, false])
    func `quit or crash during a reveal preserves the original switch`(wasOn: Bool, crash: Bool) throws {
        let install = try install()
        install.store.data = fixture(caffeine: wasOn)
        hideWithFrontRule(install.switches)
        install.switches.updateRules(front)
        #expect(install.switches.showForPick(caffeine))
        if crash { install.relaunch() }
        #expect(install.switches.restore())
        install.switches.endPick()
        try install.expectStored(caffeine: wasOn, timer: true)
    }

    @Test
    func `an import applies its rules immediately and older files clear them`() throws {
        let install = try install()
        install.switches.updateRules(front)
        try install.importFile(validSettingsFile)
        #expect(install.switches.showReason(for: caffeine) == .frontmost)
        try install.expectStored(caffeine: true, timer: false)
        try install.importFile(#"{"version":1,"hiddenApps":["\#(caffeine)"],"alwaysHiddenApps":[]}"#)
        #expect(install.switches.showRules.isEmpty)
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test
    func `a rule never takes over an outstanding move to Visible`() throws {
        let install = try install(), switches = install.switches
        install.store.data = fixture(caffeine: false)
        hideWithFrontRule(switches)
        switches.updateRules(front)
        switches.updateRules(running)
        install.store.problem = .noAccess
        switches.move(caffeine, to: .visible)
        #expect(switches.isWaitingToShow(caffeine))
        switches.updateRules(front)
        #expect(switches.showRules.isEmpty)
        install.store.problem = nil
        switches.retry()
        #expect(!switches.isWaitingToShow(caffeine))
        #expect(switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a rule for another app leaves a pending move to Visible alone`() throws {
        let install = try install(), switches = install.switches
        install.store.data = fixture(timer: false)
        hideWithFrontRule(switches)
        install.store.problem = .noAccess
        switches.move(timer, to: .visible)
        switches.updateRules(front)
        #expect(install.defaults.stringArray(forKey: "appsWaitingToShow") == [timer])

        install.store.problem = nil
        install.store.afterWrite = { [store = install.store] in store.data = fixture(timer: false) }
        switches.retry()
        #expect(switches.showReason(for: caffeine) == .frontmost)
        #expect(install.defaults.stringArray(forKey: "appsWaitingToShow") == [timer])
        try install.expectStored(caffeine: true, timer: false)

        switches.updateRules(running)
        try install.expectStored(caffeine: false, timer: true)
        #expect(install.defaults.stringArray(forKey: "appsWaitingToShow") == [])
    }

    @Test
    func `leaving Hidden discards rules and a lost write is retried`() throws {
        let install = try install(), switches = install.switches
        hideWithFrontRule(switches)
        install.store.afterWrite = { [store = install.store] in store.data = fixture(caffeine: false) }
        switches.updateRules(front)
        try install.expectStored(caffeine: true, timer: true)
        #expect(switches.problem == nil)
        install.store.afterWrite = { [store = install.store] in store.data = fixture() }
        switches.updateRules(running)
        try install.expectStored(caffeine: false, timer: true)
        switches.updateRules(front)
        switches.move(caffeine, to: .alwaysHidden)
        switches.updateRules(front)
        try install.expectStored(caffeine: false, timer: true)
        switches.move(caffeine, to: .hidden)
        #expect(switches.showRules.isEmpty)
        try install.expectStored(caffeine: false, timer: true)
    }
}
