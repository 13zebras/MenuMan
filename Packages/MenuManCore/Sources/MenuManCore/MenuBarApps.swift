import AppKit
import Observation
import os
import UniformTypeIdentifiers

public struct MenuBarApp: Identifiable, Equatable, Sendable {
    /// The bundle ID.
    public let id: String
    /// The bundle ID for an app that isn't installed.
    public let name: String
    /// Nil for an app in Hidden or Always Hidden that isn't on this Mac, such as one from an imported file.
    public let url: URL?
    /// A visible app can still be off, if it was turned off in System Settings. `MenuBarSwitches.isAllowed` tells.
    public let group: MenuBarSwitches.Group
    public let isRunning: Bool
    /// Whether it appeared after MenuMan's first complete list, and hasn't been sorted since.
    public let isNew: Bool
    /// Whether it runs in Hidden or Always Hidden, and macOS has no switch for it yet. An icon that it has stays
    /// until then.
    public let isWaitingForSwitch: Bool
    /// Set for one of Apple's own items, which is always listed.
    public let appleItem: AppleItem?

    public var isInstalled: Bool { url != nil || appleItem != nil }

    public var icon: NSImage {
        if let appleItem, let symbol = NSImage(systemSymbolName: appleItem.symbol, accessibilityDescription: nil) {
            return symbol
        }
        return url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

/// Lists the apps that have menu bar icons: those that macOS has a switch for, and those that Accessibility finds.
///
/// Of Apple's own items, it lists those in `AppleItem.all`. The apps that can't be hidden, such as MenuMan, are left
/// out.
@MainActor
@Observable
public final class MenuBarApps {
    /// False if MenuMan can't read the menu bar, so that apps may be missing from `all`.
    public private(set) var hasAccessibility: Bool
    /// Whether Little Snitch runs, but its own setting keeps its icon from Accessibility.
    public private(set) var littleSnitchIsUnreadable = false

    public private(set) var running: [RunningApp]
    private var withIcons: Set<String> = []
    public private(set) var pickMessage: String?
    @ObservationIgnored private(set) var picking: Task<Void, Never>?
    @ObservationIgnored private var watchingPick: Task<Void, Never>?
    @ObservationIgnored private(set) var pickTimeout: Task<Void, Never>?
    @ObservationIgnored var sleepForPick: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    private enum Phase { case waiting, accepted, opened }
    private var phase = Phase.waiting
    private var barDismissed = false
    private enum OpenItem { case menu, window }
    /// What the picked app opened last, and hasn't closed as far as MenuMan knows.
    private var openItem: OpenItem?
    /// Set when the press is allowed. Until then, a bar that closes ends the pick.
    private var owner: pid_t?

    @ObservationIgnored private let switches: MenuBarSwitches
    @ObservationIgnored let source: any AppSource
    @ObservationIgnored private let ownBundleID: String?
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "apps")

    /// - Parameter launchTime: How long an app gets to show its icon after it launches.
    public init(
        switches: MenuBarSwitches, source: any AppSource, ownBundleID: String?, launchTime: Duration = .seconds(2),
    ) {
        self.switches = switches
        self.source = source
        self.ownBundleID = ownBundleID
        hasAccessibility = source.hasAccessibility
        running = source.running
        source.watch { [weak self] in
            guard let self else { return }
            running = self.source.running
            readIcons(after: launchTime)
        }
    }

    /// Sorted by name. An app in Hidden or Always Hidden is listed even if it isn't installed.
    public var all: [MenuBarApp] {
        let runningURLs = runningURLs
        return apps(in: bundleIDs(runningURLs), runningURLs: runningURLs).sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// Installed apps in the order of the Hidden list, even when they aren't running. For the hidden bar.
    public var hidden: [MenuBarApp] {
        hiddenList.filter(\.isInstalled)
    }

    /// The whole Hidden list in its order, with the apps that aren't installed. For Settings.
    public var hiddenList: [MenuBarApp] {
        apps(in: switches.hidden, runningURLs: runningURLs)
    }

    public func pick(
        _ app: MenuBarApp, beforeOpen: @escaping @MainActor () -> Void = {}, onOpen: @escaping @MainActor () -> Void,
    ) {
        cancelPick()
        let processes = running.filter { $0.bundleID == owner(of: app) }.map(\.processID)
        guard !processes.isEmpty else {
            pickMessage = "\(app.name) isn’t running."
            return
        }
        let access = source.hasAccessibility
        if access != hasAccessibility {
            hasAccessibility = access
            refresh()
        }
        guard access else {
            pickMessage = "Allow Accessibility access to open \(app.name)."
            return
        }
        guard switches.showForPick(app.id) else {
            pickMessage = "Couldn’t show \(app.name) in the menu bar."
            return
        }
        watchingPick = Task { await watchPick(app) }
        picking = Task {
            // Allow the menu bar animation to finish before hit testing the item.
            guard await (try? sleepForPick(.milliseconds(700))) != nil, !Task.isCancelled else { return }
            // Bound the whole attempt, including a hung process during discovery or observer setup.
            pickTimeout = Task {
                guard await (try? sleepForPick(.seconds(4))) != nil, !Task.isCancelled else { return }
                finishPick(app)
            }
            for await event in source.openIcon(in: processes, module: app.appleItem?.module == nil ? nil : app.id) {
                guard !Task.isCancelled else { return }
                handle(event, app: app, beforeOpen: beforeOpen, onOpen: onOpen)
            }
            guard !Task.isCancelled else { return }
            finishPick(app)
        }
    }

    private func handle(
        _ event: IconEvent, app: MenuBarApp, beforeOpen: @MainActor () -> Void, onOpen: @MainActor () -> Void,
    ) {
        switch event {
        case let .pressing(pid, allow):
            // The press waits for this answer, and its menu can be open before MenuMan hears of it. So the pick is
            // kept from here, and the bar lets go of the keyboard, in one step before the press.
            owner = pid
            // `watchPick` hears only later of a pick that has ended. Without an answer, the press isn't sent.
            guard isActive(app) else { return endLostPick(app) }
            beforeOpen()
            allow()
        case .accepted:
            phase = .accepted
            pickTimeout?.cancel()
            pickTimeout = Task { await allowManualClick() }
        case .opened, .openedWindow:
            openItem = if case .opened = event { .menu } else { .window }
            // Also what the user opens by hand: from here, only its closing ends the pick.
            pickTimeout?.cancel()
            phase = .opened
            // The press is over, so the icons of other apps may move again.
            switches.pickOpened()
            if !barDismissed { onOpen() }
        case .closed:
            cancelPick()
        }
    }

    /// The click on some icons opens nothing, as on one that only turns its app on and off. Such an icon stays for a
    /// while, so that the user can click it by hand.
    private func allowManualClick() async {
        guard await (try? sleepForPick(.seconds(12))) != nil, !Task.isCancelled else { return }
        cancelPick()
    }

    private func finishPick(_ app: MenuBarApp) {
        let failed = phase == .waiting && !barDismissed
        let found = owner != nil
        cancelPick()
        if failed {
            pickMessage = found ? "\(app.name) didn’t respond to the press."
                : "Couldn’t find \(app.name) in the menu bar."
        }
    }

    private func watchPick(_ app: MenuBarApp) async {
        for await active in Observations({ [self] in isActive(app) }) {
            guard !Task.isCancelled else { return }
            if !active { return endLostPick(app) }
        }
    }

    /// True while the app is still picked, MenuMan may still press, and the process with the icon still runs.
    private func isActive(_ app: MenuBarApp) -> Bool {
        switches.picked == app.id && hasAccessibility && running.contains {
            $0.bundleID == owner(of: app) && (owner == nil || owner == $0.processID)
        }
    }

    /// The bundle ID of the app that opens what a press on the item opens.
    private func owner(of app: MenuBarApp) -> String {
        app.appleItem?.module == nil ? app.id : AppleItem.controlCenter
    }

    private func endLostPick(_ app: MenuBarApp) {
        let pending = phase == .waiting && !barDismissed
        cancelPick()
        if pending { pickMessage = "Couldn’t open \(app.name)." }
    }

    /// From a pick until its menu has closed, the pick has failed, or the bar that started it has closed. A bar
    /// that opens later has its own time, also when the closing of that menu was never reported.
    public var isPicking: Bool { switches.picked != nil && !barDismissed }

    /// From just before the press on the picked app's icon until its menu has closed, or the press has failed. Not
    /// after a press that returned, until something opens: a menu holds its press, so its opening is heard first.
    public var pickedMenuMayBeOpen: Bool { phase != .accepted && owner != nil }

    /// True while Escape is for a picked menu, and not for the bar. A bar that opens later has its own Escape: a
    /// click that opens it closes a menu that is still open. Only the shortcut can open it beside that menu, and
    /// the bar then has the keyboard.
    ///
    /// Escape closes every menu, so the bar gets the next one. A window needn't close for it, and the bar that stays
    /// open beside it could then never be closed with Escape. So that Escape is the bar's.
    public func menuTakesEscape(barHasKeyboard: Bool) -> Bool {
        pickedMenuMayBeOpen && openItem != .window && (!barDismissed || barHasKeyboard)
    }

    public func barClosed() {
        barDismissed = true
        cancelPendingPick()
        pickMessage = nil
    }

    /// A click that opens or closes the bar has closed a picked menu that was still open, also when that closing is
    /// never reported. A window can stay open under the click, and the shortcut works beside a menu.
    public func barToggled(byClick: Bool) {
        if byClick, openItem == .menu { cancelPick() }
    }

    /// Ends a pick whose icon isn't pressed yet, as when the bar closes or opens another entry.
    /// After the press, the icon stays for its menu. Its closing, a timeout, or the app's exit then ends the pick.
    public func cancelPendingPick() {
        if phase == .waiting, owner == nil { cancelPick() }
    }

    public func cancelPick() {
        pickTimeout?.cancel()
        pickTimeout = nil
        watchingPick?.cancel()
        watchingPick = nil
        picking?.cancel()
        picking = nil
        switches.endPick()
        phase = .waiting
        barDismissed = false
        openItem = nil
        owner = nil
        pickMessage = nil
    }

    /// The name that Finder shows for an app. Finder can be set to show the extension.
    public static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func apps(in bundleIDs: some Sequence<String>, runningURLs: [String: URL]) -> [MenuBarApp] {
        let appleItems = source.appleItems
        return bundleIDs.compactMap { bundleID in
            let url = url(of: bundleID, runningURLs), group = switches.group(of: bundleID)
            let appleItem = appleItems.first { $0.id == bundleID }
            // Only a list keeps an app that isn't installed. The switch alone is what macOS keeps of a deleted app.
            guard canHide(bundleID), url != nil || group != .visible || appleItem != nil else { return nil }
            return MenuBarApp(
                id: bundleID,
                // A bundle ID keeps its ending, which can tell two apart.
                name: appleItem?.name ?? url.map(Self.displayName) ?? bundleID,
                url: url,
                group: group,
                // Control Center shows its modules.
                isRunning: runningURLs[appleItem?.module == nil ? bundleID : AppleItem.controlCenter] != nil,
                isNew: isNew(bundleID),
                isWaitingForSwitch: group != .visible && runningURLs[bundleID] != nil
                    && switches.hasNoSwitch(bundleID),
                appleItem: appleItem,
            )
        }
    }

    /// Whether MenuMan's icon shows its badge. Much cheaper than `all`: it looks up only the apps that aren't sorted.
    public var hasNewApps: Bool {
        let runningURLs = runningURLs
        return bundleIDs(runningURLs).contains { isNew($0) && url(of: $0, runningURLs) != nil }
    }

    private var runningURLs: [String: URL] {
        Dictionary(running.map { ($0.bundleID, $0.url) }) { first, _ in first }
    }

    private func bundleIDs(_ runningURLs: [String: URL]) -> Set<String> {
        Set(switches.isAllowed.keys)
            .union(switches.hidden).union(switches.alwaysHidden)
            .union(withIcons.filter { runningURLs[$0] != nil })
            .union(source.appleItems.map(\.id))
            .filter(canHide)
    }

    /// Nil for a deleted app. macOS keeps its switch for a while.
    private func url(of bundleID: String, _ runningURLs: [String: URL]) -> URL? {
        runningURLs[bundleID] ?? source.url(of: bundleID)
    }

    private func isNew(_ bundleID: String) -> Bool {
        // Apple's items were always there.
        switches.sorted?.contains(bundleID) == false && switches.group(of: bundleID) == .visible
            && !source.appleItems.contains { $0.id == bundleID }
    }

    /// Reads the menu bar again. For launch, and after a permission is given: call `MenuBarSwitches.applyLists()`
    /// first.
    public func refresh() {
        readIcons(after: .zero)
    }

    private func readIcons(after delay: Duration) {
        reading?.cancel()
        reading = Task {
            guard await (try? Task.sleep(for: delay)) != nil, !Task.isCancelled else { return }
            hasAccessibility = source.hasAccessibility
            // Apple's items have a switch, or can't be hidden.
            let readable = running.filter { $0.bundleID != ownBundleID && !$0.bundleID.hasPrefix("com.apple.") }
            let found = hasAccessibility ? await source.withIcons(readable) : []
            guard !Task.isCancelled else { return }
            withIcons = found
            // Any of its processes can own the icon.
            let littleSnitch = readable.map(\.bundleID).filter { $0.hasPrefix("at.obdev.littlesnitch") }
            littleSnitchIsUnreadable = hasAccessibility && !littleSnitch.isEmpty && found.isDisjoint(with: littleSnitch)

            // On MenuMan's first launch, no app is new. An incomplete list would make the rest look new later.
            if hasAccessibility, switches.problem != .noAccess, switches.problem != .unreadable {
                switches.startSorting(with: all.map(\.id))
            }
            let apps = all
            let bundleIDs = apps.map(\.id), new = apps.filter(\.isNew).map(\.id)
            log.notice("""
            Menu bar apps: \(LogDetail.text(bundleIDs), privacy: .public), \
            new: \(LogDetail.text(new), privacy: .public), \
            read with Accessibility: \(LogDetail.text(found), privacy: .public), access: \(self.hasAccessibility)
            """)
            // It tells that the user runs Little Snitch.
            if LogDetail.namesApps { log.notice("Little Snitch is unreadable: \(self.littleSnitchIsUnreadable)") }
        }
    }
}

private extension MenuBarApps {
    func canHide(_ bundleID: String) -> Bool {
        MenuBarSwitches.canHide(bundleID, ownBundleID: ownBundleID)
    }
}
