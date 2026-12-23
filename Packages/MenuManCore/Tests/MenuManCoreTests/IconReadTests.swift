import Foundation
@testable import MenuManCore
import Testing

extension MenuBarAppsTests {
    /// macOS shows each read in its access indicator, for more than a minute.
    @Test
    func `reads an app once after its launch, and nothing when an app quits or one of Apple's launches`() async {
        let early = "com.example.early", late = "com.example.late"
        source.running = [app(early), app("com.example.iconless")]
        source.iconOwners = [early, late]
        let (apps, _) = await launch()
        #expect(source.asked == [early, "com.example.iconless"])

        source.running = [app(early), app("com.apple.calculator")]
        await apps.reading?.value
        #expect(source.asked.isEmpty)
        #expect(apps.all.map(\.id).contains(early), "What was read still counts")

        source.running.append(app(late))
        await apps.reading?.value
        #expect(source.asked == [late])
        #expect(apps.all.map(\.id).sorted() == [early, late, timer, caffeine])

        // Settings reads all of them again each time it opens, for an icon that came or went since.
        source.iconOwners = [late]
        apps.refresh()
        await apps.reading?.value
        #expect(source.asked == [early, late])
        #expect(apps.all.map(\.id).sorted() == [late, timer, caffeine])
    }
}
