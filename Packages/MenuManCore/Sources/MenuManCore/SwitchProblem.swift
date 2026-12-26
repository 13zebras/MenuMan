import Foundation

public enum SwitchProblem: LocalizedError, Equatable {
    case noAccess
    case unreadable
    case writeFailed
    /// macOS saved these apps' switches as off, but the menu bar still shows their icons. By name.
    case notApplied([String], stalePaths: [String] = [])
    /// Accessibility couldn't tell whether the menu bar hid these apps. By name.
    case notVerified([String])

    public var errorDescription: String? {
        switch self {
        case let .notApplied(apps, stalePaths):
            let shown = "\(apps.formatted()) \(apps.count == 1 ? "is" : "are") still in the menu bar. "
            let location = stalePaths.count == 1 ? "another copy" : "other copies"
            let detail = stalePaths.isEmpty ? "" : "macOS tied the switch to \(location): \(stalePaths.formatted()). "
            return shown + detail
                + "Try again, or toggle \(apps.count == 1 ? "it" : "them") in System Settings > Menu Bar."
        case let .notVerified(apps):
            return "Couldn’t check if \(apps.formatted()) hid. Try again, or check the menu bar."
        case .noAccess: return "No access to the Control Center folder, so apps can't be hidden or shown."
        case .unreadable: return "The menu bar switches of macOS can't be read, so apps can't be hidden or shown."
        case .writeFailed: return "macOS didn't save the change to the menu bar switches."
        }
    }
}
