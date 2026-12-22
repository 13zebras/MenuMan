import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "textInput")

/// Emoji & Symbols, for the app that has the keyboard. Selecting its input source shows nothing on macOS 27.3.
public enum EmojiPicker {
    /// The app that gets the emoji. Read it when the entry is picked, before the bar closes.
    @MainActor public static var target: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// Call this after the bar has closed, so that the keyboard is back with `target`.
    ///
    /// Off the main thread, since an app that hangs holds up each Accessibility call until it times out.
    /// - Returns: False for an app without the menu item, or one that refuses the press. Globe-E is no way out: such
    ///   an app gets it as a typed "e".
    @concurrent
    public nonisolated static func open(in target: pid_t) async -> Bool {
        if target == ProcessInfo.processInfo.processIdentifier {
            // Accessibility doesn't find the item in MenuMan's own menu bar.
            await MainActor.run { NSApp.orderFrontCharacterPalette(nil) }
            return true
        }
        guard let item = menuItem(in: target) else {
            log.notice("Emoji & Symbols: process \(target) has no menu item")
            return false
        }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        log.notice("Emoji & Symbols: pressed the menu item of process \(target), result \(result.rawValue)")
        // A press that times out can still work, so it has no second attempt and counts as done.
        return result == .success || result == .cannotComplete
    }

    /// The app's own Edit > Emoji & Symbols item. AppKit names an item after its action, in every language.
    private static func menuItem(in pid: pid_t) -> AXUIElement? {
        guard let bar = WorkspaceApps.value(of: kAXMenuBarAttribute, in: AXUIElementCreateApplication(pid)),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast
        return find(in: bar as! AXUIElement, levels: 3)
    }

    /// The menu bar's children are the menu titles, theirs the menus, and theirs the items. Submenus are left out.
    private static func find(in element: AXUIElement, levels: Int) -> AXUIElement? {
        if WorkspaceApps
            .value(of: kAXIdentifierAttribute, in: element) as? String ==
            "orderFrontCharacterPalette:" { return element }
        guard levels > 0,
              let children = WorkspaceApps.value(of: kAXChildrenAttribute, in: element) as? [AXUIElement]
        else {
            return nil
        }
        for child in children {
            if let item = find(in: child, levels: levels - 1) { return item }
        }
        return nil
    }
}

public enum KeyboardViewer {
    /// Apple's input menu uses this private controller. Selecting the palette through TIS can succeed
    /// without showing a window after login. Check the state first so a second choice never hides it.
    /// - Returns: False if the viewer is off afterwards, or minimized. Only a click on the minimized viewer brings
    ///   it back: it ignores Accessibility, a click sent to its process, and being turned off and on.
    @MainActor
    public static func open() async -> Bool {
        let bundle = Bundle(path: "/System/Library/PrivateFrameworks/TextInputMenuUI.framework")
        let toggle = NSSelectorFromString("toggle")
        guard let controller = bundle?.classNamed("KeyboardViewerController") as? NSObject.Type,
              controller.responds(to: NSSelectorFromString("isEnabled")),
              controller.responds(to: toggle),
              let enabled = (controller as AnyObject).value(forKey: "isEnabled") as? Bool else { return false }
        if enabled {
            let helpers = NSRunningApplication.runningApplications(withBundleIdentifier: helper)
            guard let pid = helpers.first?.processIdentifier,
                  await isMinimized(parts: panelParts(of: pid)) else { return true }
            log.notice("Keyboard Viewer: it is minimized")
            return false
        }
        _ = controller.perform(toggle)
        // shortcut: this trusts the controller, upgrade to a look for the window if the viewer can stay away.
        let isOn = (controller as AnyObject).value(forKey: "isEnabled") as? Bool == true
        if !isOn { log.notice("Keyboard Viewer: the toggle left it off") }
        return isOn
    }

    private static let helper = "com.apple.inputmethod.AssistiveControl"

    /// The minimized viewer is one button, without the buttons of the title bar. A viewer that couldn't be read in
    /// full counts as open, so that no error is wrong.
    /// - Parameter parts: The role of each child of the viewer's panel. Nil for what couldn't be read.
    static func isMinimized(parts: [String?]?) -> Bool {
        guard let parts, !parts.isEmpty else { return false }
        return parts.allSatisfy { $0 != nil && $0 != kAXButtonRole }
    }

    /// Off the main thread, since a helper that hangs holds up each Accessibility call until it times out.
    @concurrent
    private nonisolated static func panelParts(of helper: pid_t) async -> [String?]? {
        // For all calls together.
        let deadline = ContinuousClock.now + .seconds(1)
        func value(_ attribute: String, in element: AXUIElement) -> CFTypeRef? {
            let left = Float((deadline - .now) / .seconds(1))
            // Zero would set the default of several seconds.
            guard left > 0 else { return nil }
            AXUIElementSetMessagingTimeout(element, left)
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
        }
        guard let windows = value(kAXChildrenAttribute, in: AXUIElementCreateApplication(helper)) as? [AXUIElement],
              let panel = windows.first(where: {
                  value(kAXIdentifierAttribute, in: $0) as? String == "Assistive Control Panel"
              }),
              let parts = value(kAXChildrenAttribute, in: panel) as? [AXUIElement] else { return nil }
        return parts.map { value(kAXRoleAttribute, in: $0) as? String }
    }
}

public enum KeyboardSettings {
    @MainActor
    public static func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
