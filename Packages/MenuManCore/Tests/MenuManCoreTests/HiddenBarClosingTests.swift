@testable import MenuManCore
import Testing

struct HiddenBarClosingTests {
    private func choices(_ closing: HiddenBarClosing) -> [Bool] {
        [closing.onPick, closing.onClickElsewhere, closing.afterSeconds]
    }

    @Test
    func `a pick and a click elsewhere close the bar until the user chooses otherwise`() {
        let closing = HiddenBarClosing()
        #expect(choices(closing) == [true, true, false])
        #expect(!closing.onlyByUser)
        #expect(closing.seconds == 10)
        #expect(closing.delay == nil)
    }

    @Test(arguments: [
        [true, false, false], [false, true, false], [false, false, true], [true, true, false], [true, false, true],
        [false, true, true], [true, true, true],
    ])
    func `every combination of the three with one or more on is allowed`(wanted: [Bool]) {
        var closing = HiddenBarClosing()
        // On before off, so that there is never a moment with all three off.
        for isOn in [true, false] {
            if wanted[0] == isOn { closing.onPick = isOn }
            if wanted[1] == isOn { closing.onClickElsewhere = isOn }
            if wanted[2] == isOn { closing.afterSeconds = isOn }
        }
        #expect(choices(closing) == wanted)
        #expect(!closing.onlyByUser)
        #expect(HiddenBarClosing(dictionary: closing.dictionary) == closing)
    }

    @Test
    func `turning the last of the three off leaves only the user to close the bar`() {
        var closing = HiddenBarClosing()
        closing.onPick = false
        #expect(!closing.onlyByUser)
        closing.onClickElsewhere = false
        #expect(closing.onlyByUser)
        #expect(choices(closing) == [false, false, false])
    }

    @Test
    func `only by the user turns the other three off, and they can't be turned on`() {
        var closing = HiddenBarClosing()
        closing.afterSeconds = true
        closing.onlyByUser = true
        #expect(choices(closing) == [false, false, false])
        #expect(closing.delay == nil)
        closing.onPick = true
        closing.onClickElsewhere = true
        closing.afterSeconds = true
        #expect(choices(closing) == [false, false, false])
        #expect(HiddenBarClosing(dictionary: closing.dictionary) == closing)

        closing.onlyByUser = false
        #expect(choices(closing) == [true, true, true], "As they were")
    }

    @Test
    func `the seconds stay between 1 and 60, and count only with their setting on`() {
        var closing = HiddenBarClosing()
        closing.seconds = 0
        #expect(closing.seconds == 1)
        closing.seconds = 600
        #expect(closing.seconds == 60)
        #expect(closing.delay == nil)
        closing.afterSeconds = true
        #expect(closing.delay == .seconds(60))
    }

    @Test
    func `saved values that make no sense become the first settings`() {
        let allOff = HiddenBarClosing(dictionary: [
            "pick": false, "clickElsewhere": false, "timer": false, "onlyByUser": false, "seconds": 0,
        ])
        #expect(choices(allOff) == [true, true, false])
        #expect(allOff.seconds == 1)
        #expect(HiddenBarClosing(dictionary: ["pick": "yes", "seconds": "soon"]) == HiddenBarClosing())
        #expect(HiddenBarClosing(dictionary: nil) == HiddenBarClosing())
    }
}
