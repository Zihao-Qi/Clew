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

/// SPEC "Days: a month of rings" (2026-12-07). Items are made Monday Nov 9, 09:00.
@Suite struct DaysTests {
    let store = FakeStore()
    let clock = TestClock(at(9, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape, priority: Bool = false) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape, priority: priority)).id
    }
    /// What the app does after every refresh.
    func record() throws { try clew.recordDay(try clew.today()) }
    func stored(_ d: LocalDay) throws -> DayRecord? { store.state.dayRecords[d] }
    func counts(_ d: LocalDay) throws -> DayCounts? {
        try clew.daysMonth(year: d.year, month: d.month).days[d]
    }

    @Test func aPassedDayKeepsWhatItsListCountedWithPrioritiesFirst() throws {
        let a = try add("a", .today)
        let b = try add("b", .today, priority: true)
        try record()
        try clew.checkIn(itemId: b)
        try record()
        clock.set(at(10, 9))
        #expect(try counts(day(9)) == DayCounts(done: 1, total: 2, gold: 1))
        let detail = try #require(try clew.dayDetail(day(9)))
        #expect(detail.rows.map(\.id) == [b, a])
        #expect(detail.rows.map(\.done) == [true, false] && detail.rows.map(\.priority) == [true, false])
        #expect(detail.counts == DayCounts(done: 1, total: 2, gold: 1))
        // The once task carried over to the 10th is that day's, not the 9th's again.
        try record()
        #expect(try stored(day(10))?.itemIds == [a])
        #expect(try stored(day(9))?.itemIds == [b, a])         // Today's order: priorities first
    }

    @Test func theSelectedDayShowsItsDiaryWhenItHasWords() throws {
        // SPEC "A few words" (*user* 2026-12-15): History shows the day's diary.
        _ = try add("a", .today)
        try record()
        try clew.setDiary("Quiet day.\n\nGood tea.", on: day(9))
        clock.set(at(10, 9))
        try record()
        try clew.setDiary(" \n ", on: day(10))
        clock.set(at(11, 9))
        #expect(try clew.dayDetail(day(9))?.diary == "Quiet day.\n\nGood tea.")
        #expect(try #require(try clew.dayDetail(day(10))).diary == nil)        // only blanks: none
    }

    @Test func anUndonePriorityIsNoGold() throws {
        let a = try add("a", .today, priority: true)
        _ = try add("b", .today)
        try record()
        clock.set(at(10, 9))
        #expect(try counts(day(9)) == DayCounts(done: 0, total: 2, gold: 0))
        let first = try #require(try clew.dayDetail(day(9))?.rows.first)
        #expect(first.id == a && first.priority && !first.done)
    }

    @Test func doneIsReadLiveFromTheTicksDatedThatDay() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(10, 9))
        try record()
        clock.set(at(11, 9))
        #expect(try counts(day(10)) == DayCounts(done: 0, total: 1, gold: 0))
        let late = try clew.makeUp(itemId: walk, day: day(10))
        #expect(try counts(day(10)) == DayCounts(done: 1, total: 1, gold: 0))
        try clew.removeMadeUp(checkInId: late.id)
        #expect(try counts(day(10)) == DayCounts(done: 0, total: 1, gold: 0))
    }

    @Test func nothingIsWrittenWhenTheListIsUnchanged() throws {
        _ = try add("a", .today)
        try record()
        let first = try #require(try stored(day(9)))
        clock.set(at(9, 15))
        try record()
        #expect(try stored(day(9))?.updatedAt == first.updatedAt)
    }

    @Test func anEmptyDayIsRecordedAsSeenAndClearsLaterToo() throws {
        try record()
        #expect(try stored(day(9))?.itemIds == [])
        let a = try add("a", .today)
        try record()
        try clew.deleteItem(itemId: a)
        try record()
        #expect(try stored(day(9))?.itemIds == [])
        clock.set(at(10, 9))
        #expect(try counts(day(9)) == nil)
        #expect(try clew.dayDetail(day(9)) == nil)
        // An empty day is no ring, so ‹ does not stop there.
        #expect(try clew.daysMonth(year: 2026, month: 11).firstMonth == day(1))
        #expect(try clew.daysMonth(year: 2026, month: 11).days.isEmpty)
    }

    @Test func aPassedDayIsFrozenOnceALaterDayHasARecord() throws {
        let a = try add("a", .today)
        try record()
        clock.set(at(10, 9))
        try record()
        // The clock goes back to the 9th: a done (on the 10th) and deleted, the 9th stays.
        clock.set(at(9, 22))
        _ = try add("b", .today)
        try clew.deleteItem(itemId: a)
        try record()
        #expect(try stored(day(9))?.itemIds == [a])
    }

    @Test func aRecordAWeekAheadStillFreezes() throws {
        let a = try add("a", .today)
        try store.write { try $0.save(DayRecord(day: day(16), itemIds: [a], priorityIds: [], updatedAt: at(9, 9))) }
        try record()
        #expect(try stored(day(9)) == nil)
    }

    @Test func aStrayRecordMoreThanAWeekAheadFreezesNothing() throws {
        let a = try add("a", .today)
        try store.write { try $0.save(DayRecord(day: day(17), itemIds: [a], priorityIds: [], updatedAt: at(9, 9))) }
        try record()
        #expect(try stored(day(9))?.itemIds == [a])
        #expect(try counts(day(17)) == nil)                     // a day after today shows no ring
    }

    @Test func aGoalGivenANextRoundTheSameDayStaysInTheDayDone() throws {
        let read = try add("read", .goal(target: 1))
        try clew.checkIn(itemId: read)
        try record()
        #expect(try stored(day(9))?.itemIds == [read])
        clock.set(at(9, 10))
        _ = try clew.startNextRound(itemId: read)
        #expect(try clew.today().total == 0)
        try record()
        #expect(try stored(day(9))?.itemIds == [read])
        clock.set(at(10, 9))
        #expect(try counts(day(9)) == DayCounts(done: 1, total: 1, gold: 0))
    }

    @Test func aTaskTickedThenDeletedTheSameDayLeavesTheDay() throws {
        let a = try add("a", .today)
        _ = try add("b", .today)
        try clew.checkIn(itemId: a)
        try record()
        try clew.deleteItem(itemId: a)
        try record()
        #expect(try stored(day(9))?.itemIds.contains(a) == false)
        // A goal too, though a ticked goal otherwise stays in its day.
        let read = try add("read", .goal(target: 30))
        try clew.checkIn(itemId: read)
        try record()
        try clew.deleteItem(itemId: read)
        try record()
        #expect(try stored(day(9))?.itemIds.contains(read) == false)
    }

    @Test func prioritiesAreTodaysRowsAsTheyLastStood() throws {
        let a = try add("a", .today, priority: true)
        try record()
        #expect(try stored(day(9))?.priorityIds == [a])
        try clew.setPriority(itemId: a, false)
        try record()
        #expect(try stored(day(9))?.priorityIds == [])
    }

    @Test func todayIsTheLiveListAndTheMonthLineCountsEveryRing() throws {
        let a = try add("a", .today, priority: true)
        let b = try add("b", .today)
        try clew.checkIn(itemId: a)
        try clew.checkIn(itemId: b)
        try record()
        clock.set(at(10, 9))
        let c = try add("c", .today, priority: true)
        try clew.checkIn(itemId: c)
        _ = try add("d", .today)
        // Nothing recorded for the 10th yet: today's cell is the live list's.
        let month = try clew.daysMonth(year: 2026, month: 11)
        #expect(month.days[day(10)] == DayCounts(done: 1, total: 2, gold: 1))
        #expect(month.days[day(9)] == DayCounts(done: 2, total: 2, gold: 1))
        #expect(month.daysAllDone == 1)
        #expect(month.prioritiesDone == 2)                    // the all done day's too
        #expect(month.firstMonth == day(1))
        let detail = try #require(try clew.dayDetail(day(10)))
        #expect(detail.rows.map(\.item.title) == ["c", "d"])
        // Days after today, and other months, have no rings.
        #expect(try clew.dayDetail(day(11)) == nil)
        #expect(try clew.daysMonth(year: 2026, month: 12).days.isEmpty)
    }

    @Test func theFirstMonthIsTheEarliestDayWithARing() throws {
        let a = try add("a", .today)
        #expect(try clew.daysMonth(year: 2026, month: 11).firstMonth == day(1))
        try store.write { try $0.save(DayRecord(day: day(20, month: 10), itemIds: [a], priorityIds: [], updatedAt: at(9, 9))) }
        try store.write { try $0.save(DayRecord(day: day(5, month: 9), itemIds: [], priorityIds: [], updatedAt: at(9, 9))) }
        #expect(try clew.daysMonth(year: 2026, month: 11).firstMonth == day(1, month: 10))
    }

    @Test func todaysDetailListsGoalsTickedBelowAfterTodaysRows() throws {
        let read = try add("read", .goal(target: 30))
        let a = try add("a", .today)
        _ = try add("someday", .later)                             // below, not ticked: not the day's
        try clew.checkIn(itemId: read)
        try record()
        #expect(try stored(day(9))?.itemIds == [a, read])
        let detail = try #require(try clew.dayDetail(day(9)))
        #expect(detail.rows.map(\.id) == [a, read] && detail.rows.map(\.priority) == [false, false])
        #expect(detail.counts == DayCounts(done: 1, total: 2, gold: 0))
    }

    @Test func aPriorityTickedBelowIsNoGold() throws {
        // Moved to Later it keeps its mark, which Goals & Later does not show.
        let a = try add("a", .today, priority: true)
        try clew.moveToLater(itemId: a)
        try clew.checkIn(itemId: a)
        try record()
        #expect(try stored(day(9))?.itemIds == [a] && stored(day(9))?.priorityIds == [])
        #expect(try clew.dayDetail(day(9))?.rows.map(\.priority) == [false])
        #expect(try clew.dayDetail(day(9))?.counts.gold == 0)
    }

    /// A deleted task is gone from its past days (*user*, 2027-01-01): row, ring, gold and
    /// best, in History and on the Board; Restore brings all of it back.
    @Test func aDeletedItemLeavesItsPastDaysUntilRestored() throws {
        let bank = try add("call the bank", .today, priority: true)
        let rent = try add("pay rent", .today)
        try clew.checkIn(itemId: bank)
        try record()
        try clew.setFeeling(4, on: day(9))
        try clew.setBest(bank, on: day(9))
        clock.set(at(10, 9))
        func month() throws -> DaysMonth { try clew.daysMonth(year: 2026, month: 11) }
        func board() throws -> BoardDay? { try clew.board(from: day(9), through: day(9)).first }
        let full = DayCounts(done: 1, total: 2, gold: 1), left = DayCounts(done: 0, total: 1, gold: 0)
        let before = try clew.dayDetail(day(9))
        #expect(before?.counts == full && before?.best == "call the bank")
        try clew.deleteItem(itemId: bank)
        let detail = try clew.dayDetail(day(9))
        #expect(detail?.rows.map(\.id) == [rent] && detail?.counts == left)
        #expect(detail?.level == 4 && detail?.best == nil)
        #expect(try month().days[day(9)] == left && month().bests.isEmpty)
        #expect(try board()?.rows.map(\.id) == [rent] && board()?.counts == left && board()?.best == nil)
        #expect(try clew.doneSoFar().perDay[day(9)] == 1)          // what was done stays done
        try clew.undeleteItem(itemId: bank)
        let back = try clew.dayDetail(day(9))
        #expect(back?.rows.map(\.id) == before?.rows.map(\.id) && back?.counts == full && back?.best == "call the bank")
        #expect(try month().days[day(9)] == full && month().bests == [day(9): "call the bank"])
        // Every task of a day deleted: a day with no ring.
        for id in [bank, rent] { try clew.deleteItem(itemId: id) }
        #expect(try clew.dayDetail(day(9)) == nil && month().days[day(9)] == nil)
    }

    /// ‹ stops at the first month with a ring: not at one whose tasks were all deleted.
    @Test func theFirstMonthIsOneThatStillHasATask() throws {
        func first(_ month: Int) -> LocalDay { LocalDay(year: 2026, month: month, day: 1)! }
        func firsts() throws -> [LocalDay] { [try clew.daysMonth(year: 2026, month: 12).firstMonth, try clew.boardFirstMonth()] }
        clock.set(at(5, 9, month: 9))
        let a = try add("a", .today)
        try clew.checkIn(itemId: a)
        try record()
        clock.set(at(5, 9, month: 10))
        let b = try add("b", .today)
        try clew.checkIn(itemId: b)
        try record()
        clock.set(at(5, 9, month: 12))
        #expect(try firsts() == [first(9), first(9)])
        try clew.deleteItem(itemId: a)
        #expect(try firsts() == [first(10), first(10)])
        try clew.deleteItem(itemId: b)
        #expect(try firsts() == [first(12), first(12)])
        try clew.undeleteItem(itemId: a)
        #expect(try firsts() == [first(9), first(9)])
    }

    /// A collection's item leaves when its site's list does, which can mean finished.
    @Test func aCollectionsItemKeepsItsDay() throws {
        let post = try add("a post", .today)
        try clew.checkIn(itemId: post)
        try record()
        clock.set(at(10, 9))
        try store.write { w in
            var item = try #require(try w.item(id: post))
            item.source = .extensionX
            item.deletedAt = at(10, 9)
            try w.update(item)
        }
        #expect(try clew.dayDetail(day(9))?.rows.map(\.id) == [post])
        #expect(try counts(day(9)) == DayCounts(done: 1, total: 1, gold: 0))
    }

    @Test func makingUpAnItemNotOnThatDaysListAddsNoPart() throws {
        _ = try add("a", .today)
        try record()
        let walk = try add("walk", .habit(.daily))                 // made after the 9th was last seen
        clock.set(at(11, 9))
        _ = try clew.makeUp(itemId: walk, day: day(9))
        #expect(try counts(day(9)) == DayCounts(done: 0, total: 1, gold: 0))
    }

    @Test func theDetailHasThatDaysFocusTime() throws {
        let a = try add("a", .today)
        try record()
        _ = try clew.addFocusTime(itemId: a, day: day(9), minutes: 50)
        clock.set(at(10, 9))
        _ = try clew.addFocusTime(itemId: a, day: day(10), minutes: 5)
        #expect(try clew.dayDetail(day(9))?.focusMinutes == 50)
    }

    @Test func exportsCarryTheDaysAndOlderFilesReadAsNone() throws {
        let a = try add("a", .today)
        try record()
        let records = try store.read { try $0.allRecords() }
        #expect(records.dayRecords.map(\.itemIds) == [[a]])
        let data = try JSONEncoder().encode(records)
        #expect(try JSONDecoder().decode(ExportRecords.self, from: data).dayRecords == records.dayRecords)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["dayRecords"] = nil
        let oldData = try JSONSerialization.data(withJSONObject: old)
        #expect(try JSONDecoder().decode(ExportRecords.self, from: oldData).dayRecords.isEmpty)
    }
}

