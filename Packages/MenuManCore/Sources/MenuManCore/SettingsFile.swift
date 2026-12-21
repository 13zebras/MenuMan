import Foundation

/// Why a settings file wasn't imported. Nothing has changed then.
public struct SettingsFileError: LocalizedError, Equatable {
    public let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }

    fileprivate init(_ error: DecodingError) {
        let (path, isMissing): ([any CodingKey], Bool) = switch error {
        case let .keyNotFound(key, context): (context.codingPath + [key], true)
        case let .typeMismatch(_, context), let .valueNotFound(_, context), let .dataCorrupted(context):
            (context.codingPath, false)
        @unknown default: ([], false)
        }
        let name = path.map(\.stringValue).joined(separator: ".")
        self.init(
            name.isEmpty ? "The file holds no settings."
                : isMissing ? "The file has no “\(name)”." : "The file has a wrong value for “\(name)”.",
        )
    }
}

/// The Hidden and Always Hidden lists, and the settings of the settings window, as one JSON file.
///
/// To add a setting, give it a property with its first value, and a line each in `init(from:)`,
/// `init(switches:preferences:loginItem:)`, and `apply`. A file without it then gives that first value. A rule that
/// the type of the setting can't check itself goes in `validate`.
public struct SettingsFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    var version = SettingsFile.currentVersion
    /// In the order of the hidden bar.
    var hiddenApps: [String] = []
    var alwaysHiddenApps: [String] = []
    var showRules: [String: ShowRules] = [:]
    var iconStyle = MenuBarIcon.chevron
    var hiddenBarStyle = HiddenBarStyle.vertical
    var hiddenBarSpacing = HiddenBarSpacing.medium
    var showsTextInput = false
    var hiddenBarShortcut: Shortcut?
    var hiddenBarClosing = HiddenBarClosing()
    var showEverythingShortcut: Shortcut?
    /// Nil leaves it as it is, since macOS keeps this setting.
    var startAtLogin: Bool?

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        version = try file.decode(Int.self, forKey: .version)
        guard version <= Self.currentVersion else {
            throw SettingsFileError("The file is from a newer version, which this version can’t read.")
        }
        guard version == Self.currentVersion else {
            throw SettingsFileError("The file has a wrong value for “version”.")
        }
        hiddenApps = try file.decode([String].self, forKey: .hiddenApps)
        alwaysHiddenApps = try file.decode([String].self, forKey: .alwaysHiddenApps)
        showRules = try file.decodeIfPresent([String: ShowRules].self, forKey: .showRules) ?? showRules
        iconStyle = try file.decodeIfPresent(MenuBarIcon.self, forKey: .iconStyle) ?? iconStyle
        hiddenBarStyle = try file.decodeIfPresent(HiddenBarStyle.self, forKey: .hiddenBarStyle) ?? hiddenBarStyle
        hiddenBarSpacing = try file.decodeIfPresent(HiddenBarSpacing.self, forKey: .hiddenBarSpacing)
            ?? hiddenBarSpacing
        showsTextInput = try file.decodeIfPresent(Bool.self, forKey: .showsTextInput) ?? showsTextInput
        hiddenBarShortcut = try file.decodeIfPresent(Shortcut.self, forKey: .hiddenBarShortcut)
        hiddenBarClosing = try file.decodeIfPresent(HiddenBarClosing.self, forKey: .hiddenBarClosing)
            ?? hiddenBarClosing
        showEverythingShortcut = try file.decodeIfPresent(Shortcut.self, forKey: .showEverythingShortcut)
        startAtLogin = try file.decodeIfPresent(Bool.self, forKey: .startAtLogin)
    }

    /// Reads and checks a whole file.
    /// - Parameter ownBundleID: MenuMan's, which a file can't hide.
    public init(data: Data, ownBundleID: String?) throws {
        do {
            self = try JSONDecoder().decode(Self.self, from: data)
        } catch let error as DecodingError {
            throw SettingsFileError(error)
        }
        try validate(ownBundleID: ownBundleID)
    }

    private func validate(ownBundleID: String?) throws {
        var seen: Set<String> = []
        for app in hiddenApps + alwaysHiddenApps {
            let id = app.lowercased()
            // Control Center also shows the recording and microphone indicators.
            guard !id.isEmpty, id != ownBundleID?.lowercased(), !id.hasPrefix("com.apple.controlcenter"),
                  id != "com.apple.systemuiserver"
            else { throw SettingsFileError("“\(app)” can’t be hidden.") }
            guard seen.insert(id).inserted else {
                throw SettingsFileError("“\(app)” is in the lists more than once.")
            }
        }
        for (id, rules) in showRules {
            guard hiddenApps.contains(id)
            else { throw SettingsFileError("“\(id)” has show rules but isn’t in Hidden.") }
            guard rules.companion?.lowercased() != id.lowercased() else {
                throw SettingsFileError("“\(id)” can’t be its own companion.")
            }
        }
        if let hiddenBarShortcut, hiddenBarShortcut.isSameKeyPress(as: showEverythingShortcut) {
            throw SettingsFileError("“hiddenBarShortcut” and “showEverythingShortcut” are the same shortcut.")
        }
    }

    /// MenuMan as it is now.
    @MainActor
    public init(switches: MenuBarSwitches, preferences: Preferences, loginItem: LoginItem) {
        hiddenApps = switches.hidden
        alwaysHiddenApps = switches.alwaysHidden
        showRules = switches.showRules
        iconStyle = preferences.icon
        hiddenBarStyle = preferences.barStyle
        hiddenBarSpacing = preferences.barSpacing
        showsTextInput = preferences.showsTextInput
        hiddenBarShortcut = preferences.hiddenBarShortcut
        hiddenBarClosing = preferences.barClosing
        showEverythingShortcut = preferences.showEverythingShortcut
        startAtLogin = Self.startsAtLogin(loginItem)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Makes MenuMan as the file says. The lists go through `switches`, so the menu bar follows at once.
    /// - Parameters:
    ///   - setHiddenBarShortcut: Returns false for a shortcut that can't be used: another app has it, or the other
    ///     shortcut still does. The old one then stays.
    ///   - setShowEverythingShortcut: The same, for the other shortcut.
    @MainActor
    public func apply(
        to switches: MenuBarSwitches, preferences: Preferences, loginItem: LoginItem,
        setHiddenBarShortcut: (Shortcut?) -> Bool, setShowEverythingShortcut: (Shortcut?) -> Bool,
    ) {
        switches.setLists(hidden: hiddenApps, alwaysHidden: alwaysHiddenApps, rules: showRules)
        preferences.icon = iconStyle
        preferences.barStyle = hiddenBarStyle
        preferences.barSpacing = hiddenBarSpacing
        preferences.showsTextInput = showsTextInput
        preferences.barClosing = hiddenBarClosing
        // The hidden bar can only get the shortcut of Show Everything once that gives it up, as in a file that swaps
        // the two.
        let old = preferences.showEverythingShortcut
        let takesOver = hiddenBarShortcut?.isSameKeyPress(as: old) == true
        if takesOver { _ = setShowEverythingShortcut(nil) }
        if setHiddenBarShortcut(hiddenBarShortcut) { preferences.hiddenBarShortcut = hiddenBarShortcut }
        // What stays saved for the hidden bar is taken, even if it isn't registered: macOS can have refused it at
        // launch, and it can be free now.
        let isTaken = showEverythingShortcut?.isSameKeyPress(as: preferences.hiddenBarShortcut) == true
        if setShowEverythingShortcut(showEverythingShortcut), !isTaken {
            preferences.showEverythingShortcut = showEverythingShortcut
        } else if takesOver {
            // Show Everything loses its old one only if the hidden bar got it, or if macOS refuses it now.
            let barGotIt = preferences.hiddenBarShortcut?.isSameKeyPress(as: old) == true
            if barGotIt || !setShowEverythingShortcut(old) { preferences.showEverythingShortcut = nil }
        }
        if let startAtLogin, startAtLogin != Self.startsAtLogin(loginItem) { loginItem.setOn(startAtLogin) }
    }

    /// Turned off in System Settings counts as on: MenuMan still asks for it, and an import can't change that.
    @MainActor
    private static func startsAtLogin(_ loginItem: LoginItem) -> Bool {
        loginItem.refresh()
        return loginItem.isOn || loginItem.needsApproval
    }
}
