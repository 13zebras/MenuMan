@testable import MenuManCore
import Testing

@MainActor
struct HiddenBarTimerTests {
    @Test
    func `only a change of the delay starts the time again`() async {
        var delay: Duration? = .seconds(10)
        var started: [Duration] = []
        let timer = HiddenBarTimer(delay: { delay }, onEnd: { Issue.record("Ended a time that was stopped") })
        timer.sleep = {
            started.append($0)
            throw CancellationError()
        }
        timer.restart()
        // An app starts or quits.
        timer.update()
        // The setting changes.
        delay = .seconds(20)
        timer.update()
        // A pick begins, and ends.
        delay = nil
        timer.update()
        timer.update()
        delay = .seconds(20)
        timer.update()
        await timer.task?.value
        #expect(started == [.seconds(10), .seconds(20), .seconds(20)])
        // The user presses a key in the bar.
        timer.restart()
        await timer.task?.value
        #expect(started.count == 4)
    }

    @Test
    func `a time that ends during a pick, or just before it is stopped, doesn't close the bar`() async {
        var delay: Duration? = .seconds(10)
        var ended = 0
        let timer = HiddenBarTimer(delay: { delay }, onEnd: { ended += 1 })
        timer.sleep = { _ in delay = nil }
        timer.restart()
        await timer.task?.value
        #expect(ended == 0)

        // The pick is over, and no update came in between.
        delay = .seconds(10)
        timer.sleep = { _ in }
        timer.update()
        await timer.task?.value
        #expect(ended == 1)

        timer.sleep = { _ in timer.stop() }
        timer.restart()
        let stopped = timer.task
        await stopped?.value
        #expect(ended == 1)
    }
}
