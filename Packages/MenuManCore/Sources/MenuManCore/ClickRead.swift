/// Runs the slow read that follows a click, and drops its answer when it is late.
@MainActor
public final class ClickRead {
    private var actions = 0
    private var isReading = false

    public init() {}

    /// Call for every press of a mouse button, every time the hidden bar is asked to open or close, and every change
    /// of the displays.
    /// - Returns: The number of this action, which `answer` takes for a press.
    @discardableResult
    public func noteAction() -> Int {
        actions += 1
        return actions
    }

    /// - Parameter action: What `noteAction` returned for the press. The task that asks may start after later actions.
    /// - Returns: What `read` answers. False, without a read, if an action came after the press, if the deadline has
    ///   passed, or if another read still runs. False if one of the first two happened during the read.
    public func answer(
        since action: Int, by deadline: ContinuousClock.Instant, read: @Sendable () async -> Bool,
    ) async -> Bool {
        // A read that never returns would get company from every further click.
        guard action == actions, ContinuousClock.now < deadline, !isReading else { return false }
        isReading = true
        defer { isReading = false }
        let answer = await read()
        return answer && action == actions && ContinuousClock.now < deadline
    }
}
