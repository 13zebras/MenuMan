import Foundation
import Observation

public enum HiddenBarStyle: String, Codable, Sendable {
    case vertical, horizontal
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
        didSet { defaults.set(barSpacing.points, forKey: Keys.barSpacing) }
    }

    public var barLook: HiddenBarLook {
        didSet { defaults.set(barLook.dictionary, forKey: Keys.barLook) }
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

    private enum Keys {
        static let barClosing = "hiddenBarClosing"
        static let icon = "iconStyle"
        static let barStyle = "hiddenBarStyle"
        static let barSpacing = "hiddenBarSpacing"
        static let barLook = "hiddenBarLook"
        static let hiddenBarShortcut = "hiddenBarShortcut"
        static let showEverythingShortcut = "showEverythingShortcut"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        icon = defaults.string(forKey: Keys.icon).flatMap(MenuBarIcon.init) ?? .chevron
        barStyle = defaults.string(forKey: Keys.barStyle).flatMap(HiddenBarStyle.init) ?? .vertical
        barSpacing = HiddenBarSpacing(saved: defaults.object(forKey: Keys.barSpacing)) ?? HiddenBarSpacing()
        barLook = HiddenBarLook(dictionary: defaults.dictionary(forKey: Keys.barLook))
        barClosing = HiddenBarClosing(dictionary: defaults.dictionary(forKey: Keys.barClosing))
        // An optional starts as nil, so the plain name would count as a change here, and save what it just read.
        _hiddenBarShortcut = Shortcut(dictionary: defaults.dictionary(forKey: Keys.hiddenBarShortcut))
        _showEverythingShortcut = Shortcut(dictionary: defaults.dictionary(forKey: Keys.showEverythingShortcut))
    }
}
