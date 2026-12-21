import AppKit
import MenuManCore
import Observation
import SwiftUI

final class HiddenBar: NSObject {
    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
    )
    private var updates: Task<Void, Never>?
    private var content: NSHostingController<HiddenBarView>?
    private var localClicks: Any?
    private var otherClicks: Any?
    private weak var apps: MenuBarApps?

    var isVisible: Bool { updates != nil }

    override init() {
        super.init()
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = true
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // A hosting view directly sizing the window can trigger a constraint update loop on macOS 27.
        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        panel.contentView = background
    }

    func show(
        on screen: NSScreen, centeredAt anchorX: CGFloat, apps: MenuBarApps, preferences: Preferences,
        statusWindow: NSWindow?,
    ) {
        let placement = HiddenBarPlacement(
            screen: screen.frame, visibleFrame: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
            menuBarHeight: NSStatusBar.system.thickness,
        )
        self.apps = apps
        updates = Task {
            let views = Observations {
                HiddenBarView(entries: apps.hidden, style: preferences.barStyle, spacing: preferences.barSpacing,
                              error: apps.pickError, bar: self)
            }
            for await view in views {
                guard !Task.isCancelled else { return }
                guard content?.rootView != view else { continue }
                display(view, placement: placement, centeredAt: anchorX)
            }
        }
        watchClicks(statusWindow: statusWindow)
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
    }

    func pick(_ app: MenuBarApp) {
        apps?.pick(app) { [weak self] in self?.close() }
    }

    @objc func close() {
        apps?.barClosed()
        apps = nil
        updates?.cancel()
        updates = nil
        if let localClicks { NSEvent.removeMonitor(localClicks) }
        if let otherClicks { NSEvent.removeMonitor(otherClicks) }
        localClicks = nil
        otherClicks = nil
        panel.orderOut(nil)
        content?.view.removeFromSuperview()
        content = nil
    }

    private func watchClicks(statusWindow: NSWindow?) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let outsideClick = { [weak self] (event: NSEvent) in
            guard event.window !== self?.panel else { return }
            // A status click can arrive globally first, without a window. Its mouse-up toggles the bar.
            if event.type == .leftMouseDown, !event.modifierFlags.contains(.control), let statusWindow,
               event.window === statusWindow || NSMouseInRect(NSEvent.mouseLocation, statusWindow.frame, false)
            { return }
            self?.close()
        }
        localClicks = NSEvent.addLocalMonitorForEvents(matching: clicks) { event in
            outsideClick(event)
            return event
        }
        otherClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: outsideClick)
    }
}