@Suite struct DaysSectionRulesTests {
    func month(_ m: Int, days: [LocalDay: DayCounts] = [:], first: LocalDay = day(1, month: 10)) -> DaysMonth {
        DaysMonth(year: 2026, month: m, today: day(9), days: days, firstMonth: first)
    }
    let ring = DayCounts(done: 1, total: 2, gold: 0)

    @Test func theArrowsStopAtTheFirstRingAndAtTodaysMonth() {
        #expect(month(11).canGoBack && !month(11).canGoForward)
        #expect(!month(10).canGoBack && month(10).canGoForward)
        #expect(!month(11, first: day(1)).canGoBack)                    // no ring before this month
    }

    @Test func openingSelectsTodayOnlyWithARing() {
        #expect(month(11, days: [day(9): ring]).openingSelection == day(9))
        #expect(month(11, days: [day(8): ring]).openingSelection == nil)
    }

    @Test func aSelectionStaysOnlyOnADayWithARingInTheMonth() {
        let m = month(11, days: [day(8): ring])
        #expect(m.keeping(day(8)) == day(8))
        #expect(m.keeping(day(7)) == nil)                               // no ring (any more)
        #expect(month(10).keeping(day(8)) == nil)                       // another month
        #expect(m.keeping(nil) == nil)
    }

    @Test func theMonthShownStaysBetweenTheEnds() {
        #expect(DaysMonth.clamped(day(15, month: 9), firstMonth: day(1, month: 10), today: day(9)) == day(1, month: 10))
        #expect(DaysMonth.clamped(day(3, month: 12), firstMonth: day(1, month: 10), today: day(9)) == day(1))
        #expect(DaysMonth.clamped(day(20, month: 10), firstMonth: day(1, month: 10), today: day(9)) == day(1, month: 10))
    }
}
