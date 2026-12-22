import AppKit
@testable import MenuManCore
import ServiceManagement
import Testing

private let own = settingsFileOwnID
private let missing = settingsFileMissingApp
private let valid = validSettingsFile

private func changed(_ old: String, to new: String) -> String {
    precondition(valid.contains(old))
    return valid.replacingOccurrences(of: old, with: new)
}

/// The label and the order of the modifiers don't make another shortcut.
private let sameShortcutTwice = changed(
    "{\"keyCode\": 96, \"modifiers\": [\"shift\"], \"key\": \"F5\"}",
    to: "{\"keyCode\": 11, \"modifiers\": [\"option\", \"control\"], \"key\": \"X\"}",
)

private let damaged = [
    sameShortcutTwice,
    changed("\"\(caffeine)\": {", to: "\"\(timer)\": {"),
    changed("\"launchSeconds\": 12", to: "\"launchSeconds\": 0"),
    changed("\"launchSeconds\": 12", to: "\"launchSeconds\": 61"),
    changed("\"battery\"", to: "\"solar\""),
    changed("\"companion\": \"\(timer)\"", to: "\"companion\": \"\""),
    changed("\"companion\": \"\(timer)\"", to: "\"companion\": \"com.example. timer\""),
    changed("\"companion\": \"\(timer)\"", to: "\"companion\": \"\(caffeine)\""),
    changed("\"showRules\": {", to: "\"showRules\": {\"\(missing)\": {},"),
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
    changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": \"huge\""),
    changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": 3"),
    changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": 25"),
    changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": 8.5"),
    changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": true"),
    changed("\"custom\"", to: "\"mirror\""),
    changed("\"#0A141E\"", to: "\"blue\""),
    changed("\"#0A141E\"", to: "\"0A141E\""),
    changed("\"backgroundOpacity\": 0.45", to: "\"backgroundOpacity\": 0"),
    changed("\"backgroundOpacity\": 0.45", to: "\"backgroundOpacity\": 1.5"),
    changed("\"strong\"", to: "\"thick\""),
    changed("\"#FF8000\"", to: "7"),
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
    func install(_ name: String = "first") throws -> SettingsInstall {
        // A name alone would leave a file in ~/Library/Preferences, even after its removal.
        try SettingsInstall(defaults: #require(UserDefaults(suiteName: folder.appending(path: name).path)))
    }

    @Test
    func `export, reset, and import returns the same state, on the same Mac and on another`() throws {
        let first = try install()
        let fresh = try first.file.data()
        for id in [timer, missing, caffeine] { first.switches.move(id, to: .hidden) }
        first.switches.move("com.example.gone", to: .alwaysHidden)
        var rules = ShowRules()
        rules.frontmost = true
        first.switches.setRules(rules, for: caffeine)
        first.preferences.icon = .ellipsis
        first.preferences.barStyle = .horizontal
        first.preferences.barSpacing.points = 21
        first.preferences.barLook.background = .darkGlass
        first.preferences.barLook.backgroundColor = BarColor(red: 0.2, green: 0.4, blue: 0.6)
        first.preferences.barLook.backgroundOpacity = 0.35
        first.preferences.barLook.border = .custom
        first.preferences.barLook.borderColor = BarColor(red: 1, green: 0, blue: 0.5)
        first.record(
            hiddenBar: Shortcut(keyCode: 96, modifiers: [.shift, .command], characters: nil),
            showEverything: Shortcut(keyCode: 97, modifiers: [], characters: nil),
        )
        first.preferences.barClosing.onPick = false
        first.preferences.barClosing.afterSeconds = true
        first.preferences.barClosing.seconds = 25
        first.preferences.barClosing.onlyByUser = true
        first.loginItem.setOn(false)
        let state = first.file
        let exported = try state.data()

        try first.importFile(fresh)
        #expect(first.switches.hidden.isEmpty && first.switches.alwaysHidden.isEmpty)
        #expect(first.preferences.hiddenBarShortcut == nil && first.preferences.showEverythingShortcut == nil)
        #expect(first.loginItem.isOn && first.preferences.barLook == HiddenBarLook())
        #expect(first.preferences.barSpacing.points == 8)
        try first.expectStored(caffeine: true, timer: true, "The reset shows every app again")
        try first.importFile(exported)
        #expect(first.file == state)
        try first.expectStored(caffeine: false, timer: false)

        let second = try install("second")
        try second.importFile(exported)
        #expect(second.file == state)
        #expect(second.switches.hidden == [timer, missing, caffeine])
        #expect(second.preferences.barSpacing.points == 21)
        #expect(second.preferences.barLook == first.preferences.barLook)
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
        #expect(file.showRules[caffeine]?.launchSeconds == 12)
        #expect(file.iconStyle == .dot)
        #expect(file.hiddenBarStyle == .horizontal)
        #expect(file.hiddenBarSpacing.points == 16)
        #expect(file.hiddenBarLook.background == .custom && file.hiddenBarLook.border == .strong)
        #expect(file.hiddenBarLook.backgroundColor.hex == "#0A141E" && file.hiddenBarLook.backgroundOpacity == 0.45)
        #expect(file.hiddenBarLook.borderColor.hex == "#FF8000")
        #expect(file.hiddenBarShortcut?.description == "⌃⌥B")
        #expect(file.hiddenBarClosing.delay == .seconds(25))
        #expect(!file.hiddenBarClosing.onPick && file.hiddenBarClosing.onClickElsewhere)
        #expect(file.showEverythingShortcut?.description == "⇧F5")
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
            message(changed("\"hiddenBarSpacing\": 16", to: "\"hiddenBarSpacing\": 25"))
                == "The file has a wrong value for “hiddenBarSpacing”.",
        )
        #expect(
            message(changed("\"#0A141E\"", to: "\"blue\""))
                == "The file has a wrong value for “hiddenBarLook.backgroundColor”.",
        )
        #expect(
            message(changed("\"backgroundOpacity\": 0.45", to: "\"backgroundOpacity\": 0"))
                == "“backgroundOpacity” must be from 0.1 to 1.",
        )
        #expect(
            message(changed("[\"\(timer)\"]", to: "[\"\(caffeine)\"]"))
                == "“\(caffeine)” is in the lists more than once.",
        )
        #expect(message(changed("[\"\(timer)\"]", to: "[\"\(own)\"]")) == "“\(own)” can’t be hidden.")
        #expect(
            message(sameShortcutTwice) == "“hiddenBarShortcut” and “showEverythingShortcut” are the same shortcut.",
        )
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
    func `an app that isn't installed shows its whole bundle ID, also one that ends in ".app"`() throws {
        let install = try install()
        for id in ["com.example", "com.example.app", caffeine] { install.switches.move(id, to: .hidden) }
        #expect(install.apps.hiddenList.map(\.name) == ["com.example", "com.example.app", "Caffeine"])
    }

    @Test
    func `a file without a setting gives the setting of a first launch, and leaves start at login alone`() throws {
        let fresh = try install("fresh").file
        let install = try install()
        install.preferences.icon = .dot
        install.preferences.barStyle = .horizontal
        install.preferences.barSpacing.points = 16
        install.preferences.barLook.background = .glass
        install.preferences.barLook.border = .none
        install.preferences.barClosing.onlyByUser = true
        install.record(
            hiddenBar: Shortcut(keyCode: 96, modifiers: [], characters: nil),
            showEverything: Shortcut(keyCode: 97, modifiers: [], characters: nil),
        )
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
