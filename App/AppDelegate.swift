import AppKit
import MenuManCore
import Observation
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let switches = MenuBarSwitches(
        store: ControlCenterStore(folder: URL.libraryDirectory.appending(
            path: "Group Containers/group.com.apple.controlcenter/Library/Preferences",
        )),
        defaults: .standard,
    )
    private(set) lazy var apps = MenuBarApps(
        switches: switches, source: WorkspaceApps(), ownBundleID: Bundle.main.bundleIdentifier,
    )
    private(set) lazy var permissions = Permissions(switches: switches, apps: apps)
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
        // macOS doesn't report a change of a permission. They change in System Settings. The user leaves it for another app,
        // or opens MenuMan's menu, which doesn't activate MenuMan.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkPermissions), name: NSWorkspace.didActivateApplicationNotification,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(checkPermissions), name: NSMenu.didBeginTrackingNotification, object: nil,
        )
        switches.applyLists()
        apps.refresh()
        openSetupForMissingPermissions()
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        // A second signal would open a second alert.
        terminationSignal?.cancel()
        if !switches.restore() {
            let alert = NSAlert()
            alert.messageText = "Some hidden apps stay hidden after \(MenuManApp.name) quits"
            alert.informativeText = """
            \(switches.problem?.localizedDescription ?? "")
            Turn them on in System Settings > Menu Bar > Menu Bar Controls, or open \(MenuManApp.name) again.
            """
            NSApplication.shared.activate()
            alert.runModal()
        }
        return .terminateNow
    }

    @objc private func willSleep() {
        switches.pause()
    }

    @objc private func didWake() {
        switches.applyLists()
        apps.refresh()
    }

    @objc private func checkPermissions() {
        permissions.check()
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
        setupChecks = Task {
            while !Task.isCancelled, window.isVisible {
                permissions.check()
                try? await Task.sleep(for: .seconds(1))
            }
        }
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
