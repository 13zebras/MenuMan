import AppKit
import ApplicationServices
import os

public struct RunningApp: Sendable {
    public let bundleID: String
    public let processID: pid_t
    public let url: URL
    public let launchDate: Date?

    public init(bundleID: String, processID: pid_t, url: URL, launchDate: Date? = nil) {
        self.bundleID = bundleID
        self.processID = processID
        self.url = url
        self.launchDate = launchDate
    }
}

public enum IconEvent: Sendable {
    /// The icon is found. The press is sent only after `allow` is called, so that nothing can cancel the pick between.
    case pressing(pid_t, allow: @MainActor () -> Void = {})
    case accepted
    /// A menu. A click elsewhere closes it, also when `closed` never comes.
    case opened
    /// A window or a popover. It can stay open under a click elsewhere.
    case openedWindow
    case closed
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
    /// Watches the item until cancellation, or finishes if the attempt fails.
    /// - Parameter module: The identifier of a Control Center module's item, which Control Center's processes open.
    ///   Nil for the first icon of the processes themselves.
    func openIcon(in processes: [pid_t], module: String?) -> AsyncStream<IconEvent>
    /// Apple's own items that can be hidden.
    var appleItems: [AppleItem] { get }
    /// Where the app is, or nil if it isn't on this Mac.
    func url(of bundleID: String) -> URL?
}

/// What the menu bar shows. macOS can save a switch that the menu bar never hears of (13Z-1026), so only the menu
/// bar can tell whether a change took effect.
@MainActor
public protocol IconCheck {
    /// Whether each app shows an icon in the menu bar now. Left out where Accessibility couldn't tell.
    func iconsShown(of bundleIDs: Set<String>) async -> [String: Bool]
}

public final class WorkspaceApps: AppSource, IconCheck {
    /// The user data of the clicks that open a picked icon. Any number that other apps don't use.
    public nonisolated static let clickMark: Int64 = 0x4D_656E_754D_616E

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
            return RunningApp(
                bundleID: bundleID,
                processID: app.processIdentifier,
                url: url,
                launchDate: app.launchDate,
            )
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

    @concurrent
    public nonisolated func iconsShown(of bundleIDs: Set<String>) async -> [String: Bool] {
        var result: [String: Bool] = [:]
        for id in bundleIDs where !Task.isCancelled {
            var shown: Bool? = false
            // Any of its processes can own an icon.
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where shown != true {
                switch Self.showsIcon(app.processIdentifier) {
                case true: shown = true
                case nil: shown = nil
                case false: break
                }
            }
            result[id] = shown
        }
        return result
    }

