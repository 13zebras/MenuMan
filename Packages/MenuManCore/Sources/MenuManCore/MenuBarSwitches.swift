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

    /// The apps that the user has put in a group, and those from before MenuMan's first complete list. Nil until
    /// that list.
    public private(set) var sorted: Set<String>? {
        didSet { defaults.set(sorted?.sorted(), forKey: Keys.sorted) }
    }

    /// Why the switches don't match the lists, or nil if they do.
    public private(set) var problem: SwitchProblem?

    private(set) var picked: String?

    /// Switches MenuMan must turn back on, including failed requests to show an app. Survives a crash.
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
        static let sorted = "sortedApps"
        static let picked = "pickedApp"
    }

    @ObservationIgnored let store: any SwitchStore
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
        sorted = defaults.stringArray(forKey: Keys.sorted).map(Set.init)
    }

    public func group(of bundleID: String) -> Group {
        if hidden.contains(bundleID) { return .hidden }
        return alwaysHidden.contains(bundleID) ? .alwaysHidden : .visible
    }

    /// Puts an app in a group, and turns its switch on or off at once. An app that macOS doesn't track yet is hidden
    /// when its first icon appears.
    public func move(_ bundleID: String, to group: Group) {
        move(bundleID, to: group, before: [])
    }

    public func isWaitingToShow(_ bundleID: String) -> Bool {
        toTurnOn.contains(bundleID) && group(of: bundleID) == .visible
    }

    /// The drop offset is a gap in the displayed list, before removing the dragged row.
    public func dropInHidden(_ bundleID: String, at offset: Int, in rows: [MenuBarApp]) {
        guard (0 ... rows.count).contains(offset) else { return }
        if let index = rows.firstIndex(where: { $0.id == bundleID }) {
            guard offset != index, offset != index + 1 else { return }
            switchesChanged()
            guard hidden.contains(bundleID) else { return }
            placeInHidden(bundleID, before: rows[offset...])
        } else {
            move(bundleID, to: .hidden, before: rows[offset...])
        }
    }

    private func placeInHidden(_ bundleID: String, before following: ArraySlice<MenuBarApp>) {
        var order = hidden.filter { $0 != bundleID }
        // Deleted apps still have places in storage, and an outside switch change can remove a neighbor.
        let index = following.lazy.compactMap { order.firstIndex(of: $0.id) }.first
        order.insert(bundleID, at: index ?? order.endIndex)
        hidden = order
    }

    private func move(_ bundleID: String, to group: Group, before following: ArraySlice<MenuBarApp>) {
        sorted?.insert(bundleID)
        // An outside change may not be reported yet. The lists would undo it otherwise.
        switchesChanged()
        guard group != self.group(of: bundleID) || group == .visible else { return }
        if picked == bundleID { picked = nil }
        if group != .hidden { hidden.removeAll { $0 == bundleID } }
        alwaysHidden.removeAll { $0 == bundleID }
        switch group {
        case .visible: break
        case .hidden: placeInHidden(bundleID, before: following)
        case .alwaysHidden: alwaysHidden.append(bundleID)
        }
        // Also if it was off before MenuMan touched it: the user asks for it here.
        applyLists(turningOn: group == .visible ? [bundleID] : [])
        if group == .visible, problem == .writeFailed, isAllowed[bundleID] == false {
            toTurnOn.insert(bundleID)
        }
    }

    /// Replaces both lists at once, for an import. An app that leaves them is turned on, as a move to Visible does.
    public func setLists(hidden newHidden: [String], alwaysHidden newAlwaysHidden: [String]) {
        let listed = Set(newHidden + newAlwaysHidden)
        let removed = Set(hidden + alwaysHidden).subtracting(listed)
        // A pick belongs to the old lists. Its icon is hidden below, if the app is still in a list.
        picked = nil
        sorted?.formUnion(listed)
        hidden = newHidden
        alwaysHidden = newAlwaysHidden
        applyLists(turningOn: removed)
        if problem == .writeFailed {
            toTurnOn.formUnion(removed.filter { isAllowed[$0] == false })
        }
    }

    /// Takes these apps as sorted, so that only later ones are new. Does nothing after the first time.
    func startSorting(with bundleIDs: [String]) {
        if sorted == nil { sorted = Set(bundleIDs) }
    }

    /// Makes the switches match the lists, and starts to notice outside changes. For launch, after sleep, and after the
    /// folder grant is given.
    public func applyLists() {
        applyLists(turningOn: [])
    }

    /// The lists stay intact. On relaunch there's no active pick, so the lists hide the icon again.
    func showForPick(_ id: String) -> Bool {
        endPick()
        switchesChanged()
        guard group(of: id) == .hidden, isAllowed[id] == false, problem == nil else { return false }
        picked = id
        defaults.set(id, forKey: Keys.picked)
        defaults.synchronize()
        applyLists(turningOn: [id])
        guard problem == nil, isAllowed[id] == true, picked == id else {
            endPick()
            return false
        }
        return true
    }

    func endPick() {
        guard picked != nil else { return }
        switchesChanged()
        picked = nil
        applyLists()
        // A single failed write mustn't leave the icon on until the next launch.
        if problem == .writeFailed { applyLists() }
    }

    private func applyLists(turningOn bundleIDs: Set<String>) {
        store.watch { [weak self] in self?.switchesChanged() }
        update { apps in
            turnOn(bundleIDs, in: &apps)
            turnOffListed(in: &apps)
        }
        // Something else may have changed a switch during the update.
        if problem == nil { switchesChanged() }
    }

    /// Stops noticing outside changes until `applyLists()`. For sleep, so that the lists win after it.
    public func pause() {
        endPick()
        store.stopWatching()
    }

    /// Turns on every switch that MenuMan turned off, and keeps the lists for the next launch. For quitting.
    /// - Returns: False if that failed. `problem` says why.
    public func restore() -> Bool {
        endPick()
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
            if let picked, apps.isAllowed[picked] != true {
                // Respect an outside switch-off, even when we quit.
                if apps.isAllowed[picked] == false { toTurnOn.remove(picked) }
                self.picked = nil
            }
            // An app without an earlier record is new, not turned on by someone.
            hidden = hidden.filter { $0 == picked || isAllowed[$0] != false || apps.isAllowed[$0] != true }
            turnOffListed(in: &apps)
        }
    }

    private func turnOffListed(in apps: inout TrackedApps) {
        let listed = Set(hidden + alwaysHidden)
        turnOn(toTurnOn.subtracting(listed), in: &apps)
        let turnedOff = listed.filter { $0 != picked && apps.isAllowed[$0] == true }
        for bundleID in turnedOff {
            apps.setAllowed(false, for: bundleID)
        }
        // Saved before the switches change, so that a crash in between can't leave an app hidden for good.
        // A temporarily shown app may already have been off before MenuMan first hid it.
        let lastPick = defaults.string(forKey: Keys.picked)
        toTurnOn.formUnion(turnedOff.filter { $0 != lastPick })
        defaults.synchronize()
    }

    private func turnOn(_ bundleIDs: Set<String>, in apps: inout TrackedApps) {
        for bundleID in bundleIDs {
            apps.setAllowed(true, for: bundleID)
        }
    }

    /// Reads the switches, lets `change` edit them, and saves them if they differ.
    private func update(_ change: (inout TrackedApps) -> Void) {
        defer {
            if picked == nil, problem == nil { defaults.removeObject(forKey: Keys.picked) }
        }
        do {
            var apps = try TrackedApps(data: store.read())
            let before = apps.isAllowed
            change(&apps)
            isAllowed = before
            let wanted = apps.isAllowed
            guard wanted != before else {
                forgetTurnedOn(before)
                problem = nil
                return
            }
            let saved = Result { try store.write(apps.data()) }
            let now = try TrackedApps(data: store.read()).isAllowed
            forgetTurnedOn(now)
            let changed = wanted.filter { before[$0.key] != $0.value }
            // Another app that differs from `wanted` was changed by something else. `switchesChanged` handles it.
            isAllowed = wanted.merging(now.filter { changed[$0.key] != nil }) { $1 }
            try saved.get()
            guard changed.allSatisfy({ now[$0.key] == $0.value }) else { throw SwitchProblem.writeFailed }
            log.notice("Switches changed: \(changed, privacy: .public)")
            problem = nil
        } catch {
            let problem = error as? SwitchProblem ?? .writeFailed
            log.error("\(problem.localizedDescription, privacy: .public)")
            self.problem = problem
        }
    }

    /// Also after a failed write, so that MenuMan doesn't turn on an app later that it never turned off.
    private func forgetTurnedOn(_ isAllowed: [String: Bool]) {
        let lastPick = defaults.string(forKey: Keys.picked)
        toTurnOn = toTurnOn.filter { isAllowed[$0] != true || ($0 == lastPick && group(of: $0) != .visible) }
    }
}
