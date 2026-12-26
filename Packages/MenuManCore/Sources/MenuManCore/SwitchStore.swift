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
    /// Kept, since an observation ends with the object that it observes.
    private var observed: UserDefaults?
    private var observation: NSKeyValueObservation?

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
            ContainerPreferences.shared?.disableDaemonCache(domain: domain, container: path as CFString)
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
            return
        }
        CFPreferencesSetValue(Self.key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { throw SwitchProblem.writeFailed }
    }

    /// Reports a change within milliseconds. macOS may write the file itself only seconds later.
    public func watch(onChange: @escaping @MainActor () -> Void) {
        guard (try? checkAccess()) != nil, observation == nil else { return }
        if let containerPath, let spi = ContainerPreferences.shared {
            observed = spi.userDefaults(suiteName: Self.suiteName, containerPath: containerPath)
        } else {
            observed = UserDefaults(suiteName: domain as String)
        }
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
    private typealias SetDaemonCacheImp = @convention(c) (
        AnyObject, Selector, Bool, CFString, CFString, CFString, CFString?,
    ) -> Void
    private typealias AllocImp = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    private typealias InitSuiteContainerImp = @convention(c) (
        UnsafeMutableRawPointer, Selector, NSString, NSURL,
    ) -> Unmanaged<UserDefaults>?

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

    /// Tells `cfprefsd` not to reuse a stale cached source for this container, which also heals an already-split
    /// trailing-slash source back to the no-slash container path without restarting `MenuBarAgent`.
    func disableDaemonCache(domain: CFString, container: CFString) {
        guard let prefsClass = NSClassFromString("_CFXPreferences") else { return }
        let copySel = NSSelectorFromString("copyDefaultPreferences")
        let cacheSel = NSSelectorFromString("setDaemonCacheEnabled:identifier:user:host:container:")
        guard (prefsClass as AnyObject).responds(to: copySel),
              prefsClass.instancesRespond(to: cacheSel),
              let prefs = (prefsClass as AnyObject).perform(copySel)?.takeRetainedValue(),
              let imp = class_getMethodImplementation(prefsClass, cacheSel) else { return }
        let setCache = unsafeBitCast(imp, to: SetDaemonCacheImp.self)
        setCache(prefs, cacheSel, false, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
    }

    func userDefaults(suiteName: String, containerPath: String) -> UserDefaults? {
        let allocSel = NSSelectorFromString("alloc")
        let initSel = NSSelectorFromString("_initWithSuiteName:container:")
        guard UserDefaults.instancesRespond(to: initSel),
              let metaClass = object_getClass(UserDefaults.self),
              let allocImp = class_getMethodImplementation(metaClass, allocSel),
              let initImp = class_getMethodImplementation(UserDefaults.self, initSel) else { return nil }
        let alloc = unsafeBitCast(allocImp, to: AllocImp.self)
        let initWithContainer = unsafeBitCast(initImp, to: InitSuiteContainerImp.self)
        guard let allocated = alloc(UserDefaults.self, allocSel) else { return nil }
        // `isDirectory: false` keeps the container URL free of a trailing slash.
        let url = NSURL(fileURLWithPath: containerPath, isDirectory: false)
        return initWithContainer(allocated.toOpaque(), initSel, suiteName as NSString, url)?.takeRetainedValue()
    }
}

private extension UserDefaults {
    /// Named after the key, so that it can be observed.
    @objc dynamic var trackedApplications: Data? { data(forKey: "trackedApplications") }
}
