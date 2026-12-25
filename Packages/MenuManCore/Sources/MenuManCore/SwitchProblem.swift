import Foundation

public enum SwitchProblem: LocalizedError, Equatable {
    case noAccess
    case unreadable
    case writeFailed
    /// macOS saved these apps' switches as off, but the menu bar still shows their icons. By name.
    case notApplied([String])
    /// Accessibility couldn't tell whether the menu bar hid these apps. By name.
    case notVerified([String])

    public var errorDescription: String? {
        switch self {
        case let .notApplied(apps):
            apps.count == 1
                ? "The menu bar still shows \(apps[0]), though its switch is off. Try again, or turn it on and off in "
                + "System Settings > Menu Bar."
                : "The menu bar still shows \(apps.formatted()), though their switches are off. Try again, or turn "
                + "them on and off in System Settings > Menu Bar."
        case let .notVerified(apps):
            "Accessibility couldn't tell whether the menu bar hid \(apps.formatted()). Try again, or look for "
                + (apps.count == 1 ? "its icon." : "their icons.")
        case .noAccess: "No access to the Control Center folder, so apps can't be hidden or shown."
        case .unreadable: "The menu bar switches of macOS can't be read, so apps can't be hidden or shown."
        case .writeFailed: "macOS didn't save the change to the menu bar switches."
        }
    }
}
