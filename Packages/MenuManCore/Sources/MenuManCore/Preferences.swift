import Foundation
import Observation

/// The settings that macOS doesn't keep for MenuMan.
@MainActor
@Observable
public final class Preferences {
    public var icon: MenuBarIcon {
        didSet { defaults.set(icon.rawValue, forKey: Keys.icon) }
    }

    private enum Keys {
        static let icon = "iconStyle"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        icon = defaults.string(forKey: Keys.icon).flatMap(MenuBarIcon.init) ?? .chevron
    }
}
