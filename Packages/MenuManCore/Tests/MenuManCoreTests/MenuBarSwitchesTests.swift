import Foundation
@testable import MenuManCore
import Testing

@MainActor
final class MenuBarSwitchesTests {
    private let store = FakeStore(fixture())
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

    /// MenuMan as it is after a launch, with the lists that the last one saved.
    private func launch() -> MenuBarSwitches {
        let switches = MenuBarSwitches(store: store, defaults: defaults)
        switches.applyLists()
        return switches
    }

    private func expectStored(_ expected: Data, _ comment: Comment? = nil) throws {
        #expect(try text(store.data) == text(expected), comment)
    }

    @Test
    func `hides and shows an app`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        try expectStored(fixture(caffeine: false))
        #expect(switches.group(of: caffeine) == .hidden)
        #expect(switches.isAllowed == [caffeine: false, timer: true])
        switches.move(caffeine, to: .visible)
        try expectStored(fixture())
        #expect(switches.group(of: caffeine) == .visible)
        #expect(store.writes == 2)
    }

    @Test
    func `moving between Hidden and Always Hidden keeps the switch off`() {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(caffeine, to: .alwaysHidden)
        #expect(switches.hidden.isEmpty)
        #expect(switches.alwaysHidden == [caffeine])
        #expect(store.writes == 1)
    }

    @Test
    func `quitting shows the hidden apps, and the next launch hides them again`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .alwaysHidden)
        #expect(switches.restore())
        try expectStored(fixture())
        #expect(launch().group(of: caffeine) == .hidden)
        try expectStored(fixture(caffeine: false, timer: false))
    }

    @Test
    func `quitting leaves an app off that was off before`() throws {
        store.data = fixture(caffeine: false)
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .hidden)
        #expect(switches.restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `after a crash, quitting still shows the apps that MenuMan hid`() throws {
        launch().move(caffeine, to: .hidden)
        let switches = launch()
        try expectStored(fixture(caffeine: false))
        #expect(switches.restore())
        try expectStored(fixture())
    }

    /// Why MenuMan doesn't forget an app that it hid when the app's record is gone.
    @Test
    func `an app whose record disappears and comes back is still shown on quit`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        try store.changeOutside(PropertyListSerialization.data(fromPropertyList: [], format: .binary, options: 0))
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.restore())
        try expectStored(fixture())
    }

    @Test
    func `an app turned off elsewhere after quitting stays off at the next quit`() throws {
        let first = launch()
        first.move(caffeine, to: .hidden)
        #expect(first.restore())
        store.data = fixture(caffeine: false)
        #expect(launch().restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `a Hidden app turned on elsewhere becomes visible`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        store.changeOutside(fixture())
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.isAllowed[caffeine] == true)
        try expectStored(fixture())
    }

    @Test
    func `an Always Hidden app turned on elsewhere is turned off again, and shown on quit`() throws {
        store.data = fixture(caffeine: false)
        let switches = launch()
        switches.move(caffeine, to: .alwaysHidden)
        store.changeOutside(fixture())
        try expectStored(fixture(caffeine: false))
        #expect(switches.group(of: caffeine) == .alwaysHidden)
        #expect(switches.restore())
        try expectStored(fixture())
    }

    @Test
    func `opening Settings takes in a change that the store hasn't reported`() {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        store.data = fixture()
        switches.refresh()
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test
    func `a visible app turned off elsewhere stays off`() throws {
        let switches = launch()
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.isAllowed[caffeine] == false)
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `a Hidden app that macOS doesn't track yet is hidden when its record appears`() throws {
        store.data = try PropertyListSerialization.data(fromPropertyList: [String](), format: .binary, options: 0)
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == nil)
        store.changeOutside(fixture())
        try expectStored(fixture(caffeine: false))
        #expect(switches.group(of: caffeine) == .hidden)
    }

    @Test
    func `missing access is reported, and the lists apply once it is given`() throws {
        store.problem = .noAccess
        let switches = launch()
        #expect(switches.problem == .noAccess)
        #expect(switches.restore(), "Nothing is hidden, so nothing is left to show")
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .noAccess)
        store.problem = nil
        switches.applyLists()
        #expect(switches.problem == nil)
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `a write without effect is reported, and not repeated forever`() {
        let switches = launch()
        store.ignoresWrites = true
        switches.move(caffeine, to: .hidden)
        store.reportChange()
        #expect(store.writes == 2, "The move, and its one retry")
        #expect(switches.problem == .writeFailed)
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test(arguments: [false, true])
    func `an app that could not be hidden stays off if it is turned off elsewhere`(writeThrows: Bool) throws {
        let switches = launch()
        store.ignoresWrites = !writeThrows
        store.writeProblem = writeThrows ? .writeFailed : nil
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .writeFailed)
        store.ignoresWrites = false
        store.writeProblem = nil
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `moving to Visible leaves nothing to restore without access`() {
        store.problem = .noAccess
        let switches = launch()
        switches.move(caffeine, to: .visible)
        #expect(switches.restore())
    }

    @Test
    func `moving an app without a record to Visible leaves nothing to restore`() {
        let switches = launch()
        switches.move("com.example.unknown", to: .visible)
        store.problem = .noAccess
        #expect(switches.restore())
    }

    @Test
    func `moving to Visible shows an app that was off before`() throws {
        store.data = fixture(caffeine: false)
        launch().move(caffeine, to: .visible)
        try expectStored(fixture())
    }

    @Test
    func `an Always Hidden app turned on while another is hidden is turned off again`() throws {
        let switches = launch()
        switches.move(timer, to: .alwaysHidden)
        store.afterWrite = { [store] in store.data = fixture(caffeine: false, timer: true) }
        switches.move(caffeine, to: .hidden)
        try expectStored(fixture(caffeine: false, timer: false))
        #expect(switches.isAllowed == [caffeine: false, timer: false])
        #expect(switches.restore())
        try expectStored(fixture())
    }

    @Test
    func `a Hidden app turned on while another is hidden becomes visible`() throws {
        let switches = launch()
        switches.move(timer, to: .hidden)
        store.afterWrite = { [store] in store.data = fixture(caffeine: false, timer: true) }
        switches.move(caffeine, to: .hidden)
        #expect(switches.hidden == [caffeine])
        try expectStored(fixture(caffeine: false, timer: true))
    }

    @Test
    func `a Hidden app turned on just before another is hidden becomes visible`() throws {
        let switches = launch()
        switches.move(timer, to: .hidden)
        store.data = fixture()
        switches.move(caffeine, to: .hidden)
        #expect(switches.hidden == [caffeine])
        try expectStored(fixture(caffeine: false, timer: true))
    }

    @Test
    func `an Always Hidden app turned on while MenuMan answers an outside change is turned off again`() throws {
        let switches = launch()
        switches.move(caffeine, to: .alwaysHidden)
        switches.move(timer, to: .alwaysHidden)
        store.afterWrite = { [store] in store.data = fixture(caffeine: false, timer: true) }
        store.changeOutside(fixture(caffeine: true, timer: false))
        store.reportChange()
        try expectStored(fixture(caffeine: false, timer: false))
    }

    @Test
    func `a failed restore is reported, and the next launch can still undo it`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        store.problem = .noAccess
        #expect(!switches.restore())
        store.problem = nil
        launch().move(caffeine, to: .visible)
        try expectStored(fixture())
    }
}

