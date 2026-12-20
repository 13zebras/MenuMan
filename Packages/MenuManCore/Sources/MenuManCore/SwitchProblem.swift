import Foundation

public enum SwitchProblem: LocalizedError {
    case noAccess
    case unreadable
    case writeFailed

    public var errorDescription: String? {
        switch self {
        case .noAccess: "No access to the Control Center folder, so apps can't be hidden or shown."
        case .unreadable: "The menu bar switches of macOS can't be read, so apps can't be hidden or shown."
        case .writeFailed: "macOS didn't save the change to the menu bar switches."
        }
    }
}
