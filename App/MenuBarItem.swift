import AppKit
import MenuManCore

/// MenuMan's own icon in the menu bar. SwiftUI's `MenuBarExtra` can't tell a right click from a left click.
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: NSMenu
    private let onLeftClick: () -> Void

    var window: NSWindow? { item.button?.window }

    /// - Parameter menu: Opens with a right click, a Control-click, the keyboard, or VoiceOver.
    init(menu: NSMenu, onLeftClick: @escaping () -> Void) {
        self.menu = menu
        self.onLeftClick = onLeftClick
        super.init()
        item.button?.setAccessibilityLabel(MenuManApp.name)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func show(_ icon: MenuBarIcon, mark: MenuBarIcon.Mark?) {
        item.button?.image = icon.image(mark: mark)
        let meaning: String? = switch mark {
        case .newApps: "New apps to sort"
        case .missingPermission: "A permission is missing"
        case nil: nil
        }
        item.button?.toolTip = meaning
        item.button?.setAccessibilityValue(meaning)
    }

    @objc private func clicked() {
        // During VoiceOver's press, `currentEvent` can be an old click, also one in MenuMan's windows.
        // That press opens the menu: only the menu leads to Settings and Quit, and the hidden bar gets a shortcut.
        if let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp,
           !event.modifierFlags.contains(.control),
           ProcessInfo.processInfo.systemUptime - event.timestamp < 1, pointerIsInMenuBar
        {
            onLeftClick()
            return
        }
        // With a menu set, every click would open it. `performClick` returns when the menu is closed.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// macOS sends Space in the menu bar as a left click. Only the pointer's place tells them apart.
    private var pointerIsInMenuBar: Bool {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            // It is 0 for a menu bar that hides itself. 50 points is more than any menu bar, also with a notch.
            let height = menuBar > 0 ? menuBar : 50
            let top = NSRect(
                x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height,
            )
            return NSMouseInRect(pointer, top, false)
        }
    }
}
