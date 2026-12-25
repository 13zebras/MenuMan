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

    private var time = ContinuousClock.now

    /// Each check takes a second, and an icon has 2.5 seconds to leave.
    private func launch(_ icons: FakeIcons) -> MenuBarSwitches {
        let switches = MenuBarSwitches(store: store, defaults: defaults, icons: icons)
        switches.iconTiming.every = .milliseconds(1)
        switches.now = { [unowned self] in time }
        icons.afterCheck = { [unowned self] in time += .seconds(1) }
        switches.applyLists()
        return switches
    }

    private func hideCaffeine(_ icons: FakeIcons) async -> MenuBarSwitches {
        let switches = launch(icons)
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
    func `an icon that leaves by a later read is no problem`() async {
        let icons = FakeIcons([caffeine: true], [caffeine: false])
        let switches = await hideCaffeine(icons)
        #expect(switches.problem == nil)
        #expect(icons.checks == 2)
    }

    @Test
    func `an icon that stays is a problem that names it, and quitting still shows the app`() async throws {
        let switches = await hideCaffeine(FakeIcons([caffeine: true]))
        let name = MenuBarSwitches.name(caffeine)
        #expect(switches.problem == .notApplied([name]))
        #expect(switches.problem?.localizedDescription.contains(name) == true)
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
    func `an icon that Accessibility can't read to the end is no problem`() async {
        let switches = await hideCaffeine(FakeIcons([:]))
        #expect(switches.problem == nil)
    }

    @Test
    func `an icon read after a failed read is still checked`() async {
        let switches = await hideCaffeine(FakeIcons([:], [caffeine: true]))
        #expect(switches.iconsStayed == [caffeine])
    }

    @Test
    func `a hide whose reread failed is checked once the switches can be read`() async {
        let icons = FakeIcons([caffeine: true])
        let switches = launch(icons)
        store.afterWrite = { [store] in store.problem = .unreadable }
        switches.move(caffeine, to: .hidden)
        #expect(switches.problem == .unreadable)
        store.problem = nil
        switches.retry()
        await switches.iconCheck?.value
        #expect(switches.iconsStayed == [caffeine])
    }

    @Test
    func `the part of a write that macOS took is checked`() async {
        let icons = FakeIcons([caffeine: true])
        let switches = launch(icons)
        // Another writer undoes the timer's switch, so the write is tried again for it alone.
        store.afterWrite = { [store] in store.data = fixture(caffeine: false) }
        switches.setLists(hidden: [caffeine, timer], alwaysHidden: [])
        await switches.iconCheck?.value
        #expect(switches.iconsStayed == [caffeine])
    }

    @Test
    func `a switch-on in System Settings during the wait ends the check`() async {
        let switches = launch(FakeIcons([caffeine: true]))
        switches.move(caffeine, to: .hidden)
        store.changeOutside(fixture())
        await switches.iconCheck?.value
        #expect(switches.group(of: caffeine) == .visible)
        #expect(switches.problem == nil)
    }

    @Test
    func `trying again checks the icons once more`() async {
        let icons = FakeIcons([caffeine: true])
        let switches = await hideCaffeine(icons)
        let checks = icons.checks
        icons.answers = [[caffeine: false]]
        switches.retry()
        await switches.iconCheck?.value
        #expect(icons.checks > checks)
        #expect(switches.problem == nil)
    }

    @Test
    func `other changes don't put off the warning`() async throws {
        let switches = launch(FakeIcons([caffeine: true]))
        switches.move(caffeine, to: .hidden)
        for index in 0 ..< 15 {
            switches.move(timer, to: index.isMultiple(of: 2) ? .hidden : .visible)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(switches.iconsStayed == [caffeine])
    }

    @Test
    func `an icon that stayed doesn't hide which apps have no switch`() async {
        let switches = await hideCaffeine(FakeIcons([caffeine: true]))
        switches.move("com.example.new", to: .hidden)
        #expect(switches.iconsStayed == [caffeine])
        #expect(switches.hasNoSwitch("com.example.new"))
    }
}
