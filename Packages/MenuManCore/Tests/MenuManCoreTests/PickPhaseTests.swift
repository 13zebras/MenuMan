import Foundation
@testable import MenuManCore
import Testing

extension MenuBarAppsTests {
    private func hideCaffeine() async -> (MenuBarApps, MenuBarSwitches) {
        source.running = [RunningApp(bundleID: caffeine, processID: 1, url: URL(filePath: "/Running/Caffeine.app"))]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        return (apps, switches)
    }

    /// The search for the icon of a slow app can take seconds.
    @Test(.timeLimit(.minutes(1)))
    func `through the search for the icon, Escape is the bar's, and a bar that closes ends the pick`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { delay in
            // The 4 seconds start with the search.
            guard delay == .seconds(4) else { return }
            #expect(apps.isPicking && !apps.pickedMenuMayBeOpen)
            // The icon is found, and the bar closes before MenuMan answers.
            events.yield(.pressing(1) { Issue.record("Pressed the icon of a pick that had ended") })
            apps.barClosed()
        }
        apps.pick(apps.hidden[0]) {
            Issue.record("Took the keyboard from the bar")
        } onOpen: {
            Issue.record("Closed a bar that was closed")
        }
        await apps.picking?.value
        #expect(source.presses == 1)
        #expect(!apps.isPicking)
        #expect(switches.isAllowed[caffeine] == false)
    }

    /// As when the bar's Text Input entry opens right after a pick, in a bar that stays open.
    @Test(.timeLimit(.minutes(1)))
    func `another entry ends a pick before its press, and keeps one after its press`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        // The other entry opens while the pick waits for the menu bar's animation.
        apps.sleepForPick = { _ in apps.cancelPendingPick() }
        apps.pick(apps.hidden[0]) { Issue.record("Opened a pick that had ended") }
        await apps.picking?.value
        #expect(source.presses == 0)
        #expect(!apps.isPicking && switches.isAllowed[caffeine] == false)

        apps.sleepForPick = { if $0 == .seconds(4) { try await Task.sleep(for: $0) } }
        events.yield(.pressing(1))
        apps.pick(apps.hidden[0]) {
            apps.cancelPendingPick()
            #expect(switches.picked == caffeine && switches.isAllowed[caffeine] == true)
            events.yield(.closed)
        } onOpen: {}
        await apps.picking?.value
        #expect(source.presses == 1)
    }

    @Test(arguments: [true, false])
    func `another icon waits for a pending pick to be cancelled before moving`(show: Bool) async {
        let (apps, switches) = await hideCaffeine()
        switches.move(timer, to: .hidden)
        var rule = ShowRules()
        rule.frontmost = true
        switches.setRules(rule, for: timer)
        var state = RuleConditions()
        state.running[timer] = .distantPast
        state.frontmost = show ? nil : timer
        switches.updateRules(state)

        apps.pick(apps.hidden[0]) { Issue.record("Opened a cancelled pick") }
        state.frontmost = show ? timer : nil
        switches.updateRules(state)
        #expect(switches.isAllowed[timer] == !show)
        apps.cancelPendingPick()
        #expect(switches.isAllowed[timer] == show)
        #expect(switches.isAllowed[caffeine] == false)
    }

    /// The watcher of the pick hears only later that the pick is no longer kept.
    @Test(.timeLimit(.minutes(1)))
    func `an icon found for a pick that is no longer kept gets no press`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { delay in
            guard delay == .seconds(4) else { return }
            // The icon is found, and before MenuMan answers, the user moves the app in Settings.
            events.yield(.pressing(1) { Issue.record("Pressed the icon of a pick that had ended") })
            switches.move(caffeine, to: .visible)
            try await Task.sleep(for: delay)
        }
        apps.pick(apps.hidden[0]) {
            Issue.record("Took the keyboard from the bar")
        } onOpen: {
            Issue.record("Closed the bar")
        }
        await apps.picking?.value
        #expect(apps.pickMessage == "Couldn’t open Caffeine.")
        #expect(!apps.isPicking)
        #expect(switches.isAllowed[caffeine] == true)
    }

    /// The press comes from another thread, so its menu can be open before any later event of the pick arrives.
    @Test(.timeLimit(.minutes(1)))
    func `the press waits until the pick is kept: then Escape is the menu's, and the icon stays`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { if $0 == .seconds(4) { try await Task.sleep(for: $0) } }
        var order: [String] = []
        events.yield(.pressing(1) { order.append("press") })
        apps.pick(apps.hidden[0]) {
            order.append("kept")
            #expect(apps.pickedMenuMayBeOpen)
            #expect(apps.menuTakesEscape(barHasKeyboard: true))
            #expect(apps.menuTakesEscape(barHasKeyboard: false), "The press gets Escape as the panel gives up the keys")
            apps.barClosed()
            #expect(switches.picked == caffeine)
            #expect(switches.isAllowed[caffeine] == true)
            events.yield(.opened)
            events.yield(.closed)
        } onOpen: {
            Issue.record("Closed a bar that was closed")
        }
        #expect(!apps.pickedMenuMayBeOpen)
        await apps.picking?.value
        #expect(order == ["kept", "press"])
        #expect(!apps.isPicking)
        #expect(switches.isAllowed[caffeine] == false)
    }

    /// A bar that opens again must not hide an icon whose menu or window is still open. But that pick isn't its own.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func `a pick without a reported closing lasts until a click opens the bar, or the next pick`(menu: Bool) async {
        let (apps, switches) = await hideCaffeine()
        switches.move(timer, to: .hidden)
        let events = source.events.continuation
        events.yield(.pressing(1))
        events.yield(.accepted)
        events.yield(menu ? .opened : .openedWindow)
        var opened = false
        apps.pick(apps.hidden[0]) { opened = true }
        while !opened {
            await Task.yield()
        }
        #expect(apps.isPicking, "The time of the pick's bar waits for it")
        // Escape closes a menu, but needn't close a window. So beside a window, Escape is the bar's at once.
        #expect(apps.menuTakesEscape(barHasKeyboard: false) == menu)
        // No closing is reported. The bar closes, the shortcut opens it beside the menu, and it closes again.
        for _ in 1 ... 2 {
            apps.barClosed()
            #expect(!apps.isPicking, "The time of a later bar runs")
            #expect(apps.menuTakesEscape(barHasKeyboard: true) == menu, "The shortcut can open the bar beside it")
            #expect(!apps.menuTakesEscape(barHasKeyboard: false), "The bar gets Escape when it loses the keyboard")
            apps.barToggled(byClick: false)
            #expect(switches.picked == caffeine && switches.isAllowed[caffeine] == true)
        }

        // That click closed the menu. A window stays open under it.
        apps.barToggled(byClick: true)
        #expect(apps.pickedMenuMayBeOpen == !menu)
        #expect(switches.isAllowed[caffeine] == !menu)
        apps.pick(apps.hidden[1]) { Issue.record("Opened a stopped app") }
        #expect(!apps.isPicking && !apps.pickedMenuMayBeOpen)
        #expect(switches.isAllowed[caffeine] == false)
    }

    /// The bar can stay open after a pick. The click on MenuMan's icon that closes it then closes the menu too.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func `a click that closes the bar of a pick ends a menu without a reported closing, and keeps a window`(
        menu: Bool,
    ) async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        events.yield(.pressing(1))
        events.yield(.accepted)
        events.yield(menu ? .opened : .openedWindow)
        var opened = false
        apps.pick(apps.hidden[0]) { opened = true }
        while !opened {
            await Task.yield()
        }
        apps.barToggled(byClick: true)
        apps.barClosed()
        #expect(apps.pickedMenuMayBeOpen == !menu)
        #expect(switches.isAllowed[caffeine] == !menu)
        apps.cancelPick()
    }

    /// Other icons must keep their places only until the press. A menu can stay open for minutes.
    @Test(.timeLimit(.minutes(1)))
    func `once a picked menu is open, another app's launch rule starts and ends without a reported closing`() async {
        let (apps, switches) = await hideCaffeine()
        switches.move(timer, to: .hidden)
        var rule = ShowRules()
        rule.launchSeconds = 10
        switches.setRules(rule, for: timer)
        let start = Date.now
        var state = RuleConditions()
        state.running[timer] = start
        apps.sleepForPick = { [state] delay in
            guard delay == .milliseconds(700) else { return try await Task.sleep(for: delay) }
            // The other app launches before the press. Its icon would move the target.
            switches.updateRules(state, now: start)
            #expect(switches.isAllowed[timer] == false)
        }
        let events = source.events.continuation
        events.yield(.pressing(1))
        events.yield(.accepted)
        events.yield(.opened)
        var opened = false
        apps.pick(apps.hidden[0]) { opened = true }
        while !opened {
            await Task.yield()
        }
        #expect(switches.showReason(for: timer) == .launched)
        #expect(switches.isAllowed[timer] == true)

        switches.updateRules(state, now: start.addingTimeInterval(10))
        #expect(switches.isAllowed[timer] == false)
        #expect(switches.picked == caffeine && switches.isAllowed[caffeine] == true)
        state.running[timer] = start.addingTimeInterval(20)
        switches.updateRules(state, now: start.addingTimeInterval(20))
        #expect(switches.isAllowed[timer] == true, "The next launch shows it again, during the same pick")
        apps.cancelPick()
    }

    /// The time of a bar that stays open waits only for a pick. So it runs again under these messages.
    @Test(.timeLimit(.minutes(1)))
    func `a message that ends a pick leaves no pick`() async {
        let (apps, _) = await hideCaffeine()
        apps.sleepForPick = { _ in }
        source.events.continuation.finish()
        apps.pick(apps.hidden[0]) { Issue.record("Closed the bar on failure") }
        #expect(apps.isPicking)
        await apps.picking?.value
        #expect(apps.pickMessage == "Couldn’t find Caffeine in the menu bar.")
        #expect(!apps.isPicking)

        source.running = []
        apps.pick(apps.hidden[0]) { Issue.record("Opened a stopped app") }
        #expect(apps.pickMessage == "Caffeine isn’t running.")
        #expect(!apps.isPicking)
    }

    @Test(.timeLimit(.minutes(1)))
    func `a menu that the user opens by hand closes a bar that is still open`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { delay in
            if delay == .seconds(12) {
                #expect(apps.isPicking && apps.pickMessage == nil, "The bar asks for nothing, and its time waits")
                // The click by hand comes during the 12 seconds.
                events.yield(.opened)
                try await Task.sleep(for: .milliseconds(250))
            } else if delay == .seconds(4) { try await Task.sleep(for: delay) }
        }
        events.yield(.pressing(1))
        events.yield(.accepted)
        var closedBar = false
        apps.pick(apps.hidden[0]) {
            closedBar = true
            #expect(apps.pickedMenuMayBeOpen)
            apps.barClosed()
            events.yield(.closed)
        }
        await apps.picking?.value
        #expect(closedBar)
        #expect(switches.isAllowed[caffeine] == false)
    }

    /// The closing of a menu under a click on MenuMan's icon isn't always reported. A window stays open under it.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func `a click that opens the bar ends a menu opened by hand, and keeps a window`(window: Bool) async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { delay in
            if delay == .seconds(4) { return try await Task.sleep(for: delay) }
            guard delay == .seconds(12) else { return }
            // The click by hand comes during the 12 seconds, and ends them.
            events.yield(window ? .openedWindow : .opened)
            try await Task.sleep(for: .seconds(60))
        }
        events.yield(.pressing(1))
        events.yield(.accepted)
        var opened = false
        apps.pick(apps.hidden[0]) {
            opened = true
            apps.barClosed()
        }
        let picking = apps.picking
        while !opened {
            await Task.yield()
        }
        apps.barToggled(byClick: true)
        #expect(apps.pickedMenuMayBeOpen == window)
        #expect(switches.isAllowed[caffeine] == window)
        events.yield(.closed)
        await picking?.value
        #expect(switches.isAllowed[caffeine] == false)
    }

    enum Action: Sendable { case none, openAndClose, leaveOpen }

    @Test(.timeLimit(.minutes(1)), arguments: [Action.none, .openAndClose, .leaveOpen])
    func `an accepted action gets one press and time to open the menu by hand`(action: Action) async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        var opened = false, timeIsUp = false
        apps.sleepForPick = { delay in
            if delay == .seconds(4) { return try await Task.sleep(for: delay) }
            guard delay == .seconds(12) else { return }
            #expect(apps.isPicking && apps.pickMessage == nil, "The bar asks for nothing, and its time waits")
            #expect(switches.isAllowed[caffeine] == true)
            if action != .none { events.yield(.opened) }
            if action == .openAndClose { events.yield(.closed) }
            try await Task.sleep(for: .milliseconds(250))
            timeIsUp = true
        }
        events.yield(.pressing(1))
        events.yield(.accepted)
        apps.pick(apps.hidden[0]) { opened = true }
        let picking = apps.picking
        if action == .leaveOpen {
            while !opened {
                await Task.yield()
            }
            await apps.pickTimeout?.value
            #expect(switches.isAllowed[caffeine] == true, "An open menu has no time limit")
            events.yield(.closed)
        }
        await picking?.value
        #expect(timeIsUp == (action == .none), "A menu that closes ends the pick at once")
        #expect(source.presses == 1)
        #expect(switches.isAllowed[caffeine] == false)
        #expect(apps.pickMessage == nil)
    }

    /// As on an icon that only turns its app on and off. A menu holds its press until it closes, so a press that
    /// returns has opened none.
    @Test(.timeLimit(.minutes(1)))
    func `after a press that opens nothing, Escape is the bar's, and a menu opened by hand gets it back`() async {
        let (apps, _) = await hideCaffeine()
        let events = source.events.continuation
        var waited = false
        apps.sleepForPick = { delay in
            if delay == .seconds(4) { return try await Task.sleep(for: delay) }
            guard delay == .seconds(12) else { return }
            // The wait for a click by hand starts as the press returns.
            #expect(apps.isPicking && !apps.pickedMenuMayBeOpen)
            #expect(!apps.menuTakesEscape(barHasKeyboard: false) && !apps.menuTakesEscape(barHasKeyboard: true))
            waited = true
            events.yield(.opened)
            try await Task.sleep(for: .seconds(60))
        }
        events.yield(.pressing(1))
        events.yield(.accepted)
        var opened = false
        apps.pick(apps.hidden[0]) { opened = true }
        while !opened {
            await Task.yield()
        }
        #expect(waited)
        #expect(apps.menuTakesEscape(barHasKeyboard: false))
        apps.cancelPick()
    }
}
