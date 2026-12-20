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
    /// Where the app is, or nil if it isn't on this Mac.
    func url(of bundleID: String) -> URL?
}

public final class WorkspaceApps: AppSource {
    private var observation: NSKeyValueObservation?

    public init() {}

    public var hasAccessibility: Bool {
        // macOS 27.3 can limit the access to some apps, and `AXIsProcessTrusted()` says yes to that too. "*" asks for
        // all
        // apps. These are the values of kAXTrustedCheckOptionTargetBundleIdentifier and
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
            guard let menuBar = Self.value(
                of: kAXExtrasMenuBarAttribute, in: AXUIElementCreateApplication(app.processID),
            ), CFGetTypeID(menuBar) == AXUIElementGetTypeID() else { continue }
            // swiftlint:disable:next force_cast
            let icons = Self.value(of: kAXChildrenAttribute, in: menuBar as! AXUIElement) as? [AXUIElement]
            if icons?.isEmpty == false { result.insert(app.bundleID) }
        }
        return result
    }

    public func url(of bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    private nonisolated static func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        // Each element has its own timeout. The default is several seconds.
        AXUIElementSetMessagingTimeout(element, 1)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }
}
