import AppKit
@testable import MenuManCore
import ServiceManagement
import Testing

private let missing = settingsFileMissingApp
private let valid = validSettingsFile

/// The two shortcuts. `valid` gives ⌃⌥B to the hidden bar, and ⇧F5 to Show Everything.
extension SettingsFileTests {
    private var keyB: Shortcut? { Shortcut(keyCode: 11, modifiers: [.control, .option], characters: "b") }
    private var keyF5: Shortcut? { Shortcut(keyCode: 96, modifiers: [.shift], characters: nil) }
    private var keyF6: Shortcut? { Shortcut(keyCode: 97, modifiers: [], characters: nil) }
    private var keyF7: Shortcut? { Shortcut(keyCode: 98, modifiers: [], characters: nil) }

    @Test(arguments: [0, 1])
    func `a shortcut that another app has leaves the old one, and the rest is imported`(refused: Int) throws {
        let install = try install()
        install.record(hiddenBar: keyF6, showEverything: keyF7)
        install.refuses = { index, _ in index == refused }
        try install.importFile(valid)
        #expect(install.held == (refused == 0 ? [keyF6, keyF5] : [keyB, keyF7]))
        #expect(install.saved == install.held)
        #expect(install.preferences.icon == .dot)
        #expect(install.switches.hidden == [missing, caffeine])
    }

    @Test
    func `a file that swaps the two shortcuts, or gives the shortcut of one to the other, is imported`() throws {
        let install = try install()
        for old in [[keyF5, keyB], [keyF6, keyB], [keyF5, keyF6]] {
            install.record(hiddenBar: old[0], showEverything: old[1])
            try install.importFile(valid)
            #expect(install.held == [keyB, keyF5])
            #expect(install.saved == [keyB, keyF5])
        }
    }

    @Test
    func `the old shortcut of Show Everything is lost only when the hidden bar gets it`() throws {
        let install = try install()
        install.record(hiddenBar: keyF6, showEverything: keyB)
        install.refuses = { [keyF5] _, shortcut in shortcut == keyF5 }
        try install.importFile(valid)
        #expect(install.held == [keyB, nil], "The file gives the old one to the hidden bar")
        #expect(install.saved == [keyB, nil])

        install.record(hiddenBar: keyF6, showEverything: keyB)
        install.refuses = { [keyF5] index, shortcut in index == 0 || shortcut == keyF5 }
        try install.importFile(valid)
        #expect(install.held == [keyF6, keyB], "Both are refused")
        #expect(install.saved == [keyF6, keyB])

        install.record(hiddenBar: keyF5, showEverything: keyB)
        install.refuses = { index, _ in index == 0 }
        try install.importFile(valid)
        #expect(install.held == [keyF5, keyB], "A swap of which one half is refused")
        #expect(install.saved == [keyF5, keyB])

        install.record(hiddenBar: keyF6, showEverything: keyB)
        install.refuses = { _, _ in true }
        try install.importFile(valid)
        #expect(install.held == [keyF6, nil], "Both are refused, and macOS no longer gives the old one back")
        #expect(install.saved == [keyF6, nil])
    }

    @Test
    func `a shortcut that stays saved for the hidden bar isn't given to Show Everything`() throws {
        let install = try install()
        install.record(hiddenBar: keyF6, showEverything: nil)
        // Saved, but not registered: another app had it at launch, and it is free now.
        install.held = [nil, nil]
        install.refuses = { [keyB] _, shortcut in shortcut == keyB }
        try install.importFile("""
        {
          "version": 1, "hiddenApps": [], "alwaysHiddenApps": [],
          "hiddenBarShortcut": {"keyCode": 11, "modifiers": ["control", "option"], "key": "B"},
          "showEverythingShortcut": {"keyCode": 97, "modifiers": [], "key": "F6"}
        }
        """)
        #expect(install.saved == [keyF6, nil])
        try install.importFile(install.file.data())
    }
}

