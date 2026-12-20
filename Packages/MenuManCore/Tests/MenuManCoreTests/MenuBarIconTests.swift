import AppKit
import MenuManCore
import Testing

struct MenuBarIconTests {
    /// A wrong symbol name builds, and leaves an empty space in the menu bar.
    @Test
    func `symbol exists`() {
        #expect(NSImage(systemSymbolName: MenuBarIcon.symbolName, accessibilityDescription: nil) != nil)
    }
}
