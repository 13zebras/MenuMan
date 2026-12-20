import Foundation
import Observation
import os

/// Hides and shows apps in the menu bar, through their "Allow in Menu Bar" switches.
@MainActor
@Observable
public final class MenuBarSwitches {
    public enum Group: CaseIterable, Sendable {
        case visible, hidden, alwaysHidden
    }

    /// Whether each app's switch is on, by bundle ID. Holds every app that macOS tracks.
    public private(set) var isAllowed: [String: Bool] = [:]
    /// Bundle IDs, in the order of the hidden bar.
    public private(set) var hidden: [String] {
        didSet { defaults.set(hidden, forKey: Keys.hidden) }
    }

    public private(set) var alwaysHidden: [String] {
        didSet { defaults.set(alwaysHidden, forKey: Keys.alwaysHidden) }
    }

    /// Why the switches don't match the lists, or nil if they do.
    public private(set) var problem: SwitchProblem?

    /// The apps whose switch MenuMan turned off, and turns back on. Saved, so that it survives a crash.
    private var toTurnOn: Set<String> {
        didSet {
            guard toTurnOn != oldValue else { return }
            defaults.set(toTurnOn.sorted(), forKey: Keys.toTurnOn)
        }
    }

    private enum Keys {
        static let hidden = "hiddenApps"
        static let alwaysHidden = "alwaysHiddenApps"
        static let toTurnOn = "appsToTurnOn"
    }

    @ObservationIgnored private let store: any SwitchStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "switches",
    )

    public init(store: any SwitchStore, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        hidden = defaults.stringArray(forKey: Keys.hidden) ?? []
        alwaysHidden = defaults.stringArray(forKey: Keys.alwaysHidden) ?? []
        toTurnOn = Set(defaults.stringArray(forKey: Keys.toTurnOn) ?? [])
    }

    public func group(of bundleID: String) -> Group {
        if hidden.contains(bundleID) { return .hidden }
        return alwaysHidden.contains(bundleID) ? .alwaysHidden : .visible
    }

    /// Puts an app in a group, and turns its switch on or off at once. An app that macOS doesn't track yet is hidden
    /// when its first icon appears.
    public func move(_ bundleID: String, to group: Group) {
        guard group != self.group(of: bundleID) || group == .visible else { return }
        hidden.removeAll { $0 == bundleID }
        alwaysHidden.removeAll { $0 == bundleID }
        switch group {
        // Also if it was off before MenuMan touched it: the user asks for it here.
        case .visible: toTurnOn.insert(bundleID)
        case .hidden: hidden.append(bundleID)
        case .alwaysHidden: alwaysHidden.append(bundleID)
        }
        applyLists()
    }

    /// Makes the switches match the lists, and starts to notice outside changes. For launch, after sleep, and after the
    /// folder grant is given.
    public func applyLists() {
        store.watch { [weak self] in self?.switchesChanged() }
        update { apps in turnOffListed(in: &apps) }
    }

    /// Turns on every switch that MenuMan turned off, and keeps the lists for the next launch. For quitting.
    /// - Returns: False if that failed. `problem` says why.
    public func restore() -> Bool {
        // Otherwise the change made here would hide the apps again.
        store.stopWatching()
        guard !toTurnOn.isEmpty else { return true }
        update { apps in turnOn(toTurnOn, in: &apps) }
        return problem == nil
    }

    private func switchesChanged() {
        // Most likely MenuMan's own change. Trying again after a write that had no effect would never end.
        if problem == nil || problem == .writeFailed,
           let current = try? TrackedApps(data: store.read()).isAllowed, current == isAllowed { return }
        update { apps in
            // An app without an earlier record is new, not turned on by someone.
            hidden = hidden.filter { isAllowed[$0] != false || apps.isAllowed[$0] != true }
            turnOffListed(in: &apps)
        }
    }

    private func turnOffListed(in apps: inout TrackedApps) {
        let listed = Set(hidden + alwaysHidden)
        turnOn(toTurnOn.subtracting(listed), in: &apps)
        let turnedOff = listed.filter { apps.isAllowed[$0] == true }
        for bundleID in turnedOff {
            apps.setAllowed(false, for: bundleID)
        }
        // Saved before the switches change, so that a crash in between can't leave an app hidden for good.
        toTurnOn.formUnion(turnedOff)
        defaults.synchronize()
    }

    private func turnOn(_ bundleIDs: Set<String>, in apps: inout TrackedApps) {
        for bundleID in bundleIDs {
            apps.setAllowed(true, for: bundleID)
        }
    }

    /// Reads the switches, lets `change` edit them, and saves them if they differ.
    private func update(_ change: (inout TrackedApps) -> Void) {
        do {
            var apps = try TrackedApps(data: store.read())
            let before = apps.isAllowed
            change(&apps)
            isAllowed = before
            let wanted = apps.isAllowed
            if wanted != before {
                try store.write(apps.data())
                isAllowed = try TrackedApps(data: store.read()).isAllowed
                let changed = wanted.filter { before[$0.key] != $0.value }
                guard changed.allSatisfy({ isAllowed[$0.key] == $0.value }) else { throw SwitchProblem.writeFailed }
                log.notice("Switches changed: \(changed, privacy: .public)")
            }
            toTurnOn = toTurnOn.filter { isAllowed[$0] != true }
            problem = nil
        } catch {
            let problem = error as? SwitchProblem ?? .writeFailed
            log.error("\(problem.localizedDescription, privacy: .public)")
            self.problem = problem
        }
    }
}
