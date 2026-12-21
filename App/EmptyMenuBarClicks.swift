import AppKit
import ApplicationServices
import MenuManCore

/// Tells of each left click on an empty part of the menu bar. It only listens, so each click does what it always does.
///
/// macOS 27 draws every menu bar in MenuBarAgent, and Accessibility gives the frames of all icons there.
final class EmptyMenuBarClicks {
    private var monitor: Any?

    /// - Parameter onClick: Gets the screen that was clicked, the global horizontal place of the click, and the click.
    init(onClick: @escaping (NSScreen, CGFloat, NSEvent) -> Void) {
        // A click in the menu bar goes to macOS, not to MenuMan, also while MenuMan is in front.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            // A double click would open and close the bar. A click with a modifier means something else.
            guard event.clickCount == 1,
                  event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
                  let point = event.cgEvent?.location, let screen = self?.screenWithEmptyBar(at: point) else { return }
            onClick(screen, point.x, event)
        }
    }

    private func screenWithEmptyBar(at point: CGPoint) -> NSScreen? {
        // Most clicks are far from a menu bar. They must cost nothing, so this comes before any call to another app.
        guard let primary = NSScreen.screens.first else { return nil }
        let pointFromBottom = NSPoint(x: point.x, y: primary.frame.maxY - point.y)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointFromBottom, $0.frame, false) }),
              screen.frame.maxY - pointFromBottom.y < 50 else { return nil }
        // Accessibility reports the menus and the icons also while a full-screen app hides the menu bar. Only the
        // window that was clicked tells whether the bar is there.
        let clicked = NSWindow.windowNumber(at: pointFromBottom, belowWindowWithWindowNumber: 0)
        guard let id = CGWindowID(exactly: clicked),
              let window = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[CFString: Any]])?.first,
              window[kCGWindowLayer] as? CGWindowLevel == CGWindowLevelForKey(.mainMenuWindow) else { return nil }

        let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
            .map { AXUIElementCreateApplication($0.processIdentifier) }
        let bars = agents.flatMap(children(of:))
            .filter { value(of: kAXRoleAttribute, in: $0) as? String == kAXWindowRole }
            .compactMap { window -> MenuBarLayout? in
                guard let frame = frame(of: window) else { return nil }
                return MenuBarLayout(
                    frame: frame, icons: children(of: window).compactMap(frame(of:)),
                    notch: frame.contains(point) ? notch(of: screen, in: frame) : nil,
                )
            }
        let menus = NSWorkspace.shared.menuBarOwningApplication
            .flatMap { element(of: kAXMenuBarAttribute, in: AXUIElementCreateApplication($0.processIdentifier)) }
            .map { children(of: $0).compactMap(frame(of:)) }
        guard MenuBarLayout.emptyBar(at: point, bars: bars, menus: menus ?? []) != nil else { return nil }
        // A second opinion. With too many menus, macOS adds a button for the icons that don't fit, and later
        // versions may add more. In an empty place, MenuBarAgent finds only its window.
        for agent in agents {
            AXUIElementSetMessagingTimeout(agent, Self.timeout)
            var hit: AXUIElement?
            AXUIElementCopyElementAtPosition(agent, Float(point.x), Float(point.y), &hit)
            if let hit, value(of: kAXRoleAttribute, in: hit) as? String != kAXWindowRole { return nil }
        }
        return screen
    }

    /// The camera housing of a MacBook's screen, in the coordinates of Accessibility.
    private func notch(of screen: NSScreen, in bar: CGRect) -> CGRect? {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        return CGRect(x: left.maxX, y: bar.minY, width: right.minX - left.maxX, height: bar.height)
    }

    /// An app that hangs holds up each call for this long, and the click then opens nothing.
    private static let timeout: Float = 0.25

    private func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, Self.timeout)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }

    private func element(of attribute: String, in element: AXUIElement) -> AXUIElement? {
        guard let value = value(of: attribute, in: element), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        return (value as! AXUIElement)
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        value(of: kAXChildrenAttribute, in: element) as? [AXUIElement] ?? []
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard let value = value(of: "AXFrame", in: element), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var frame = CGRect.zero
        // swiftlint:disable:next force_cast
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) ? frame : nil
    }
}