extension MenuBarSwitchesTests {
    @Test
    func `toggling Show Everything restores both lists without touching an unrelated switch`() throws {
        store.data = fixture(timer: false)
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(true)
        try expectStored(fixture(timer: false))
        switches.move(caffeine, to: .alwaysHidden)
        switches.move(timer, to: .hidden)
        try expectStored(fixture())
        switches.setShowingEverything(false)
        try expectStored(fixture(caffeine: false, timer: false))
        #expect(switches.hidden == [timer])
        #expect(switches.alwaysHidden == [caffeine])
        #expect(switches.restore())
        try expectStored(fixture(timer: false))
    }

    @Test
    func `the Show Everything mode survives sleep and respects an outside switch-off at quit`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.setShowingEverything(true)
        store.changeOutside(fixture(caffeine: false, timer: false))
        try expectStored(fixture(timer: false))
        switches.pause()
        store.changeOutside(fixture(caffeine: false))
        switches.applyLists()
        try expectStored(fixture())
        #expect(switches.restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `an unreadable file defers Show Everything changes without losing the list`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        for show in [true, false] {
            store.problem = .unreadable
            switches.setShowingEverything(show)
            try expectStored(fixture(caffeine: !show))
            #expect(switches.problem == .unreadable)
            store.problem = nil
            store.reportChange()
            #expect(switches.problem == nil)
            try expectStored(fixture(caffeine: show))
            #expect(switches.hidden == [caffeine])
        }
    }

    @Test
    func `a lost cleanup write is retried without losing the original switch`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        #expect(switches.showForPick(caffeine))
        store.afterWrite = { [store] in store.data = fixture() }
        switches.endPick()
        try expectStored(fixture(caffeine: false))
        #expect(switches.restore())
        try expectStored(fixture())
    }

    @Test
    func `picking another app hides the first and leaves the order alone`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        switches.move(timer, to: .hidden)
        #expect(switches.showForPick(caffeine))
        store.reportChange()
        switches.applyLists()
        try expectStored(fixture(timer: false))
        #expect(switches.showForPick(timer))
        try expectStored(fixture(caffeine: false))
        #expect(switches.hidden == [caffeine, timer])
        switches.pause()
        try expectStored(fixture(caffeine: false, timer: false))
        #expect(switches.restore())
        try expectStored(fixture())
    }

    @Test(arguments: [true, false])
    func `a crash during a pick preserves the original switch on quit`(wasOn: Bool) throws {
        store.data = fixture(caffeine: wasOn)
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        #expect(switches.showForPick(caffeine))
        try expectStored(fixture())
        let relaunched = launch()
        try expectStored(fixture(caffeine: false))
        #expect(relaunched.restore())
        try expectStored(fixture(caffeine: wasOn))
    }

    @Test(arguments: [MenuBarSwitches.Group.visible, .alwaysHidden])
    func `moving a picked app takes precedence over cleanup`(group: MenuBarSwitches.Group) throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        #expect(switches.showForPick(caffeine))
        switches.move(caffeine, to: group)
        switches.endPick()
        #expect(switches.picked == nil)
        try expectStored(fixture(caffeine: group == .visible))
        #expect(!switches.showForPick(caffeine))
    }

    @Test
    func `turning a pick off outside ends it and turning it back on makes it visible`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        #expect(switches.showForPick(caffeine))
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.picked == nil)
        try expectStored(fixture(caffeine: false))
        store.changeOutside(fixture())
        switches.endPick()
        #expect(switches.hidden.isEmpty)
        try expectStored(fixture())
        switches.move(caffeine, to: .hidden)
        try expectStored(fixture(caffeine: false))
        #expect(switches.restore())
        try expectStored(fixture())
    }
}
