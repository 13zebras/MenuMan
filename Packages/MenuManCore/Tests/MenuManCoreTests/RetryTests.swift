import Foundation
@testable import MenuManCore
import Testing

private let sound = "com.apple.menuextra.sound"

/// One failure that passes, of the switches and of a module, is made up for at once.
extension AppleItemsTests {
    private func failNextSwitchWrite() {
        store.writeProblem = .writeFailed
        store.afterWrite = { [store] in store.writeProblem = nil }
    }

    /// Also that both failures were used up.
    private func expect(
        _ switches: MenuBarSwitches, sound: Int, caffeine isOn: Bool, sourceLocation: SourceLocation = #_sourceLocation,
    ) throws {
        #expect(!modules.failsNextWrite && store.writeProblem == nil, sourceLocation: sourceLocation)
        #expect(switches.problem == nil, sourceLocation: sourceLocation)
        #expect(settings == ["Sound": sound, "WiFi": 2], sourceLocation: sourceLocation)
        #expect(try stored[caffeine] == isOn, sourceLocation: sourceLocation)
    }

    @Test
    func `a move that fails once works at the second attempt`() throws {
        let switches = launch()
        // Each move writes to one of the two.
        for (group, value, isOn) in [(MenuBarSwitches.Group.hidden, 8, false), (.visible, 18, true)] {
            modules.failsNextWrite = true
            switches.move(sound, to: group)
            #expect(settings == ["Sound": value, "WiFi": 2])
            failNextSwitchWrite()
            switches.move(caffeine, to: group)
            try expect(switches, sound: value, caffeine: isOn)
        }
    }

    @Test
    func `an import that fails once works at the second attempt`() throws {
        let switches = launch()
        modules.failsNextWrite = true
        failNextSwitchWrite()
        switches.setLists(hidden: [sound], alwaysHidden: [caffeine])
        try expect(switches, sound: 8, caffeine: false)
        modules.failsNextWrite = true
        failNextSwitchWrite()
        switches.setLists(hidden: [], alwaysHidden: [])
        try expect(switches, sound: 18, caffeine: true)
    }

    @Test
    func `a pick that fails once shows its icon at the second attempt`() throws {
        let switches = launch()
        switches.setLists(hidden: [sound, caffeine], alwaysHidden: [])
        modules.failsNextWrite = true
        #expect(switches.showForPick(sound))
        try expect(switches, sound: 18, caffeine: false)
        switches.endPick()
        failNextSwitchWrite()
        #expect(switches.showForPick(caffeine))
        try expect(switches, sound: 8, caffeine: true)
    }

    @Test
    func `quitting restores what fails once at the second attempt`() throws {
        let switches = launch()
        switches.setLists(hidden: [sound, caffeine], alwaysHidden: [])
        modules.failsNextWrite = true
        failNextSwitchWrite()
        #expect(switches.restore())
        try expect(switches, sound: 18, caffeine: true)
        #expect(switches.hidden == [sound, caffeine])
    }
}
