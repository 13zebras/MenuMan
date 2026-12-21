import AppKit
import ApplicationServices

public struct RunningApp: Sendable {
    public let bundleID: String
    public let processID: pid_t
    public let url: URL

    public init(bundleID: String, processID: pid_t, url: URL) {
        self.bundleID = bundleID
        self.processID = processID
        self.url = url
    }
}

public enum IconEvent: Sendable {
    case pressing(pid_t)
    case opened
}

/// What macOS knows about apps. Tests use a made-up one.
@MainActor
public protocol AppSource {
    /// Never asks for access.
    var hasAccessibility: Bool { get }
    var running: [RunningApp] { get }
    /// Calls `onChange` after each launch and quit.
    func watch(onChange: @escaping @MainActor () -> Void)
    /// The bundle IDs of the apps whose menu bar icons Accessibility can read.
    func withIcons(_ apps: [RunningApp]) async -> Set<String>
    /// Finishes when the opened item closes, or when the attempt fails.
    func openIcon(in processes: [pid_t]) -> AsyncStream<IconEvent>
    /// Where the app is, or nil if it isn't on this Mac.
    func url(of bundleID: String) -> URL?
}

public final class WorkspaceApps: AppSource {
    private var observation: NSKeyValueObservation?

    public init() {}

    public var hasAccessibility: Bool {
        // macOS 27.3 can limit the access to some apps, and `AXIsProcessTrusted()` says yes to that too. "*" asks for
        // all apps. These are the values of kAXTrustedCheckOptionTargetBundleIdentifier and
        // kAXTrustedCheckTargetAllApplications, which the SDK of macOS 27.2 doesn't have.
        if #available(macOS 27.3, *) {
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier": "*"] as CFDictionary)
        } else {
            AXIsProcessTrusted()
        }
    }

    public var running: [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bundleID = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            return RunningApp(bundleID: bundleID, processID: app.processIdentifier, url: url)
        }
    }

    /// The launch and quit notifications of `NSWorkspace` leave out apps without a Dock icon, as most of these are.
    public func watch(onChange: @escaping @MainActor () -> Void) {
        observation = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            Task { @MainActor in onChange() }
        }
    }

    /// Off the main thread, since an app that hangs holds up each call until it times out.
    @concurrent
    public nonisolated func withIcons(_ apps: [RunningApp]) async -> Set<String> {
        var result: Set<String> = []
        for app in apps where !Task.isCancelled {
            if Self.firstIcon(in: app.processID) != nil { result.insert(app.bundleID) }
        }
        return result
    }

    public func url(of bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    public func openIcon(in processes: [pid_t]) -> AsyncStream<IconEvent> {
        AsyncStream { events in
            // AX needs a run loop, and even a successful press can block until the menu closes.
            Thread.detachNewThread {
                defer { events.finish() }
                for pid in processes {
                    guard let icon = Self.firstIcon(in: pid) else { continue }
                    guard Self.isOnScreen(icon) else { return }
                    IconObserver(events: events).press(icon, pid: pid)
                    return
                }
            }
        }
    }

    private nonisolated static func firstIcon(in pid: pid_t) -> AXUIElement? {
        guard let bar = value(of: kAXExtrasMenuBarAttribute, in: AXUIElementCreateApplication(pid)),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        return (value(of: kAXChildrenAttribute, in: bar as! AXUIElement) as? [AXUIElement])?.first
    }

    /// A hidden icon keeps its old AX position. Only a system-wide hit test tells us it's really there.
    private nonisolated static func isOnScreen(_ icon: AXUIElement) -> Bool {
        guard let position = value(of: kAXPositionAttribute, in: icon),
              let size = value(of: kAXSizeAttribute, in: icon),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return false }
        var frame = CGRect.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size), !frame.isEmpty else { return false }
        // swiftlint:enable force_cast
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(system, Float(frame.midX), Float(frame.midY), &hit)
        return hit == icon
    }

    fileprivate nonisolated static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        // Each element has its own timeout. The default is several seconds.
        AXUIElementSetMessagingTimeout(element, 1)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }
}

/// One thread owns the observer and its elements for the lifetime of a pick.
private final class IconObserver {
    private let events: AsyncStream<IconEvent>.Continuation
    private var opened: AXUIElement?

    init(events: AsyncStream<IconEvent>.Continuation) {
        self.events = events
    }

    func press(_ icon: AXUIElement, pid: pid_t) {
        var observer: AXObserver?
        AXObserverCreate(pid, { _, element, name, context in
            guard let context else { return }
            let pick = Unmanaged<IconObserver>.fromOpaque(context).takeUnretainedValue()
            pick.receive(name as String, element: element)
        }, &observer)
        guard let observer else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        for name in [kAXMenuOpenedNotification, kAXMenuClosedNotification, kAXCreatedNotification,
                     kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification,
                     kAXUIElementDestroyedNotification]
        {
            let context = Unmanaged.passUnretained(self).toOpaque()
            AXObserverAddNotification(observer, app, name as CFString, context)
        }
        // Cancellation uses only CFRunLoop's cross-thread scheduling and wake-up calls.
        nonisolated(unsafe) let loop = CFRunLoopGetCurrent()!
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(loop, source, .defaultMode)
        defer {
            CFRunLoopRemoveSource(loop, source, .defaultMode)
            withExtendedLifetime((observer, self)) {}
        }
        events.onTermination = { reason in
            guard case .cancelled = reason else { return }
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
            CFRunLoopWakeUp(loop)
        }
        guard case .enqueued = events.yield(.pressing(pid)) else { return }
        AXUIElementSetMessagingTimeout(icon, 0.25)
        var result = AXUIElementPerformAction(icon, kAXShowMenuAction as CFString)
        if result == .actionUnsupported {
            result = AXUIElementPerformAction(icon, kAXPressAction as CFString)
        }
        // A menu tracking loop can outlast the AX timeout. Only its notifications confirm success.
        guard result == .success || result == .cannotComplete else { return }
        // Backstop for apps that never send a close notification.
        CFRunLoopRunInMode(.defaultMode, 600, false)
    }

    private func receive(_ name: String, element: AXUIElement) {
        if let opened {
            if name == kAXMenuClosedNotification || name == kAXUIElementDestroyedNotification, element == opened {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            return
        }
        if name == kAXCreatedNotification || name == kAXFocusedWindowChangedNotification {
            let role = WorkspaceApps.value(of: kAXRoleAttribute, in: element) as? String
            guard role == kAXPopoverRole || role == kAXWindowRole else { return }
        } else if name != kAXMenuOpenedNotification, name != kAXWindowCreatedNotification {
            return
        }
        opened = element
        events.yield(.opened)
    }
}
