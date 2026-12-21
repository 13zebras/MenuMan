import AppKit
@testable import MenuManCore
import ServiceManagement
import Testing

@MainActor
private final class FakeLoginItemService: LoginItemService {
    var status = SMAppService.Status.notFound
    var failure: CocoaError?
    private(set) var registrations = 0

    func register() throws {
        registrations += 1
        if let failure { throw failure }
        // As macOS does for an item that is already on, or that is off in System Settings.
        if status == .enabled { throw serviceManagementError(kSMErrorAlreadyRegistered) }
        if status == .requiresApproval { throw serviceManagementError(kSMErrorLaunchDeniedByUser) }
        status = .enabled
    }

    func unregister() throws {
        if let failure { throw failure }
        if status == .notRegistered || status == .notFound { throw serviceManagementError(kSMErrorJobNotFound) }
        status = .notRegistered
    }

    private func serviceManagementError(_ code: Int) -> NSError {
        NSError(domain: "SMAppServiceErrorDomain", code: code)
    }
}

@MainActor
final class SettingsTests {
    private let service = FakeLoginItemService()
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

    private func launch() -> LoginItem {
        let item = LoginItem(service: service, defaults: defaults)
        item.setUp()
        return item
    }

    @Test(arguments: [false, true])
    func `a drop before an app just shown elsewhere uses the next hidden app`(reordering: Bool) throws {
        let ids = ["a", "b", "c", "d"]
        let source = FakeSource()
        source.running = ids.map(app)
        let store = try FakeStore(tracked(ids))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        let apps = MenuBarApps(switches: switches, source: source, ownBundleID: nil)
        switches.applyLists()
        for id in ids.prefix(reordering ? 4 : 3) { switches.move(id, to: .hidden) }
        var outside = try TrackedApps(data: store.data)
        outside.setAllowed(true, for: "b")
        store.data = try outside.data()
        switches.dropInHidden("d", at: 1, in: apps.hidden)
        #expect(switches.hidden == ["a", "d", "c"])
        #expect(switches.isAllowed["b"] == true)
    }

    @Test(arguments: [false, true])
    func `a failed move to Visible can be retried even if the switch was off before`(wasOn: Bool) {
        let store = FakeStore(fixture(caffeine: wasOn))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        store.ignoresWrites = true
        switches.move(caffeine, to: .visible)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isWaitingToShow(caffeine))
        store.ignoresWrites = false
        switches.retry()
        #expect(switches.problem == nil)
        #expect(!switches.isWaitingToShow(caffeine))
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test
    func `the hidden bar remembers its style and spacing and falls back for unknown values`() {
        let settings = Preferences(defaults: defaults)
        #expect(settings.barStyle == .vertical)
        #expect(settings.barSpacing == .medium)
        settings.barStyle = .horizontal
        settings.barSpacing = .large
        let saved = Preferences(defaults: defaults)
        #expect(saved.barStyle == .horizontal)
        #expect(saved.barSpacing == .large)
        defaults.set("unknown", forKey: "hiddenBarStyle")
        defaults.set("unknown", forKey: "hiddenBarSpacing")
        let fallback = Preferences(defaults: defaults)
        #expect(fallback.barStyle == .vertical)
        #expect(fallback.barSpacing == .medium)
    }

    @Test
    func `the icon style survives a relaunch, and an unknown one becomes the first`() {
        #expect(Preferences(defaults: defaults).icon == .chevron)
        Preferences(defaults: defaults).icon = .ellipsis
        #expect(Preferences(defaults: defaults).icon == .ellipsis)
        defaults.set("removed style", forKey: "iconStyle")
        #expect(Preferences(defaults: defaults).icon == .chevron)
    }

    @Test
    func `the hidden bar's shortcut survives a relaunch, and can be removed`() {
        #expect(Preferences(defaults: defaults).hiddenBarShortcut == nil)
        let shortcut = Shortcut(keyCode: 11, modifiers: [.control, .option], characters: "b")
        Preferences(defaults: defaults).hiddenBarShortcut = shortcut
        #expect(Preferences(defaults: defaults).hiddenBarShortcut == shortcut)
        Preferences(defaults: defaults).hiddenBarShortcut = nil
        #expect(Preferences(defaults: defaults).hiddenBarShortcut == nil)
    }

