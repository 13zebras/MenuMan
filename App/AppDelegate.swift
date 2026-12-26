import AppKit
import MenuManCore
import Observation
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let switches = MenuBarSwitches(
        store: ControlCenterStore(folder: URL.libraryDirectory.appending(
            path: "Group Containers/group.com.apple.controlcenter/Library/Preferences",
        )),
        defaults: .standard, ownBundleID: Bundle.main.bundleIdentifier, modules: ControlCenterModules(),
        icons: WorkspaceApps(),
    )
    private(set) lazy var apps = MenuBarApps(
        switches: switches, source: WorkspaceApps(), ownBundleID: Bundle.main.bundleIdentifier,
    )
    private(set) lazy var permissions = Permissions(switches: switches, apps: apps)
    let preferences = Preferences(defaults: .standard)
    let loginItem = LoginItem(service: SMAppService.mainApp, defaults: .standard)
    private(set) lazy var hiddenBarShortcut = GlobalShortcut { [weak self] in self?.openHiddenBar() }
    private(set) lazy var showEverythingShortcut = GlobalShortcut { [switches] in
        switches.setShowingEverything(!switches.isShowingEverything)
    }

    private lazy var ruleMonitor = RuleMonitor(switches: switches, apps: apps)
    private var menuBarItem: MenuBarItem?
    let hiddenBar = HiddenBar()
    private var emptyMenuBarClicks: EmptyMenuBarClicks?
    private var setupWindow: NSWindow?
    private var setupChecks: Task<Void, Never>?
    private var terminationSignal: any DispatchSourceSignal?

    func applicationDidFinishLaunching(_: Notification) {
        quitNormallyOnTerminationSignal()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil,
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil,
        )
        // macOS doesn't report a change of a permission. They change in System Settings. The user leaves it for another
        // app, or opens MenuMan's menu, which doesn't activate MenuMan.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkPermissions), name: NSWorkspace.didActivateApplicationNotification,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(checkPermissions), name: NSMenu.didBeginTrackingNotification, object: nil,
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            hiddenBar, selector: #selector(HiddenBar.closeIfLeftBehind),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil,
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil,
        )
        showMenuBarItem()
        #if DEBUG
            DistributedNotificationCenter.default().addObserver(
                forName: .init("com.13zebras.MenuMan.dev.clickIcon"), object: nil, queue: .main,
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuBarItem?.postRealClick() }
            }
        #endif
        emptyMenuBarClicks = EmptyMenuBarClicks(
            barIsOpen: { [hiddenBar] in hiddenBar.isVisible },
            onPress: { [hiddenBar] in hiddenBar.forgetDismissal(before: $0) },
            onClick: { [weak self] screen, place, click in
                self?.toggleHiddenBar(on: screen, centeredAt: place, click: click)
            },
        )
        hiddenBarShortcut.start(with: preferences.hiddenBarShortcut)
        showEverythingShortcut.start(with: preferences.showEverythingShortcut)
        ruleMonitor.start()
        apps.refresh()
        openSetupForMissingPermissions()
        loginItem.setUp()
    }

    private func showMenuBarItem() {
        let menu = NSHostingMenu(rootView: MenuContent(delegate: self))
        NotificationCenter.default.addObserver(
            hiddenBar, selector: #selector(HiddenBar.ownMenuOpened), name: NSMenu.didBeginTrackingNotification,
            object: menu,
        )
        NotificationCenter.default.addObserver(
            hiddenBar, selector: #selector(HiddenBar.ownMenuClosed), name: NSMenu.didEndTrackingNotification,
            object: menu,
        )
        let item = MenuBarItem(menu: menu) { [weak self] event in
            self?.openHiddenBar(event)
        }
        menuBarItem = item
        Task {
            let states = Observations { [preferences, permissions, apps, switches] in
                let warning = switches.problem?.localizedDescription
                    ?? (permissions.missing.isEmpty ? nil : "A permission is missing")
                return (preferences.icon, apps.hasNewApps, warning, switches.isShowingEverything)
            }
            for await (icon, newApps, warning, showingEverything) in states {
                item.show(icon, newApps: newApps, warning: warning, showingEverything: showingEverything)
            }
        }
    }

    /// - Parameter event: The click on MenuMan's icon. The shortcut has none.
    func openHiddenBar(_ event: NSEvent? = nil) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) else { return }
        // A copy of the status item on another display needn't share its window's coordinates.
        let frame = menuBarItem?.window?.frame
        let anchor = frame.flatMap { NSMouseInRect(pointer, $0, false) ? $0.midX : nil } ?? pointer.x
        toggleHiddenBar(on: screen, centeredAt: anchor, click: event)
    }

    /// - Parameter click: The click that asks for the bar. Without one, it was the shortcut, and the bar gets the
    ///   keyboard.
    func toggleHiddenBar(on screen: NSScreen, centeredAt anchorX: CGFloat, click: NSEvent? = nil) {
        // The shortcut is no press of a mouse button, and an empty click that still waits for its answer is older.
        emptyMenuBarClicks?.noteAction()
        // No menu opens here, so nothing else would notice a permission that was taken away.
        permissions.check()
        // Also for a click that closes the bar, or has closed it already.
        apps.barToggled(byClick: click != nil)
        if let click, hiddenBar.dismissedByClick(click) { return }
        if hiddenBar.isVisible {
            hiddenBar.close()
        } else {
            hiddenBar.show(
                on: screen, centeredAt: anchorX, apps: apps, preferences: preferences, keyboard: click == nil,
            )
        }
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        // Closing the bar can end a pick, so clear temporary reveals first.
        ruleMonitor.stop()
        #if DEBUG
            // `-failRestore YES` shows the alert below after a restore that worked, to test it.
            let restored = switches.restore() && !UserDefaults.standard.bool(forKey: "failRestore")
        #else
            let restored = switches.restore()
        #endif
        // An open bar holds Escape in every app, also under the alert below.
        hiddenBar.close()
        apps.cancelPick()
        // A second signal would open a second alert.
        terminationSignal?.cancel()
        if !restored {
            // In macOS 27.3 VM tests, macOS asked MenuMan to quit after the point of no return. Logout and restart
            // continued with the alert still open (13Z-1013).
            let alert = NSAlert()
            alert.messageText = "\(MenuManApp.name) couldn’t restore all menu bar switches"
            alert.informativeText = """
            \(switches.problem?.localizedDescription ?? "")
            Check them in System Settings > Menu Bar > Menu Bar Controls, or open \(MenuManApp.name) again.
            """
            NSApplication.shared.activate()
            alert.runModal()
        }
        return .terminateNow
    }

    @objc private func willSleep() {
        ruleMonitor.stop()
        apps.cancelPick()
        hiddenBar.close()
        switches.pause()
    }

    @objc private func displaysChanged() {
        hiddenBar.close()
        emptyMenuBarClicks?.noteAction()
    }

    @objc private func didWake() {
        ruleMonitor.start()
        apps.refresh()
    }

    @objc private func checkPermissions() {
        permissions.check()
    }

    /// Restarts macOS's menu bar processes when `cfprefsd` stops delivering switch updates to them.
    func restartMenuBar() {
        Task {
            await Task.detached {
                let process = Process()
                process.executableURL = URL(filePath: "/usr/bin/killall")
                process.arguments = ["MenuBarAgent", "ControlCenter"]
                try? process.run()
                process.waitUntilExit()
            }.value
            try? await Task.sleep(for: .milliseconds(1500))
            switches.retry()
            apps.refresh()
        }
    }

    /// At launch, and whenever one is taken away. Once the user closes the window, it stays closed until then.
    private func openSetupForMissingPermissions() {
        Task {
            var known: [Permission] = []
            for await missing in Observations({ [permissions] in permissions.missing }) {
                if !missing.allSatisfy(known.contains) { openSetup() }
                known = missing
            }
        }
    }

    func openSetup() {
        let window = setupWindow ?? {
            let content = NSHostingController(rootView: SetupView(permissions: permissions))
            let window = NSWindow(contentViewController: content)
            window.title = "Set Up \(MenuManApp.name)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            // The steps have to stay in view while the user follows them in System Settings.
            window.level = .floating
            // System Settings opens in the middle of the screen, so this goes to the top right.
            window.setContentSize(content.view.fittingSize)
            if let screen = NSScreen.main?.visibleFrame {
                window.setFrameTopLeftPoint(NSPoint(x: screen.maxX - window.frame.width - 20, y: screen.maxY - 20))
            }
            return window
        }()
        setupWindow = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()

        setupChecks?.cancel()
        setupChecks = Task { await permissions.checkUntilGranted { window.isVisible } }
    }

    /// `kill` and `pkill` would end the app without putting the hidden icons back.
    private func quitNormallyOnTerminationSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApplication.shared.terminate(nil) }
        source.resume()
        terminationSignal = source
    }
}
