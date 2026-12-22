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

    @Test
    func `a toggle rolls back after a write that failed, also when no read works after it`() throws {
        let install = try SettingsInstall(defaults: defaults()), switches = install.switches, store = install.store
        switches.move(caffeine, to: .hidden)
        store.writeProblem = .writeFailed
        // The read that checks the write fails, and so does the read of the retry.
        store.afterWrite = { store.problem = .unreadable }
        switches.setShowingEverything(true)
        #expect(!switches.isShowingEverything)
        #expect(switches.problem == .unreadable)
        try install.expectStored(caffeine: false, timer: true)

        store.problem = nil
        store.writeProblem = nil
        store.reportChange()
        #expect(switches.problem == .writeFailed, "The toggle still needs Try Again")
        try install.expectStored(caffeine: false, timer: true)
        switches.retry()
        #expect(switches.isShowingEverything && switches.problem == nil)
        try install.expectStored(caffeine: true, timer: true)
    }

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
}
