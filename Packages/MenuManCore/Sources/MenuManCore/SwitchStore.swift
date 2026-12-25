import Foundation

/// Where the switches are kept. Tests use one in memory.
@MainActor
public protocol SwitchStore {
    /// Whether MenuMan has access to the folder. Never asks for it.
    var hasAccess: Bool { get }
    func read() throws -> Data
    func write(_ data: Data) throws
    /// Calls `onChange` after each change, MenuMan's own included. Does nothing if it's already watching.
    func watch(onChange: @escaping @MainActor () -> Void)
    func stopWatching()
}

/// The settings that System Settings > Menu Bar changes.
public final class ControlCenterStore: SwitchStore {
    private static let key = "trackedApplications" as CFString
    private let folder: URL
    /// The settings file's path without `.plist`.
    private let domain: CFString
    /// Kept, since an observation ends with the object that it observes.
    private var observed: UserDefaults?
    private var observation: NSKeyValueObservation?

    /// - Parameter folder: The folder that holds `group.com.apple.controlcenter.plist`.
    public init(folder: URL) {
        self.folder = folder
        domain = folder.appending(path: "group.com.apple.controlcenter").path as CFString
    }

    /// Without Full Disk Access, macOS refuses to list the folder, and doesn't ask. Access to the settings file
    /// alone, or to the folder through Choose Folders, is not enough.
    public var hasAccess: Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
    }

    public func read() throws -> Data {
        try checkAccess()
        // Without it, the value can be an old one.
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              let data = CFPreferencesCopyValue(
                  Self.key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost,
              ) as? Data else { throw SwitchProblem.unreadable }
        return data
    }

    public func write(_ data: Data) throws {
        try checkAccess()
        CFPreferencesSetValue(Self.key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { throw SwitchProblem.writeFailed }
    }

    /// Reports a change within milliseconds. macOS may write the file itself only seconds later.
    public func watch(onChange: @escaping @MainActor () -> Void) {
        guard (try? checkAccess()) != nil, observation == nil else { return }
        observed = UserDefaults(suiteName: domain as String)
        observation = observed?.observe(\.trackedApplications) { [weak self] _, _ in
            Task { @MainActor in
                // It may have stopped watching in the meantime.
                if self?.observation != nil { onChange() }
            }
        }
    }

    public func stopWatching() {
        observation = nil
        observed = nil
    }

    /// CFPreferences reports success without access to the folder, while the menu bar ignores the change.
    private func checkAccess() throws {
        guard hasAccess else {
            // An observer from before access was given, or from before it was taken away, may never hear anything.
            stopWatching()
            throw SwitchProblem.noAccess
        }
    }
}

private extension UserDefaults {
    /// Named after the key, so that it can be observed.
    @objc dynamic var trackedApplications: Data? { data(forKey: "trackedApplications") }
}
