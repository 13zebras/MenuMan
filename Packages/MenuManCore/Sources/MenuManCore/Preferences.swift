import Foundation
import Observation

public enum HiddenBarStyle: String, Codable, Sendable {
    case vertical, horizontal
}

public enum HiddenBarSpacing: String, Codable, Sendable {
    case small, medium, large

    public var points: CGFloat {
        switch self {
        case .small: 4
        case .medium: 8
        case .large: 16
        }
    }
}

/// The settings that macOS doesn't keep for MenuMan.
@MainActor
@Observable
public final class Preferences {
    public var icon: MenuBarIcon {
        didSet { defaults.set(icon.rawValue, forKey: Keys.icon) }
    }

    public var barStyle: HiddenBarStyle {
        didSet { defaults.set(barStyle.rawValue, forKey: Keys.barStyle) }
    }

    public var barSpacing: HiddenBarSpacing {
        didSet { defaults.set(barSpacing.rawValue, forKey: Keys.barSpacing) }
    }

    /// Opens and closes the hidden bar from every app. Nil until the user chooses one.
    public var hiddenBarShortcut: Shortcut? {
        didSet { defaults.set(hiddenBarShortcut?.dictionary, forKey: Keys.hiddenBarShortcut) }
    }

    public var showEverythingShortcut: Shortcut? {
        didSet { defaults.set(showEverythingShortcut?.dictionary, forKey: Keys.showEverythingShortcut) }
    }

    public var barClosing: HiddenBarClosing {
        didSet { defaults.set(barClosing.dictionary, forKey: Keys.barClosing) }
    }

    /// Whether the hidden bar has the Text Input entry.
    public var showsTextInput: Bool {
        didSet { defaults.set(showsTextInput, forKey: Keys.showsTextInput) }
    }

    private enum Keys {
        static let showsTextInput = "showsTextInput"
        static let barClosing = "hiddenBarClosing"
        static let icon = "iconStyle"
        static let barStyle = "hiddenBarStyle"
        static let barSpacing = "hiddenBarSpacing"
        static let hiddenBarShortcut = "hiddenBarShortcut"
        static let showEverythingShortcut = "showEverythingShortcut"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        icon = defaults.string(forKey: Keys.icon).flatMap(MenuBarIcon.init) ?? .chevron
        barStyle = defaults.string(forKey: Keys.barStyle).flatMap(HiddenBarStyle.init) ?? .vertical
        barSpacing = defaults.string(forKey: Keys.barSpacing).flatMap(HiddenBarSpacing.init) ?? .medium
        barClosing = HiddenBarClosing(dictionary: defaults.dictionary(forKey: Keys.barClosing))
        showsTextInput = defaults.bool(forKey: Keys.showsTextInput)
        // An optional starts as nil, so the plain name would count as a change here, and save what it just read.
        _hiddenBarShortcut = Shortcut(dictionary: defaults.dictionary(forKey: Keys.hiddenBarShortcut))
        _showEverythingShortcut = Shortcut(dictionary: defaults.dictionary(forKey: Keys.showEverythingShortcut))
    }
}
