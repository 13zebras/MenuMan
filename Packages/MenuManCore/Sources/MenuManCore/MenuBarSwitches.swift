import Foundation
import Observation
import os

/// Hides and shows apps in the menu bar, through their "Allow in Menu Bar" switches.
@MainActor
@Observable
public final class MenuBarSwitches {
    /// Whether each app's switch is on, by bundle ID. Holds every app that macOS tracks.
    public internal(set) var isAllowed: [String: Bool] = [:]
    /// Bundle IDs, in the order of the hidden bar.
    public internal(set) var hidden: [String] {
        didSet {
            guard hidden != oldValue else { return }
            defaults.set(hidden, forKey: Keys.hidden)
            for id in Set(oldValue).subtracting(hidden) {
                if showRules[id] != nil { showRules[id] = nil }
                matches[id] = nil
                dismissed.remove(id)
            }
        }
    }

    public private(set) var alwaysHidden: [String] {
        didSet { defaults.set(alwaysHidden, forKey: Keys.alwaysHidden) }
    }

    /// The apps that the user has put in a group, and those from before MenuMan's first complete list. Nil until
    /// that list.
    public private(set) var sorted: Set<String>? {
        didSet { defaults.set(sorted?.sorted(), forKey: Keys.sorted) }
    }

    /// A background refresh can fix the switches without retrying a toggle that rolled back.
    public var problem: SwitchProblem? {
        let paths = Set(iconsStayed.flatMap { checkedLocations[$0] ?? [] }).sorted()
        return switchProblem ?? (!iconsStayed.isEmpty ? .notApplied(
            iconsStayed.sorted().map(Self.name),
            recordedPaths: paths,
        )
            : !iconsUnknown.isEmpty ? .notVerified(iconsUnknown.sorted().map(Self.name)) : nil)
    }

    /// A problem that makes what MenuMan knows of the switches unreliable.
    var switchProblem: SwitchProblem? { updateProblem ?? (failedToggle || modulesFailed ? .writeFailed : nil) }

    /// The apps whose icon stayed in the menu bar after their switch went off.
    var iconsStayed: Set<String> = []
    /// The apps whose icon Accessibility couldn't read by the deadline, after their switch went off.
    var iconsUnknown: Set<String> = []
    /// The recorded executable paths once the app's locations have been checked for this switch-off.
    var checkedLocations: [String: [String]] = [:]
    /// The apps whose switch was off at the last read. An icon is checked when its switch goes off.
    @ObservationIgnored var knownOff: Set<String> = []
    /// An app can join either hidden list with its switch already off.
    @ObservationIgnored var knownManagedOff: Set<String> = []
    /// The icons still to leave the menu bar, each by when. A new turn replaces a check, whose read is then too old.
    @ObservationIgnored var toLeave: [String: PendingIconCheck] = [:]
    struct PendingIconCheck {
        let deadline: ContinuousClock.Instant
        let turn: Int
        let repaired: Bool
    }

    @ObservationIgnored var iconTurn = 0
    @ObservationIgnored var iconCheck: Task<Void, Never>?
    /// How often the icons are read, and how long one may take to leave.
    @ObservationIgnored var iconTiming = (every: Duration.milliseconds(500), limit: Duration.milliseconds(2500))
    /// For the deadlines of the icons. Tests set the time.
    @ObservationIgnored var now: () -> ContinuousClock.Instant = { .now }
    var updateProblem: SwitchProblem?
    /// Whether Control Center's setting for a module couldn't be read or written at the last attempt.
    var modulesFailed = false
    /// Whether the last update failed at a write. Without access, `updateProblem` doesn't say so.
    var writeFailed = false
    var failedToggle = false
    /// Set while the switches can differ from the lists for a reason that is no decision of the user: after sleep, a
    /// toggle that rolled back, and a write with an unknown result. Until a read shows the lists applied, they win.
    var listsWin = false
    /// The switches as read after a write that left them unlike the lists. While the lists win, a report of the same
    /// switches is no reason to write again: that would never end.
    var stuck: [String: Bool]?
    /// Whether the last write worked, but the read that checks it failed. `isAllowed` then holds what was written.
    var unchecked = false