    /// Whether any of the process's icons is in the menu bar. Nil if a read failed.
    private nonisolated static func showsIcon(_ pid: pid_t) -> Bool? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var bar: CFTypeRef?
        switch AXUIElementCopyAttributeValue(app, kAXExtrasMenuBarAttribute as CFString, &bar) {
        case .success: break
        case .noValue, .attributeUnsupported: return false
        default: return nil
        }
        guard let bar, CFGetTypeID(bar) == AXUIElementGetTypeID(),
              // swiftlint:disable:next force_cast
              let icons = value(of: kAXChildrenAttribute, in: bar as! AXUIElement) as? [AXUIElement] else { return nil }
        var shown: Bool? = false
        let system = AXUIElementCreateSystemWide()
        for icon in icons {
            // A hidden icon keeps its frame, but a hit test there no longer finds it.
            var hit: AXUIElement?
            guard let frame = frame(of: icon) else {
                shown = nil
                continue
            }
            switch AXUIElementCopyElementAtPosition(system, Float(frame.midX), Float(frame.midY), &hit) {
            case .success: if hit == icon { return true }
            // What MenuBarAgent answers where it has no icon.
            case .notImplemented, .noValue: break
            default: shown = nil
            }
        }
        return shown
    }

    public func url(of bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    public var appleItems: [AppleItem] { AppleItem.all }

    public func openIcon(in processes: [pid_t], module: String?) -> AsyncStream<IconEvent> {
        AsyncStream { events in
            // AX needs a run loop, and even a successful press can block until the menu closes.
            Thread.detachNewThread {
                defer { events.finish() }
                for pid in processes {
                    let icon = if let module { Self.moduleIcon(module) } else { Self.firstIcon(in: pid) }
                    guard let icon, Self.isOnScreen(icon) else { continue }
                    IconObserver(pid: pid, events: events).watch(pressing: icon)
                    return
                }
            }
        }
    }

    /// A rule can end while the user is in a menu they opened directly from the menu bar.
    public static func menuEvents(in pid: pid_t) -> AsyncStream<IconEvent> {
        AsyncStream { events in
            Thread.detachNewThread {
                defer { events.finish() }
                IconObserver(pid: pid, events: events).watch(pressing: nil)
            }
        }
    }

    private nonisolated static func firstIcon(in pid: pid_t) -> AXUIElement? {
        guard let bar = value(of: kAXExtrasMenuBarAttribute, in: AXUIElementCreateApplication(pid)),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        return (value(of: kAXChildrenAttribute, in: bar as! AXUIElement) as? [AXUIElement])?.first
    }

    /// MenuBarAgent shows the items of Control Center's modules, each in a view of its own.
    private nonisolated static func moduleIcon(_ identifier: String) -> AXUIElement? {
        let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
        guard let agent = agents.first,
              let bar = value(of: kAXExtrasMenuBarAttribute, in: AXUIElementCreateApplication(agent.processIdentifier)),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        let views = value(of: kAXChildrenAttribute, in: bar as! AXUIElement) as? [AXUIElement] ?? []
        return views.lazy.flatMap { value(of: kAXChildrenAttribute, in: $0) as? [AXUIElement] ?? [] }
            .first { value(of: kAXIdentifierAttribute, in: $0) as? String == identifier }
    }

    /// A hidden icon keeps its old AX position. Only a system-wide hit test tells us it's really there.
    private nonisolated static func isOnScreen(_ icon: AXUIElement) -> Bool {
        guard let frame = frame(of: icon) else { return false }
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(system, Float(frame.midX), Float(frame.midY), &hit)
        return hit == icon
    }

    /// Nil also for an empty one.
    fileprivate nonisolated static func frame(of icon: AXUIElement) -> CGRect? {
        guard let position = value(of: kAXPositionAttribute, in: icon),
              let size = value(of: kAXSizeAttribute, in: icon),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size), !frame.isEmpty else { return nil }
        // swiftlint:enable force_cast
        return frame
    }

    nonisolated static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        // Each element has its own timeout. The default is several seconds.
        AXUIElementSetMessagingTimeout(element, 1)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }
}

extension AsyncStream<IconEvent>.Continuation {
    /// Asks the main actor for the press, and waits on this thread for the answer. The main actor never waits for
    /// this thread, so the wait can't deadlock, and it ends with the pick at the latest.
    /// - Parameter onCancel: Called when the pick is cancelled, during the wait or later.
    /// - Returns: False if the pick ended before the answer.
    func mayPress(_ pid: pid_t, onCancel: @escaping @Sendable () -> Void) -> Bool {
        let answer = DispatchSemaphore(value: 0)
        let allowed = OSAllocatedUnfairLock(initialState: false)
        onTermination = { reason in
            answer.signal()
            if case .cancelled = reason { onCancel() }
        }
        let asked = yield(.pressing(pid) {
            allowed.withLock { $0 = true }
            answer.signal()
        })
        guard case .enqueued = asked else { return false }
        answer.wait()
        return allowed.withLock { $0 }
    }
}

/// One thread owns the observer and its elements while watching a menu.
private final class IconObserver {
    private let pid: pid_t
    private let app: AXUIElement
    private let events: AsyncStream<IconEvent>.Continuation
    private var opened: AXUIElement?
    private var isWindow = false
    private var previousWindows: [AXUIElement]?
    private var notifications: Set<String> = []

    init(pid: pid_t, events: AsyncStream<IconEvent>.Continuation) {
        self.pid = pid
        app = AXUIElementCreateApplication(pid)
        self.events = events
    }

