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
        try setFolderPermissions(0)
        defer { try? setFolderPermissions(0o700) }
        #expect(throws: SwitchProblem.noAccess) { try store.read() }
        #expect(throws: SwitchProblem.noAccess) { try store.write(fixture()) }
    }

    @Test(.timeLimit(.minutes(1)))
    func `notices a change by another process`() async throws {
        try store.write(fixture())
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        store.watch { continuation.yield() }
        try await expectNotice(in: changes)
    }

    @Test(.timeLimit(.minutes(1)))
    func `notices changes once it can open the folder, also after it was closed for a while`() async throws {
        try store.write(fixture())
        defer { try? setFolderPermissions(0o700) }
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        for _ in 1 ... 2 {
            try setFolderPermissions(0)
            #expect(!store.hasAccess)
            store.watch { Issue.record("It can't watch a closed folder") }
            try setFolderPermissions(0o700)
            #expect(store.hasAccess)
            store.watch { continuation.yield() }
            try await expectNotice(in: changes)
            try store.write(fixture())
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func `drops the old observer when a read finds the folder closed`() async throws {
        try store.write(fixture())
        store.watch {}
        try setFolderPermissions(0)
        defer { try? setFolderPermissions(0o700) }
        #expect(throws: SwitchProblem.noAccess) { try store.read() }
        try setFolderPermissions(0o700)
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        store.watch { continuation.yield() }
        try await expectNotice(in: changes)
    }

    private func setFolderPermissions(_ permissions: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.path)
    }

    private func expectNotice(in changes: AsyncStream<Void>) async throws {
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
