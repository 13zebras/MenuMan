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

    @Test func `the Text Input entry is off until it is turned on, and survives a relaunch`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A name would leave a file in ~/Library/Preferences, even after its removal.
        let defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
        #expect(!Preferences(defaults: defaults).showsTextInput)
        Preferences(defaults: defaults).showsTextInput = true
        #expect(Preferences(defaults: defaults).showsTextInput)
    }
}
