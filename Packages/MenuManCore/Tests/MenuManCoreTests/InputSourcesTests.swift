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
}