    var picked: String?
    /// From a pick until its menu is open. Until the press is over, the other icons keep their places.
    var pressIsPending = false
    public internal(set) var isShowingEverything = false

    public internal(set) var showRules: [String: ShowRules] {
        didSet {
            defaults.set(showRules.isEmpty ? nil : try? JSONEncoder().encode(showRules), forKey: Keys.rules)
        }
    }

    @ObservationIgnored var conditions = RuleConditions()
    var matches: [String: ShowReason] = [:]
    var dismissed: Set<String> = []

    /// Pending moves to Visible survive a quit, even for apps MenuMan never hid.
    var waitingToShow: Set<String> {
        didSet {
            guard waitingToShow != oldValue else { return }
            defaults.set(waitingToShow.sorted(), forKey: Keys.waitingToShow)
        }
    }

    /// Switches MenuMan turned off and must restore, even after a crash.
    var toTurnOn: Set<String> {
        didSet {
            guard toTurnOn != oldValue else { return }
            defaults.set(toTurnOn.sorted(), forKey: Keys.toTurnOn)
        }
    }

    /// Switches temporarily turned on for apps that were off before MenuMan touched them.
    var toTurnOff: Set<String> {
        didSet {
            guard toTurnOff != oldValue else { return }
            defaults.set(toTurnOff.sorted(), forKey: Keys.toTurnOff)
        }
    }

    /// The records that MenuMan added for Apple's apps, and must remove again, even after a crash.
    @ObservationIgnored var added: Set<String> {
        didSet { defaults.set(added.sorted(), forKey: Keys.added) }
    }

    /// The listed Apple apps that had a record before MenuMan added one. If that record is lost, MenuMan adds one in
    /// its place, but never removes it: the first one may be back by then.
    @ObservationIgnored var found: Set<String> {
        didSet {
            guard found != oldValue else { return }
            defaults.set(found.sorted(), forKey: Keys.found)
        }
    }

    /// A module's old Control Center setting, by item ID: empty if it had none. Restored even after a crash.
    @ObservationIgnored var moduleValues: [String: [Any]] {
        didSet { defaults.set(moduleValues, forKey: Keys.moduleValues) }
    }

    /// Each listed module's setting as MenuMan last left it. Another one is an outside change. Not known after a
    /// launch or a sleep: the lists win then.
    @ObservationIgnored var knownModules: [String: [Any]] = [:]

    @ObservationIgnored let store: any SwitchStore
    /// Nil if Control Center's modules can't be hidden, as in most tests.
    @ObservationIgnored let modules: any ModuleStore?
    /// Nil if the icons aren't checked, as in most tests.
    @ObservationIgnored let icons: any IconCheck?
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let ownBundleID: String?
    @ObservationIgnored let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "switches",
    )

    /// - Parameter ownBundleID: MenuMan's, which can't be hidden.
    public init(
        store: any SwitchStore, defaults: UserDefaults, ownBundleID: String? = nil, modules: any ModuleStore? = nil,
        icons: any IconCheck? = nil,
    ) {
        self.store = store
        self.modules = modules
        self.icons = icons
        self.defaults = defaults
        added = Set(defaults.stringArray(forKey: Keys.added) ?? [])
        found = Set(defaults.stringArray(forKey: Keys.found) ?? [])
        moduleValues = defaults.dictionary(forKey: Keys.moduleValues) as? [String: [Any]] ?? [:]
        self.ownBundleID = ownBundleID
        // A saved list can hold what Settings and an import refuse.
        let saved = { (defaults.stringArray(forKey: $0) ?? []).filter { Self.canHide($0, ownBundleID: ownBundleID) } }
        let ids = saved(Keys.hidden)
        hidden = ids
        alwaysHidden = saved(Keys.alwaysHidden)
        toTurnOn = Set(defaults.stringArray(forKey: Keys.toTurnOn) ?? [])
        toTurnOff = Set(defaults.stringArray(forKey: Keys.toTurnOff) ?? [])
        waitingToShow = Set(defaults.stringArray(forKey: Keys.waitingToShow) ?? [])
        let data = defaults.data(forKey: Keys.rules) ?? Data()
        showRules = Self.supported(
            (try? JSONDecoder().decode([String: ShowRules].self, from: data)) ?? [:],
            hidden: ids,
        )
        sorted = defaults.stringArray(forKey: Keys.sorted).map(Set.init)
    }

    /// Puts an app in a group, and turns its switch on or off at once. An app that macOS doesn't track yet is hidden
    /// when its first icon appears.
    public func move(_ bundleID: String, to group: Group) {
        move(bundleID, to: group, before: [])
    }

    public func isWaitingToShow(_ bundleID: String) -> Bool {
        group(of: bundleID) == .visible && (waitingToShow.contains(bundleID) || toTurnOn.contains(bundleID))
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
}

