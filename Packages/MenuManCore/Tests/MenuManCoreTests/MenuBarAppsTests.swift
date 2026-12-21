import Foundation
@testable import MenuManCore
import Observation
import Testing

private let own = "com.13zebras.MenuMan.dev"
private let untracked = "com.example.untracked"
private let snitch = "at.obdev.littlesnitch"

@MainActor
final class MenuBarAppsTests {
    private let store = FakeStore(fixture())
    private let source = FakeSource()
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

    private func launch() async -> (MenuBarApps, MenuBarSwitches) {
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        let apps = MenuBarApps(switches: switches, source: source, ownBundleID: own, launchTime: .zero)
        switches.applyLists()
        apps.refresh()
        await apps.reading?.value
        return (apps, switches)
    }

    @Test
    func `a failed reveal reports an error and preserves the original switch`() async {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        store.ignoresWrites = true
        apps.pick(apps.hidden[0]) { Issue.record("Opened after a failed switch change") }
        #expect(apps.pickMessage != nil)
        #expect(switches.picked == nil)
        #expect(switches.isAllowed[caffeine] == false)
        store.ignoresWrites = false
        #expect(switches.restore())
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test
    func `a pending outside change prevents a pick from hiding a now visible app`() async {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        store.data = fixture()
        apps.pick(apps.hidden[0]) { Issue.record("Opened a visible app") }
        #expect(switches.hidden.isEmpty)
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test
    func `picking a stopped app reports why without touching its switch`() async throws {
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        let entry = try #require(apps.hidden.first)
        apps.pick(entry) { Issue.record("Opened a stopped app") }
        #expect(apps.pickMessage == "Caffeine isn’t running.")
        #expect(store.writes == 1)
        apps.barClosed()
        #expect(apps.pickMessage == nil)
    }

    @Test(arguments: [true, false])
    func `missing icons and rejected presses explain the problem and hide again`(found: Bool) async throws {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        let entry = try #require(apps.hidden.first)
        if found { source.events.continuation.yield(.pressing(1)) }
        source.events.continuation.finish()
        apps.pick(entry) { Issue.record("Closed the bar on failure") }
        await apps.picking?.value
        #expect(apps.pickMessage?.contains(found ? "didn’t respond" : "Couldn’t find") == true)
        #expect(switches.isAllowed[caffeine] == false)
    }

    @Test(arguments: [true, false], [true, false])
    func `a pick lasts until the menu closes or its owner quits`(quit: Bool, show: Bool) async throws {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(show)
        let entry = try #require(apps.hidden.first)
        source.events.continuation.yield(.pressing(1))
        source.events.continuation.yield(.accepted)
        source.events.continuation.yield(.opened)
        var opened = false
        apps.pick(entry) {
            #expect(apps.isPicking && apps.pickedMenuMayBeOpen)
            apps.barClosed()
            opened = true
            switches.setShowingEverything(!show)
            switches.setShowingEverything(show)
            #expect(switches.picked == caffeine)
            #expect(switches.isAllowed[caffeine] == true)
            #expect(apps.hidden == [entry])
            if quit {
                self.source.running = []
            } else {
                self.source.events.continuation.yield(.closed)
            }
        }
        // The time of a bar that stays open waits for the pick, and Escape for its menu.
        #expect(apps.isPicking && !apps.pickedMenuMayBeOpen)
        await apps.picking?.value
        #expect(opened)
        #expect(!apps.isPicking && !apps.pickedMenuMayBeOpen)
        #expect(apps.pickMessage == nil)
        #expect(switches.isAllowed[caffeine] == show)
    }

    @Test
    func `late events from a cancelled pick cannot close the new bar or hide its icon`() async {
        source.running = [app(caffeine), app(timer)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .hidden)
        apps.pick(apps.hidden[0]) { Issue.record("Opened a cancelled pick") }
        let first = apps.picking
        apps.pick(apps.hidden[1]) { Issue.record("Opened before confirmation") }
        await first?.value
        #expect(switches.isAllowed[caffeine] == false)
        #expect(switches.isAllowed[timer] == true)
        apps.barClosed()
        #expect(switches.isAllowed[timer] == false)
    }

    @Test
    func `the hidden bar keeps list order across launches and quits, excluding other groups and deleted apps`() async {
        let (apps, switches) = await launch()
        #expect(apps.hidden.isEmpty)
        switches.move(caffeine, to: .hidden)
        switches.move("com.example.deleted", to: .hidden)
        switches.move(timer, to: .hidden)
        #expect(apps.hidden.map(\.name) == ["Caffeine", "Alarm"])
        source.running = [app(timer), app(caffeine)]
        #expect(apps.hidden.map(\.id) == [caffeine, timer])
        source.running = []
        #expect(await launch().0.hidden.map(\.id) == [caffeine, timer])
        switches.move(timer, to: .alwaysHidden)
        #expect(apps.hidden.map(\.id) == [caffeine])
        switches.move(caffeine, to: .visible)
        #expect(apps.hidden.isEmpty)
    }
}

extension MenuBarAppsTests {
    @Test
    func `dropping into Hidden uses the displayed gap and keeps missing apps across launches`() async {
        let (apps, switches) = await launch()
        let missing = "com.example.deleted"
        switches.move(missing, to: .hidden)
        switches.dropInHidden(timer, at: 0, in: apps.hidden)
        switches.move(caffeine, to: .alwaysHidden)
        switches.dropInHidden(caffeine, at: 0, in: apps.hidden)
        #expect(switches.hidden == [missing, caffeine, timer])
        #expect(switches.alwaysHidden.isEmpty)
        #expect(store.writes == 2)
        #expect(await launch().1.hidden == [missing, caffeine, timer])
    }

    @Test
    func `reordering in either direction keeps the other apps in order without writing switches`() async {
        source.installed[untracked] = "/Applications/New.app"
        let (apps, switches) = await launch()
        for id in [caffeine, timer, untracked] { switches.move(id, to: .hidden) }
        let writes = store.writes
        switches.dropInHidden(caffeine, at: 2, in: apps.hidden)
        #expect(switches.hidden == [timer, caffeine, untracked])
        switches.dropInHidden(timer, at: 3, in: apps.hidden)
        #expect(switches.hidden == [caffeine, untracked, timer])
        switches.dropInHidden(timer, at: 0, in: apps.hidden)
        #expect(switches.hidden == [timer, caffeine, untracked])
        #expect(store.writes == writes)
        switches.move(caffeine, to: .alwaysHidden)
        #expect(switches.hidden == [timer, untracked])
        switches.move(caffeine, to: .hidden)
        #expect(switches.hidden == [timer, untracked, caffeine])
    }

    @Test(arguments: [0, 1])
    func `dropping on either side of the same row leaves even missing apps in place`(offset: Int) async {
        let (apps, switches) = await launch()
        let order = [caffeine, "com.example.deleted", timer]
        for id in order { switches.move(id, to: .hidden) }
        switches.dropInHidden(caffeine, at: offset, in: apps.hidden)
        #expect(switches.hidden == order)
    }

    @Test
    func `lists the tracked apps by name, with their groups`() async {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(timer, to: .alwaysHidden)
        // Without the extension, and not in the order of the bundle IDs.
        #expect(apps.all.map(\.name) == ["Alarm", caffeine])
        #expect(apps.all.map(\.group) == [.alwaysHidden, .visible])
        #expect(apps.all.map(\.isRunning) == [false, true])
    }

    @Test
    func `lists an app without a switch while its icon can be read, but not Apple's or MenuMan's own`() async {
        source.running = [app(untracked), app(own), app("com.apple.TextInputMenuAgent"), app("com.example.iconless")]
        source.iconOwners = [untracked, own, "com.apple.TextInputMenuAgent"]
        let (apps, _) = await launch()
        #expect(apps.all.map(\.id).sorted() == [timer, untracked, caffeine])
        #expect(source.asked == [untracked, "com.example.iconless"])
        source.running = []
        #expect(apps.all.map(\.id).sorted() == [timer, caffeine])
    }

    @Test
    func `leaves out MenuMan's own switch, and the switch of a deleted app`() async throws {
        store.data = try tracked([caffeine, own, "com.example.deleted"])
        source.running = [app(own)]
        let (apps, _) = await launch()
        #expect(apps.all.map(\.id) == [caffeine])
    }

    @Test
    func `a hidden app whose switch is gone for now stays in the list`() async throws {
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        try store.changeOutside(tracked([timer]))
        #expect(apps.all.map(\.id).sorted() == [timer, caffeine])
    }

    @Test(arguments: [true, false])
    func `only an app that arrives after the first launch is new, until sorted`(show: Bool) async throws {
        source.installed[untracked] = "/Applications/New.app"
        let (apps, first) = await launch()
        first.setShowingEverything(show)
        #expect(!apps.hasNewApps)
        try store.changeOutside(tracked([caffeine, timer, own, "com.example.deleted"]))
        #expect(!apps.hasNewApps, "Only an app that is in the list can be new")
        try store.changeOutside(tracked([caffeine, timer, untracked]))
        #expect(apps.all.filter(\.isNew).map(\.id) == [untracked])

        first.setShowingEverything(false)
        #expect(first.isAllowed[untracked] == true)
        let (later, switches) = await launch()
        #expect(later.hasNewApps, "Still new after a relaunch")
        switches.move(untracked, to: .visible)
        #expect(!later.hasNewApps)
        #expect(await !launch().0.hasNewApps)
    }

    @Test
    func `a new app stays sorted after it was hidden and turned on elsewhere`() async throws {
        source.installed[untracked] = "/Applications/New.app"
        let (apps, switches) = await launch()
        try store.changeOutside(tracked([caffeine, timer, untracked]))
        switches.dropInHidden(untracked, at: 0, in: apps.hidden)
        #expect(!apps.hasNewApps)
        #expect(switches.isAllowed[untracked] == false)
        try store.changeOutside(tracked([caffeine, timer, untracked]))
        #expect(switches.group(of: untracked) == .visible)
        #expect(!apps.hasNewApps)
    }

    @Test(arguments: [false, true])
    func `nothing is new until both permissions are given`(accessibilityFirst: Bool) async {
        source.running = [app(untracked)]
        source.iconOwners = [untracked]
        source.hasAccessibility = accessibilityFirst
        store.problem = accessibilityFirst ? .noAccess : nil
        let (apps, switches) = await launch()
        #expect(apps.hasAccessibility == accessibilityFirst)
        #expect(source.asked.isEmpty != accessibilityFirst)
        #expect(switches.sorted == nil)

        source.hasAccessibility = true
        store.problem = nil
        switches.applyLists()
        apps.refresh()
        await apps.reading?.value
        #expect(apps.hasAccessibility)
        #expect(switches.sorted == [caffeine, timer, untracked])
        #expect(!apps.hasNewApps)
    }

    @Test
    func `notices Little Snitch when none of its processes can be read`() async {
        let (apps, _) = await launch()
        #expect(!apps.littleSnitchIsUnreadable)
        source.running = [app(snitch), app("\(snitch).agent")]
        await apps.reading?.value
        #expect(apps.littleSnitchIsUnreadable)

        source.iconOwners = ["\(snitch).agent"]
        apps.refresh()
        await apps.reading?.value
        #expect(!apps.littleSnitchIsUnreadable)

        source.iconOwners = []
        source.hasAccessibility = false
        apps.refresh()
        await apps.reading?.value
        #expect(!apps.littleSnitchIsUnreadable, "Nothing can be read then")
    }
}

extension MenuBarAppsTests {
    /// A sleep can complete normally just before the task is cancelled on the main actor.
    @Test(.timeLimit(.minutes(1)), arguments: [Duration.milliseconds(700), .seconds(4), .seconds(10)])
    func `a cancelled delay cannot start a press or end the next pick`(interrupted: Duration) async {
        source.running = [app(caffeine), app(timer)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .hidden)
        if interrupted == .seconds(10) { source.events.continuation.yield(.accepted) }
        apps.sleepForPick = { [unowned apps] delay in
            if delay == interrupted {
                apps.sleepForPick = { try await Task.sleep(for: $0) }
                apps.pick(apps.hidden[1]) {}
            } else if delay == .seconds(4) { try await Task.sleep(for: delay) }
        }
        apps.pick(apps.hidden[0]) {}
        await apps.picking?.value
        #expect(source.presses == (interrupted == .milliseconds(700) ? 0 : 1))
        #expect(switches.picked == timer)
        #expect(apps.pickTimeout == nil)
        #expect(apps.pickMessage == nil)
        apps.cancelPick()
    }

    @Test(.timeLimit(.minutes(1)))
    func `a menu opening as the delay ends cancels the manual click offer`() async {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        let events = source.events.continuation
        events.yield(.accepted)
        var resume: CheckedContinuation<Void, Never>?
        apps.sleepForPick = { delay in
            if delay == .seconds(2) {
                await withCheckedContinuation {
                    resume = $0
                    events.yield(.opened)
                }
            } else if delay != .milliseconds(700) { try await Task.sleep(for: delay) }
        }
        apps.pick(apps.hidden[0]) {
            resume?.resume()
            Task {
                await apps.pickTimeout?.value
                #expect(apps.pickMessage == nil)
                #expect(switches.isAllowed[caffeine] == true)
                events.yield(.closed)
            }
        }
        await apps.picking?.value
        #expect(switches.isAllowed[caffeine] == false)
    }

    enum Action: Sendable { case none, openAndClose, leaveOpen }

    @Test(.timeLimit(.minutes(1)), arguments: [Action.none, .openAndClose, .leaveOpen])
    func `an accepted action gets one press and time to open the menu by hand`(action: Action) async {
        source.running = [app(caffeine)]
        let (apps, switches) = await launch()
        switches.move(caffeine, to: .hidden)
        apps.sleepForPick = { delay in
            try await Task.sleep(for: delay == .seconds(10) ? .milliseconds(250) : delay)
        }
        let events = source.events.continuation
        events.yield(.pressing(1))
        events.yield(.accepted)
        apps.pick(apps.hidden[0]) { Issue.record("Closed the bar for a manual click") }
        for await message in Observations({ apps.pickMessage }) where message != nil {
            #expect(message?.contains("10 seconds") == true)
            break
        }
        apps.barClosed()
        #expect(apps.pickMessage == nil)
        #expect(switches.isAllowed[caffeine] == true)
        if action != .none { events.yield(.opened) }
        if action == .openAndClose { events.yield(.closed) }
        await apps.pickTimeout?.value
        #expect(switches.isAllowed[caffeine] == (action == .leaveOpen))
        if action == .leaveOpen {
            events.yield(.closed)
            await apps.picking?.value
        }
        #expect(source.presses == 1)
        #expect(switches.isAllowed[caffeine] == false)
        #expect(apps.pickMessage == nil)
    }
}
