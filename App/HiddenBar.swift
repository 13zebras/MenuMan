import AppKit
import Carbon.HIToolbox
import MenuManCore
import Observation
import SwiftUI

final class HiddenBar: NSObject {
    /// A borderless panel refuses the keyboard, which the bar needs after the shortcut.
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private let panel = Panel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
    )
    private var updates: Task<Void, Never>?
    private var content: NSHostingController<HiddenBarView>?
    private let backdrop = HiddenBarBackdrop()
    private let rowLabel = HiddenBarLabel()
    /// Only while it is open.
    private var placement: HiddenBarPlacement?
    private var localClicks: Any?
    private var otherClicks: Any?
    private weak var apps: MenuBarApps?
    private var keys: Any?
    /// A press in a menu bar closed the bar. Its release may still come to MenuMan's icon.
    private var dismissedByPress = false
    /// When the press came that `dismissedByPress` belongs to.
    private var dismissalTime: TimeInterval = 0
    private var closing = HiddenBarClosing()
    private lazy var timer = HiddenBarTimer { [weak self] in self?.timerDelay } onEnd: { [weak self] in self?.close() }
    private var pointerIsInside = false
    /// Only while it is open.
    private var textInputMenu: NSMenu?
    /// The bar takes the keyboard only after the shortcut, and gives it up at a pick, so Escape reaches it this way.
    private lazy var escape = GlobalShortcut { [weak self] in self?.close() }
    private var ownMenuIsOpen = false
    /// What a bar with the keys had when it gave them up for a press: its selection, and the app in front.
    private var handedOver: (selection: Int?, front: pid_t?)?

    var isVisible: Bool { updates != nil }

    override init() {
        super.init()
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        NotificationCenter.default.addObserver(
            self, selector: #selector(panelLostKeyboard), name: NSWindow.didResignKeyNotification, object: panel,
        )
        // A hosting view directly sizing the window can trigger a constraint update loop on macOS 27.
        backdrop.install(in: panel)
        backdrop.view.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
            userInfo: nil,
        ))
    }

    /// - Parameter keyboard: True after the shortcut. The arrow keys, Return, and Escape then work in the bar.
    func show(
        on screen: NSScreen, centeredAt anchorX: CGFloat, apps: MenuBarApps, preferences: Preferences,
        keyboard: Bool,
    ) {
        let placement = HiddenBarPlacement(
            screen: screen.frame, visibleFrame: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
            hasMenuBar: screen.hasMenuBar,
        )
        self.apps = apps
        self.placement = placement
        dismissedByPress = false
        closing = preferences.barClosing
        updates = Task {
            let states = Observations {
                (
                    HiddenBarView(
                        entries: Self.entries(apps.hidden),
                        style: preferences.barStyle, spacing: preferences.barSpacing,
                        message: apps.pickMessage, bar: self,
                    ),
                    preferences.barClosing, apps.isPicking, apps.pickedMenuMayBeOpen, preferences.barLook,
                )
            }
            // The state of the pick is read only so that Escape and the time follow it.
            for await (var view, closing, picking, _, look) in states {
                guard !Task.isCancelled else { return }
                backdrop.show(look, in: panel)
                // A change in Settings works at once, also for a bar that is open.
                if closing != self.closing {
                    self.closing = closing
                    watchClicks(closing.onClickElsewhere)
                }
                takeBackKeyboard(afterFailedPick: !picking && view.message != nil)
                updateEscape()
                // After the shortcut, the first entry is chosen, so that Return opens it at once.
                view.selection = keys != nil ? HiddenBarSelection.index(
                    after: content?.rootView.selection ?? 0, step: 0, count: view.entries.count,
                ) : nil
                view.arrowPresses = content?.rootView.arrowPresses ?? 0
                if content?.rootView != view { display(view, placement: placement, centeredAt: anchorX) }
                // The bar can open, grow, or come back in front under a pointer that doesn't move.
                pointerIsInside = NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
                timer.update()
            }
        }
        watchClicks(closing.onClickElsewhere)
        if keyboard { watchKeys() }
    }

    private func display(_ view: HiddenBarView, placement: HiddenBarPlacement, centeredAt anchorX: CGFloat) {
        content?.view.removeFromSuperview()
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        let size = controller.sizeThatFits(in: placement.bounds.size)
        let frame = placement.frame(for: size, centeredAt: anchorX)
        panel.setFrame(frame, display: false)
        controller.view.frame = NSRect(origin: .zero, size: frame.size)
        panel.contentView?.addSubview(controller.view)
        content = controller
        panel.orderFrontRegardless()
        backdrop.castShadow(of: panel)
        // The app in front stays in front. Only the keys come to the bar.
        if keys != nil { panel.makeKey() }
    }

    /// From the row, when the pointer or the keyboard goes to another icon. Nil when it names none.
    func showRowLabel(_ label: HiddenBarView.RowLabel?) {
        guard let label, let placement, let look = backdrop.look, isVisible else { return rowLabel.hide() }
        rowLabel.show(
            label.name, below: panel, centeredAt: panel.frame.minX + label.icon.midX, placement: placement,
            look: look,
        )
    }

    /// Nil while the time must not run. It must not end a pick before its menu opens, or while its icon waits for a
    /// click by hand.
    /// A message that ends a pick starts the time in full.
    private var timerDelay: Duration? {
        guard isVisible, !pointerIsInside, textInputMenu == nil, let apps, !apps.isPicking else { return nil }
        return closing.delay
    }

    /// Escape closes the bar, except while a menu is open that gets Escape first: MenuMan's own, or the picked app's.
    private func updateEscape() {
        let menuTakesEscape = ownMenuIsOpen || textInputMenu != nil
            || apps?.menuTakesEscape(barHasKeyboard: keys != nil) != false
        escape.set(isVisible && !menuTakesEscape ? .escape : nil)
    }

    /// After a switch to another app, the local monitor can no longer catch Escape.
    @objc private func panelLostKeyboard() {
        guard keys != nil else { return }
        stopWatchingKeys()
        updateEscape()
    }

    @objc(mouseEntered:) private func mouseEntered(_: NSEvent) {
        pointerIsInside = true
        timer.restart()
    }

    @objc(mouseExited:) private func mouseExited(_: NSEvent) {
        pointerIsInside = false
        timer.restart()
    }

    /// The keyboard and VoiceOver open MenuMan's menu without a click, so this follows "click elsewhere" for them.
    @objc func ownMenuOpened() {
        ownMenuIsOpen = true
        if isVisible, closing.onClickElsewhere { close() } else { updateEscape() }
    }

    @objc func ownMenuClosed() {
        ownMenuIsOpen = false
        updateEscape()
    }

    /// A Space or full-screen switch leaves the bar behind, where the user can't see or close it.
    @objc func closeIfLeftBehind() {
        if isVisible, !panel.isOnActiveSpace { close() }
    }

    func pick(_ entry: HiddenBarEntry) {
        handedOver = nil
        switch entry {
        case let .app(app):
            apps?.pick(app) { [weak self] in
                guard let self else { return }
                // The picked app's menu can be open a quarter of a second before MenuMan hears of it.
                updateEscape()
                if keys != nil {
                    handedOver = (
                        content?.rootView.selection,
                        NSWorkspace.shared.frontmostApplication?.processIdentifier,
                    )
                }
                handOverKeyboard()
            } onOpen: { [weak self] in
                guard let self else { return }
                handedOver = nil
                if closing.onPick { close() }
            }
        case .textInput: openTextInputMenu()
        }
    }

    /// A press that failed opened no menu that takes the keys. The bar that gave them up for it gets them back with
    /// its selection, unless the user has gone to another app or menu since.
    private func takeBackKeyboard(afterFailedPick failed: Bool) {
        guard failed, let handedOver else { return }
        self.handedOver = nil
        guard keys == nil, textInputMenu == nil, !ownMenuIsOpen,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == handedOver.front else { return }
        watchKeys()
        panel.makeKey()
        content?.rootView.selection = handedOver.selection
    }

    /// Releases the panel's keyboard focus before a menu takes it.
    /// Otherwise closing that menu can return the keyboard to the now hidden panel.
    private func handOverKeyboard() {
        stopWatchingKeys()
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func openTextInputMenu() {
        // A pick whose icon isn't pressed yet would open its menu over this one, or after it.
        apps?.cancelPendingPick()
        let bar = updates
        let selection = keys != nil ? content?.rootView.selection : nil
        // The app in front has the keyboard again when the menu closes, so the emoji go to it.
        handOverKeyboard()
        let menu = TextInputMenu.make(emojiTarget: EmojiPicker.target) { [weak self] in
            guard let self, closing.onPick else { return }
            close()
        }
        textInputMenu = menu
        // Escape closes the menu first, and the time waits for it.
        updateEscape()
        timer.update()
        // The entry is the last one: the lowest of the list, and the rightmost of the row.
        let view = panel.contentView
        let isRow = content?.rootView.style == .horizontal
        let left = isRow ? (view?.bounds.maxX ?? 0) - menu.size.width : 0
        // Without a view, Accessibility doesn't list the menu. This returns when the menu has closed.
        let chose = menu.popUp(positioning: nil, at: NSPoint(x: left, y: 0), in: view)
        textInputMenu = nil
        // A menu that closes without a choice leaves the same bar as it was: with the keys, if it had them.
        if !chose, let selection, updates == bar {
            watchKeys()
            panel.makeKey()
            content?.rootView.selection = selection
        }
        updateEscape()
        // The pointer can leave or enter the bar unseen while the menu tracks it.
        pointerIsInside = NSMouseInRect(NSEvent.mouseLocation, panel.frame, false)
        timer.restart()
    }

    @objc func close() {
        textInputMenu?.cancelTracking()
        handedOver = nil
        apps?.barClosed()
        apps = nil
        updates?.cancel()
        updates = nil
        timer.stop()
        watchClicks(false)
        escape.set(nil)
        stopWatchingKeys()
        rowLabel.hide()
        placement = nil
        panel.orderOut(nil)
        content?.view.removeFromSuperview()
        content = nil
        backdrop.clear()
    }

    /// MenuMan's own Text Input entry would be a second one next to Apple's.
    private static func entries(_ hidden: [MenuBarApp]) -> [HiddenBarEntry] {
        hidden
            .map(HiddenBarEntry.app) + (hidden.contains { $0.id == "com.apple.TextInputMenuAgent" } ? [] : [.textInput])
    }
}

