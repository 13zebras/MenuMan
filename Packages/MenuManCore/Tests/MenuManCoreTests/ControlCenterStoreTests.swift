import Foundation
@testable import MenuManCore
import Testing

/// In a folder of its own, never with the real settings.
@MainActor
final class ControlCenterStoreTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let folder: URL
    private let store: ControlCenterStore

    init() throws {
        folder = root.appending(path: "Library/Preferences")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ControlCenterStore(folder: folder)
    }

    isolated deinit {
        store.stopWatching()
        try? FileManager.default.removeItem(at: root)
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

    @Test(.timeLimit(.minutes(1)))
    func `reports its own write`() async throws {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        store.watch { continuation.yield() }
        try store.write(fixture())
        var iterator = changes.makeAsyncIterator()
        await iterator.next()
    }

    /// Without `cfprefsd`, which may save the file again at any moment.
    @Test(.timeLimit(.minutes(1)))
    func `reports a burst of saves once, and keeps watching a file that a save replaced`() async throws {
        try fixture().write(to: file, options: .atomic)
        var count = 0
        store.watch { count += 1 }
        for caffeine in [false, true, false] {
            try fixture(caffeine: caffeine).write(to: file, options: .atomic)
        }
        try fixture().write(to: file)
        try await waitFor { count == 1 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(count == 1)
        try fixture(caffeine: false).write(to: file)
        try await waitFor { count == 2 }
        try fixture().write(to: file, options: .atomic)
        try await waitFor { count == 3 }
    }

    @Test(.timeLimit(.minutes(1)))
    func `reports nothing once it stops watching`() async throws {
        try store.write(fixture())
        store.watch { Issue.record("It stopped watching") }
        store.stopWatching()
        try fixture(caffeine: false).write(to: file, options: .atomic)
        try store.write(fixture())
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test(.timeLimit(.minutes(1)))
    func `reports nothing once it is gone`() async throws {
        var other: ControlCenterStore? = ControlCenterStore(folder: folder)
        other?.watch { Issue.record("It is gone") }
        other = nil
        try fixture(caffeine: false).write(to: file, options: .atomic)
        try await Task.sleep(for: .milliseconds(300))
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private var file: URL {
        folder.appending(path: "group.com.apple.controlcenter.plist")
    }

    private func setFolderPermissions(_ permissions: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.path)
    }

    private func expectNotice(in changes: AsyncStream<Void>) async throws {
        let changed = try TrackedApps(data: fixture(caffeine: false)).data()
        let hex = changed.map { String(format: "%02x", $0) }.joined()
        // System Settings addresses the group container with no trailing slash; `/usr/bin/defaults write <path>`
        // sends a trailing slash and splits `cfprefsd`'s source cache.
        let script = """
        import Darwin
        import Foundation
        let h = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY)!
        typealias SetFn = @convention(c) (CFString, CFTypeRef?, CFString, CFString, CFString, CFString?) -> Void
        typealias SyncFn = @convention(c) (CFString, CFString, CFString, CFString?) -> DarwinBoolean
        let setFn = unsafeBitCast(dlsym(h, "_CFPreferencesSetValueWithContainer")!, to: SetFn.self)
        let syncFn = unsafeBitCast(dlsym(h, "_CFPreferencesSynchronizeWithContainer")!, to: SyncFn.self)
        let hex = CommandLine.arguments[1]
        var bytes: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            bytes.append(UInt8(hex[idx ..< next], radix: 16)!)
            idx = next
        }
        let domain = "group.com.apple.controlcenter" as CFString
        let container = CommandLine.arguments[2] as CFString
        setFn("trackedApplications" as CFString, Data(bytes) as CFData, domain,
              kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
        _ = syncFn(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
        """
        try Process.run(URL(filePath: "/usr/bin/swift"), arguments: ["-e", script, hex, root.path])
        for await _ in changes where try store.read() == changed {
            break
        }
    }
}
