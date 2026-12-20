import Foundation
@testable import MenuManCore
import Testing

/// In a folder of its own, never with the real settings.
@MainActor
final class ControlCenterStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let store: ControlCenterStore

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ControlCenterStore(folder: folder)
    }

    isolated deinit {
        store.stopWatching()
        try? FileManager.default.removeItem(at: folder)
    }

    @Test
    func `reads back what it wrote`() throws {
        #expect(throws: SwitchProblem.unreadable) { try store.read() }
        try store.write(fixture(caffeine: false))
        #expect(try store.read() == fixture(caffeine: false))
    }

    @Test
    func `reports a folder that it can't open`() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        #expect(throws: SwitchProblem.noAccess) { try store.read() }
        #expect(throws: SwitchProblem.noAccess) { try store.write(fixture()) }
    }

    @Test(.timeLimit(.minutes(1)))
    func `notices a change by another process`() async throws {
        try store.write(fixture())
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        store.watch { continuation.yield() }
        let changed = try TrackedApps(data: fixture(caffeine: false)).data()
        try Process.run(URL(filePath: "/usr/bin/defaults"), arguments: [
            "write", folder.appending(path: "group.com.apple.controlcenter").path, "trackedApplications",
            "-data", changed.map { String(format: "%02x", $0) }.joined(),
        ])
        for await _ in changes where try store.read() == changed {
            break
        }
    }
}
