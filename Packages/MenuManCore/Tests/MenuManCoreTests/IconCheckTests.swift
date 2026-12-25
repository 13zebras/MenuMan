import Foundation
@testable import MenuManCore
import Testing

/// macOS can save a switch-off that the menu bar never hears of. Only the menu bar tells.
@MainActor
final class IconCheckTests {
    private let store = FakeStore(fixture())
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let defaults: UserDefaults

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func hideCaffeine(_ icons: FakeIcons) async -> MenuBarSwitches {
        let switches = MenuBarSwitches(store: store, defaults: defaults, icons: icons)
        switches.iconWaits = [.zero, .zero]
        switches.applyLists()
        switches.move(caffeine, to: .hidden)
        await switches.iconCheck?.value
        return switches
    }

    @Test
    func `a hidden icon that leaves the menu bar is no problem`() async {
        let icons = FakeIcons([caffeine: false])
        let switches = await hideCaffeine(icons)
        #expect(switches.problem == nil)
        #expect(icons.checks == 1)
    }

    @Test
    func `an icon that leaves by the retry is no problem`() async {
        let icons = FakeIcons([caffeine: true], [caffeine: false])
        let switches = await hideCaffeine(icons)
        #expect(switches.problem == nil)
        #expect(icons.checks == 2)
    }

    @Test
    func `an icon that stays after the retry is a problem, and quitting still shows the app`() async throws {
        let icons = FakeIcons([caffeine: true])
        let switches = await hideCaffeine(icons)
        #expect(icons.checks == 2)
        #expect(switches.problem == .notApplied)
        // Saved, so the next login hides it. Nothing that restores it is forgotten.
        #expect(try text(store.data) == text(fixture(caffeine: false)))
        #expect(switches.toTurnOn == [caffeine])
        #expect(switches.restore())
        #expect(try text(store.data) == text(fixture()))
    }

    @Test
    func `showing the app again ends the problem`() async {
        let switches = await hideCaffeine(FakeIcons([caffeine: true]))
        switches.move(caffeine, to: .visible)
        #expect(switches.problem == nil)
    }

    @Test
    func `an icon that Accessibility can't read is no problem`() async {
        let switches = await hideCaffeine(FakeIcons([:]))
        #expect(switches.problem == nil)
    }
}
