import Foundation
@testable import MenuManCore
import Testing

/// Keeps nothing while `fails` is set, as when MenuMan's settings can't be saved.
private final class LostSaves: UserDefaults {
    var fails = false

    override func set(_ value: Any?, forKey key: String) {
        if !fails { super.set(value, forKey: key) }
    }

    override func synchronize() -> Bool {
        !fails && super.synchronize()
    }
}

@MainActor
final class SwitchSafetyTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func defaults() throws -> LostSaves {
        // A name alone would leave a file in ~/Library/Preferences, even after its removal.
        try #require(LostSaves(suiteName: folder.appending(path: "defaults").path))
    }

    /// - Parameters:
    ///   - unchecked: Whether the read that checks the last hide before the sleep fails.
    ///   - lateRead: Whether the read at the wake fails, so that the first read that works follows a report.
    @Test(arguments: [false, true], [false, true])
    func `the lists win after sleep`(unchecked: Bool, lateRead: Bool) throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        switches.move(caffeine, to: .hidden)
        var rule = ShowRules()
        rule.frontmost = true
        switches.setRules(rule, for: caffeine)
        if unchecked {
            switches.setShowingEverything(true)
            store.afterWrite = { store.problem = .unreadable }
            switches.setShowingEverything(false)
            #expect(switches.problem == .unreadable)
        }
        switches.pause()
        // macOS turns the switch on during the sleep.
        store.data = fixture()
        if lateRead {
            store.problem = .unreadable
            switches.applyLists()
            #expect(switches.problem == .unreadable)
        }
        store.problem = nil
        if lateRead { store.reportChange() } else { switches.applyLists() }
        try install.expectStored(caffeine: false, timer: true)
        #expect(switches.hidden == [caffeine])
        #expect(switches.showRules == [caffeine: rule])
    }

    @Test
    func `a reveal that couldn't be checked is no outside change, so the app keeps its place and rules`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        switches.move(caffeine, to: .hidden)
        var rule = ShowRules()
        rule.frontmost = true
        switches.setRules(rule, for: caffeine)
        // Only the read that checks the write fails.
        install.store.afterWrite = { [store = install.store] in store.problem = .unreadable }
        switches.setShowingEverything(true)
        try install.expectStored(caffeine: true, timer: true)
        #expect(switches.problem == .unreadable)

        install.store.problem = nil
        switches.setShowingEverything(false)
        #expect(switches.hidden == [caffeine])
        #expect(switches.showRules == [caffeine: rule])
        #expect(switches.problem == nil)
        try install.expectStored(caffeine: false, timer: true)
        #expect(switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    /// - Parameter reported: False if Try Again reads the switches before macOS reports the change.
    @Test(arguments: [true, false], [true, false])
    func `after a hide that couldn't be checked, only a switch turned on elsewhere makes the app visible`(
        turnedOn: Bool, reported: Bool,
    ) throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        install.store.afterWrite = { [store = install.store] in store.problem = .unreadable }
        switches.move(caffeine, to: .hidden)
        try install.expectStored(caffeine: false, timer: true)
        #expect(switches.problem == .unreadable)

        install.store.problem = nil
        if turnedOn { install.store.data = fixture() }
        // The first read that works.
        if reported {
            install.store.reportChange()
        } else {
            switches.retry()
        }
        #expect(switches.group(of: caffeine) == (turnedOn ? .visible : .hidden))
        #expect(switches.problem == nil)
        try install.expectStored(caffeine: turnedOn, timer: true)
    }

    @Test(arguments: [true, false], [true, false])
    func `a toggle that fails after a partial write puts the old mode back, at once or at the next report`(
        show: Bool, lasting: Bool,
    ) throws {
        let store = FakeStore(fixture(timer: false))
        let switches = try MenuBarSwitches(store: store, defaults: defaults())
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .alwaysHidden)
        switches.setShowingEverything(!show)
        let partial = { store.data = fixture(caffeine: false, timer: true) }
        store.afterWrite = {
            partial()
            // Either every later write fails, or something else undoes the second write too.
            if lasting { store.writeProblem = .writeFailed } else { store.afterWrite = partial }
        }
        switches.setShowingEverything(show)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isShowingEverything == !show)
        if lasting {
            #expect(try text(store.data) == text(fixture(caffeine: false, timer: true)))
            store.writeProblem = nil
            store.reportChange()
        }
        #expect(try text(store.data) == text(fixture(caffeine: !show, timer: !show)))
        #expect(switches.problem == .writeFailed, "The toggle itself waits for Try Again")
        switches.retry()
        #expect(switches.problem == nil)
        #expect(switches.isShowingEverything == show)
        #expect(try text(store.data) == text(fixture(caffeine: show, timer: show)))
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture(timer: false)))
    }

    /// Changes the stored switches right after the read that a move starts its write from: its second read.
    private func change(_ store: FakeStore, afterReadOfMoveTo data: Data) {
        var reads = 0
        store.afterRead = {
            reads += 1
            if reads == 2 { store.data = data }
            return reads < 2
        }
    }

    @Test
    func `a switch and a record that macOS changes between MenuMan's read and its write are kept`() throws {
        let added = "com.example.added"
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        var newer = try TrackedApps(data: tracked([caffeine, timer, added]))
        newer.setAllowed(false, for: timer)
        try change(install.store, afterReadOfMoveTo: newer.data())
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == nil)
        #expect(try TrackedApps(data: install.store.data).isAllowed == [caffeine: false, timer: false, added: true])
        #expect(install.store.writes == 1)
        #expect(switches.restore())
        #expect(try TrackedApps(data: install.store.data).isAllowed == [caffeine: true, timer: false, added: true])
    }

    @Test
    func `an app that is turned off elsewhere between MenuMan's read and its write isn't turned on at quit`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        change(install.store, afterReadOfMoveTo: fixture(caffeine: false))
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == nil)
        #expect(switches.restore())
        #expect(install.store.writes == 0)
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test
    func `an app that is turned on elsewhere between MenuMan's read and its write of another app is visible`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        switches.move(timer, to: .hidden)
        change(install.store, afterReadOfMoveTo: fixture())
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == nil)
        #expect(switches.group(of: timer) == .visible)
        try install.expectStored(caffeine: false, timer: true)
        #expect(switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a pick survives a change elsewhere between MenuMan's read and its write`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches
        switches.move(caffeine, to: .hidden)
        change(install.store, afterReadOfMoveTo: fixture(caffeine: false, timer: false))
        #expect(switches.showForPick(caffeine))
        try install.expectStored(caffeine: true, timer: false)
        #expect(switches.restore())
        try install.expectStored(caffeine: true, timer: false)
    }

    @Test
    func `a hide that was never written leaves nothing to turn on at quit`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        var reads = 0
        // The read that the move starts its write from works. The one just before the write doesn't.
        store.afterRead = {
            reads += 1
            if reads == 2 { store.problem = .unreadable }
            return reads < 2
        }
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .unreadable)
        #expect(store.writes == 0)

        store.problem = nil
        // The user turns the app off elsewhere.
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.restore())
        try install.expectStored(caffeine: false, timer: true)
    }

    @Test
    func `switches that keep changing elsewhere are left alone, until a retry`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        var timerOn = true
        store.afterRead = {
            timerOn.toggle()
            store.data = fixture(timer: timerOn)
            return true
        }
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .writeFailed)
        #expect(store.writes == 0)
        #expect(!switches.hasNoSwitch("com.example.new"), "macOS may have made a switch that MenuMan didn't take in")

        store.afterRead = nil
        switches.retry()
        #expect(switches.problem == nil)
        #expect(switches.hasNoSwitch("com.example.new"))
        try install.expectStored(caffeine: false, timer: timerOn)
        // A crash: only the write that happened left something to restore.
        install.relaunch()
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: timerOn)
    }

    /// - Parameters:
    ///   - show: False adds a change elsewhere that isn't reported yet. The toggle then tries the hide already while
    ///     it takes that change in.
    ///   - noAccess: Whether access to the folder goes away before the write, so that no error says that a write
    ///     failed.
    @Test(arguments: [true, false], [false, true])
    func `a toggle rolls back after a write that failed, also when no read works after it`(
        show: Bool, noAccess: Bool,
    ) throws {
        let readProblem: SwitchProblem = noAccess ? .noAccess : .unreadable
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        switches.move(caffeine, to: .hidden)
        var rule = ShowRules()
        rule.frontmost = true
        switches.setRules(rule, for: caffeine)
        if !show {
            switches.setShowingEverything(true)
            store.data = fixture(timer: false)
        }
        store.writeProblem = noAccess ? .noAccess : .writeFailed
        // The read that checks the write fails, and so does the read of the retry.
        store.afterWrite = {
            // The reveal turns the switch on all the same.
            if show { store.data = fixture() }
            store.problem = readProblem
        }
        switches.setShowingEverything(show)
        #expect(switches.isShowingEverything == !show)
        #expect(switches.problem == readProblem)
        try install.expectStored(caffeine: true, timer: show)

        store.problem = nil
        store.writeProblem = nil
        store.reportChange()
        #expect(switches.problem == .writeFailed, "The toggle still needs Try Again")
        try install.expectStored(caffeine: !show, timer: show)
        #expect(switches.hidden == [caffeine] && switches.showRules == [caffeine: rule])
        switches.retry()
        #expect(switches.isShowingEverything == show && switches.problem == nil)
        try install.expectStored(caffeine: show, timer: show)
    }
}