    @Test(arguments: [true, false])
    func `quitting or crashing during Show Everything preserves the original switches`(quit: Bool) throws {
        let store = FakeStore(fixture(timer: false))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .alwaysHidden)
        switches.setShowingEverything(true)
        #expect(try text(store.data) == text(fixture()))
        if quit {
            #expect(switches.restore())
            #expect(try text(store.data) == text(fixture(timer: false)))
        }
        let next = MenuBarSwitches(store: store, defaults: defaults)
        next.applyLists()
        #expect(!next.isShowingEverything)
        #expect(try text(store.data) == text(fixture(caffeine: false, timer: false)))
        #expect(next.restore())
        #expect(try text(store.data) == text(fixture(timer: false)))
    }

    @Test
    func `moving apps during Show Everything takes effect when it ends`() throws {
        let store = FakeStore(fixture())
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        let apps = MenuBarApps(switches: switches, source: FakeSource(), ownBundleID: nil)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(true)
        let writes = store.writes
        switches.dropInHidden(timer, at: 0, in: apps.hidden)
        #expect(apps.hidden.map(\.id) == [timer, caffeine])
        switches.move(caffeine, to: .visible)
        #expect(store.writes == writes)
        switches.setShowingEverything(false)
        #expect(apps.hidden.map(\.id) == [timer])
        #expect(try text(store.data) == text(fixture(timer: false)))
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture()))
    }

    @Test(arguments: [true, false])
    func `quitting Show Everything respects a pending switch-off even during a pick`(picking: Bool) throws {
        let store = FakeStore(fixture())
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .hidden)
        switches.setShowingEverything(true)
        if picking { #expect(switches.showForPick(timer)) }
        let writes = store.writes
        store.data = fixture(caffeine: false)
        #expect(switches.restore())
        #expect(switches.picked == nil)
        #expect(store.writes == writes)
        #expect(try text(store.data) == text(fixture(caffeine: false)))
    }

    @Test
    func `the Show Everything shortcut is saved independently of the hidden bar shortcut`() throws {
        let settings = Preferences(defaults: defaults)
        #expect(settings.showEverythingShortcut == nil)
        let show = try #require(Shortcut(keyCode: 11, modifiers: [.control, .option], characters: "b"))
        settings.showEverythingShortcut = show
        settings.hiddenBarShortcut = Shortcut(keyCode: 49, modifiers: .option, characters: " ")
        let next = Preferences(defaults: defaults)
        #expect(next.showEverythingShortcut == show)
        next.showEverythingShortcut = nil
        #expect(Preferences(defaults: defaults).showEverythingShortcut == nil)
        #expect(Preferences(defaults: defaults).hiddenBarShortcut == settings.hiddenBarShortcut)
    }

    @Test
    func `what closes the hidden bar survives a relaunch`() {
        let settings = Preferences(defaults: defaults)
        settings.barClosing.onPick = false
        settings.barClosing.afterSeconds = true
        settings.barClosing.seconds = 25
        #expect(Preferences(defaults: defaults).barClosing == settings.barClosing)
        #expect(Preferences(defaults: defaults).barClosing.delay == .seconds(25))
    }

    @Test
    func `the Text Input entry is off until it is turned on, and survives a relaunch`() {
        #expect(!Preferences(defaults: defaults).showsTextInput)
        Preferences(defaults: defaults).showsTextInput = true
        #expect(Preferences(defaults: defaults).showsTextInput)
    }

    /// A value from a launch argument, as the UI tests give, would otherwise become a saved setting.
    @Test
    func `reading the settings saves nothing`() throws {
        final class WriteCounter: UserDefaults {
            var writes = 0
            override func set(_: Any?, forKey _: String) { writes += 1 }
        }
        let counter = try #require(WriteCounter(suiteName: folder.appending(path: "counter").path))
        _ = Preferences(defaults: counter)
        #expect(counter.writes == 0)
    }

    @Test
    func `start at login is on after the first launch, and stays off once it is turned off`() {
        let item = launch()
        #expect(item.isOn)
        item.setOn(false)
        #expect(!item.isOn)
        #expect(!launch().isOn)
        #expect(service.registrations == 1)
    }

    @Test
    func `start at login that is turned off in System Settings shows as off, and isn't turned on again`() {
        let item = launch()
        service.status = .requiresApproval
        item.refresh()
        #expect(!item.isOn)
        #expect(item.needsApproval)
        #expect(launch().needsApproval)
        #expect(service.registrations == 1)

        item.setOn(true)
        #expect(!item.isOn)
        #expect(item.error == nil, "`needsApproval` says what to do")
        service.status = .enabled
        item.refresh()
        #expect(item.isOn)
    }

    @Test
    func `a failure is reported, shows the real state, and is tried again at the next launch`() {
        service.failure = CocoaError(.fileNoSuchFile)
        let item = launch()
        #expect(!item.isOn)
        #expect(item.error != nil)
        service.failure = nil
        #expect(launch().isOn)
    }

    @Test
    func `start at login that is already on at the first launch is no error, and can be turned off for good`() {
        service.status = .enabled
        let item = launch()
        #expect(item.isOn)
        #expect(item.error == nil)
        item.setOn(false)
        #expect(!launch().isOn)
    }

    @Test
    func `turning it off is kept, also when the first launch couldn't turn it on`() {
        service.failure = CocoaError(.fileNoSuchFile)
        let item = launch()
        service.failure = nil
        item.setOn(true)
        #expect(item.error == nil)
        item.setOn(false)
        #expect(item.error == nil)
        #expect(!launch().isOn)
    }

    @Test
    func `an old error goes away when the setting changes in System Settings`() {
        service.failure = CocoaError(.fileNoSuchFile)
        let item = launch()
        item.refresh()
        #expect(item.error != nil, "Nothing changed")
        service.status = .enabled
        item.refresh()
        #expect(item.error == nil)
    }
}

