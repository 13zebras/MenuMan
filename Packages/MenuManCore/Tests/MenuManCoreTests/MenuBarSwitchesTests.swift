import Foundation
@testable import MenuManCore
import Testing

@MainActor
private final class FakeStore: SwitchStore {
    var data: Data
    var problem: SwitchProblem?
    var ignoresWrites = false
    var writes = 0
    private var onChange: (() -> Void)?

    init(_ data: Data) {
        self.data = data
    }

    func read() throws -> Data {
        if let problem { throw problem }
        return data
    }

    func write(_ data: Data) throws {
        if let problem { throw problem }
        writes += 1
        if !ignoresWrites { self.data = data }
        // The real one reports MenuMan's own changes too.
        onChange?()
    }

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func stopWatching() {
        onChange = nil
    }

    /// As System Settings, or another app, would.
    func changeOutside(_ data: Data) {
        self.data = data
        onChange?()
    }
}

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
    func `a visible app turned off elsewhere stays off`() throws {
        let switches = launch()
        store.changeOutside(fixture(caffeine: false))
        #expect(switches.isAllowed[caffeine] == false)
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.restore())
        try expectStored(fixture(caffeine: false))
    }

    @Test
    func `the lists win after sleep`() throws {
        let switches = launch()
        switches.move(caffeine, to: .hidden)
        store.data = fixture()
        switches.applyLists()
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
        #expect(store.writes == 1)
        #expect(switches.problem == .writeFailed)
        #expect(switches.isAllowed[caffeine] == true)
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
