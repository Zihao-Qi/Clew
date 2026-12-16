import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
}
private func day(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 11, day: d)! }

/// SPEC 2026-12-02, "Making up a missed day". Items are made Monday Nov 9, 09:00; the
/// tests run on Friday Nov 13 unless they say otherwise.
@Suite struct MakeUpTests {
    let store = FakeStore()
    let clock = TestClock(at(9, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape)).id
    }
    func item(_ id: UUID) throws -> Item { try #require(try clew.item(id: id)) }
    /// The item's row on Today or in Goals & Later (goals live there).
    func row(_ id: UUID) throws -> TodayRow? {
        let list = try clew.today()
        return (list.rows + list.goalsAndLater).first { $0.id == id }
    }
    func perDay(_ id: UUID) throws -> [LocalDay: Int] { try #require(try clew.details(itemId: id)).stats.amountByDay }

    @Test func fromTheCreationDayToYesterday() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(13, 9))
        #expect(try clew.makeUpDays(for: item(walk)) == day(9)...day(12))
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: walk, day: day(8)) }   // before it was made
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: walk, day: day(13)) }  // today: tick it
        try clew.makeUp(itemId: walk, day: day(9))
        try clew.makeUp(itemId: walk, day: day(12))
        // At 1 a.m. Saturday the Clew day is still Friday: yesterday is Thursday.
        clock.set(at(14, 1))
        #expect(try clew.makeUpDays(for: item(walk)) == day(9)...day(12))
        // Made today: no days.
        let new = try add("new", .habit(.daily))
        #expect(try clew.makeUpDays(for: item(new)) == nil)
    }

    @Test func aHabitIsDoneThatDayOnceAndCountsThere() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(13, 9))
        let late = try clew.makeUp(itemId: walk, day: day(11))
        #expect(late.localDay == day(11) && late.at == at(13, 9) && late.source == .addedLater && late.amount == 1)
        #expect(throws: ClewError.alreadyDone) { try clew.makeUp(itemId: walk, day: day(11)) }
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: walk, day: day(10), amount: 2) }
        #expect(try perDay(walk) == [day(11): 1])
        // Not today's: the row is still to do, and today's count is unchanged.
        let today = try clew.today()
        #expect(today.rows.first?.state == .due && today.done == 0 && today.total == 1)
        #expect(try clew.activeDays().last7 == 0)                       // not a day Clew was used
    }

    /// The Board's take back (SPEC "Board", step 4, *user* 2026-12-16): every live tick
    /// of a habit that day, made on the day or added later, voided; the day stays active
    /// for the one made on it; the habit can then be made up again.
    @Test func aPastHabitsTicksAreTakenBackAndItsDayStaysActive() throws {
        let walk = try add("walk", .habit(.daily))
        let read = try add("read", .habit(.daily))
        clock.set(at(10, 9))
        let own = try clew.checkIn(itemId: walk)                         // on Tuesday itself
        _ = try clew.checkIn(itemId: read)
        clock.set(at(13, 9))
        let late = try clew.makeUp(itemId: walk, day: day(11))
        #expect(try perDay(walk) == [day(10): 1, day(11): 1])
        #expect(try clew.takeBack(itemId: walk, day: day(10)).map(\.id) == [own.id])
        #expect(try clew.takeBack(itemId: walk, day: day(11)).map(\.id) == [late.id])
        #expect(try perDay(walk).isEmpty)
        #expect(try perDay(read) == [day(10): 1])                         // only that habit
        #expect(store.state.checkIns[own.id]?.isVoided == true && store.state.checkIns[own.id] != nil)
        #expect(try clew.activeDays().last7 == 1)                         // Tuesday: Clew was used
        // Nothing left that day: nothing to take back; made up again, it counts there.
        #expect(throws: ClewError.checkInNotFound) { try clew.takeBack(itemId: walk, day: day(10)) }
        _ = try clew.makeUp(itemId: walk, day: day(10))
        #expect(try perDay(walk) == [day(10): 1])
    }

    @Test func takeBackKeepsToAHabitsMakeUpDays() throws {
        let walk = try add("walk", .habit(.daily))
        let task = try add("call", .today)
        let goal = try add("pages", .goal(target: 50))
        clock.set(at(10, 9))
        _ = try clew.checkIn(itemId: task)
        _ = try clew.checkIn(itemId: goal)
        _ = try clew.checkIn(itemId: walk)
        clock.set(at(13, 9))
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: task, day: day(10)) }       // not a habit
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: goal, day: day(10)) }       // a goal neither
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: walk, day: day(8)) }        // before it was made
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: walk, day: day(13)) }       // today: the menu's undo
        try clew.archive(itemId: walk)
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: walk, day: day(10)) }       // archived
        #expect(try perDay(walk) == [day(10): 1] && (try perDay(task)) == [day(10): 1])
    }

    /// A tick recorded by a block on that day's timeline is not taken back: nothing changes.
    @Test func aTickMadeByThatDaysTimelineIsNotTakenBack() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(10, 9))
        let own = try clew.checkIn(itemId: walk)
        let byBlock = CheckIn(id: UUID(), itemId: walk, localDay: day(10), at: at(10, 10), timeZoneId: "America/New_York",
                              source: .timeline)
        try store.write { try $0.insert(byBlock) }
        clock.set(at(13, 9))
        #expect(throws: ClewError.tickedOnTimeline) { try clew.takeBack(itemId: walk, day: day(10)) }
        #expect(store.state.checkIns[own.id]?.isVoided == false && store.state.checkIns[byBlock.id]?.isVoided == false)
    }

    @Test func aHabitTickedOnTheDayCannotBeMadeUp() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(10, 20))
        try clew.checkIn(itemId: walk)
        clock.set(at(13, 9))
        #expect(throws: ClewError.alreadyDone) { try clew.makeUp(itemId: walk, day: day(10)) }
        let tuesday = try clew.missedDay(itemId: walk, day: day(10))
        #expect(tuesday.added.isEmpty && tuesday.tickedOnTheDay == 1)
    }

    @Test func aGoalGetsAnAmountUpToWhatIsLeft() throws {
        let read = try add("read", .goal(target: 10))
        clock.set(at(13, 9))
        for _ in 0..<5 { try clew.checkIn(itemId: read) }
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: read, day: day(11), amount: 0) }
        #expect(throws: ClewError.onlyLeft(5)) { try clew.makeUp(itemId: read, day: day(11), amount: 6) }
        #expect(throws: ClewError.onlyLeft(5)) { try clew.makeUp(itemId: read, day: day(11), amount: 50_000) }
        try clew.makeUp(itemId: read, day: day(11), amount: 3)
        #expect(try perDay(read) == [day(11): 3, day(13): 5])
        try clew.makeUp(itemId: read, day: day(10), amount: 2)          // exactly what is left: reached
        #expect(throws: ClewError.goalReached) { try clew.makeUp(itemId: read, day: day(9)) }
        #expect(try row(read)?.progressAmount == 10)
    }

    @Test func aGoalReachedByMakingUpShowsItsChoicesTodayOnly() throws {
        let read = try add("read", .goal(target: 4))
        clock.set(at(13, 9))
        try clew.makeUp(itemId: read, day: day(11), amount: 4)          // no tick today
        let reached = try #require(try row(read))
        #expect(reached.progressAmount == 4 && reached.todayAmount == 0)
        #expect(try clew.today().total == 0)                            // not in today's count
        clock.set(at(14, 9))                                            // the next day: hidden, as before
        #expect(try row(read) == nil)
    }

    @Test func removeVoidsOnlyAddedLaterTicksOfTheRoundUnderWay() throws {
        let read = try add("read", .goal(target: 4))
        clock.set(at(13, 9))
        try clew.checkIn(itemId: read)
        let late = try clew.makeUp(itemId: read, day: day(11), amount: 3)   // reached
        let friday = try #require(try row(read))
        #expect(friday.progressAmount == 4)
        #expect(try clew.missedDay(itemId: read, day: day(11)).added.map(\.id) == [late.id])
        let own = try #require(store.state.checkIns.values.first { $0.source == .user })
        #expect(throws: ClewError.notAllowed) { try clew.removeMadeUp(checkInId: own.id) }
        try clew.removeMadeUp(checkInId: late.id)                         // un-reaches the round
        #expect(store.state.checkIns[late.id]?.voidReason == "removed")
        #expect(try row(read)?.progressAmount == 1)
        #expect(throws: ClewError.checkInNotFound) { try clew.removeMadeUp(checkInId: late.id) }
        #expect(try clew.missedDay(itemId: read, day: day(11)).added.isEmpty)
        // After Next round, an earlier round's tick stays.
        let again = try clew.makeUp(itemId: read, day: day(11), amount: 3)
        clock.set(at(13, 9, 1))
        try clew.startNextRound(itemId: read)
        #expect(throws: ClewError.notAllowed) { try clew.removeMadeUp(checkInId: again.id) }
        #expect(try clew.missedDay(itemId: read, day: day(11)).added.isEmpty)   // not offered
    }

    /// No cap but what is left (review: an invented 9,999 refused a big goal's day).
    @Test func aBigGoalTakesABigAmount() throws {
        let words = try add("words", .goal(target: 50_000))
        clock.set(at(13, 9))
        try clew.makeUp(itemId: words, day: day(12), amount: 12_000)
        #expect(try perDay(words) == [day(12): 12_000])
    }

    @Test func onlyHabitsAndGoalsOnTodayOrLater() throws {
        let once = try add("once", .today)
        let link = try clew.addItem(NewItem(title: "link", url: URL(string: "https://example.com")!, shape: .later)).id
        let walk = try add("walk", .habit(.daily))
        clock.set(at(13, 9))
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: once, day: day(11)) }
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: link, day: day(11)) }
        try clew.archive(itemId: walk)
        #expect(throws: ClewError.notAllowed) { try clew.makeUp(itemId: walk, day: day(11)) }
        #expect(throws: ClewError.itemNotFound) { try clew.makeUp(itemId: UUID(), day: day(11)) }
    }

    /// A 3x/week habit done Mon and Tue, made up for Wed on Thu: done for the week.
    @Test func aHabitMadeUpThisWeekCanFinishTheWeek() throws {
        let gym = try add("gym", .habit(.timesPerWeek(3)))
        try clew.checkIn(itemId: gym)                                    // Mon
        clock.set(at(10, 9))
        try clew.checkIn(itemId: gym)                                    // Tue
        clock.set(at(12, 9))                                             // Thu
        #expect(try clew.today().rows.contains { $0.id == gym })
        try clew.makeUp(itemId: gym, day: day(11))
        #expect(try clew.today().rows.contains { $0.id == gym } == false)
    }
}
