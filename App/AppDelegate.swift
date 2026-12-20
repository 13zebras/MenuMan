import AppKit
import MenuManCore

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
    private var terminationSignal: any DispatchSourceSignal?

    func applicationDidFinishLaunching(_: Notification) {
        quitNormallyOnTerminationSignal()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil,
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil,
        )
        switches.applyLists()
        apps.refresh()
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
