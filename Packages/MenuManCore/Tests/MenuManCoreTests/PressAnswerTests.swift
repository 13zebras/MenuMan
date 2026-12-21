import Foundation
@testable import MenuManCore
import Testing

/// The thread that presses the icon waits for the main actor's answer. A wait without an end fails the time limit.
@MainActor
struct PressAnswerTests {
    /// The stream lives only as long as its reader, as in a pick.
    private func answer(to read: @escaping @MainActor (AsyncStream<IconEvent>) async -> Void) async -> Bool {
        await withCheckedContinuation { done in
            Task {
                await read(AsyncStream { events in
                    Thread.detachNewThread {
                        let allowed = events.mayPress(1) {}
                        events.finish()
                        done.resume(returning: allowed)
                    }
                })
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func `the press is sent only after the answer, and a pick that ends first refuses it`() async {
        let allowed = await answer { events in
            for await case let .pressing(_, allow) in events {
                allow()
            }
        }
        #expect(allowed)

        let left = await answer { events in
            for await _ in events {
                return
            }
        }
        #expect(!left, "The reader has left without an answer")

        let cancelled = await answer { events in
            let pick = Task {
                for await case let .pressing(_, allow) in events {
                    guard !Task.isCancelled else { return }
                    allow()
                }
            }
            pick.cancel()
            await pick.value
        }
        #expect(!cancelled, "The pick was cancelled before the event reached it")
    }
}
