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
    private var dismissalClick: Int64?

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

    func show(on screen: NSScreen, centeredAt anchorX: CGFloat, apps: MenuBarApps, preferences: Preferences) {
        let placement = HiddenBarPlacement(
            screen: screen.frame, visibleFrame: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
        )
        self.apps = apps
        dismissalClick = nil
        updates = Task {
            let views = Observations {
                HiddenBarView(entries: apps.hidden, style: preferences.barStyle, spacing: preferences.barSpacing,
                              message: apps.pickMessage, bar: self)
            }
            for await view in views {
                guard !Task.isCancelled else { return }
                guard content?.rootView != view else { continue }
                display(view, placement: placement, centeredAt: anchorX)
            }
        }
        watchClicks()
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

    /// The global monitor can see mouse-down before the status item gets the click. Its window's frame
    /// doesn't cover copies on other displays, so match the two halves of the click by number.
    func dismissedByClick(_ mouseUp: NSEvent) -> Bool {
        defer { dismissalClick = nil }
        guard let dismissalClick else { return false }
        return dismissalClick == mouseUp.cgEvent?.getIntegerValueField(.mouseEventNumber)
    }

    private func watchClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let outsideClick = { [weak self] (event: NSEvent) in
            guard let self, event.window !== panel else { return }
            if event.type == .leftMouseDown {
                dismissalClick = event.cgEvent?.getIntegerValueField(.mouseEventNumber)
            }
            close()
        }
        localClicks = NSEvent.addLocalMonitorForEvents(matching: clicks) { event in
            outsideClick(event)
            return event
        }
        otherClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: outsideClick)
    }
}
