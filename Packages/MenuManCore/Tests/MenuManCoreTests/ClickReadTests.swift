import MenuManCore
import Testing

@MainActor
struct ClickReadTests {
    private let clicks = ClickRead()
    private let later = ContinuousClock.now + .seconds(60)

    /// Starts a read that waits until `release` gets a value.
    private func heldRead() async -> (answer: Task<Bool, Never>, release: AsyncStream<Void>.Continuation) {
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let click = clicks.noteAction()
        let answer = Task { [clicks, later] in
            await clicks.answer(since: click, by: later) {
                didStart.yield()
                for await _ in held {
                    break
                }
                return true
            }
        }
        for await _ in started {
            break
        }
        return (answer, release)
    }

    /// - Returns: The answer for a press with the number `click`, and how many reads it started.
    private func answer(since click: Int, by deadline: ContinuousClock.Instant) async -> (Bool, reads: Int) {
        let (reads, didRead) = AsyncStream.makeStream(of: Void.self)
        let answer = await clicks.answer(since: click, by: deadline) {
            didRead.yield()
            return true
        }
        didRead.finish()
        var count = 0
        for await _ in reads {
            count += 1
        }
        return (answer, count)
    }

    @Test
    func `the answer of a read counts when nothing else happened`() async {
        #expect(await clicks.answer(since: clicks.noteAction(), by: later) { true })
        #expect(await !clicks.answer(since: clicks.noteAction(), by: later) { false })
        let (answer, release) = await heldRead()
        release.yield()
        #expect(await answer.value)
    }

    @Test
    func `the answer is dropped after the bar opened and closed during the read`() async {
        let (answer, release) = await heldRead()
        clicks.noteAction()
        clicks.noteAction()
        release.yield()
        #expect(await !answer.value)
        #expect(await clicks.answer(since: clicks.noteAction(), by: later) { true }, "The next click counts again")
    }

    @Test
    func `the answer is dropped, without a read, after the bar opened and closed before the read`() async {
        let click = clicks.noteAction()
        clicks.noteAction()
        clicks.noteAction()
        #expect(await answer(since: click, by: later) == (false, reads: 0))
    }

    @Test
    func `a click during a running read doesn't count, and starts no second read`() async {
        let (first, release) = await heldRead()
        #expect(await answer(since: clicks.noteAction(), by: later) == (false, reads: 0))
        release.yield()
        #expect(await !first.value, "The second click is an action after the first")
    }

    @Test
    func `a click after the deadline doesn't count, and starts no read`() async {
        #expect(await answer(since: clicks.noteAction(), by: .now - .seconds(1)) == (false, reads: 0))
    }
}
