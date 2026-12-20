import AppKit
import MenuManCore
import Testing

struct MenuBarIconTests {
    /// A wrong symbol name builds, and leaves an empty space in the menu bar.
    @Test(arguments: MenuBarIcon.allCases)
    func `symbol exists`(icon: MenuBarIcon) {
        #expect(NSImage(systemSymbolName: icon.symbolName, accessibilityDescription: nil) != nil)
    }

    @Test
    func `each style looks different with each mark, at the same size`() throws {
        let images = MenuBarIcon.allCases.flatMap { icon in
            [icon.image(mark: nil)] + MenuBarIcon.Mark.allCases.map(icon.image)
        }
        let pictures = try images.map { try #require($0.tiffRepresentation) }
        #expect(Set(pictures).count == images.count)
        #expect(Set(images.map(\.size.width)).count == 1)
        #expect(!images.map(\.isTemplate).contains(false))
    }
}
