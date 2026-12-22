import Foundation

/// Knows which apps have a menu open, for the rules.
@MainActor
public final class MenuWatcher {
    private(set) var tasks: [pid_t: Task<Void, Never>] = [:]
    private var open: [pid_t: String] = [:]
    private let events: @MainActor (pid_t) -> AsyncStream<IconEvent>
    private let delays: [Duration]
    private let onChange: @MainActor () -> Void

    /// The bundle IDs of the watched apps with an open menu.
    public var openMenus: Set<String> { Set(open.values) }

    /// - Parameter delays: The wait before each attempt to watch an app.
    public init(
        events: @escaping @MainActor (pid_t) -> AsyncStream<IconEvent> = WorkspaceApps.menuEvents,
        delays: [Duration] = [0, 250, 750, 1500, 3000].map { .milliseconds($0) },
        onChange: @escaping @MainActor () -> Void,
    ) {
        self.events = events
        self.delays = delays
        self.onChange = onChange
    }

    /// Watches these apps, and no others. An app that used up its attempts gets new ones at the next call.
    public func watch(_ apps: [RunningApp]) {
        let pids = Set(apps.map(\.processID))
        for pid in tasks.keys where !pids.contains(pid) {
            tasks.removeValue(forKey: pid)?.cancel()
            open[pid] = nil
        }
        for app in apps where tasks[app.processID] == nil {
            tasks[app.processID] = Task { await watch(app) }
        }
    }

    private func watch(_ app: RunningApp) async {
        // A newly launched app may refuse Accessibility notifications until it finishes starting up.
        for delay in delays {
            guard await (try? Task.sleep(for: delay)) != nil, !Task.isCancelled else { return }
            for await event in events(app.processID) {
                guard !Task.isCancelled else { return }
                switch event {
                case .opened: open[app.processID] = app.bundleID
                case .closed: open[app.processID] = nil
                default: continue
                }
                onChange()
            }
            // No `closed` can follow once the events end, and the icon would stay.
            guard !Task.isCancelled else { return }
            if open.removeValue(forKey: app.processID) != nil { onChange() }
        }
        // A task that stayed here would keep the app from ever being watched again.
        tasks[app.processID] = nil
    }
}
