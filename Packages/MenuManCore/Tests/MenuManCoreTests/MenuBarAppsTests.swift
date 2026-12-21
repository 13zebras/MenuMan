import Foundation
@testable import MenuManCore
import Testing

private let own = "com.13zebras.MenuMan.dev"
private let untracked = "com.example.untracked"
private let snitch = "at.obdev.littlesnitch"

@MainActor
final class FakeSource: AppSource {
    var hasAccessibility = true
    var running: [RunningApp] = [] {
        didSet { onChange?() }
    }

    var iconOwners: Set<String> = []
    var installed: [String: String] = [
        caffeine: "/Applications/Caffeine.app",
        timer: "/Users/me/Applications/Alarm.app",
    ]
    private(set) var asked: [String] = []
    private var onChange: (() -> Void)?

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func withIcons(_ apps: [RunningApp]) async -> Set<String> {
        asked = apps.map(\.bundleID)
        return iconOwners.intersection(asked)
    }

    func url(of bundleID: String) -> URL? {
        installed[bundleID].map { URL(filePath: $0) }
    }
}

private func app(_ bundleID: String) -> RunningApp {
    RunningApp(bundleID: bundleID, processID: 1, url: URL(filePath: "/Running/\(bundleID).app"))
}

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

    /// macOS's settings, with only these apps, all switched on.
    private func tracked(_ bundleIDs: [String]) throws -> Data {
        let records: [[String: Any]] = bundleIDs.flatMap { [["bundle": ["_0": $0]], ["isAllowed": true]] }
        return try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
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
        for bundleID in [caffeine, timer, untracked] {
            switches.move(bundleID, to: .hidden)
        }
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
        for bundleID in order {
            switches.move(bundleID, to: .hidden)
        }
        switches.dropInHidden(caffeine, at: offset, in: apps.hidden)
        #expect(switches.hidden == order)
    }

    @Test
    func `dropping a new app into Hidden clears the badge and hides the icon`() async throws {
        let (apps, switches) = await launch()
        source.installed[untracked] = "/Applications/New.app"
        try store.changeOutside(tracked([caffeine, timer, untracked]))
        #expect(apps.hasNewApps)
        switches.dropInHidden(untracked, at: 0, in: apps.hidden)
        #expect(!apps.hasNewApps)
        #expect(switches.isAllowed[untracked] == false)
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

    @Test
    func `only an app that arrives after the first launch is new, until it is sorted`() async throws {
        source.installed[untracked] = "/Applications/New.app"
        let (apps, _) = await launch()
        #expect(!apps.hasNewApps)
        try store.changeOutside(tracked([caffeine, timer, own, "com.example.deleted"]))
        #expect(!apps.hasNewApps, "Only an app that is in the list can be new")
        try store.changeOutside(tracked([caffeine, timer, untracked]))
        #expect(apps.all.filter(\.isNew).map(\.id) == [untracked])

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
        switches.move(untracked, to: .hidden)
        #expect(!apps.hasNewApps)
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
