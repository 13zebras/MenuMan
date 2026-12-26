import Foundation
@testable import MenuManCore

let caffeine = "net.domzilla.caffeine"
let timer = "com.example.timer"

/// Made-up settings in macOS's layout, with a build folder app, and records and fields that MenuMan doesn't know.
func fixture(caffeine caffeineOn: Bool = true, timer timerOn: Bool = true) -> Data {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><array>
    <dict><key>adhocBinary</key><dict><key>_0</key><dict>
      <key>relative</key><string>file:///tmp/tool</string>
    </dict></dict></dict>
    <dict><key>isAllowed</key><true/><key>menuItemLocations</key><array/></dict>
    <dict><key>bundle</key><dict><key>_0</key><string>\(caffeine)</string></dict></dict>
    <dict>
      <key>isAllowed</key><\(caffeineOn)/>
      <key>location</key><dict><key>bundle</key><dict><key>_0</key><string>\(caffeine)</string></dict></dict>
      <key>menuItemLocations</key><array>
        <dict><key>bundle</key><dict><key>_0</key><string>\(caffeine)</string></dict></dict>
      </array>
      <key>futureField</key><array><integer>1</integer><real>1</real><true/><data>AAE=</data>
        <date>2026-12-19T00:00:00Z</date></array>
    </dict>
    <string>future key</string>
    <integer>7</integer>
    <dict><key>bundle</key><dict><key>_0</key><string>\(timer)</string></dict></dict>
    <dict>
      <key>isAllowed</key><\(timerOn)/>
      <key>location</key><dict><key>bundle</key><dict><key>_0</key><string>\(timer)</string></dict></dict>
      <key>menuItemLocations</key><array><dict><key>adhocBinary</key><dict><key>_0</key><dict><key>relative</key>
        <string>file:///Users/test/build/Debug/DEV%20Timer.app/Contents/MacOS/DEV%20Timer</string>
      </dict></dict></dict></array>
    </dict>
    </array></plist>
    """
    return Data(xml.utf8)
}

func binary(_ plist: Any) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
}

/// The record of the program without a bundle in `fixture()`: its key, then its value.
func adHocRecord() throws -> [Any] {
    try Array((PropertyListSerialization.propertyList(from: fixture(), format: nil) as? [Any] ?? []).prefix(2))
}

/// As text, since `==` takes 1 and true for the same value.
func text(_ plist: Data) throws -> String? {
    let value = try PropertyListSerialization.propertyList(from: plist, format: nil)
    let xml = try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
    return String(bytes: xml, encoding: .utf8)
}

@MainActor
final class FakeStore: SwitchStore {
    var data: Data
    var problem: SwitchProblem?
    var writeProblem: SwitchProblem?
    var ignoresWrites = false
    var writes = 0
    /// Runs once, between a write and the read that checks it, also when that write fails.
    var afterWrite: (() -> Void)?
    /// Runs after the next read, for a change that MenuMan's read just missed. It stays if it returns true.
    var afterRead: (() -> Bool)?
    private(set) var onChange: (() -> Void)?
    var hasAccess: Bool { problem != .noAccess }

    init(_ data: Data) {
        self.data = data
    }

    func read() throws -> Data {
        if let problem { throw problem }
        let read = data
        if afterRead?() != true { afterRead = nil }
        return read
    }

    func write(_ data: Data) throws {
        defer {
            // It may set the next one.
            let hook = afterWrite
            afterWrite = nil
            hook?()
        }
        if let problem = problem ?? writeProblem { throw problem }
        writes += 1
        if !ignoresWrites { self.data = data }
    }

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func stopWatching() {
        onChange = nil
    }

    /// As System Settings, or another app, would.
    func changeOutside(_ data: Data) {
        self.data = data
        reportChange()
    }

    /// The real one does this after each change, MenuMan's own included, once MenuMan is done with it.
    func reportChange() {
        onChange?()
    }
}

@MainActor
final class FakeSource: AppSource {
    var hasAccessibility = true
    var running: [RunningApp] = [] {
        didSet { onChange?() }
    }

    var iconOwners: Set<String> = []
    var events = AsyncStream<IconEvent>.makeStream()
    private(set) var presses = 0
    /// None, so that a test lists only its own apps.
    var appleItems: [AppleItem] = []
    private(set) var pressed: (processes: [pid_t], module: String?)?

    func openIcon(in processes: [pid_t], module: String?) -> AsyncStream<IconEvent> {
        presses += 1
        pressed = (processes, module)
        return events.stream
    }

    var installed: [String: String] = [
        caffeine: "/Applications/Caffeine.app",
        timer: "/Users/me/Applications/Alarm.app",
    ]
    private(set) var asked: [String] = []
    private var onChange: (() -> Void)?

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func withIcons(_ apps: [RunningApp]) async -> Set<String> {
        asked = apps.map(\.bundleID)
        return iconOwners.intersection(asked)
    }

    func url(of bundleID: String) -> URL? {
        installed[bundleID].map { URL(filePath: $0) }
    }
}

@MainActor
final class FakeIcons: IconLocationCheck {
    /// One answer per check, by bundle ID. The last one stays.
    var answers: [[String: Bool]]
    private(set) var checks = 0
    var locationResult: IconLocationResult = .unresolved
    private(set) var locationChecks = 0
    /// Runs after each check, as the time that it takes.
    var afterCheck: () -> Void = {}
    /// While true, each check waits for `resume()` before it answers what it read at its start.
    var holds = false
    private var held: CheckedContinuation<Void, Never>?

    init(_ answers: [String: Bool]...) {
        self.answers = answers
    }

    func iconsShown(of bundleIDs: Set<String>) async -> [String: Bool] {
        let answer = answers.count > 1 ? answers.removeFirst() : answers.first ?? [:]
        checks += 1
        if holds { await withCheckedContinuation { held = $0 } }
        afterCheck()
        return answer.filter { bundleIDs.contains($0.key) }
    }

    func resume() {
        held?.resume()
        held = nil
    }

    func locationOfShownIcon(of _: String) async -> IconLocationResult {
        locationChecks += 1
        return locationResult
    }
}

@MainActor
final class FakeModules: ModuleStore {
    var values: [String: Any]
    var failsReads = false
    var failsWrites = false
    /// Only the next write fails.
    var failsNextWrite = false
    private(set) var writes = 0
    private(set) var onChange: (() -> Void)?

    init(_ values: [String: Any] = [:]) {
        self.values = values
    }

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func stopWatching() {
        onChange = nil
    }

    /// As System Settings, or another app, would. The real one also reports MenuMan's own changes, once it is done.
    func changeOutside(_ module: String, to value: Any?) {
        values[module] = value
        for _ in 1 ... 2 { onChange?() }
    }

    func value(of module: String) throws -> Any? {
        if failsReads { throw SwitchProblem.unreadable }
        return values[module]
    }

    func set(_ value: Any?, for module: String) throws {
        let fails = failsWrites || failsNextWrite
        failsNextWrite = false
        if fails { throw SwitchProblem.writeFailed }
        writes += 1
        values[module] = value
    }
}

func app(_ bundleID: String) -> RunningApp {
    RunningApp(bundleID: bundleID, processID: 1, url: URL(filePath: "/Running/\(bundleID).app"))
}

/// macOS's settings, with only these apps, all switched on.
func tracked(_ bundleIDs: [String]) throws -> Data {
    let records: [[String: Any]] = bundleIDs.flatMap { [["bundle": ["_0": $0]], ["isAllowed": true]] }
    return try PropertyListSerialization.data(fromPropertyList: records, format: .binary, options: 0)
}