extension MenuBarSwitches {
    private func placeInHidden(_ bundleID: String, before following: ArraySlice<MenuBarApp>) {
        var order = hidden.filter { $0 != bundleID }
        // Deleted apps still have places in storage, and an outside switch change can remove a neighbor.
        let index = following.lazy.compactMap { order.firstIndex(of: $0.id) }.first
        order.insert(bundleID, at: index ?? order.endIndex)
        hidden = order
    }

    private func move(_ bundleID: String, to group: Group, before following: ArraySlice<MenuBarApp>) {
        guard group == .visible || canHide(bundleID) else { return }
        sorted?.insert(bundleID)
        if group != .visible { waitingToShow.remove(bundleID) }
        // An outside change may not be reported yet. The lists would undo it otherwise.
        switchesChanged()
        guard group != self.group(of: bundleID) || group == .visible else { return }
        failedToggle = false
        if picked == bundleID { clearPick() }
        if group != .hidden { hidden.removeAll { $0 == bundleID } }
        alwaysHidden.removeAll { $0 == bundleID }
        switch group {
        case .visible: break
        case .hidden: placeInHidden(bundleID, before: following)
        case .alwaysHidden: alwaysHidden.append(bundleID)
        }
        // Also if it was off before MenuMan touched it: the user asks for it here.
        showOrWait(group == .visible ? [bundleID] : [])
    }

    /// Queue before applying the lists because the last switch values may be stale.
    private func showOrWait(_ bundleIDs: Set<String>) {
        waitingToShow.formUnion(bundleIDs)
        applyWithRetry()
    }

    /// Takes these apps as sorted, so that only later ones are new. Does nothing after the first time.
    func startSorting(with bundleIDs: [String]) {
        if sorted == nil { sorted = Set(bundleIDs) }
    }

    /// Applies the lists and watches for outside changes after launch, wake, or new access to the folder.
    public func applyLists() {
        store.watch { [weak self] in self?.switchesChanged() }
        modules?.watch { [weak self] in self?.switchesChanged() }
        update { apps in try applyVisibility(in: &apps) }
        applyModules()
        // Something else may have changed a switch during the update.
        if updateProblem == nil { switchesChanged() }
    }

    /// Takes in a switch change that macOS hasn't saved to the file yet. For when the Settings window opens.
    public func refresh() {
        if updateProblem == nil { switchesChanged() }
    }

    /// Undoes MenuMan's switch changes, and keeps the lists for the next launch. For quitting. Tries twice.
    /// - Returns: False if that failed. `problem` says why.
    public func restore() -> Bool {
        // No need to hide a picked app first. Its original switch is already recorded.
        failedToggle = false
        isShowingEverything = false
        matches.removeAll()
        picked = nil
        iconCheck?.cancel()
        // Otherwise the change made here would hide the apps again.
        store.stopWatching()
        modules?.stopWatching()
        toTurnOff = toTurnOff.filter { group(of: $0) != .visible }
        var restored = true
        if !toTurnOn.isEmpty || !toTurnOff.isEmpty || !added.isEmpty {
            restored = restoreSwitches() || restoreSwitches()
        }
        // Also after switches that couldn't be restored: each store gets back what it can.
        modulesFailed = !(applyModules(hiding: []) || applyModules(hiding: []))
        return restored && !modulesFailed
    }

