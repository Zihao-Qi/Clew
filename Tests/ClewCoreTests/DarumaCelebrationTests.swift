import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))!
}

/// SPEC "Daruma" (2026-12-10), "Celebrated once": each Daruma is celebrated at most once.
@Suite struct DarumaCelebrationTests {
    let store = FakeStore()
    let clock = TestClock(at(1, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func task(_ title: String) throws -> UUID { try clew.addItem(NewItem(title: title, shape: .today)).id }

    /// The first launch with Daruma adds every earned one quietly, today's too.
    @Test func theFirstLaunchAddsEveryEarnedOneQuietly() throws {
        _ = try clew.checkIn(itemId: try task("Write"))
        let first = try clew.darumaNews()
        #expect(first.toCelebrate.isEmpty)
        #expect(first.earned == ["done.1"])
        // Quietly added: still nothing to celebrate on the next read; one earned after it is
        // news (the first launch is over).
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 1))).id
        _ = try clew.checkIn(itemId: read)
        #expect(try clew.darumaNews().toCelebrate.map(\.kind) == [.goalRound(goal: read, round: nil)])
    }

    /// One earned today is handed out until it starts showing; undone and earned again,
    /// it is not celebrated twice.
    @Test func oneEarnedTodayIsCelebratedOnce() throws {
        _ = try clew.darumaNews()                      // the first launch, nothing earned
        let write = try task("Write")
        let tick = try clew.checkIn(itemId: write)
        #expect(try clew.darumaNews().toCelebrate.map(\.kind) == [.done(1)])
        // Not shown yet (the menu was on a details page): still handed out.
        #expect(try clew.darumaNews().toCelebrate.map(\.kind) == [.done(1)])
        try clew.markDarumaCelebrated("done.1")
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        try clew.voidCheckIn(id: tick.id, reason: "undo")
        #expect(try clew.darumaNews().earned.isEmpty)
        _ = try clew.checkIn(itemId: write)
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
    }

    /// Undone before it showed: it is no longer handed out.
    @Test func oneUndoneBeforeItShowsIsDropped() throws {
        _ = try clew.darumaNews()
        let tick = try clew.checkIn(itemId: try task("Write"))
        #expect(try clew.darumaNews().toCelebrate.count == 1)
        try clew.voidCheckIn(id: tick.id, reason: "undo")
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
    }

    /// One dated before today (a made-up day, or one not shown before the rollover) is
    /// added quietly.
    @Test func oneDatedBeforeTodayIsAddedQuietly() throws {
        _ = try clew.darumaNews()
        let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
        clock.set(at(3, 9))
        _ = try clew.makeUp(itemId: walk, day: LocalDay(year: 2026, month: 11, day: 2)!)
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        // A goal reached on day 3, the menu never shown that day: on day 4 it is added
        // quietly, not just left out (with the clock set back to day 3 it is not news).
        let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 1))).id
        _ = try clew.checkIn(itemId: read)
        clock.set(at(4, 9))
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        clock.set(at(3, 20))
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        #expect(try clew.darumaNews().earned.contains("goal.round.\(read.uuidString).first"))
    }

    /// The celebrated set only grows: a Daruma no longer earned stays in it.
    @Test func theCelebratedOnesAreKept() throws {
        _ = try clew.darumaNews()
        let write = try task("Write")
        var tick = try clew.checkIn(itemId: write)
        try clew.markDarumaCelebrated("done.1")
        try clew.voidCheckIn(id: tick.id, reason: "undo")
        _ = try clew.checkIn(itemId: try task("Read"))        // another done.1, earned anew
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
        tick = try clew.checkIn(itemId: write)
        // A second done.10 later: celebrating it keeps done.1.
        for n in 1...8 { _ = try clew.checkIn(itemId: try task("T\(n)")) }
        #expect(try clew.darumaNews().toCelebrate.map(\.kind) == [.done(10)])
        try clew.markDarumaCelebrated("done.10")
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
    }

    /// An existing installation already celebrated the first tick. On upgrade the
    /// newly supported seventh day is in the past; only today's other habit is news.
    @Test func pastHabitMilestonesAreQuietWhileTodaysAreNews() throws {
        let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
        let swim = try clew.addItem(NewItem(title: "Swim", shape: .habit(.daily))).id
        for day in 1...8 {
            clock.set(at(day, 9))
            if day <= 7 { _ = try clew.checkIn(itemId: walk) }
            if day >= 2 { _ = try clew.checkIn(itemId: swim) }
        }
        try clew.markDarumaCelebrated("done.1")
        try clew.markDarumaCelebrated("done.10")
        let news = try clew.darumaNews()
        #expect(news.earned.contains("habit.days.\(walk.uuidString).7"))
        #expect(news.toCelebrate.map(\.kind) == [.habitDays(habit: swim, days: 7)])
        clock.set(at(7, 10))
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
    }

    /// 999 distinct active days with gaps, plus a duplicate and a day made up later.
    /// A count of items done, or of every day with a tick, would already be over 1,000.
    private func activityHistory() throws {
        let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
        let read = try clew.addItem(NewItem(title: "Read", shape: .habit(.daily))).id
        let first = clew.currentDay()
        try store.write { w in
            for n in 0..<999 {
                let date = first.adding(days: 2 * n)
                try w.insert(CheckIn(id: UUID(), itemId: walk, localDay: date, at: at(1 + 2 * n, 9),
                                     timeZoneId: "America/New_York", source: .user))
            }
        }
        _ = try clew.checkIn(itemId: read)
        clock.set(at(1999, 9))
        _ = try clew.makeUp(itemId: walk, day: first.adding(days: 1997))
    }

    /// SPEC "How did today feel?" › A Daruma: the 30th day with a face picked earns 省 that
    /// day; a day answered and cleared (a row with no level) is no day looked back.
    @Test func theThirtiethFacePickedEarnsTheFirstShengOnce() throws {
        let first = clew.currentDay()
        try store.write { w in
            for n in 0..<29 {
                try w.save(DayReflection(day: first.adding(days: 2 * n), level: 1 + n % 5, bestItemId: nil, updatedAt: at(1 + 2 * n, 21)))
            }
            try w.save(DayReflection(day: first.adding(days: 59), level: nil, bestItemId: nil, updatedAt: at(60, 21)))
        }
        clock.set(at(60, 21))
        _ = try clew.darumaNews()                      // the first launch
        let key = "looked.back.30"
        #expect(try !clew.darumaShelf().contains { $0.kind == .lookedBack(30) })
        let today = clew.currentDay()
        #expect(try clew.setFeeling(4, on: today))
        #expect(try clew.darumaNews().toCelebrate == [Daruma(kind: .lookedBack(30), day: today)])
        try clew.markDarumaCelebrated(key)
        #expect(try clew.setFeeling(nil, on: today))
        #expect(try !clew.darumaNews().earned.contains(key))
        #expect(try clew.setFeeling(2, on: today))
        let again = try clew.darumaNews()
        #expect(again.earned.contains(key) && again.toCelebrate.isEmpty)
    }

    @Test func aStepAloneCanEarnTheThousandthActiveDayOnce() throws {
        try activityHistory()
        let key = "active.days.1000"
        let before = try clew.darumaNews()
        #expect(!before.earned.contains(key))
        let write = try task("Write")
        let outline = try clew.addStep(taskId: write, title: "Outline").id
        _ = try clew.addStep(taskId: write, title: "Draft")
        try clew.tickStep(id: outline)
        let today = clew.currentDay()
        #expect(try clew.darumaNews().toCelebrate == [Daruma(kind: .activeDays(1000), day: today)])
        try clew.markDarumaCelebrated(key)
        try clew.untickStep(id: outline)
        #expect(try !clew.darumaNews().earned.contains(key))
        try clew.tickStep(id: outline)
        let again = try clew.darumaNews()
        #expect(again.earned.contains(key) && again.toCelebrate.isEmpty)
    }

    @Test func anExistingThousandthActiveDayIsAddedQuietly() throws {
        try activityHistory()
        try clew.markDarumaCelebrated("done.1") // An upgrade, not first launch.
        _ = try clew.checkIn(itemId: try task("Write"))
        clock.set(at(2000, 9))
        let news = try clew.darumaNews()
        #expect(news.earned.contains("active.days.1000") && news.toCelebrate.isEmpty)
        clock.set(at(1999, 10))
        #expect(try clew.darumaNews().toCelebrate.isEmpty)
    }

    /// Several earned at once come in the table's order.
    @Test func severalComeInTheTablesOrder() throws {
        _ = try clew.darumaNews()
        let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 1))).id
        _ = try clew.checkIn(itemId: read)
        #expect(try clew.darumaNews().toCelebrate.map(\.kind) == [.done(1), .goalRound(goal: read, round: nil)])
    }
}
