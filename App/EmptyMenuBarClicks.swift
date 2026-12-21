import AppKit
import ApplicationServices
import MenuManCore

/// Tells of each left click on an empty part of the menu bar. It only listens, so each click does what it always does.
///
/// macOS 27 draws every menu bar in MenuBarAgent, and Accessibility gives the frames of all icons there.
final class EmptyMenuBarClicks {
    private var monitors: [Any?] = []
    private let reads = ClickRead()
    private let barIsOpen: () -> Bool
    private let onPress: (NSEvent) -> Void
    private let onClick: (NSScreen, CGFloat, NSEvent) -> Void

    /// - Parameters:
    ///   - barIsOpen: Whether the hidden bar shows now.
    ///   - onPress: Gets every press of a mouse button, in MenuMan and in other apps.
    ///   - onClick: Gets the screen that was clicked, the global horizontal place of the click, and the click.
    init(
        barIsOpen: @escaping () -> Bool, onPress: @escaping (NSEvent) -> Void,
        onClick: @escaping (NSScreen, CGFloat, NSEvent) -> Void,
    ) {
        self.barIsOpen = barIsOpen
        self.onPress = onPress
        self.onClick = onClick
        // A click in the menu bar goes to macOS, not to MenuMan, also while MenuMan is in front. Only a click in
        // MenuMan's own windows is local.
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] in self?.pressed($0, inMenuMan: false) },
            NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
                self?.pressed(event, inMenuMan: true)
                return event
            },
        ]
    }

    /// Makes the answer about an earlier click late. For what no press shows: the bar opens or closes, or the
    /// displays change.
    func noteAction() {
        reads.noteAction()
    }

    private func pressed(_ event: NSEvent, inMenuMan: Bool) {
        // Taken here, because the task below may start after the bar opened and closed.
        let action = reads.noteAction()
        onPress(event)
        // A double click would open and close the bar. A click with a modifier means something else.
        guard !inMenuMan, event.type == .leftMouseDown, event.clickCount == 1,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
              let point = event.cgEvent?.location, let screen = screenWithMenuBar(at: point) else { return }
        let owner = { NSWorkspace.shared.menuBarOwningApplication?.processIdentifier }
        let state = { [barIsOpen] in (barIsOpen(), owner()) }
        let before = state()
        let deadline = ContinuousClock.now + .milliseconds(250)
        let probe = Probe(
            point: point,
            notch: screen.auxiliaryTopLeftArea.flatMap { left in
                screen.auxiliaryTopRightArea.map { left.maxX ... $0.minX }
            },
            agents: NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
                .map(\.processIdentifier),
            owner: owner(),
            deadline: deadline,
        )
        Task {
            // The answer is also late if the bar closed another way, or another app came to the front.
            guard await reads.answer(since: action, by: deadline, read: { await probe.isEmpty() }),
                  before == state() else { return }
            onClick(screen, point.x, event)
        }
    }

    /// Asks no other app, so that the many clicks far from a menu bar cost nothing.
    private func screenWithMenuBar(at point: CGPoint) -> NSScreen? {
        guard let primary = NSScreen.screens.first else { return nil }
        let pointFromBottom = NSPoint(x: point.x, y: primary.frame.maxY - point.y)
        guard let screen = NSScreen.withMenuBar(at: pointFromBottom) else { return nil }
        // Accessibility reports the menus and the icons also while a full-screen app hides the menu bar. Only the
        // window that was clicked tells whether the bar is there.
        let clicked = NSWindow.windowNumber(at: pointFromBottom, belowWindowWithWindowNumber: 0)
        guard let id = CGWindowID(exactly: clicked),
              let window = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[CFString: Any]])?.first,
              window[kCGWindowLayer] as? CGWindowLevel == CGWindowLevelForKey(.mainMenuWindow) else { return nil }
        return screen
    }
}

/// What Accessibility says about one click. It runs off the main thread, since an app that hangs holds up each call
/// until it times out.
private nonisolated struct Probe {
    let point: CGPoint
    /// From the left edge of the camera housing of the clicked screen to its right edge.
    let notch: ClosedRange<CGFloat>?
    let agents: [pid_t]
    /// The app whose menus the menu bar shows.
    let owner: pid_t?
    /// For all calls together. After it, the click opens nothing.
    let deadline: ContinuousClock.Instant

    @concurrent
    func isEmpty() async -> Bool {
        let agents = agents.map(AXUIElementCreateApplication)
        let menuBar = owner.flatMap { element(of: kAXMenuBarAttribute, in: AXUIElementCreateApplication($0)) }
        let menus = menuBar.flatMap(children(of:))?.map(frame(of:))
        guard MenuBarLayout.emptyBar(at: point, bars: bars(of: agents), menus: menus) != nil else { return false }
        // A second opinion. With too many menus, macOS adds a button for the icons that don't fit, and later
        // versions may add more.
        return MenuBarLayout.isEmpty(hits: agents.map { agent in
            guard allowTime(for: agent) else { return (.cannotComplete, nil) }
            var hit: AXUIElement?
            let status = AXUIElementCopyElementAtPosition(agent, Float(point.x), Float(point.y), &hit)
            return (status, hit.flatMap { value(of: kAXRoleAttribute, in: $0) as? String })
        })
    }

    /// Nil, also for one bar, if it couldn't be read.
    private func bars(of agents: [AXUIElement]) -> [MenuBarLayout?]? {
        var bars: [MenuBarLayout?] = []
        for agent in agents {
            guard let windows = children(of: agent) else { return nil }
            for window in windows {
                guard let role = value(of: kAXRoleAttribute, in: window) as? String else { return nil }
                guard role == kAXWindowRole else { continue }
                let frame = frame(of: window)
                let notch = notch.flatMap { notch in
                    frame.flatMap { frame in
                        frame.contains(point) ? CGRect(
                            x: notch.lowerBound, y: frame.minY, width: notch.upperBound - notch.lowerBound,
                            height: frame.height,
                        ) : nil
                    }
                }
                bars.append(MenuBarLayout(read: frame, icons: children(of: window)?.map(frame(of:)), notch: notch))
            }
        }
        return bars
    }

    /// Each element has its own timeout, and gets the time that is left. False if none is left.
    private func allowTime(for element: AXUIElement) -> Bool {
        let left = Float((deadline - .now) / .seconds(1))
        // Zero would set the default of several seconds.
        guard left > 0 else { return false }
        AXUIElementSetMessagingTimeout(element, left)
        return true
    }

    /// Nil if the value couldn't be read.
    private func value(of attribute: String, in element: AXUIElement) -> CFTypeRef? {
        guard allowTime(for: element) else { return nil }
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private func element(of attribute: String, in element: AXUIElement) -> AXUIElement? {
        guard let value = value(of: attribute, in: element), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        // swiftlint:disable:next force_cast
        return (value as! AXUIElement)
    }

    private func children(of element: AXUIElement) -> [AXUIElement]? {
        value(of: kAXChildrenAttribute, in: element) as? [AXUIElement]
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