/// The clicks and the keys that the bar watches.
extension HiddenBar {
    /// The global monitor sees the press before the status item gets the release. The two can't be matched by
    /// event number: the release that macOS 27 brings to the icon has the number 0, and a mouse's press doesn't.
    func dismissedByClick(_: NSEvent) -> Bool {
        defer { dismissedByPress = false }
        return dismissedByPress
    }

    /// Any later press starts a new click. macOS brings one press on MenuMan's icon twice. Up to 10 ms apart were
    /// measured.
    func forgetDismissal(before press: NSEvent) {
        if dismissedByPress, abs(press.timestamp - dismissalTime) > 0.1 { dismissedByPress = false }
    }

    private func watchClicks(_ isOn: Bool) {
        if let localClicks { NSEvent.removeMonitor(localClicks) }
        if let otherClicks { NSEvent.removeMonitor(otherClicks) }
        localClicks = nil
        otherClicks = nil
        guard isOn else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let outsideClick = { [weak self] (event: NSEvent) in
            guard let self, event.window !== panel,
                  // Not the click that opens the picked Spotlight.
                  event.cgEvent?.getIntegerValueField(.eventSourceUserData) != WorkspaceApps.clickMark else { return }
            // Only such a click can ask for the bar again.
            dismissalTime = event.timestamp
            let asksForBar = event.type == .leftMouseDown && !event.modifierFlags.contains(.control)
                && NSScreen.withMenuBar(at: NSEvent.mouseLocation) != nil
            dismissedByPress = asksForBar
            close()
        }
        localClicks = NSEvent.addLocalMonitorForEvents(matching: clicks) { event in
            outsideClick(event)
            return event
        }
        otherClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: outsideClick)
    }

    private func watchKeys() {
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // The keys of MenuMan's own menu are the menu's.
            if self?.ownMenuIsOpen == true { return event }
            self?.pressed(Int(event.keyCode))
            // While the bar has the keyboard, no key may reach MenuMan's own commands, such as Quit.
            return nil
        }
    }

    private func stopWatchingKeys() {
        guard let keys else { return }
        NSEvent.removeMonitor(keys)
        self.keys = nil
        content?.rootView.selection = nil
    }

    private func pressed(_ key: Int) {
        guard let view = content?.rootView else { return }
        timer.restart()
        switch key {
        case kVK_UpArrow, kVK_LeftArrow, kVK_DownArrow, kVK_RightArrow:
            let step = key == kVK_UpArrow || key == kVK_LeftArrow ? -1 : 1
            content?.rootView.selection = HiddenBarSelection.index(
                after: view.selection, step: step, count: view.entries.count,
            )
            content?.rootView.arrowPresses += 1
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let index = view.selection, view.entries.indices.contains(index) { pick(view.entries[index]) }
        case kVK_Escape: close()
        default: break
        }
    }
}
