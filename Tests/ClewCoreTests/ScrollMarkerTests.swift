import ClewCore
import Testing

/// The timeline's scroll marker (user, 2026-12-06): a day of 1440 points seen 360 at a
/// time, 4 points free at each end, never shorter than 24.
@Suite struct ScrollMarkerTests {
    private func bar(_ offset: Double, content: Double = 1440, visible: Double = 360,
                     minimum: Double = 24) -> (top: Double, length: Double)? {
        ScrollMarker.bar(offset: offset, visible: visible, content: content, inset: 4, minimum: minimum)
    }

    @Test func itsLengthIsTheShareOfTheDayInView() {
        // A quarter of the day shows: a quarter of the 352-point track.
        #expect(bar(0)?.length == 88)
        #expect(bar(0, content: 720)?.length == 176)
    }

    @Test func itsPlaceIsHowFarDownTheViewIs() {
        #expect(bar(0)?.top == 4)                          // at the top
        #expect(bar(540)?.top == 136)                      // halfway: 4 + 264 / 2
        let end = bar(1080)                                // at the bottom: its end at 356
        #expect(end?.top == 268 && end.map { $0.top + $0.length } == 356)
    }

    @Test func pastEitherEndItStaysAtThatEnd() {
        #expect(bar(-50)?.top == 4)
        #expect(bar(2000)?.top == 268)
    }

    @Test func aVeryLongDayStillGivesABarToSee() {
        #expect(bar(0, content: 100_000)?.length == 24)
        // ...but never longer than the track.
        #expect(bar(0, content: 40, visible: 30)?.length == 22)
    }

    @Test func nothingToScrollShowsNoBar() {
        #expect(bar(0, content: 360) == nil)
        #expect(bar(0, content: 300) == nil)
        #expect(bar(0, content: 1440, visible: 8) == nil)
    }
}
