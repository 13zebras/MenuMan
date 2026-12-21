import Foundation
import Observation

public enum HiddenBarStyle: String, Sendable {
    case vertical, horizontal
}

public enum HiddenBarSpacing: String, Sendable {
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

    private enum Keys {
        static let icon = "iconStyle"
        static let barStyle = "hiddenBarStyle"
        static let barSpacing = "hiddenBarSpacing"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        icon = defaults.string(forKey: Keys.icon).flatMap(MenuBarIcon.init) ?? .chevron
        barStyle = defaults.string(forKey: Keys.barStyle).flatMap(HiddenBarStyle.init) ?? .vertical
        barSpacing = defaults.string(forKey: Keys.barSpacing).flatMap(HiddenBarSpacing.init) ?? .medium
    }
}
