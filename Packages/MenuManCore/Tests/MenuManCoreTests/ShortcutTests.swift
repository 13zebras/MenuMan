import AppKit
@testable import MenuManCore
import Testing

struct ShortcutTests {
    @Test
    func `a shortcut shows its modifiers in the order of menus, then its key`() {
        let shortcut = Shortcut(keyCode: 11, modifiers: [.command, .shift, .option, .control], characters: "b")
        #expect(shortcut?.description == "⌃⌥⇧⌘B")
        #expect(Shortcut(keyCode: 49, modifiers: .option, characters: " ")?.description == "⌥Space")
        #expect(Shortcut(keyCode: 125, modifiers: .command, characters: "\u{F701}")?.description == "⌘↓")
    }

    @Test
    func `a key that would type text is no shortcut`() {
        #expect(Shortcut(keyCode: 11, modifiers: [], characters: "b") == nil)
        #expect(Shortcut(keyCode: 11, modifiers: .shift, characters: "b") == nil)
        #expect(Shortcut(keyCode: 11, modifiers: [.capsLock, .function], characters: "b") == nil)
        #expect(Shortcut(keyCode: 11, modifiers: .control, characters: nil) == nil)
    }

    @Test
    func `a function key needs no modifier`() {
        #expect(Shortcut(keyCode: 105, modifiers: [], characters: "\u{F710}")?.description == "F13")
        #expect(Shortcut(keyCode: 96, modifiers: .shift, characters: nil)?.description == "⇧F5")
    }

    @Test
    func `only the four modifiers are kept, so equal shortcuts compare equal`() {
        let plain = Shortcut(keyCode: 11, modifiers: .command, characters: "b")
        let withExtras = Shortcut(keyCode: 11, modifiers: [.command, .capsLock, .numericPad], characters: "B")
        #expect(plain == withExtras)
        #expect(plain?.modifiers == .command)
    }

    @Test
    func `a shortcut comes back from its stored form, and a broken one doesn't`() throws {
        let shortcut = try #require(Shortcut(keyCode: 11, modifiers: [.control, .option], characters: "b"))
        #expect(Shortcut(dictionary: shortcut.dictionary) == shortcut)
        #expect(Shortcut(dictionary: nil) == nil)
        #expect(Shortcut(dictionary: ["keyCode": 11, "key": "B"]) == nil)
        #expect(Shortcut(dictionary: ["keyCode": -1, "modifiers": 0, "key": "B"]) == nil)
        #expect(Shortcut(dictionary: ["keyCode": 11, "modifiers": 0, "key": "B"]) == nil, "No modifier")
    }
}
