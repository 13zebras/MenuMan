import Foundation
import Observation

/// The settings that macOS doesn't keep for MenuMan.
@MainActor
@Observable
public final class Preferences {
    public var icon: MenuBarIcon {
        didSet { defaults.set(icon.rawValue, forKey: Keys.icon) }
    }

    /// Opens and closes the hidden bar from every app. Nil until the user chooses one.
    public var hiddenBarShortcut: Shortcut? {
        didSet { defaults.set(hiddenBarShortcut?.dictionary, forKey: Keys.hiddenBarShortcut) }
    }

    private enum Keys {
        static let icon = "iconStyle"
        static let hiddenBarShortcut = "hiddenBarShortcut"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        icon = defaults.string(forKey: Keys.icon).flatMap(MenuBarIcon.init) ?? .chevron
        hiddenBarShortcut = Shortcut(dictionary: defaults.dictionary(forKey: Keys.hiddenBarShortcut))
    }
}
