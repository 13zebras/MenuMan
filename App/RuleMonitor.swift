import AppKit
import IOKit.ps
import MenuManCore
import Observation

final class RuleMonitor {
    private let switches: MenuBarSwitches
    private let apps: MenuBarApps
    private var conditions = RuleConditions()
    private var frontChange: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var observation: Task<Void, Never>?
    private var front: NSKeyValueObservation?
    private var power: CFRunLoopSource?
    private var menus: [pid_t: Task<Void, Never>] = [:]
    private var open: [pid_t: String] = [:]
    private var launches: [pid_t: Date] = [:]

    init(switches: MenuBarSwitches, apps: MenuBarApps) {
        self.switches = switches
        self.apps = apps
    }

    func start() {
        stop()
        front = NSWorkspace.shared.observe(\.frontmostApplication) { [weak self] _, _ in
            Task { @MainActor in self?.frontChanged() }
        }
        power = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<RuleMonitor>.fromOpaque(context).takeUnretainedValue().powerChanged()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let power { CFRunLoopAddSource(CFRunLoopGetMain(), power, .commonModes) }
        conditions.power = currentPower()
        let app = NSWorkspace.shared.frontmostApplication
        if app != NSRunningApplication.current { conditions.frontmost = app?.bundleIdentifier }
        refresh(resuming: true)
        observation = Task {
            for await _ in Observations({ [switches, apps] in
                (switches.showRules, apps.running, apps.hasAccessibility) })
            {
                guard !Task.isCancelled else { return }
                refresh()
            }
        }
    }

    func stop() {
        observation?.cancel()
        observation = nil
        front = nil
        frontChange?.cancel()
        frontChange = nil
        expiry?.cancel()
        expiry = nil
        if let power { CFRunLoopSourceInvalidate(power) }
        power = nil
        for task in menus.values { task.cancel() }
        menus.removeAll()
        open.removeAll()
    }

    private func frontChanged() {
        let app = NSWorkspace.shared.frontmostApplication
        guard front != nil, app != NSRunningApplication.current else { return }
        let id = app?.bundleIdentifier
        frontChange?.cancel()
        frontChange = Task {
            // Ignore apps the user passes through while switching. A menu bar change takes about 0.6 s to settle.
            guard await (try? Task.sleep(for: .milliseconds(700))) != nil, !Task.isCancelled else { return }
            conditions.frontmost = id
            evaluate()
        }
    }

    private func currentPower() -> ShowRules.Power? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return nil }
        return switch source as String {
        case kIOPMACPowerKey: .external
        case kIOPMBatteryPowerKey, kIOPMUPSPowerKey: .battery
        default: nil
        }
    }

    private func powerChanged() {
        let source = currentPower()
        guard source != conditions.power else { return }
        conditions.power = source
        evaluate()
    }

    private func refresh(resuming: Bool = false) {
        let running = apps.running
        // Apps started outside Launch Services can lack a launch date. Count only launches we saw.
        var dates: [pid_t: Date] = [:]
        conditions.running = Dictionary(running.map { app in
            let date = app.launchDate ?? launches[app.processID] ?? (resuming ? .distantPast : .now)
            dates[app.processID] = date
            return (app.bundleID, date)
        }, uniquingKeysWith: max)
        launches = dates
        let watched = running.filter { apps.hasAccessibility && switches.showRules[$0.bundleID] != nil }
        let pids = Set(watched.map(\.processID))
        for pid in menus.keys where !pids.contains(pid) {
            menus.removeValue(forKey: pid)?.cancel()
            open[pid] = nil
        }
        for app in watched where menus[app.processID] == nil {
            menus[app.processID] = Task { await watchMenus(in: app) }
        }
        evaluate(resuming: resuming)
    }

    private func watchMenus(in app: RunningApp) async {
        // A newly launched app may refuse Accessibility notifications until it finishes starting up.
        for delay in [0, 250, 750, 1500, 3000] {
            guard await (try? Task.sleep(for: .milliseconds(delay))) != nil, !Task.isCancelled else { return }
            for await event in WorkspaceApps.menuEvents(in: app.processID) {
                guard !Task.isCancelled else { return }
                switch event {
                case .opened: open[app.processID] = app.bundleID
                case .closed: open[app.processID] = nil
                default: continue
                }
                evaluate()
            }
            // No `closed` can follow once the events end, and the icon would stay.
            guard !Task.isCancelled else { return }
            if open.removeValue(forKey: app.processID) != nil { evaluate() }
        }
    }

    private func evaluate(resuming: Bool = false) {
        conditions.openMenus = Set(open.values)
        let now = Date.now
        switches.updateRules(conditions, now: now, resuming: resuming)
        expiry?.cancel()
        if let end = conditions.nextExpiry(for: switches.showRules, now: now) {
            expiry = Task {
                let delay = max(0, end.timeIntervalSinceNow)
                guard await (try? Task.sleep(for: .seconds(delay))) != nil, !Task.isCancelled else { return }
                evaluate()
            }
        }
    }
}
