import AppKit
import ApplicationServices
import Carbon
import os

/// Emoji & Symbols, for the app that has the keyboard. Selecting its input source shows nothing on macOS 27.3.
public enum EmojiPicker {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "textInput")

    /// The app that gets the emoji. Read it when the entry is picked, before the bar closes.
    @MainActor public static var target: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// Call this after the bar has closed, so that the keyboard is back with `target`.
    ///
    /// Off the main thread, since an app that hangs holds up each Accessibility call until it times out.
    @concurrent
    public nonisolated static func open(in target: pid_t) async {
        if let item = menuItem(in: target) {
            // A press can time out and still work, so a failure here has no second attempt.
            let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
            log.notice("Emoji & Symbols: pressed the menu item of process \(target), result \(result.rawValue)")
        } else {
            log.notice("Emoji & Symbols: process \(target) has no menu item, so Globe-E is sent")
            // Globe-E, for an app without the menu item. It closes a picker that is already open.
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_E), keyDown: keyDown)
                event?.flags = .maskSecondaryFn
                event?.post(tap: .cghidEventTap)
            }
        }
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

@MainActor
public enum KeyboardViewer {
    // Undocumented: the Accessibility Keyboard setting, which Apple's "Show Keyboard Viewer" turns on. macOS has no
    // public call that opens the viewer, and opens it when this value changes to true.
    private static let domain = "com.apple.universalaccess" as CFString
    private static let key = "virtualKeyboardOnOff" as CFString

    /// False if macOS refused the change, as it does for an app without MenuMan's permissions.
    public static func open() -> Bool {
        // A value that is already true would be no change, if the viewer was closed without turning it off.
        if CFPreferencesCopyAppValue(key, domain) as? Bool == true, !set(false) { return false }
        return set(true)
    }

    private static func set(_ isOn: Bool) -> Bool {
        CFPreferencesSetAppValue(key, isOn ? kCFBooleanTrue : kCFBooleanFalse, domain)
        return CFPreferencesAppSynchronize(domain)
    }
}

public enum KeyboardSettings {
    @MainActor
    public static func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
