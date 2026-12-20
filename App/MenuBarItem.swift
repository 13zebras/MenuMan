import AppKit
import MenuManCore

/// MenuMan's own icon in the menu bar. SwiftUI's `MenuBarExtra` can't tell a right click from a left click.
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: NSMenu
    private let onLeftClick: () -> Void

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
        let event = NSApplication.shared.currentEvent
        // VoiceOver's press has no event. Only the menu leads to Settings and Quit, and the hidden bar gets a shortcut.
        if event?.type == .leftMouseUp, event?.modifierFlags.contains(.control) == false, pointerIsInMenuBar {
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
            // 50 points is more than any menu bar, also with a notch.
            let top = NSRect(x: screen.frame.minX, y: screen.frame.maxY - 50, width: screen.frame.width, height: 50)
            return NSMouseInRect(pointer, top, false)
        }
    }
}
