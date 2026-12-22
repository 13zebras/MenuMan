import Foundation
@testable import MenuManCore
import Testing

@MainActor
struct MenuWatcherTests {
    @Test(.timeLimit(.minutes(1)))
    func `an app that used up its attempts is watched again at the next call`() async {
        var streams = 0, changes = 0
        var live: AsyncStream<IconEvent>.Continuation?
        let watcher = MenuWatcher(events: { _ in
            streams += 1
            // The app answers only from the third attempt on.
            return AsyncStream { if streams < 3 { $0.finish() } else { live = $0 } }
        }, delays: [.zero, .zero], onChange: { changes += 1 })
        let app = RunningApp(bundleID: "com.example.app", processID: 1, url: URL(filePath: "/Example.app"))

        watcher.watch([app])
        watcher.watch([app])
        await watcher.tasks[1]?.value
        #expect(streams == 2, "A call during the attempts starts no more of them")
        #expect(watcher.tasks.isEmpty)

        watcher.watch([app])
        while live == nil {
            await Task.yield()
        }
        live?.yield(.opened)
        while changes == 0 {
            await Task.yield()
        }
        #expect(watcher.openMenus == ["com.example.app"])

        // No closing can follow once the events end.
        live?.finish()
        while changes == 1 {
            await Task.yield()
        }
        #expect(watcher.openMenus.isEmpty)
        watcher.watch([])
        #expect(watcher.tasks.isEmpty)
    }
}
