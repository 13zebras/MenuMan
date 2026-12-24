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

    /// Checks each second, so that the setup window shows a permission as soon as it is given. Ends once nothing is
    /// missing: other checks then notice one that is taken away.
    public func checkUntilGranted(
        while isNeeded: () -> Bool,
        sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    ) async {
        repeat {
            check()
            // A check takes effect during the wait: Accessibility is read off the main actor.
            try? await sleep(.seconds(1))
        } while !Task.isCancelled && isNeeded() && !missing.isEmpty
    }
}
