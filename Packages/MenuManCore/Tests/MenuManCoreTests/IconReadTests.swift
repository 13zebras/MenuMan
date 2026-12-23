import Foundation
@testable import MenuManCore
import Testing

extension MenuBarAppsTests {
    /// An app can show its icon long after its launch, and the read of a busy app can time out. So each launch and
    /// quit reads every app again, and not only the new one.
    @Test
    func `an icon that an app adds after its first read is found when another app launches`() async {
        let late = "com.example.late"
        source.running = [app(late)]
        let (apps, _) = await launch()
        #expect(!apps.hasNewApps)

        source.iconOwners = [late]
        source.running.append(app("com.example.other"))
        await apps.reading?.value
        #expect(source.asked == [late, "com.example.other"])
        #expect(apps.hasNewApps, "Without a refresh")
        #expect(apps.all.first { $0.id == late }?.isNew == true)
    }
}
