import AppKit
@testable import MenuManCore
import ServiceManagement
import Testing

private let own = "com.13zebras.MenuMan.dev"
private let missing = "com.example.missing"

/// A file of version 1, as MenuMan writes it. A change that this no longer reads breaks the files that users have.
private let valid = """
{
  "version": 1,
  "hiddenApps": ["\(missing)", "\(caffeine)"],
  "alwaysHiddenApps": ["\(timer)"],
  "iconStyle": "dot",
  "hiddenBarStyle": "horizontal",
  "hiddenBarSpacing": "large",
  "hiddenBarShortcut": {"keyCode": 11, "modifiers": ["control", "option"], "key": "B"},
  "hiddenBarClosing": {
    "onPick": false, "onClickElsewhere": true, "afterSeconds": true, "onlyByUser": false, "seconds": 25
  },
  "startAtLogin": false
}
"""

private func changed(_ old: String, to new: String) -> String {
    precondition(valid.contains(old))
    return valid.replacingOccurrences(of: old, with: new)
}

private let damaged = [
    "", "not a settings file", "[]", "{}", String(valid.dropLast(60)),
    changed("\"version\": 1", to: "\"version\": 2"),
    changed("\"version\": 1", to: "\"version\": 0"),
    changed("\"version\": 1", to: "\"version\": \"1\""),
    changed("\"version\": 1,", to: ""),
    changed("\"alwaysHiddenApps\": [\"\(timer)\"],", to: ""),
    changed("[\"\(timer)\"]", to: "\"\(timer)\""),
    changed("[\"\(timer)\"]", to: "[7]"),
    changed("[\"\(timer)\"]", to: "[\"\(caffeine)\"]"),
    changed("[\"\(timer)\"]", to: "[\"\(timer)\", \"\(timer)\"]"),
    changed("[\"\(timer)\"]", to: "[\"\"]"),
    changed("[\"\(timer)\"]", to: "[\"\(own)\"]"),
    changed("[\"\(timer)\"]", to: "[\"com.apple.controlcenter\"]"),
    changed("\"\(missing)\"", to: "\"com.apple.ControlCenter\""),
    changed("\"dot\"", to: "\"star\""),
    changed("\"horizontal\"", to: "3"),
    changed("\"large\"", to: "\"huge\""),
    changed("\"control\"", to: "\"hyper\""),
    changed("[\"control\", \"option\"]", to: "[]"),
    changed("\"keyCode\": 11", to: "\"keyCode\": -1"),
    changed(
        "\"onClickElsewhere\": true, \"afterSeconds\": true",
        to: "\"onClickElsewhere\": false, \"afterSeconds\": false",
    ),
    changed("\"seconds\": 25", to: "\"seconds\": 0"),
    changed("\"seconds\": 25", to: "\"seconds\": 61"),
    changed("\"seconds\": 25", to: "\"seconds\": 2.5"),
    changed("\"onPick\": false", to: "\"onPick\": 0"),
    changed("\"startAtLogin\": false", to: "\"startAtLogin\": \"no\""),
]

/// MenuMan on one Mac: what macOS keeps, and what a launch makes of it.
@MainActor
private final class Install {
    let store = FakeStore(fixture())
    let service = FakeLoginItemService()
    let source = FakeSource()
    private let defaults: UserDefaults
    private(set) var switches: MenuBarSwitches
    private(set) var apps: MenuBarApps
    private(set) var preferences: Preferences
    private(set) var loginItem: LoginItem
    var refusesShortcut = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        switches = MenuBarSwitches(store: store, defaults: defaults)
        apps = MenuBarApps(switches: switches, source: source, ownBundleID: own)
        preferences = Preferences(defaults: defaults)
        loginItem = LoginItem(service: service, defaults: defaults)
        switches.applyLists()
        loginItem.setUp()
    }

    func relaunch() {
        switches = MenuBarSwitches(store: store, defaults: defaults)
        apps = MenuBarApps(switches: switches, source: source, ownBundleID: own)
        preferences = Preferences(defaults: defaults)
        loginItem = LoginItem(service: service, defaults: defaults)
        switches.applyLists()
        loginItem.setUp()
    }

    var file: SettingsFile {
        SettingsFile(switches: switches, preferences: preferences, loginItem: loginItem)
    }

    /// As the Import command does.
    func importFile(_ data: Data) throws {
        try SettingsFile(data: data, ownBundleID: own)
            .apply(to: switches, preferences: preferences, loginItem: loginItem) { _ in !self.refusesShortcut }
    }

    func importFile(_ text: String) throws {
        try importFile(Data(text.utf8))
    }

    func expectStored(caffeine caffeineOn: Bool, timer timerOn: Bool, _ comment: Comment? = nil) throws {
        #expect(try text(store.data) == text(fixture(caffeine: caffeineOn, timer: timerOn)), comment)
    }
}

