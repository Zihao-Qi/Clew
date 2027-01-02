import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 11) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h, minute: m))!
}
private func day(_ d: Int, month: Int = 11) -> LocalDay { LocalDay(year: 2026, month: month, day: d)! }

/// SPEC "Board" (2026-12-15): the days side by side. Items are made Monday Nov 9, 09:00.
@Suite struct BoardTests {
    let store = FakeStore()
    let clock = TestClock(at(9, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape, priority: Bool = false, laterDay: LocalDay? = nil) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape, laterDay: laterDay, priority: priority)).id
    }
    /// What the app does after every refresh.
    func record() throws { try clew.recordDay(try clew.today()) }
    func board(_ from: Int, _ through: Int) throws -> [BoardDay] { try clew.board(from: day(from), through: day(through)) }

    @Test func aPastDayIsHistorysDayTodayIsTheLiveListALaterDayWhatWaitsForIt() throws {
        let a = try add("a", .today)
        let b = try add("b", .today, priority: true)
        try record()
        try clew.checkIn(itemId: b)
        try record()
        clock.set(at(10, 9))
        try record()
        let call = try add("call", .later, laterDay: day(12))
        let days = try board(9, 12)
        #expect(days.map(\.day) == [day(9), day(10), day(11), day(12)])
        #expect(days.map(\.when) == [.past, .today, .later, .later])
        // The 9th: History's rows, priorities first, done read live.
        let history = try #require(try clew.dayDetail(day(9)))
        #expect(days[0].rows == history.rows && days[0].counts == history.counts)
        #expect(days[0].rows.map(\.id) == [b, a] && days[0].rows.map(\.done) == [true, false])
        // Today: the live list (the once task carried over).
        #expect(days[1].rows.map(\.id) == [a] && days[1].rows.map(\.done) == [false])
        // Later days: what waits for each, none done; no ring.
        #expect(days[2].rows.isEmpty)
        #expect(days[3].rows.map(\.id) == [call] && days[3].rows.map(\.done) == [false])
        #expect(days[3].counts.total == 0)
    }

    @Test func aLaterDayShowsOnlyTasksWaitingForItInGoalsAndLatersOrder() throws {
        _ = try add("walk", .habit(.daily))                         // habits are not shown ahead
        _ = try add("pages", .goal(target: 10))                     // nor goals
        let second = try add("second", .later, laterDay: day(12))
        let moved = try add("moved", .later, laterDay: day(12))
        let third = try add("third", .later, laterDay: day(12))
        _ = try add("plain", .later)                                 // no day: not on the board
        let other = try add("other", .later, laterDay: day(13))
        try clew.moveToToday(itemId: moved)                           // moved to Today: its day is dropped
        let days = try board(9, 13)                                   // the 9th is today
        #expect(days[3].rows.map(\.id) == [second, third])           // Goals & Later's order
        #expect(days[4].rows.map(\.id) == [other])
        #expect(days[0].rows.contains { $0.id == moved } && days[1].rows.isEmpty && days[2].rows.isEmpty)
    }

    @Test func notesGoToTheDayTheyWereWrittenByTheRolloverOldestFirst() throws {
        clock.set(at(9, 22))
        let late = try clew.addNote("late on the 9th")
        clock.set(at(10, 2))                                          // before 4 a.m.: still the 9th
        let night = try clew.addNote("after midnight")
        clock.set(at(10, 5))
        let morning = try clew.addNote("the 10th")
        clock.set(at(10, 6))
        let gone = try clew.addNote("deleted")
        clock.set(at(10, 7))
        let done = try clew.addNote("done")
        try clew.deleteNote(id: gone.id)
        try clew.setNoteDone(id: done.id, true)
        let days = try board(9, 10)
        #expect(days[0].notes.map(\.id) == [late.id, night.id])
        #expect(days[1].notes.map(\.id) == [morning.id, done.id])    // done kept, deleted left out
        #expect(try board(10, 10)[0].notes.map(\.id) == [morning.id, done.id])
        #expect(try board(9, 9)[0].notes.map(\.id) == [late.id, night.id])
    }

    @Test func aDayCarriesItsLevelBestWordsAndFocus() throws {
        let a = try add("a", .today)
        try record()
        try clew.checkIn(itemId: a)
        #expect(try clew.setFeeling(4, on: day(9)))
        #expect(try clew.setBest(a, on: day(9)))
        #expect(try clew.setDiary("Rain\nSun", on: day(9)))
        _ = try clew.addFocusTime(itemId: a, day: day(9), minutes: 45)
        clock.set(at(10, 9))
        try record()
        #expect(try clew.setDiary("  \n", on: day(10)))
        let days = try board(9, 10)
        #expect(days[0].level == 4 && days[0].best == "a" && days[0].diary == "Rain\nSun" && days[0].focusMinutes == 45)
        #expect(days[1].level == nil && days[1].best == nil && days[1].diary == nil && days[1].focusMinutes == 0)
    }

    @Test func aDayWithNoRecordStillShowsItsWordsAndNotes() throws {
        clock.set(at(10, 9))                                          // nothing recorded on the 10th or 11th
        _ = try clew.addNote("an idea")
        clock.set(at(11, 9))
        #expect(try clew.setDiary("Slept in.", on: day(11)))
        clock.set(at(12, 9))
        let days = try board(9, 11)
        #expect(days[0].isEmpty)
        #expect(days[1].rows.isEmpty && days[1].when == .past && days[1].notes.count == 1 && !days[1].isEmpty)
        #expect(days[2].rows.isEmpty && days[2].diary == "Slept in." && !days[2].isEmpty)
    }

    @Test func aTaskFinishedOrTakenBackTakesAnotherPlace() throws {
        let a = try add("a", .today)
        let b = try add("b", .today)
        let c = try add("c", .today)
        let start = try board(9, 10)
        try clew.checkIn(itemId: b)
        let done = try board(9, 10)
        #expect(done[0].cards.map(\.id) == [b, a, c])
        #expect(BoardDay.changedPlace(from: start, to: done) == [day(9): [b]])
        #expect(BoardDay.changedPlace(from: done, to: start) == [day(9): [b]])
        // The first is done: it stays where it is.
        try clew.undoToday(itemId: b)
        try clew.checkIn(itemId: a)
        #expect(BoardDay.changedPlace(from: start, to: try board(9, 10)).isEmpty)
        try clew.undoToday(itemId: a)
        // Its star takes it up too.
        try clew.setPriority(itemId: c, true)
        #expect(BoardDay.changedPlace(from: start, to: try board(9, 10)) == [day(9): [c]])
    }

    @Test func newCardsAndOtherDaysTakeNoOtherPlace() throws {
        _ = try add("a", .today)
        let b = try add("b", .today)
        let start = try board(9, 10)
        #expect(BoardDay.changedPlace(from: start, to: start).isEmpty)
        try clew.checkIn(itemId: b)
        // The same day in another span: another week was opened.
        #expect(BoardDay.changedPlace(from: start, to: try board(9, 11)).isEmpty)
        // One came at the same time: the cards aren't the same ones.
        _ = try add("c", .today)
        #expect(BoardDay.changedPlace(from: start, to: try board(9, 10)).isEmpty)
    }

    @Test func cardsAreDoneFirstThenTheRestPrioritiesFirstInEach() throws {
        _ = try add("p1", .today, priority: true)
        let p2 = try add("p2", .today, priority: true)
        let o1 = try add("o1", .today)
        _ = try add("o2", .today)
        try record()
        try clew.checkIn(itemId: p2)
        try clew.checkIn(itemId: o1)
        try record()
        clock.set(at(10, 9))
        let ninth = try board(9, 9)[0]
        #expect(ninth.rows.map(\.item.title) == ["p1", "p2", "o1", "o2"])       // History's order
        #expect(ninth.cards.map(\.item.title) == ["p2", "o1", "p1", "o2"])
    }

    @Test func oneReadCoversAtMostSixWeeksInOrder() throws {
        #expect(try clew.board(from: day(1), through: day(12, month: 12)).count == 42)
        #expect(throws: ClewError.notAllowed) { try clew.board(from: day(1), through: day(13, month: 12)) }
        #expect(throws: ClewError.notAllowed) { try clew.board(from: day(10), through: day(9)) }
        #expect(try board(9, 9).count == 1)
    }

    @Test func theFirstMonthIsTheEarliestWithARecordALevelWordsOrANote() throws {
        func first() throws -> LocalDay {
            clock.set(at(3, 9, month: 12))
            return try clew.boardFirstMonth()
        }
        clock.set(at(30, 9))
        _ = try clew.setDiary(" \n", on: day(30))                      // blanks are nothing
        #expect(try first() == day(1, month: 12))                    // nothing yet: today's month
        clock.set(at(30, 9))
        _ = try clew.setDiary("Words", on: day(30))
        #expect(try first() == day(1, month: 11))                    // words
        clock.set(at(20, 9, month: 10))
        _ = try clew.addNote("an old idea")
        #expect(try first() == day(1, month: 10))                    // a note
        clock.set(at(15, 9, month: 9))
        _ = try add("a", .today)
        try record()
        #expect(try first() == day(1, month: 9))                     // a day record
        clock.set(at(10, 9, month: 8))
        _ = try clew.setFeeling(3, on: day(10, month: 8))
        #expect(try first() == day(1, month: 8))                     // a level
    }
}
