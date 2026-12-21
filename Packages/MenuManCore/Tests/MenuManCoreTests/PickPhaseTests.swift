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
    @Test(.timeLimit(.minutes(1)))
    func `a pick without a reported closing lasts until the next pick, and a later bar has time and Escape`() async {
        let (apps, switches) = await hideCaffeine()
        switches.move(timer, to: .hidden)
        let events = source.events.continuation
        events.yield(.pressing(1))
        events.yield(.accepted)
        events.yield(.opened)
        var opened = false
        apps.pick(apps.hidden[0]) { opened = true }
        while !opened {
            await Task.yield()
        }
        #expect(apps.isPicking && apps.menuTakesEscape(barHasKeyboard: false), "The bar of the pick waits for it")
        // No closing is reported. The bar closes, opens again, and closes again.
        for _ in 1 ... 2 {
            apps.barClosed()
            #expect(!apps.isPicking, "The time of a later bar runs")
            #expect(apps.menuTakesEscape(barHasKeyboard: true), "The shortcut can open the bar beside the menu")
            #expect(!apps.menuTakesEscape(barHasKeyboard: false), "The bar gets Escape when it loses the keyboard")
            #expect(switches.picked == caffeine && switches.isAllowed[caffeine] == true)
        }

        apps.pick(apps.hidden[1]) { Issue.record("Opened a stopped app") }
        #expect(!apps.isPicking && !apps.pickedMenuMayBeOpen)
        #expect(switches.isAllowed[caffeine] == false)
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
            if delay == .seconds(10) {
                #expect(apps.isPicking && apps.pickMessage != nil, "The time waits while the bar asks for the click")
                // The click by hand comes during the 10 seconds.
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
            #expect(apps.pickMessage == nil, "A bar that stays open no longer asks for the click")
            apps.barClosed()
            events.yield(.closed)
        }
        await apps.picking?.value
        #expect(closedBar)
        #expect(switches.isAllowed[caffeine] == false)
    }
}
