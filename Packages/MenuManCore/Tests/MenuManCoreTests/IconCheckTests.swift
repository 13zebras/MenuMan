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
    func `an off switch for Spotlight warns by name if its icon stays`() async throws {
        let spotlight = AppleItem.spotlight
        let switches = launch(FakeIcons([spotlight: true]))
        switches.move(spotlight, to: .hidden)
        await switches.iconCheck?.value
        #expect(try TrackedApps(data: store.data).isAllowed[spotlight] == false)
        #expect(switches.problem == .notApplied(["Spotlight"]))
    }

    @Test
    func `showing the app again ends the problem`() async {
        let switches = await hideCaffeine(FakeIcons([caffeine: true]))
        switches.move(caffeine, to: .visible)
        #expect(switches.problem == nil)
    }

    @Test
    func `an icon that Accessibility can't read to the end is a problem of its own`() async {
        let switches = await hideCaffeine(FakeIcons([:]))
        #expect(switches.problem == .notVerified([MenuBarSwitches.name(caffeine)]))
        switches.move(caffeine, to: .visible)
        #expect(switches.problem == nil)
    }

    @Test
    func `trying again keeps the warning until a read tells`() async {
        let icons = FakeIcons([caffeine: true])
        let switches = await hideCaffeine(icons)
        let stayed = SwitchProblem.notApplied([MenuBarSwitches.name(caffeine)])
        icons.answers = [[:]]
        switches.retry()
        #expect(switches.problem == stayed)
        await switches.iconCheck?.value
        #expect(switches.problem == stayed)
    }

    @Test
    func `an Always Hidden app turned on elsewhere is checked again when MenuMan turns it off`() async throws {
        let icons = FakeIcons([caffeine: false])
        let switches = launch(icons)
        switches.move(caffeine, to: .alwaysHidden)
        await switches.iconCheck?.value
        #expect(icons.checks == 1)
        store.changeOutside(fixture())
        #expect(try text(store.data) == text(fixture(caffeine: false)))
        await switches.iconCheck?.value
        #expect(icons.checks == 2)
    }

    @Test
    func `a read from before the app was hidden again doesn't count`() async throws {
        let icons = FakeIcons([caffeine: false])
        icons.holds = true
        let switches = launch(icons)
        switches.move(caffeine, to: .hidden)
        while icons.checks == 0 {
            try await Task.sleep(for: .milliseconds(1))
        }
        switches.move(caffeine, to: .visible)
        switches.move(caffeine, to: .hidden)
        icons.holds = false
        icons.answers = [[caffeine: true]]
        icons.resume()
        await switches.iconCheck?.value
        #expect(switches.iconsStayed == [caffeine])
    }

    @Test
    func `a slow read of another app doesn't make an early sighting count`() async throws {
        let slow = "org.example.slow"
        store.data = try tracked([caffeine, slow])
        let icons = FakeIcons([caffeine: true], [:], [caffeine: false], [slow: false])
        let switches = launch(icons)
        icons.afterCheck = { [unowned self, unowned icons] in
            time += icons.checks == 2 ? .seconds(3) : .milliseconds(100)
        }
        switches.setLists(hidden: [caffeine, slow], alwaysHidden: [])
        await switches.iconCheck?.value
        #expect(icons.checks == 4)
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

extension IconCheckTests {
    @Test(arguments: [MenuItemLocation.bundle(timer), .binary(URL(filePath: "/home/example/Helper"))])
    func `repairs a managed icon once after its deadline, checks again, and keeps the repair when quitting`(
        location: MenuItemLocation,
    ) async throws {
        let icons = FakeIcons([timer: true], [timer: true], [timer: true], [timer: true], [timer: false])
        icons.locationResult = .located(location)
        let switches = launch(icons)
        switches.move(timer, to: .hidden)
        #expect(store.writes == 1)
        await switches.iconCheck?.value
        #expect(icons.locationChecks == 1)
        #expect(icons.checks == 5)
        #expect(store.writes == 2)
        #expect(switches.problem == nil)
        #expect(switches.toTurnOn == [timer])
        let repaired = try TrackedApps(data: store.data).menuItemLocations(for: timer)
        #expect(repaired?.count == 2)
        #expect(repaired?.last == location)
        #expect(switches.restore())
        #expect(try TrackedApps(data: store.data).isAllowed[timer] == true)
        #expect(try TrackedApps(data: store.data).menuItemLocations(for: timer) == repaired)
    }

    @Test(arguments: [MenuBarSwitches.Group.hidden, .alwaysHidden], [true, false])
    func `moving an already off app queues repair`(group: MenuBarSwitches.Group, readable: Bool) async throws {
        store.data = fixture(timer: false)
        let icons = FakeIcons([timer: true])
        icons.locationResult = .located(.bundle(timer))
        let switches = launch(icons)
        await switches.iconCheck?.value
        #expect(switches.problem == .notApplied([MenuBarSwitches.name(timer)]))
        #expect(icons.locationChecks == 0)
        #expect(store.writes == 0)

        let afterRepair: [String: Bool] = readable ? [timer: false] : [:]
        icons.answers = [[timer: true], [timer: true], [timer: true], [timer: true], afterRepair]
        switches.move(timer, to: group)
        await switches.iconCheck?.value
        let warning: SwitchProblem? = readable ? nil : .notVerified([MenuBarSwitches.name(timer)])
        #expect(switches.problem == warning)
        #expect(icons.locationChecks == 1)
        #expect(store.writes == 1)
        #expect(switches.toTurnOn.isEmpty)
        #expect(try TrackedApps(data: store.data).menuItemLocations(for: timer)?.last == .bundle(timer))
    }

    @Test
    func `an icon that leaves during the owner lookup clears its warning`() async {
        store.data = fixture(timer: false)
        let icons = FakeIcons([timer: true])
        let switches = launch(icons)
        await switches.iconCheck?.value
        #expect(switches.problem == .notApplied([MenuBarSwitches.name(timer)]))

        icons.locationResult = .absent
        switches.move(timer, to: .hidden)
        await switches.iconCheck?.value
        #expect(icons.locationChecks == 1)
        #expect(switches.problem == nil)
        #expect(store.writes == 0)
    }

    @Test(arguments: [true, false])
    func `names the recorded path if the repair fails or the live owner is ambiguous`(foundOwner: Bool) async {
        let icons = FakeIcons([timer: true])
        if foundOwner { icons.locationResult = .located(.bundle(timer)) }
        let switches = launch(icons)
        switches.move(timer, to: .alwaysHidden)
        await switches.iconCheck?.value
        #expect(icons.locationChecks == 1)
        #expect(store.writes == (foundOwner ? 2 : 1))
        let path = "/Users/test/build/Debug/DEV Timer.app/Contents/MacOS/DEV Timer"
        let warning = SwitchProblem.notApplied([MenuBarSwitches.name(timer)], recordedPaths: [path])
        #expect(switches.problem == warning)
        #expect(switches.problem?.localizedDescription.contains("macOS recorded the executable path \(path).") == true)
        switches.retry()
        await switches.iconCheck?.value
        #expect(icons.locationChecks == 1)
        #expect(store.writes == (foundOwner ? 2 : 1))
        #expect(switches.problem == warning)
    }

    @Test
    func `unreadable icons after a repair retain the verification warning`() async {
        let icons = FakeIcons([timer: true], [timer: true], [timer: true], [timer: true], [:])
        icons.locationResult = .located(.bundle(timer))
        let switches = launch(icons)
        switches.move(timer, to: .hidden)
        await switches.iconCheck?.value
        #expect(store.writes == 2)
        #expect(switches.problem == .notVerified([MenuBarSwitches.name(timer)]))
    }

    @Test
    func `a repair preserves a switch changed outside MenuMan during its read`() async throws {
        let icons = FakeIcons([timer: true], [timer: true], [timer: true], [timer: true], [timer: false])
        icons.locationResult = .located(.bundle(timer))
        let switches = launch(icons)
        switches.move(timer, to: .hidden)
        var concurrent = try TrackedApps(data: store.data)
        concurrent.setAllowed(false, for: caffeine)
        let change = try concurrent.data()
        store.afterRead = { [store] in
            store.data = change
            return false
        }
        await switches.iconCheck?.value
        let repaired = try TrackedApps(data: store.data)
        #expect(store.writes == 2)
        #expect(repaired.isAllowed[caffeine] == false)
        #expect(repaired.menuItemLocations(for: timer)?.last == .bundle(timer))
    }

    @Test
    func `a matching binary entry needs no repair even if the icon stays`() async throws {
        let icons = FakeIcons([timer: true])
        let location = try #require(TrackedApps(data: store.data).menuItemLocations(for: timer)?.first)
        icons.locationResult = .located(location)
        let switches = launch(icons)
        switches.move(timer, to: .hidden)
        await switches.iconCheck?.value
        #expect(store.writes == 1)
        #expect(switches.problem == .notApplied([MenuBarSwitches.name(timer)]))
    }
}