extension SwitchSafetyTests {
    @Test(arguments: [true, false])
    func `a switch stays as it is until MenuMan has saved that it must restore it`(retried: Bool) throws {
        let defaults = try defaults()
        let install = SettingsInstall(defaults: defaults), switches = install.switches
        defaults.fails = true
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .writeFailed)
        #expect(install.store.writes == 0)
        try install.expectStored(caffeine: true, timer: true)

        defaults.fails = false
        if retried {
            switches.retry()
            #expect(switches.problem == nil)
            try install.expectStored(caffeine: false, timer: true)
        }
        // A crash: the next launch knows only what was saved.
        install.relaunch()
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `an unrelated switch change doesn't save the Hidden list from launch arguments`() throws {
        let defaults = try defaults()
        defaults.set([caffeine], forKey: "hiddenApps")
        let install = SettingsInstall(defaults: defaults)
        // As with -hiddenApps, the list in memory differs from the one on disk.
        defaults.set([], forKey: "hiddenApps")
        install.store.changeOutside(fixture(caffeine: false, timer: false))
        #expect(install.switches.isAllowed[timer] == false)
        #expect(install.switches.hidden == [caffeine])
        #expect(defaults.stringArray(forKey: "hiddenApps") == [])
    }

    @Test
    func `the lists win after sleep, also for a switch that macOS turns on while MenuMan writes`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        var rule = ShowRules()
        rule.frontmost = true
        switches.setLists(hidden: [caffeine, timer], alwaysHidden: [], rules: [timer: rule])
        switches.pause()
        // macOS turns one switch on during the sleep, and the other one while MenuMan turns the first one off.
        store.data = fixture(timer: false)
        store.afterWrite = { store.data = fixture(caffeine: false) }
        switches.applyLists()
        try install.expectStored(caffeine: false, timer: false)
        #expect(switches.hidden == [caffeine, timer])
        #expect(switches.showRules == [timer: rule])
    }

    @Test
    func `the lists still win after sleep when macOS turns on a switch after writes without effect`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        var rule = ShowRules()
        rule.frontmost = true
        switches.setLists(hidden: [caffeine, timer], alwaysHidden: [], rules: [timer: rule])
        switches.pause()
        // macOS turns one switch on during the sleep, and ignores the write at the wake, and its retry.
        store.data = fixture(timer: false)
        store.ignoresWrites = true
        switches.applyWithRetry()
        #expect(switches.problem == .writeFailed)
        #expect(store.writes == 3)
        store.reportChange()
        #expect(store.writes == 3, "The same switches are no reason to write again")

        // Then it turns the other one on.
        store.ignoresWrites = false
        store.changeOutside(fixture())
        try install.expectStored(caffeine: false, timer: false)
        #expect(switches.hidden == [caffeine, timer])
        #expect(switches.showRules == [timer: rule])
        #expect(switches.problem == nil)
    }
}
