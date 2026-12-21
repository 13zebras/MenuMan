@testable import MenuManCore
import Observation
import Testing

private let english = InputSource(id: "com.apple.keylayout.US", name: "U.S.")
private let german = InputSource(id: "com.apple.keylayout.German", name: "German")

@MainActor
private final class FakeInputSystem: InputSourceSystem {
    var enabled = [english, german]
    var currentID: String? = english.id
    private var onChange: (() -> Void)?

    func select(_ id: String) -> Bool {
        guard enabled.contains(where: { $0.id == id }) else { return false }
        currentID = id
        return true
    }

    func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func change() {
        onChange?()
    }
}

@MainActor
struct InputSourcesTests {
    private let system = FakeInputSystem()

    @Test func `lists the sources and the current one`() {
        let sources = InputSources(system: system)
        #expect(sources.list == [english, german])
        #expect(sources.currentID == english.id)
    }

    @Test func `selecting a source makes it current`() {
        let sources = InputSources(system: system)
        #expect(sources.select(german))
        #expect(system.currentID == german.id)
        #expect(sources.currentID == german.id)
    }

    @Test func `a source that is gone is not selected and leaves the list`() {
        let sources = InputSources(system: system)
        system.enabled = [english]
        #expect(!sources.select(german))
        #expect(sources.currentID == english.id)
        #expect(sources.list == [english])
    }

    @Test func `follows changes made elsewhere`() {
        let sources = InputSources(system: system)
        let french = InputSource(id: "com.apple.keylayout.French", name: "French")
        system.enabled = [english, french]
        system.currentID = french.id
        #expect(sources.list == [english, german], "Nothing is read again without a notification")
        system.change()
        #expect(sources.list == [english, french])
        #expect(sources.currentID == french.id)
    }

    @Test func `views see a change`() async {
        let sources = InputSources(system: system)
        await confirmation { changed in
            withObservationTracking { _ = sources.currentID } onChange: { changed() }
            sources.select(german)
        }
    }

    /// Reads this Mac's input sources, and changes nothing.
    @Test func `macOS lists the current source and no palettes`() throws {
        let real = SystemInputSources()
        let ids = real.enabled.map(\.id)
        #expect(try ids.contains(#require(real.currentID)))
        #expect(!ids.contains("com.apple.CharacterPaletteIM"))
        #expect(!real.select("com.example.no-such-source"))
    }
}
