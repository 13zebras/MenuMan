import Darwin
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
    private static let suiteName = "group.com.apple.controlcenter"
    private let folder: URL
    /// The group container path with no trailing slash, matching what `MenuBarAgent` registers with `cfprefsd`.
    /// Passing a full plist path to public `CFPreferences` makes CoreFoundation send a trailing slash, which splits
    /// `cfprefsd`'s source cache once the daemon purges its cache and strands `MenuBarAgent` on the old source.
    private let containerPath: String?
    /// The suite name when using the container path, or the settings file's path without `.plist` otherwise.
    private let domain: CFString
    /// One on the folder, for the atomic replacement of the file, and one on the file, for a write in place.
    private var folderSource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var onChange: (@MainActor () -> Void)?
    /// Collects the burst of events that one save makes.
    private var pendingChange: Task<Void, Never>?

    /// - Parameter folder: The folder that holds `group.com.apple.controlcenter.plist`.
    public init(folder: URL) {
        self.folder = folder
        if folder.lastPathComponent == "Preferences",
           folder.deletingLastPathComponent().lastPathComponent == "Library",
           ContainerPreferences.shared != nil
        {
            var path = folder.deletingLastPathComponent().deletingLastPathComponent().path
            while path.count > 1, path.hasSuffix("/") {
                path.removeLast()
            }
            containerPath = path
            domain = Self.suiteName as CFString
        } else {
            containerPath = nil
            domain = folder.appending(path: Self.suiteName).path as CFString
        }
    }

    /// Without Full Disk Access, macOS refuses to list the folder, and doesn't ask. Access to the settings file
    /// alone, or to the folder through Choose Folders, is not enough.
    public var hasAccess: Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
    }

    public func read() throws -> Data {
        try checkAccess()
        // Without it, the value can be an old one.
        if let containerPath, let spi = ContainerPreferences.shared {
            let container = containerPath as CFString
            guard spi.synchronize(domain: domain, container: container),
                  let data = spi.copyValue(key: Self.key, domain: domain, container: container) as? Data
            else { throw SwitchProblem.unreadable }
            return data
        }
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              let data = CFPreferencesCopyValue(
                  Self.key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost,
              ) as? Data else { throw SwitchProblem.unreadable }
        return data
    }

    public func write(_ data: Data) throws {
        try checkAccess()
        if let containerPath, let spi = ContainerPreferences.shared {
            let container = containerPath as CFString
            spi.setValue(key: Self.key, value: data as CFData, domain: domain, container: container)
            guard spi.synchronize(domain: domain, container: container) else { throw SwitchProblem.writeFailed }
        } else {
            CFPreferencesSetValue(Self.key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            else { throw SwitchProblem.writeFailed }
        }
        // `cfprefsd` may save the file only later.
        noticeChange()
    }

    /// Watches the file rather than `cfprefsd`. A preferences observer for this domain makes `cfprefsd` stop
    /// notifying `MenuBarAgent` after MenuMan relaunches. macOS may write the file only seconds after a change.
    public func watch(onChange: @escaping @MainActor () -> Void) {
        guard (try? checkAccess()) != nil, self.onChange == nil,
              let source = makeSource(path: folder.path, events: .write) else { return }
        self.onChange = onChange
        folderSource = source
        watchFile()
    }

    public func stopWatching() {
        onChange = nil
        pendingChange?.cancel()
        pendingChange = nil
        folderSource?.cancel()
        folderSource = nil
        fileSource?.cancel()
        fileSource = nil
    }

    isolated deinit {
        stopWatching()
    }

    /// Again after each event, since a save replaces the file with a new one.
    private func watchFile() {
        fileSource?.cancel()
        let file = folder.appending(path: "\(Self.suiteName).plist").path
        fileSource = makeSource(path: file, events: [.write, .extend, .delete, .rename])
    }

    private func makeSource(path: String, events: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: events,
            queue: .main,
        )
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.noticeChange() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private func noticeChange() {
        guard onChange != nil else { return }
        watchFile()
        guard pendingChange == nil else { return }
        pendingChange = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let self else { return }
            pendingChange = nil
            onChange?()
        }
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

/// CoreFoundation's container-explicit preferences SPI, so MenuMan addresses the group container with no trailing
/// slash.
private final class ContainerPreferences: Sendable {
    private typealias CopyValueFn = @convention(c) (
        CFString, CFString, CFString, CFString, CFString?,
    ) -> Unmanaged<CFTypeRef>?
    private typealias SetValueFn = @convention(c) (
        CFString, CFTypeRef?, CFString, CFString, CFString, CFString?,
    ) -> Void
    private typealias SynchronizeFn = @convention(c) (
        CFString, CFString, CFString, CFString?,
    ) -> DarwinBoolean

    static let shared: ContainerPreferences? = ContainerPreferences()

    private let copyValueFn: CopyValueFn
    private let setValueFn: SetValueFn
    private let synchronizeFn: SynchronizeFn

    private init?() {
        guard let handle = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY),
              let copySym = dlsym(handle, "_CFPreferencesCopyValueWithContainer"),
              let setSym = dlsym(handle, "_CFPreferencesSetValueWithContainer"),
              let syncSym = dlsym(handle, "_CFPreferencesSynchronizeWithContainer") else { return nil }
        copyValueFn = unsafeBitCast(copySym, to: CopyValueFn.self)
        setValueFn = unsafeBitCast(setSym, to: SetValueFn.self)
        synchronizeFn = unsafeBitCast(syncSym, to: SynchronizeFn.self)
    }

    func copyValue(key: CFString, domain: CFString, container: CFString) -> AnyObject? {
        copyValueFn(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)?.takeRetainedValue()
    }

    func setValue(key: CFString, value: CFTypeRef?, domain: CFString, container: CFString) {
        setValueFn(key, value, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
    }

    func synchronize(domain: CFString, container: CFString) -> Bool {
        synchronizeFn(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container).boolValue
    }
}
