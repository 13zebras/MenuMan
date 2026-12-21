/// Runs the slow read that follows a click, and drops its answer when it is late.
@MainActor
public final class ClickRead {
    private var actions = 0
    private var isReading = false

    public init() {}

    /// Call for every press of a mouse button, every time the hidden bar is asked to open or close, and every change
    /// of the displays.
    public func noteAction() {
        actions += 1
    }

    /// - Returns: What `read` answers. False if another read still runs, if the deadline has passed, or if an action
    ///   came during the read.
    public func answer(by deadline: ContinuousClock.Instant, read: @Sendable () async -> Bool) async -> Bool {
        // A read that never returns would get company from every further click.
        guard !isReading else { return false }
        isReading = true
        defer { isReading = false }
        let before = actions
        let answer = await read()
        return answer && before == actions && ContinuousClock.now < deadline
    }
}
