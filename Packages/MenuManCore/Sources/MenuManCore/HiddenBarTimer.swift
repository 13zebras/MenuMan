/// Closes the hidden bar after its time.
@MainActor
public final class HiddenBarTimer {
    private(set) var task: Task<Void, Never>?
    /// The delay that `task` waits for.
    private var running: Duration?
    private let delay: () -> Duration?
    private let onEnd: () -> Void
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// - Parameter delay: How long the bar may stay open now, or nil while the time must not run.
    public init(delay: @escaping () -> Duration?, onEnd: @escaping () -> Void) {
        self.delay = delay
        self.onEnd = onEnd
    }

    /// Starts the whole time again. For what the user does in the bar.
    public func restart() {
        stop()
        guard let time = delay() else { return }
        running = time
        task = Task {
            // A sleep can end normally just before its task is cancelled.
            guard await (try? sleep(time)) != nil, !Task.isCancelled else { return }
            running = nil
            // The state can change without an update. The next update then starts the time again.
            if delay() != nil { onEnd() }
        }
    }

    /// Starts the time again only if the delay changed. For what the user doesn't do: an app that starts or quits
    /// brings the same list of the bar again.
    public func update() {
        if delay() != running { restart() }
    }

    public func stop() {
        task?.cancel()
        task = nil
        running = nil
    }
}