    private func restoreSwitches() -> Bool {
        update { apps in
            for id in toTurnOn { apps.setAllowed(true, for: id) }
            for id in toTurnOff { apps.setAllowed(false, for: id) }
            for id in added { apps.remove(id) }
        }
        return updateProblem == nil
    }

    /// Takes in what something else did to the switches and the modules, and applies the lists to the rest.
    func switchesChanged() {
        let modulesChanged = takeOutsideModuleChanges()
        // Most likely MenuMan's own change. Trying again after a write that had no effect would never end.
        if !modulesChanged, updateProblem == nil || updateProblem == .writeFailed,
           let current = try? TrackedApps(data: store.read()).isAllowed, current == (listsWin ? stuck : isAllowed)
        { return }
        update { apps in
            if !listsWin { takeOutsideChanges(from: apps.isAllowed) }
            try applyVisibility(in: &apps)
        }
        applyModules()
    }

    func takeOutsideChanges(from current: [String: Bool]) {
        // Ending a pick can make a deferred rule mask an outside switch-on. New records don't count.
        hidden = hidden.filter { temporarilyShown($0) || isAllowed[$0] != false || current[$0] != true }
        // Before the write of a pick, its switch is still off.
        if let picked, isAllowed[picked] == true, current[picked] != true {
            // Respect an outside switch-off, even when we quit.
            if current[picked] == false { toTurnOn.remove(picked) }
            clearPick()
        }
    }

    private func applyVisibility(in apps: inout TrackedApps) throws {
        let recorded = (toTurnOn, toTurnOff, added)
        // The last check before a switch goes off, however the app got into a list.
        let listed = Set(hidden + alwaysHidden).filter(canHide)
        for id in toTurnOn.union(waitingToShow).subtracting(listed) {
            apps.setAllowed(true, for: id)
        }
        updateRecords(in: &apps, hiding: listed)
        let current = apps.isAllowed
        for id in listed {
            guard let allowed = current[id] else { continue }
            // A switch-off in System Settings dismisses the whole reveal until the last matching rule ends. While
            // the lists win, the user didn't do it.
            if !listsWin, !allowed, isAllowed[id] == true, matches[id] != nil { dismissed.insert(id) }
            let show = temporarilyShown(id)
            guard show != allowed else { continue }
            if show {
                if !toTurnOn.contains(id) { toTurnOff.insert(id) }
            } else if !toTurnOff.contains(id) {
                toTurnOn.insert(id)
            }
            apps.setAllowed(show, for: id)
        }
        // Save before the switches change, so a crash can't lose the original state.
        guard defaults.synchronize() || recorded == (toTurnOn, toTurnOff, added) else {
            // What is not saved must not look saved to a later attempt.
            (toTurnOn, toTurnOff, added) = recorded
            throw SwitchProblem.writeFailed
        }
    }
}

public extension MenuBarSwitches {
    /// Replaces both lists at once, for an import. An app that leaves them is turned on, as a move to Visible does.
    func setLists(
        hidden newHidden: [String], alwaysHidden newAlwaysHidden: [String], rules: [String: ShowRules] = [:],
    ) {
        let newHidden = newHidden.filter(canHide), newAlwaysHidden = newAlwaysHidden.filter(canHide)
        let listed = Set(newHidden + newAlwaysHidden)
        let removed = Set(hidden + alwaysHidden).subtracting(listed)
        failedToggle = false
        sorted?.formUnion(listed)
        waitingToShow.subtract(listed)
        hidden = newHidden
        alwaysHidden = newAlwaysHidden
        showRules = Self.supported(rules, hidden: hidden)
        clearPick()
        showOrWait(removed)
    }
}