extension SettingsTests {
    @Test(arguments: MenuBarSwitches.Group.allCases)
    func `a failed request to show an app leaves its original switch off at quit`(group: MenuBarSwitches.Group) throws {
        let store = FakeStore(fixture(caffeine: false))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        if group != .visible { switches.move(caffeine, to: group) }
        store.ignoresWrites = true
        switches.move(caffeine, to: .visible)
        #expect(switches.isWaitingToShow(caffeine))
        if group == .visible {
            store.problem = .noAccess
        } else {
            store.ignoresWrites = false
            switches.move(caffeine, to: group)
            #expect(!switches.isWaitingToShow(caffeine))
            switches.setShowingEverything(true)
            #expect(switches.isAllowed[caffeine] == true)
            switches.setShowingEverything(false)
        }
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture(caffeine: false)))
    }

    @Test(arguments: [true, false], [true, false])
    func `a failed toggle retries once before rolling back`(show: Bool, lasting: Bool) throws {
        let store = FakeStore(fixture(timer: false))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .alwaysHidden)
        switches.setShowingEverything(!show)
        let writes = store.writes
        store.afterWrite = {
            store.data = fixture(caffeine: !show, timer: !show)
            store.ignoresWrites = lasting
        }
        switches.setShowingEverything(show)
        store.reportChange()
        #expect(store.writes == writes + 2)
        #expect(switches.problem == (lasting ? .writeFailed : nil))
        let expected = lasting ? !show : show
        #expect(switches.isShowingEverything == expected)
        #expect(try text(store.data) == text(fixture(caffeine: expected, timer: expected)))
        if lasting {
            #expect(!switches.isWaitingToShow(caffeine))
            store.ignoresWrites = false
            switches.retry()
            #expect(switches.problem == nil)
            #expect(switches.isShowingEverything == show)
            #expect(try text(store.data) == text(fixture(caffeine: show, timer: show)))
        }
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture(timer: false)))
    }

    @Test(arguments: [true, false])
    func `a partial write preserves both original switches after rollback`(show: Bool) throws {
        let store = FakeStore(fixture(timer: false))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .alwaysHidden)
        switches.setShowingEverything(!show)
        store.afterWrite = {
            store.data = fixture(caffeine: false, timer: true)
            store.writeProblem = .writeFailed
        }
        switches.setShowingEverything(show)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isShowingEverything == !show)
        store.writeProblem = nil
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture(timer: false)))
    }

    @Test
    func `ending Show Everything never reverses a pending switch-off`() throws {
        let store = FakeStore(fixture())
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(true)
        let writes = store.writes
        store.data = fixture(caffeine: false)
        store.afterWrite = { [unowned store] in store.writeProblem = .writeFailed }
        switches.setShowingEverything(false)
        #expect(store.writes == writes)
        #expect(!switches.isShowingEverything)
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture(caffeine: false)))
    }

    @Test
    func `moving a temporarily shown app to Visible during access loss needs no restore`() {
        let store = FakeStore(fixture(caffeine: false))
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(true)
        store.problem = .noAccess
        switches.move(caffeine, to: .visible)
        #expect(switches.restore())
    }
}
