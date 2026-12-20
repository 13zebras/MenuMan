public enum Permission: CaseIterable, Sendable {
    case accessibility, controlCenterFolder
}

/// Which permissions MenuMan has. Views and `Observations` that read `missing` follow its changes.
@MainActor
public final class Permissions {
    private let switches: MenuBarSwitches
    private let apps: MenuBarApps

    public init(switches: MenuBarSwitches, apps: MenuBarApps) {
        self.switches = switches
        self.apps = apps
    }

    /// As of the last check, or the last use of a permission.
    public var missing: [Permission] {
        Permission.allCases.filter {
            switch $0 {
            case .accessibility: !apps.hasAccessibility
            case .controlCenterFolder: switches.problem == .noAccess
            }
        }
    }

    /// Notices a permission that was given or taken away, and puts it to use. Never asks for one.
    ///
    /// macOS doesn't report these changes, so call this when one is likely.
    public func check() {
        guard apps.source.hasAccessibility != apps.hasAccessibility
            || switches.store.hasAccess == (switches.problem == .noAccess) else { return }
        switches.applyLists()
        apps.refresh()
    }
}
