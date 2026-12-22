import Foundation
@testable import MenuManCore
import Testing

@MainActor
struct InputSourcesTests {
    /// Reads this Mac's input sources, and changes nothing.
    @Test func `macOS lists the current source and no palettes`() throws {
        let ids = InputSources.enabled.map(\.id)
        #expect(try ids.contains(#require(InputSources.currentID)))
        #expect(!ids.contains("com.apple.CharacterPaletteIM"))
        #expect(!InputSources.select("com.example.no-such-source"))
    }

    @Test func `only a Keyboard Viewer that was read in full, and has no title bar buttons, is minimized`() {
        #expect(KeyboardViewer.isMinimized(parts: ["AXGroup"]))
        #expect(!KeyboardViewer.isMinimized(parts: ["AXGroup", "AXButton", "AXButton", "AXStaticText", "AXButton"]))
        #expect(!KeyboardViewer.isMinimized(parts: ["AXGroup", nil]), "A part that couldn't be read may be a button")
        #expect(!KeyboardViewer.isMinimized(parts: []))
        #expect(!KeyboardViewer.isMinimized(parts: nil))
    }
}
