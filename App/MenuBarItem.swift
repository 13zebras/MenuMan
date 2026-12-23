import AppKit
import MenuManCore

/// MenuMan's own icon in the menu bar. SwiftUI's `MenuBarExtra` can't tell a right click from a left click.
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: NSMenu
    private let onLeftClick: (NSEvent) -> Void

    var window: NSWindow? { item.button?.window }

    /// - Parameter menu: Opens with a right click, a Control-click, the keyboard, or VoiceOver.
    init(menu: NSMenu, onLeftClick: @escaping (NSEvent) -> Void) {
        self.menu = menu
        self.onLeftClick = onLeftClick
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func show(_ icon: MenuBarIcon, newApps: Bool, warning: String?, showingEverything: Bool) {
        let mark: MenuBarIcon.Mark? = warning != nil ? .warning : newApps ? .newApps : nil
        item.button?.image = icon.image(mark: mark, showingEverything: showingEverything)
        let label = showingEverything ? "\(MenuManApp.name), Show Everything on" : MenuManApp.name
        item.button?.setAccessibilityLabel(label)
        let meaning = warning ?? (newApps ? "New apps to sort" : nil)
        item.button?.toolTip = showingEverything ? [label, meaning].compactMap(\.self).joined(separator: "\n") : meaning
        item.button?.setAccessibilityValue(meaning)
    }

    #if DEBUG
        /// For UI tests: a click with a real event number, like the mouse's, which the test runner can't post.
        func postRealClick() {
            guard let frame = window?.frame, let primary = NSScreen.screens.first else { return }
            let point = CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY)
            // A mouse's down and up share one number, which isn't 0.
            let number = Int64.random(in: 1000 ... 1_000_000)
            Task {
                for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                    let event = CGEvent(
                        mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                        mouseCursorPosition: point, mouseButton: .left,
                    )
                    event?.setIntegerValueField(.mouseEventNumber, value: number)
                    event?.post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        }
    #endif

    @objc private func clicked() {
        // During VoiceOver's press, `currentEvent` can be an old click, also one in MenuMan's windows.
        // That press opens the menu: only the menu leads to Settings and Quit, and the hidden bar gets a shortcut.
        // macOS sends Space in the menu bar as a left click. Only the pointer's place tells them apart.
        if let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp,
           !event.modifierFlags.contains(.control),
           ProcessInfo.processInfo.systemUptime - event.timestamp < 1,
           NSScreen.withMenuBar(at: NSEvent.mouseLocation) != nil
        {
            onLeftClick(event)
            return
        }
        // With a menu set, every click would open it. `performClick` returns when the menu is closed.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }
}
