import AppKit
import MenuManCore

/// MenuMan's own icon in the menu bar. SwiftUI's `MenuBarExtra` can't tell a right click from a left click.
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: NSMenu
    private let onLeftClick: () -> Void

    /// - Parameter menu: Opens with a right click, or a Control-click.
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
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else {
            onLeftClick()
            return
        }
        // With a menu set, every click would open it. `performClick` returns when the menu is closed.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }
}
