import Foundation
@testable import MenuManCore
import Testing

@MainActor
final class PermissionsTests {
    private let store = FakeStore(fixture())
    private let source = FakeSource()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let switches: MenuBarSwitches
    private let apps: MenuBarApps
    private let permissions: Permissions

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name would leave a file in ~/Library/Preferences, even after its removal.
        let defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
        switches = MenuBarSwitches(store: store, defaults: defaults)
        source.hasAccessibility = false
        store.problem = .noAccess
        apps = MenuBarApps(switches: switches, source: source, ownBundleID: nil, launchTime: .zero)
        permissions = Permissions(switches: switches, apps: apps)
        switches.applyLists()
        apps.refresh()
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func check() async {
        permissions.check()
        await apps.reading?.value
    }

    @Test
    func `a pick sees Accessibility granted before the next refresh`() async {
        source.running = [RunningApp(
            bundleID: caffeine,
            processID: 1,
            url: URL(filePath: "/Applications/Caffeine.app"),
        )]
        give(.controlCenterFolder)
        await check()
        switches.move(caffeine, to: .hidden)
        give(.accessibility)
        source.events.continuation.yield(.opened)
        source.events.continuation.yield(.closed)
        apps.pick(apps.hidden[0]) {}
        await apps.picking?.value
        #expect(permissions.missing.isEmpty)
        #expect(source.presses == 1)
        #expect(apps.pickMessage == nil)
    }

    @Test
    func `a pick sees Accessibility taken away before the next refresh, and asks for it`() async throws {
        source.running = [RunningApp(
            bundleID: caffeine,
            processID: 1,
            url: URL(filePath: "/Applications/Caffeine.app"),
        )]
        Permission.allCases.forEach(give)
        await check()
        switches.move(caffeine, to: .hidden)
        let entry = try #require(apps.hidden.first)
        source.hasAccessibility = false
        apps.pick(entry) { Issue.record("Opened without Accessibility") }
        #expect(apps.pickMessage == "Allow Accessibility access to open \(entry.name).")
        #expect(permissions.missing == [.accessibility])
        #expect(source.presses == 0)
        #expect(switches.isAllowed[caffeine] == false)
    }

    @Test
    func `on the first launch, both are missing`() async {
        #expect(permissions.missing == [.accessibility, .controlCenterFolder])
        await check()
        #expect(permissions.missing == [.accessibility, .controlCenterFolder])
    }

    @Test(arguments: [Permission.accessibility, .controlCenterFolder])
    func `each is put to use as soon as it is given, in any order`(first: Permission) async throws {
        switches.move(caffeine, to: .hidden)
        for permission in [first] + Permission.allCases.filter({ $0 != first }) {
            #expect(switches.sorted == nil)
            give(permission)
            await check()
            #expect(!permissions.missing.contains(permission))
        }
        #expect(permissions.missing.isEmpty)
        #expect(try text(store.data) == text(fixture(caffeine: false)))
        #expect(switches.sorted == [caffeine, timer])
    }

    @Test(arguments: Permission.allCases)
    func `one that is taken away is missing, until it is given again`(lost: Permission) async {
        Permission.allCases.forEach(give)
        await check()
        switch lost {
        case .accessibility: source.hasAccessibility = false
        case .controlCenterFolder: store.problem = .noAccess
        }
        await check()
        #expect(permissions.missing == [lost])
        give(lost)
        await check()
        #expect(permissions.missing.isEmpty)
    }

    @Test
    func `outside changes and regained access keep a failed toggle available for retry`() async {
        Permission.allCases.forEach(give)
        await check()
        switches.move(caffeine, to: .hidden)
        store.ignoresWrites = true
        switches.setShowingEverything(true)
        #expect(switches.problem == .writeFailed)
        store.ignoresWrites = false
        store.changeOutside(fixture(caffeine: false, timer: false))
        #expect(switches.problem == .writeFailed)
        #expect(switches.isAllowed[timer] == false)
        store.problem = .noAccess
        await check()
        #expect(switches.problem == .noAccess)
        give(.controlCenterFolder)
        await check()
        #expect(switches.problem == .writeFailed)
        switches.retry()
        #expect(switches.problem == nil)
        #expect(switches.isShowingEverything)
        #expect(switches.isAllowed == [caffeine: true, timer: false])
    }

    @Test
    func `a retry without access leaves a failed toggle for later`() async {
        Permission.allCases.forEach(give)
        await check()
        switches.move(caffeine, to: .hidden)
        store.ignoresWrites = true
        switches.setShowingEverything(true)
        store.ignoresWrites = false
        // Nothing has noticed the lost access yet.
        store.problem = .noAccess
        switches.retry()
        #expect(!switches.isShowingEverything)
        #expect(switches.problem == .noAccess)
        give(.controlCenterFolder)
        switches.retry()
        #expect(switches.isShowingEverything)
        #expect(switches.problem == nil)
        #expect(switches.isAllowed[caffeine] == true)
    }

    @Test
    func `a check without a change leaves the switches and the list alone`() async {
        Permission.allCases.forEach(give)
        await check()
        store.stopWatching()
        await check()
        #expect(store.onChange == nil, "It would watch the store again")
        store.problem = .unreadable
        switches.applyLists()
        store.stopWatching()
        await check()
        #expect(store.onChange == nil, "Settings that can't be read are not a missing permission")
        #expect(permissions.missing.isEmpty)
    }

    @Test
    func `the setup window's checks end once both are given`() async {
        var sleeps = 0
        await permissions.checkUntilGranted(while: { sleeps < 10 }, sleep: { [self] _ in
            sleeps += 1
            await apps.reading?.value
            if sleeps == 2 { Permission.allCases.forEach(give) }
        })
        #expect(permissions.missing.isEmpty)
        #expect(sleeps == 3, "One more check finds them, and none follows")
    }

    @Test
    func `the setup window's checks end when it closes with a permission missing`() async {
        var sleeps = 0
        give(.accessibility)
        await permissions.checkUntilGranted(while: { sleeps < 2 }, sleep: { [self] _ in
            sleeps += 1
            await apps.reading?.value
        })
        #expect(permissions.missing == [.controlCenterFolder])
        #expect(sleeps == 2)
    }

    @Test
    func `the setup window's checks stay on the main actor after a real sleep`() async {
        var checks = 0
        await permissions.checkUntilGranted {
            checks += 1
            return checks < 2
        }
        #expect(checks == 2)
        #expect(permissions.missing == [.accessibility, .controlCenterFolder])
    }

    private func give(_ permission: Permission) {
        switch permission {
        case .accessibility: source.hasAccessibility = true
        case .controlCenterFolder: store.problem = nil
        }
    }
}
