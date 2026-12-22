import AppKit
@testable import MenuManCore
import ServiceManagement
import Testing

let settingsFileOwnID = "com.13zebras.MenuMan.dev"
let settingsFileMissingApp = "com.example.missing"

/// A file of version 1, as MenuMan writes it. A change that this no longer reads breaks the files that users have.
let validSettingsFile = """
{
  "version": 1,
  "hiddenApps": ["\(settingsFileMissingApp)", "\(caffeine)"],
  "alwaysHiddenApps": ["\(timer)"],
  "showRules": {
    "\(caffeine)": {"frontmost": true, "launchSeconds": 12, "power": "battery", "companion": "\(timer)"}
  },
  "iconStyle": "dot",
  "hiddenBarStyle": "horizontal",
  "hiddenBarSpacing": 16,
  "hiddenBarLook": {
    "background": "custom", "backgroundColor": "#0A141E", "backgroundOpacity": 0.45,
    "border": "strong", "borderColor": "#FF8000"
  },
  "hiddenBarShortcut": {"keyCode": 11, "modifiers": ["control", "option"], "key": "B"},
  "hiddenBarClosing": {
    "onPick": false, "onClickElsewhere": true, "afterSeconds": true, "onlyByUser": false, "seconds": 25
  },
  "showEverythingShortcut": {"keyCode": 96, "modifiers": ["shift"], "key": "F5"},
  "startAtLogin": false
}
"""

/// A file as MenuMan wrote it before 13Z-1012: a name for the spacing, a Text Input setting, and no look.
let oldSettingsFile = """
{
  "version": 1,
  "hiddenApps": ["\(settingsFileMissingApp)", "\(caffeine)"],
  "alwaysHiddenApps": ["\(timer)"],
  "showRules": {
    "\(caffeine)": {"frontmost": true, "launchSeconds": 12, "power": "battery", "companion": "\(timer)"}
  },
  "iconStyle": "dot",
  "hiddenBarStyle": "horizontal",
  "hiddenBarSpacing": "large",
  "showsTextInput": true,
  "hiddenBarShortcut": {"keyCode": 11, "modifiers": ["control", "option"], "key": "B"},
  "hiddenBarClosing": {
    "onPick": false, "onClickElsewhere": true, "afterSeconds": true, "onlyByUser": false, "seconds": 25
  },
  "showEverythingShortcut": {"keyCode": 96, "modifiers": ["shift"], "key": "F5"},
  "startAtLogin": false
}
"""

/// MenuMan on one Mac: what macOS keeps, and what a launch makes of it.
@MainActor
final class SettingsInstall {
    let store = FakeStore(fixture())
    let service = FakeLoginItemService()
    let source = FakeSource()
    let defaults: UserDefaults
    private(set) var switches: MenuBarSwitches
    private(set) var apps: MenuBarApps
    private(set) var preferences: Preferences
    private(set) var loginItem: LoginItem
    /// What the hidden bar and Show Everything hold, as the two `GlobalShortcut` do: neither takes what the other
    /// holds, and one that is refused keeps its old shortcut.
    var held: [Shortcut?] = [nil, nil]
    /// Whether macOS refuses a shortcut, for the hidden bar (0) or Show Everything (1).
    var refuses: (Int, Shortcut) -> Bool = { _, _ in false }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        switches = MenuBarSwitches(store: store, defaults: defaults)
        apps = MenuBarApps(switches: switches, source: source, ownBundleID: settingsFileOwnID)
        preferences = Preferences(defaults: defaults)
        loginItem = LoginItem(service: service, defaults: defaults)
        switches.applyLists()
        loginItem.setUp()
    }

    func relaunch() {
        switches = MenuBarSwitches(store: store, defaults: defaults)
        apps = MenuBarApps(switches: switches, source: source, ownBundleID: settingsFileOwnID)
        preferences = Preferences(defaults: defaults)
        loginItem = LoginItem(service: service, defaults: defaults)
        switches.applyLists()
        loginItem.setUp()
    }

    var file: SettingsFile {
        SettingsFile(switches: switches, preferences: preferences, loginItem: loginItem)
    }

    /// As the recorders in Settings do.
    func record(hiddenBar: Shortcut?, showEverything: Shortcut?) {
        held = [hiddenBar, showEverything]
        preferences.hiddenBarShortcut = hiddenBar
        preferences.showEverythingShortcut = showEverything
    }

    var saved: [Shortcut?] { [preferences.hiddenBarShortcut, preferences.showEverythingShortcut] }

    private func hold(_ shortcut: Shortcut?, at index: Int) -> Bool {
        if let shortcut, shortcut.isSameKeyPress(as: held[1 - index]) || refuses(index, shortcut) { return false }
        held[index] = shortcut
        return true
    }

    /// As the Import command does.
    func importFile(_ data: Data) throws {
        try SettingsFile(data: data, ownBundleID: settingsFileOwnID).apply(
            to: switches, preferences: preferences, loginItem: loginItem,
            setHiddenBarShortcut: { self.hold($0, at: 0) }, setShowEverythingShortcut: { self.hold($0, at: 1) },
        )
    }

    func importFile(_ text: String) throws {
        try importFile(Data(text.utf8))
    }

    func expectStored(caffeine caffeineOn: Bool, timer timerOn: Bool, _ comment: Comment? = nil) throws {
        #expect(try text(store.data) == text(fixture(caffeine: caffeineOn, timer: timerOn)), comment)
    }
}
