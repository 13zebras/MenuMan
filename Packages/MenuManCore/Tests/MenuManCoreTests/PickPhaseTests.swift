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

    /// The press comes from another thread, so the menu can be open before any event of the pick arrives.
    @Test(.timeLimit(.minutes(1)))
    func `from just before the press, Escape is the menu's, and a bar that closes leaves the icon`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.pick(apps.hidden[0]) {
            #expect(apps.pickedMenuMayBeOpen)
            apps.barClosed()
            #expect(apps.isPicking)
            #expect(switches.isAllowed[caffeine] == true)
            events.yield(.opened)
            events.yield(.closed)
        } onOpen: {
            Issue.record("Closed a bar that was closed")
        }
        #expect(!apps.pickedMenuMayBeOpen)
        await apps.picking?.value
        #expect(!apps.isPicking)
        #expect(switches.isAllowed[caffeine] == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func `a menu that the user opens by hand closes a bar that is still open`() async {
        let (apps, switches) = await hideCaffeine()
        let events = source.events.continuation
        apps.sleepForPick = { delay in
            if delay == .seconds(10) {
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
