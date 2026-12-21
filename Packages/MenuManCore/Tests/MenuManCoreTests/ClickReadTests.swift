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
        let answer = Task { [clicks, later] in
            await clicks.answer(by: later) {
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

    @Test
    func `the answer of a read counts when nothing else happened`() async {
        #expect(await clicks.answer(by: later) { true })
        #expect(await !clicks.answer(by: later) { false })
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
        #expect(await clicks.answer(by: later) { true }, "The next click counts again")
    }

    @Test
    func `a click during a running read doesn't count, and starts no second read`() async {
        let (answer, release) = await heldRead()
        let (reads, didRead) = AsyncStream.makeStream(of: Void.self)
        #expect(await !clicks.answer(by: later) {
            didRead.yield()
            return true
        })
        didRead.finish()
        var count = 0
        for await _ in reads {
            count += 1
        }
        #expect(count == 0)
        release.yield()
        #expect(await answer.value)
    }

    @Test
    func `an answer after the deadline is dropped`() async {
        #expect(await !clicks.answer(by: .now - .seconds(1)) { true })
    }
}
