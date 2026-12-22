@testable import MenuManCore
import Testing

struct LogDetailTests {
    @Test
    func `a DEV build logs which apps, as the VM experiments need`() {
        #expect(LogDetail.text([caffeine, timer], namesApps: true) == "\([caffeine, timer])")
        #expect(LogDetail.text([caffeine: false], namesApps: true) == "\([caffeine: false])")
    }

    @Test
    func `a Release build logs only how many apps`() {
        #expect(LogDetail.text([caffeine, timer], namesApps: false) == "2")
        #expect(LogDetail.text(Set([caffeine]), namesApps: false) == "1")
        #expect(LogDetail.text([caffeine: false, timer: true], namesApps: false) == "2")
    }

    @Test
    func `the tests run as a DEV build`() {
        #expect(LogDetail.namesApps)
    }
}
