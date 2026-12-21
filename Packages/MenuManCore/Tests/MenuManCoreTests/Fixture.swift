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
    /// Runs once, between a write and the read that checks it.
    var afterWrite: (() -> Void)?
    private(set) var onChange: (() -> Void)?
    var hasAccess: Bool { problem != .noAccess }

    init(_ data: Data) {
        self.data = data
    }

    func read() throws -> Data {
        if let problem { throw problem }
        return data
    }

    func write(_ data: Data) throws {
        if let problem = problem ?? writeProblem { throw problem }
        writes += 1
        if !ignoresWrites { self.data = data }
        afterWrite?()
        afterWrite = nil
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