    func watch(pressing icon: AXUIElement?) {
        var observer: AXObserver?
        AXObserverCreate(pid, { _, element, name, context in
            guard let context else { return }
            let pick = Unmanaged<IconObserver>.fromOpaque(context).takeUnretainedValue()
            pick.receive(name as String, element: element)
        }, &observer)
        guard let observer else { return }
        AXUIElementSetMessagingTimeout(app, 0.5)
        let menuEvents = [kAXMenuOpenedNotification, kAXMenuClosedNotification, kAXUIElementDestroyedNotification]
        let pickEvents = [kAXCreatedNotification,
                          kAXWindowCreatedNotification,
                          kAXWindowMiniaturizedNotification, kAXApplicationDeactivatedNotification,
                          kAXFocusedWindowChangedNotification]
        for name in icon == nil ? menuEvents : menuEvents + pickEvents {
            let context = Unmanaged.passUnretained(self).toOpaque()
            if AXObserverAddNotification(observer, app, name as CFString, context) == .success {
                notifications.insert(name)
            }
        }
        // Cancellation uses only CFRunLoop's cross-thread scheduling and wake-up calls.
        nonisolated(unsafe) let loop = CFRunLoopGetCurrent()!
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(loop, source, .defaultMode)
        defer {
            CFRunLoopRemoveSource(loop, source, .defaultMode)
            withExtendedLifetime((observer, self)) {}
        }
        guard let icon else {
            guard notifications.contains(kAXMenuOpenedNotification),
                  notifications.contains(kAXMenuClosedNotification) else { return }
            events.onTermination = { _ in
                CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
                CFRunLoopWakeUp(loop)
            }
            CFRunLoopRun()
            return
        }
        previousWindows = WorkspaceApps.value(of: kAXWindowsAttribute, in: app) as? [AXUIElement]
        let allowed = events.mayPress(pid) {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
            CFRunLoopWakeUp(loop)
        }
        guard allowed else { return }
        let result = press(icon)
        // A menu tracking loop can outlast the AX timeout. Never retry an ambiguous press.
        guard result == .success || result == .cannotComplete else { return }
        if result == .success { events.yield(.accepted) }
        CFRunLoopRun()
    }

    private func press(_ icon: AXUIElement) -> AXError {
        // Spotlight's icon reports that a press worked, but only a click opens it.
        if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == AppleItem.spotlight { return click(icon) }
        AXUIElementSetMessagingTimeout(icon, 0.25)
        let result = AXUIElementPerformAction(icon, kAXShowMenuAction as CFString)
        return result == .actionUnsupported ? AXUIElementPerformAction(icon, kAXPressAction as CFString) : result
    }

    /// Clicks like the mouse, and puts the pointer back.
    private func click(_ icon: AXUIElement) -> AXError {
        guard let frame = WorkspaceApps.frame(of: icon) else { return .failure }
        let pointer = CGEvent(source: nil)?.location
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(
                mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: frame.midX, y: frame.midY),
                mouseButton: .left,
            )
            // Not the modifier keys that the user still holds.
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: WorkspaceApps.clickMark)
            event?.post(tap: .cghidEventTap)
            usleep(80000)
        }
        if let pointer { CGWarpMouseCursorPosition(pointer) }
        return .success
    }

    private func receive(_ name: String, element: AXUIElement) {
        if let opened {
            let closed = element == opened && [kAXMenuClosedNotification, kAXUIElementDestroyedNotification,
                                               kAXWindowMiniaturizedNotification].contains(name)
            let lostFocus = name == kAXApplicationDeactivatedNotification ||
                (name == kAXFocusedWindowChangedNotification && element != opened)
            if closed || (isWindow && lostFocus) {
                self.opened = nil
                isWindow = false
                events.yield(.closed)
            }
            return
        }
        // Don't start an unbounded wait for a closing event we couldn't subscribe to.
        let canObserveDestruction = notifications.contains(kAXUIElementDestroyedNotification)
        switch name {
        case kAXMenuOpenedNotification:
            guard canObserveDestruction || notifications.contains(kAXMenuClosedNotification) else { return }
        case kAXCreatedNotification:
            guard canObserveDestruction,
                  WorkspaceApps.value(of: kAXRoleAttribute, in: element) as? String == kAXPopoverRole else { return }
        case kAXWindowCreatedNotification:
            // Focus alone could be an existing window brought to the front by an action.
            guard canObserveDestruction, let previousWindows, !previousWindows.contains(element),
                  let focused = WorkspaceApps.value(of: kAXFocusedWindowAttribute, in: app),
                  CFEqual(focused, element) else { return }
            isWindow = true
        default: return
        }
        opened = element
        events.yield(name == kAXMenuOpenedNotification ? .opened : .openedWindow)
    }
}
