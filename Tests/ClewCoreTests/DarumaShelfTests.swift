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

/// SPEC "Daruma" (2026-12-10): the shelf is worked out from the data each time it is read.
@Suite struct DarumaShelfTests {
    let store = FakeStore()
    let clock = TestClock(at(1, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func task(_ title: String) throws -> UUID { try clew.addItem(NewItem(title: title, shape: .today)).id }

    /// Undoing the tick that earned it takes the Daruma away; ticking again brings it back.
    @Test func undoTakesADarumaAwayAndTickingBringsItBack() throws {
        let write = try task("Write")
        let tick = try clew.checkIn(itemId: write)
        #expect(try clew.darumaShelf().map(\.kind) == [.done(1)])
        try clew.voidCheckIn(id: tick.id, reason: "undo")
        #expect(try clew.darumaShelf().isEmpty)
        clock.set(at(2, 9))
        _ = try clew.checkIn(itemId: write)
        #expect(try clew.darumaShelf().map(\.day) == [day(2)])
    }

    /// Deleting a task left undone fills its day's ring, and earns no Daruma; deleting a
    /// done one takes none away (*user*, 2027-01-01: deleted tasks leave History's days).
    @Test func deletingATaskNeitherEarnsNorLosesADayAllDone() throws {
        var done: [UUID] = [], open = UUID()
        for d in 1...10 {
            clock.set(at(d, 9))
            done.append(try task("Task \(d)"))
            _ = try clew.checkIn(itemId: done[d - 1])
            if d == 10 { open = try task("Open") }
            try clew.recordDay(try clew.today())
        }
        clock.set(at(11, 9))
        func tenDays() throws -> Bool { try clew.darumaShelf().contains { $0.kind == .daysAllDone(10) } }
        try clew.deleteItem(itemId: open)
        #expect(try clew.daysMonth(year: 2026, month: 11).daysAllDone == 10 && !tenDays())
        try clew.undeleteItem(itemId: open)
        try store.write { try $0.insert(CheckIn(id: UUID(), itemId: open, localDay: day(10), at: at(11, 9),
                                                timeZoneId: "America/New_York", amount: 1, source: .addedLater)) }
        #expect(try tenDays())
        try clew.deleteItem(itemId: done[2])
        #expect(try clew.daysMonth(year: 2026, month: 11).daysAllDone == 9 && tenDays())
    }

    /// Days all done are History's filled rings: past days from their records (done is
    /// live), today from the live list.
    @Test func tenDaysAllDoneComeFromHistorysRings() throws {
        var ticks: [CheckIn] = []
        for d in 1...10 {
            clock.set(at(d, 9))
            let id = try task("Task \(d)")
            ticks.append(try clew.checkIn(itemId: id))
            try clew.recordDay(try clew.today())
        }
        #expect(try clew.darumaShelf().contains { $0.kind == .daysAllDone(10) && $0.day == day(10) })
        // Day 3's tick undone: its ring is no longer full, nine days remain.
        try clew.voidCheckIn(id: ticks[2].id, reason: "undo")
        #expect(try !clew.darumaShelf().contains { $0.kind == .daysAllDone(10) })
        // Today's list not all done: today does not count either.
        clock.set(at(11, 9))
        let open = try task("Open")
        try clew.recordDay(try clew.today())
        _ = try clew.checkIn(itemId: try task("Done"))
        #expect(try !clew.darumaShelf().contains { $0.kind == .daysAllDone(10) })
        _ = try clew.checkIn(itemId: open)
        #expect(try !clew.darumaShelf().contains { $0.kind == .daysAllDone(10) })  // Task 3 carried over, open
        _ = try clew.checkIn(itemId: ticks[2].itemId)
        // Today is the live list, not its record: a task added since and left open counts.
        let late = try task("Late")
        #expect(try !clew.darumaShelf().contains { $0.kind == .daysAllDone(10) })
        _ = try clew.checkIn(itemId: late)
        #expect(try clew.darumaShelf().first { $0.kind == .daysAllDone(10) }?.day == day(11))
    }

    /// The clock set back: a tick dated after today waits for its day.
    @Test func ticksAfterTodayWaitForTheirDay() throws {
        let write = try task("Write")
        let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 1))).id
        clock.set(at(3, 9))
        _ = try clew.checkIn(itemId: write)
        _ = try clew.checkIn(itemId: read)
        clock.set(at(2, 9))
        #expect(try clew.darumaShelf().isEmpty)
        clock.set(at(3, 9))
        #expect(try clew.darumaShelf().map(\.kind) == [.done(1), .goalRound(goal: read, round: nil)])
    }

    /// A deleted goal's own Daruma are not shown; Restore brings them back.
    @Test func aDeletedGoalsDarumaComeBackWithRestore() throws {
        let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 1))).id
        _ = try clew.checkIn(itemId: read)
        #expect(try clew.darumaShelf().map(\.kind) == [.done(1), .goalRound(goal: read, round: nil)])
        try clew.deleteItem(itemId: read)
        #expect(try clew.darumaShelf().map(\.kind) == [.done(1)])
        try clew.restore(try #require(try clew.trash().first))
        #expect(try clew.darumaShelf().map(\.kind) == [.done(1), .goalRound(goal: read, round: nil)])
    }

    /// A habit's days come from its live ticks, made-up days included.
    @Test func aHabitsMadeUpDaysCount() throws {
        clock.set(at(1, 9))
        let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
        clock.set(at(30, 9))
        for d in 1...28 { _ = try clew.makeUp(itemId: walk, day: day(d)) }
        #expect(try !clew.darumaShelf().contains { $0.kind == .habitDays(habit: walk, days: 30) })
        _ = try clew.makeUp(itemId: walk, day: day(29))
        _ = try clew.checkIn(itemId: walk)
        #expect(try clew.darumaShelf().first { $0.kind == .habitDays(habit: walk, days: 30) }?.day == day(30))
    }
}
