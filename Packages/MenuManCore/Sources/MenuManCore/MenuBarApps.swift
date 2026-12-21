import AppKit
import Observation
import os

public struct MenuBarApp: Identifiable, Equatable, Sendable {
    /// The bundle ID.
    public let id: String
    public let name: String
    public let url: URL
    /// A visible app can still be off, if it was turned off in System Settings. `MenuBarSwitches.isAllowed` tells.
    public let group: MenuBarSwitches.Group
    public let isRunning: Bool
    /// Whether it appeared after MenuMan's first complete list, and hasn't been sorted since.
    public let isNew: Bool

    public var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
}

/// Lists the apps that have menu bar icons: those that macOS has a switch for, and those that Accessibility finds.
///
/// Apple's own items without a switch are left out, and so is MenuMan.
@MainActor
@Observable
public final class MenuBarApps {
    /// False if MenuMan can't read the menu bar, so that apps may be missing from `all`.
    public private(set) var hasAccessibility: Bool
    /// Whether Little Snitch runs, but its own setting keeps its icon from Accessibility.
    public private(set) var littleSnitchIsUnreadable = false

    private var running: [RunningApp]
    private var withIcons: Set<String> = []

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

    /// Sorted by name.
    public var all: [MenuBarApp] {
        let runningURLs = runningURLs
        return apps(in: bundleIDs(runningURLs), runningURLs: runningURLs).sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// Installed apps in the order of the Hidden list, even when they aren't running.
    public var hidden: [MenuBarApp] {
        apps(in: switches.hidden, runningURLs: runningURLs)
    }

    private func apps(in bundleIDs: some Sequence<String>, runningURLs: [String: URL]) -> [MenuBarApp] {
        bundleIDs.compactMap { bundleID in
            guard bundleID != ownBundleID, let url = url(of: bundleID, runningURLs) else { return nil }
            let name = FileManager.default.displayName(atPath: url.path)
            return MenuBarApp(
                id: bundleID,
                // Finder can be set to show the extension.
                name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                url: url,
                group: switches.group(of: bundleID),
                isRunning: runningURLs[bundleID] != nil,
                isNew: isNew(bundleID),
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
            .filter { $0 != ownBundleID }
    }

    /// Nil for a deleted app. macOS keeps its switch for a while.
    private func url(of bundleID: String, _ runningURLs: [String: URL]) -> URL? {
        runningURLs[bundleID] ?? source.url(of: bundleID)
    }

    private func isNew(_ bundleID: String) -> Bool {
        switches.sorted?.contains(bundleID) == false && switches.group(of: bundleID) == .visible
    }

    /// Reads the menu bar again. For launch, and after a permission is given: call `MenuBarSwitches.applyLists()`
    /// first.
    public func refresh() {
        readIcons(after: .zero)
    }

    private func readIcons(after delay: Duration) {
        reading?.cancel()
        reading = Task {
            guard await (try? Task.sleep(for: delay)) != nil else { return }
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
            Menu bar apps: \(bundleIDs, privacy: .public), new: \(new, privacy: .public), \
            read with Accessibility: \(found, privacy: .public), access: \(self.hasAccessibility), \
            Little Snitch is unreadable: \(self.littleSnitchIsUnreadable)
            """)
        }
    }
}
