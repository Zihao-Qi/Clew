import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))!
}
private func day(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 11, day: d)! }

/// SPEC 2026-12-09, Settings › History › Goals reached.
@Suite struct GoalsReachedTests {
    let store = FakeStore()
    let clock = TestClock(at(9, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func goal(_ title: String, _ target: Int) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: .goal(target: target))).id
    }

    @Test func listsEachReachedGoalLatestFirstWithItsRounds() throws {
        let read = try goal("Read", 2), run = try goal("Run", 1), swim = try goal("Swim", 3), gone = try goal("Gone", 1)
        _ = try clew.checkIn(itemId: read); _ = try clew.checkIn(itemId: read)       // reached Nov 9
        _ = try clew.checkIn(itemId: swim)                                            // never reached
        _ = try clew.checkIn(itemId: gone)
        try clew.deleteItem(itemId: gone)                                             // in Trash instead
        clock.set(at(10, 9))
        _ = try clew.checkIn(itemId: run)                                             // reached Nov 10
        try clew.startNextRound(itemId: read)
        clock.set(at(11, 9))
        _ = try clew.checkIn(itemId: read); _ = try clew.checkIn(itemId: read)       // reached again Nov 11
        clock.set(at(12, 9))
        try clew.startNextRound(itemId: run)                                          // a new round under way
        let list = try clew.goalsReached()
        #expect(list.map(\.id) == [read, run])
        #expect(list.map(\.times) == [2, 1])
        #expect(list.map(\.lastDay) == [day(11), day(10)])
        #expect(list.map(\.canStartNextRound) == [true, false])
        #expect(list.map(\.target) == [2, 1])
    }

    @Test func nextRoundFromTheListBringsTheGoalBack() throws {
        let read = try goal("Read", 1)
        _ = try clew.checkIn(itemId: read)
        clock.set(at(12, 9))                                    // days later: hidden from the list
        #expect(try !clew.today().goalsAndLater.contains { $0.id == read })
        try clew.startNextRound(itemId: read)
        #expect(try clew.today().goalsAndLater.contains { $0.id == read })
        #expect(try clew.goalsReached().map(\.canStartNextRound) == [false])
    }

    /// The clock set back a day: a goal reached "tomorrow" is still listed, with Next
    /// round as its bar allows (Gemini review).
    @Test func aGoalReachedAfterTodayAfterTheClockWentBackIsListed() throws {
        let read = try goal("Read", 1)
        clock.set(at(10, 9))
        _ = try clew.checkIn(itemId: read)
        clock.set(at(9, 9))
        #expect(try clew.goalsReached().map(\.lastDay) == [day(10)])
        #expect(try clew.goalsReached().map(\.canStartNextRound) == [true])
    }

    @Test func anArchivedGoalHasNoNextRound() throws {
        let read = try goal("Read", 1)
        _ = try clew.checkIn(itemId: read)
        try clew.archive(itemId: read)
        #expect(try clew.goalsReached().map(\.canStartNextRound) == [false])
    }

    @Test func sameDayTiesGoByTitle() throws {
        let b = try goal("B", 1), a = try goal("A", 1)
        _ = try clew.checkIn(itemId: b); _ = try clew.checkIn(itemId: a)
        #expect(try clew.goalsReached().map(\.id) == [a, b])
    }
}
