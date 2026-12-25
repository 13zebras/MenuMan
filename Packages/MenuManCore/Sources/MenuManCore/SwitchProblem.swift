import Foundation

public enum SwitchProblem: LocalizedError {
    case noAccess
    case unreadable
    case writeFailed
    /// macOS saved a switch-off, but the menu bar still shows the icon.
    case notApplied

    public var errorDescription: String? {
        switch self {
        case .notApplied: "macOS saved the change, but the menu bar didn't apply it, so a hidden app still shows."
        case .noAccess: "No access to the Control Center folder, so apps can't be hidden or shown."
        case .unreadable: "The menu bar switches of macOS can't be read, so apps can't be hidden or shown."
        case .writeFailed: "macOS didn't save the change to the menu bar switches."
        }
    }
}
