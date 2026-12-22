import MenuManCore
import Testing

struct HiddenBarSelectionTests {
    @Test func `an arrow key moves to the next entry, and stops at both ends`() {
        #expect(HiddenBarSelection.index(after: 0, step: 1, count: 3) == 1)
        #expect(HiddenBarSelection.index(after: 2, step: 1, count: 3) == 2)
        #expect(HiddenBarSelection.index(after: 1, step: -1, count: 3) == 0)
        #expect(HiddenBarSelection.index(after: 0, step: -1, count: 3) == 0)
    }

    @Test func `the first arrow key chooses the first or the last entry`() {
        #expect(HiddenBarSelection.index(after: nil, step: 1, count: 3) == 0)
        #expect(HiddenBarSelection.index(after: nil, step: -1, count: 3) == 2)
    }

    @Test func `an empty bar has no entry to choose`() {
        #expect(HiddenBarSelection.index(after: nil, step: 1, count: 0) == nil)
        #expect(HiddenBarSelection.index(after: 4, step: -1, count: 0) == nil)
    }

    @Test func `the choice stays in the list when apps leave it`() {
        #expect(HiddenBarSelection.index(after: 5, step: 1, count: 2) == 1)
        #expect(HiddenBarSelection.index(after: 5, step: -1, count: 2) == 1)
    }
}
