import Foundation
@testable import MenuManCore
import Testing

/// Control Center shows the recording and microphone indicators. Of its items, only those in `AppleItem.all` can
/// be hidden. An import refuses these apps too: see `SettingsFileTests`.
@MainActor
final class ProtectedAppsTests {
    private let own = "com.13zebras.MenuMan.dev"
    private var protected: [String] {
        [
            "com.apple.controlcenter", "com.apple.ControlCenter.helper", "com.apple.menuextra.clock",
            "com.apple.menuextra.controlcenter", "com.apple.menuextra.WiFi", own,
        ]
    }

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

    private func launch() throws -> (FakeStore, MenuBarSwitches) {
        let store = try FakeStore(tracked(protected + [caffeine]))
        let switches = MenuBarSwitches(store: store, defaults: defaults, ownBundleID: own)
        switches.applyLists()
        return (store, switches)
    }

    @Test
    func `an app that can't be hidden isn't listed, and a move leaves it visible`() async throws {
        let (store, switches) = try launch()
        let source = FakeSource()
        source.running = protected.map(app)
        let apps = MenuBarApps(switches: switches, source: source, ownBundleID: own, launchTime: .zero)
        apps.refresh()
        await apps.reading?.value
        #expect(apps.all.map(\.id) == [caffeine])

        for id in protected {
            switches.move(id, to: .hidden)
            switches.dropInHidden(id, at: 0, in: apps.hidden)
            switches.move(id, to: .alwaysHidden)
        }
        #expect(switches.hidden.isEmpty && switches.alwaysHidden.isEmpty)
        #expect(store.writes == 0)
    }

    @Test
    func `a saved or replaced list can't turn off an app that can't be hidden`() throws {
        defaults.set(protected + [caffeine], forKey: "hiddenApps")
        defaults.set(protected, forKey: "alwaysHiddenApps")
        let (store, switches) = try launch()
        #expect(switches.hidden == [caffeine])
        #expect(switches.alwaysHidden.isEmpty)
        let expected = Dictionary(uniqueKeysWithValues: protected.map { ($0, true) })
        #expect(try TrackedApps(data: store.data).isAllowed == expected.merging([caffeine: false]) { $1 })

        switches.setLists(hidden: protected, alwaysHidden: protected)
        #expect(switches.hidden.isEmpty && switches.alwaysHidden.isEmpty)
        #expect(try TrackedApps(data: store.data).isAllowed == expected.merging([caffeine: true]) { $1 })
    }
}