@MainActor
final class SettingsFileTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// MenuMan after its first launch, with a name for each Mac.
    private func install(_ name: String = "first") throws -> Install {
        // A name alone would leave a file in ~/Library/Preferences, even after its removal.
        try Install(defaults: #require(UserDefaults(suiteName: folder.appending(path: name).path)))
    }

    @Test
    func `export, reset, and import returns the same state, on the same Mac and on another`() throws {
        let first = try install()
        let fresh = try first.file.data()
        for id in [timer, missing, caffeine] { first.switches.move(id, to: .hidden) }
        first.switches.move("com.example.gone", to: .alwaysHidden)
        first.preferences.icon = .ellipsis
        first.preferences.barStyle = .horizontal
        first.preferences.barSpacing = .small
        first.preferences.hiddenBarShortcut = Shortcut(keyCode: 96, modifiers: [.shift, .command], characters: nil)
        first.preferences.barClosing.onPick = false
        first.preferences.barClosing.afterSeconds = true
        first.preferences.barClosing.seconds = 25
        first.preferences.barClosing.onlyByUser = true
        first.loginItem.setOn(false)
        let state = first.file
        let exported = try state.data()

        try first.importFile(fresh)
        #expect(first.switches.hidden.isEmpty && first.switches.alwaysHidden.isEmpty)
        #expect(first.preferences.hiddenBarShortcut == nil)
        #expect(first.loginItem.isOn)
        try first.expectStored(caffeine: true, timer: true, "The reset shows every app again")
        try first.importFile(exported)
        #expect(first.file == state)
        try first.expectStored(caffeine: false, timer: false)

        let second = try install("second")
        try second.importFile(exported)
        #expect(second.file == state)
        #expect(second.switches.hidden == [timer, missing, caffeine])
        try second.expectStored(caffeine: false, timer: false)
        second.relaunch()
        #expect(second.file == state, "The import is saved")
        #expect(!second.loginItem.isOn)
        second.preferences.barClosing.onlyByUser = false
        #expect(second.preferences.barClosing.delay == .seconds(25), "What was on under it comes back")
        #expect(!second.preferences.barClosing.onPick)
        #expect(second.switches.restore())
        try second.expectStored(caffeine: true, timer: true, "Quitting still shows what the import hid")
    }

    @Test
    func `reads a file of version 1, and writes the same again`() throws {
        let file = try SettingsFile(data: Data(valid.utf8), ownBundleID: own)
        #expect(file.hiddenApps == [missing, caffeine])
        #expect(file.alwaysHiddenApps == [timer])
        #expect(file.iconStyle == .dot)
        #expect(file.hiddenBarStyle == .horizontal)
        #expect(file.hiddenBarSpacing == .large)
        #expect(file.hiddenBarShortcut?.description == "⌃⌥B")
        #expect(file.hiddenBarClosing.delay == .seconds(25))
        #expect(!file.hiddenBarClosing.onPick && file.hiddenBarClosing.onClickElsewhere)
        #expect(file.startAtLogin == false)
        let written = try JSONSerialization.jsonObject(with: file.data()) as? NSDictionary
        #expect(try written == JSONSerialization.jsonObject(with: Data(valid.utf8)) as? NSDictionary)
    }

    @Test(arguments: damaged)
    func `a damaged file gives a message and changes nothing`(text: String) throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        install.preferences.icon = .ellipsis
        let before = install.file, writes = install.store.writes
        let error = #expect(throws: SettingsFileError.self) { try install.importFile(text) }
        #expect(error?.errorDescription?.isEmpty == false)
        #expect(install.file == before)
        #expect(install.store.writes == writes)
        #expect(install.service.registrations == 1)
    }

    @Test
    func `the message names what is wrong`() {
        func message(_ text: String) -> String? {
            #expect(throws: SettingsFileError.self) { try SettingsFile(data: Data(text.utf8), ownBundleID: own) }?
                .errorDescription
        }
        #expect(message("{") == "The file holds no settings.")
        #expect(message("{}") == "The file has no “version”.")
        #expect(message(changed("\"version\": 1", to: "\"version\": 2"))?.contains("newer version") == true)
        #expect(message(changed("\"dot\"", to: "\"star\"")) == "The file has a wrong value for “iconStyle”.")
        #expect(
            message(changed("\"onPick\": false", to: "\"onPick\": 0"))
                == "The file has a wrong value for “hiddenBarClosing.onPick”.",
        )
        #expect(message(changed("\"seconds\": 25", to: "\"seconds\": 61")) == "“seconds” must be from 1 to 60.")
        #expect(
            message(changed("[\"\(timer)\"]", to: "[\"\(caffeine)\"]"))
                == "“\(caffeine)” is in the lists more than once.",
        )
        #expect(message(changed("[\"\(timer)\"]", to: "[\"\(own)\"]")) == "“\(own)” can’t be hidden.")
    }

    @Test
    func `an app that isn't installed stays in its list, and is marked`() throws {
        let install = try install()
        try install.importFile(changed("[\"\(timer)\"]", to: "[\"\(timer)\", \"com.example.gone\"]"))
        #expect(install.switches.hidden == [missing, caffeine])
        #expect(install.apps.hiddenList.map(\.id) == [missing, caffeine])
        #expect(install.apps.hiddenList.map(\.isInstalled) == [false, true])
        #expect(install.apps.hiddenList.map(\.name) == [missing, "Caffeine"])
        #expect(install.apps.hidden.map(\.id) == [caffeine], "The hidden bar has no entry that can't open")
        let alwaysHidden = install.apps.all.filter { $0.group == .alwaysHidden }
        #expect(alwaysHidden.map(\.id) == [timer, "com.example.gone"])
        #expect(alwaysHidden.map(\.isInstalled) == [true, false])
        #expect(alwaysHidden.map(\.isRunning) == [false, false], "Not running is no reason for the mark")
        #expect(!install.apps.hasNewApps)

        install.relaunch()
        #expect(install.apps.hiddenList.map(\.id) == [missing, caffeine])
        install.source.installed[missing] = "/Applications/Missing.app"
        #expect(install.apps.hidden.map(\.name) == ["Missing", "Caffeine"], "Once it is installed, it is as the others")
        install.switches.move("com.example.gone", to: .visible)
        #expect(install.apps.all.map(\.id).sorted() == [missing, timer, caffeine].sorted())
    }

    @Test
    func `a file without a setting gives the setting of a first launch, and leaves start at login alone`() throws {
        let fresh = try install("fresh").file
        let install = try install()
        install.preferences.icon = .dot
        install.preferences.barStyle = .horizontal
        install.preferences.barSpacing = .large
        install.preferences.barClosing.onlyByUser = true
        install.preferences.hiddenBarShortcut = Shortcut(keyCode: 96, modifiers: [], characters: nil)
        install.switches.move(caffeine, to: .hidden)
        try install.importFile(#"{"version": 1, "hiddenApps": [], "alwaysHiddenApps": [], "later": true}"#)
        #expect(install.file == fresh)
        #expect(install.service.registrations == 1)
        install.loginItem.setOn(false)
        try install.importFile(#"{"version": 1, "hiddenApps": [], "alwaysHiddenApps": []}"#)
        #expect(!install.loginItem.isOn)
    }

    @Test
    func `an app that leaves the lists comes back, and quitting restores the rest`() throws {
        let install = try install()
        install.store.data = fixture(caffeine: false)
        install.switches.move(caffeine, to: .alwaysHidden)
        install.switches.move(timer, to: .hidden)
        try install.importFile(changed("\"\(caffeine)\"", to: "\"com.example.gone\""))
        #expect(install.switches.group(of: caffeine) == .visible)
        try install.expectStored(caffeine: true, timer: false, "Also an app that was off before, as a move to Visible")
        #expect(install.switches.group(of: timer) == .alwaysHidden)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `an import during a pick hides the picked app again, or shows it for good`() throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        install.switches.move(timer, to: .hidden)
        #expect(install.switches.showForPick(caffeine))
        try install.importFile(valid)
        #expect(install.switches.picked == nil)
        try install.expectStored(caffeine: false, timer: false)
        #expect(install.switches.showForPick(caffeine))
        try install.importFile(#"{"version": 1, "hiddenApps": [], "alwaysHiddenApps": []}"#)
        #expect(install.switches.picked == nil)
        try install.expectStored(caffeine: true, timer: true)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test(arguments: [false, true])
    func `an import without access, or with a failed write, is kept and applies later`(noAccess: Bool) throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        install.store.problem = noAccess ? .noAccess : nil
        install.store.ignoresWrites = !noAccess
        try install.importFile(#"{"version": 1, "hiddenApps": ["\#(timer)"], "alwaysHiddenApps": []}"#)
        #expect(install.switches.problem == (noAccess ? .noAccess : .writeFailed))
        #expect(install.switches.hidden == [timer])
        try install.expectStored(caffeine: false, timer: true)
        install.store.problem = nil
        install.store.ignoresWrites = false
        // As "Try Again" does, or the launch after the permission is given.
        install.switches.applyLists()
        #expect(install.switches.problem == nil)
        try install.expectStored(caffeine: true, timer: false)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a shortcut that can't be used leaves the old one, and the rest is imported`() throws {
        let install = try install()
        let old = Shortcut(keyCode: 96, modifiers: [], characters: nil)
        install.preferences.hiddenBarShortcut = old
        install.refusesShortcut = true
        try install.importFile(valid)
        #expect(install.preferences.hiddenBarShortcut == old)
        #expect(install.preferences.icon == .dot)
        #expect(install.switches.hidden == [missing, caffeine])
    }

    @Test
    func `start at login that is off in System Settings is exported as on, and an import doesn't ask again`() throws {
        let install = try install()
        install.service.status = .requiresApproval
        #expect(install.file.startAtLogin == true)
        try install.importFile(changed("\"startAtLogin\": false", to: "\"startAtLogin\": true"))
        #expect(install.service.registrations == 1)
        #expect(install.loginItem.needsApproval)
        try install.importFile(valid)
        #expect(!install.loginItem.isOn && !install.loginItem.needsApproval)
    }
}