/// Show Everything, which is no setting, so an import leaves it as it is. And failures of the switches.
extension SettingsFileTests {
    private func lists(hidden: [String] = [], alwaysHidden: [String] = []) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: ["version": 1, "hiddenApps": hidden, "alwaysHiddenApps": alwaysHidden],
        )
    }

    @Test
    func `an import while Show Everything is on leaves it on, and the new lists hide when it is turned off`() throws {
        let install = try install()
        install.store.data = fixture(caffeine: false, timer: false)
        install.switches.move(caffeine, to: .hidden)
        install.switches.move(timer, to: .hidden)
        let file = try install.file.data()
        install.switches.setShowingEverything(true)
        #expect(try install.file.data() == file, "The file doesn't say whether it is on")
        try install.importFile(lists(alwaysHidden: [caffeine]))
        #expect(install.switches.isShowingEverything)
        try install.expectStored(caffeine: true, timer: true)
        install.switches.setShowingEverything(false)
        try install.expectStored(caffeine: false, timer: true)
        #expect(install.switches.restore())
        try install.expectStored(
            caffeine: false,
            timer: true,
            "Off before, and only the app that left the lists stays on",
        )
    }

    @Test
    func `a failed write of an import while Show Everything is on is done by Try Again`() throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.switches.move(caffeine, to: .hidden)
        install.switches.setShowingEverything(true)
        install.store.ignoresWrites = true
        try install.importFile(lists(hidden: [timer]))
        #expect(install.switches.problem == .writeFailed)
        #expect(install.switches.isShowingEverything && install.switches.hidden == [timer])
        install.store.ignoresWrites = false
        install.switches.retry()
        #expect(install.switches.problem == nil && install.switches.isShowingEverything)
        try install.expectStored(caffeine: true, timer: true)
        install.switches.setShowingEverything(false)
        try install.expectStored(caffeine: true, timer: false)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: false, "It was off before")
    }

    @Test
    func `after a failed Show Everything and an import, Try Again applies the lists and toggles nothing`() throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        install.store.ignoresWrites = true
        install.switches.setShowingEverything(true)
        #expect(!install.switches.isShowingEverything && install.switches.problem == .writeFailed)
        try install.importFile(lists(hidden: [timer]))
        #expect(install.switches.problem == .writeFailed)
        install.store.ignoresWrites = false
        install.switches.retry()
        #expect(!install.switches.isShowingEverything && install.switches.problem == nil)
        try install.expectStored(caffeine: true, timer: false)

        install.switches.setShowingEverything(true)
        install.store.ignoresWrites = true
        install.switches.setShowingEverything(false)
        #expect(install.switches.isShowingEverything && install.switches.problem == .writeFailed)
        try install.importFile(lists(hidden: [caffeine]))
        #expect(install.switches.problem == nil, "Every icon shows, so the import has nothing to write")
        install.store.ignoresWrites = false
        install.switches.retry()
        #expect(install.switches.isShowingEverything)
        try install.expectStored(caffeine: true, timer: true)
        install.switches.setShowingEverything(false)
        try install.expectStored(caffeine: false, timer: true)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test(arguments: [SwitchProblem.noAccess, .unreadable, .writeFailed], [false, true])
    func `an app that was already off, and is shown during a failure, is shown by Try Again`(
        problem: SwitchProblem, byImport: Bool,
    ) throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.switches.move(timer, to: .alwaysHidden)
        install.store.problem = problem == .writeFailed ? nil : problem
        install.store.ignoresWrites = problem == .writeFailed
        if byImport { try install.importFile(lists()) } else { install.switches.move(timer, to: .visible) }
        #expect(install.switches.problem == problem)
        #expect(install.switches.isWaitingToShow(timer))
        install.store.problem = nil
        install.store.ignoresWrites = false
        install.switches.retry()
        #expect(install.switches.problem == nil && !install.switches.isWaitingToShow(timer))
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a failed request of an import to show an app leaves its original switch off at quit`() throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.switches.move(timer, to: .alwaysHidden)
        install.store.ignoresWrites = true
        try install.importFile(lists())
        install.store.ignoresWrites = false
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: false)
        install.relaunch()
        try install.expectStored(caffeine: true, timer: true, "The request is carried out at the next launch")
    }

    @Test
    func `the lists of a file win over a switch change elsewhere that isn't reported yet`() throws {
        let install = try install()
        install.switches.move(timer, to: .hidden)
        install.store.data = fixture(caffeine: false, timer: true)
        try install.importFile(lists(hidden: [timer, caffeine]))
        #expect(install.switches.hidden == [timer, caffeine])
        try install.expectStored(caffeine: false, timer: false)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: false, timer: true, "Quitting leaves off what was turned off elsewhere")
    }

    @Test
    func `an import while Show Everything is on respects a switch-off elsewhere that isn't reported yet`() throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        install.switches.setShowingEverything(true)
        install.store.data = fixture(caffeine: false)
        try install.importFile(lists(hidden: [caffeine], alwaysHidden: [timer]))
        try install.expectStored(caffeine: true, timer: true)
        install.switches.setShowingEverything(false)
        try install.expectStored(caffeine: false, timer: false)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: false, timer: true)
    }
}
