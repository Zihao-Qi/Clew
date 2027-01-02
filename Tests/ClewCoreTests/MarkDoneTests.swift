import ClewCore
import ClewDomain
import Foundation
import Testing

/// 2026-11-`d` at `h:m` in New York (Clew's day rolls over at 4 a.m.).
private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
}
private func day(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 11, day: d)! }

/// SPEC "Board" (*user*, 2027-01-02): a past day's empty circle marks it done that day.
/// Items are made Monday Nov 9, unless said.
@Suite struct MarkDoneTests {
    let store = FakeStore()
    let clock = TestClock(at(9, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape)).id
    }
    func live(_ id: UUID) -> [CheckIn] {
        store.state.checkIns.values.filter { $0.itemId == id && !$0.isVoided }.sorted { $0.at < $1.at }
    }
    /// What the app does after every refresh.
    func record() throws { try clew.recordDay(try clew.today()) }
    func row(_ id: UUID, on d: Int) throws -> DayDetail.Row? {
        try clew.board(from: day(d), through: day(d)).first?.rows.first { $0.id == id }
    }
    func isOnToday(_ id: UUID) throws -> Bool { try clew.today().rows.contains { $0.id == id } }

    /// Done on Monday, not today: off Today, Monday's ring filled, no active day. Clicked
    /// again, it is open on Today as before.
    @Test func aTaskNotDoneIsDoneThatDayAndOpenAgain() throws {
        let call = try add("call", .today)
        try record()
        clock.set(at(12, 9))
        #expect(try row(call, on: 9).map { !$0.done && $0.canMarkDone && !$0.canTakeBack } == true)
        let tick = try clew.markDone(itemId: call, on: day(9))
        #expect(tick.localDay == day(9) && tick.source == .addedLater && tick.amount == 1 && tick.at == at(12, 9))
        #expect(live(call).map(\.id) == [tick.id] && store.state.timeBlocks.isEmpty)
        #expect(try row(call, on: 9).map { $0.done && !$0.canMarkDone && $0.canTakeBack } == true)
        #expect(try clew.board(from: day(9), through: day(9)).first?.counts == DayCounts(done: 1, total: 1, gold: 0))
        #expect(try !isOnToday(call) && clew.activeDays().last7 == 0)
        #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: call, on: day(9)) }
        _ = try clew.takeBack(itemId: call, day: day(9))
        #expect(try live(call).isEmpty && isOnToday(call) && row(call, on: 9)?.canMarkDone == true)
    }

    /// Done on one day, its other days' circles can't be clicked: never counted twice.
    @Test func aTaskDoneOnAnotherDayCannotBeMarked() throws {
        let call = try add("call", .today)
        try record()
        clock.set(at(10, 9)); try record()
        clock.set(at(11, 9)); _ = try clew.checkIn(itemId: call); try record()
        #expect(try row(call, on: 10).map { !$0.done && !$0.canMarkDone } == true)
        clock.set(at(12, 9))
        #expect(try row(call, on: 9).map { !$0.done && !$0.canMarkDone } == true)
        #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: call, on: day(10)) }
        #expect(live(call).count == 1)
    }

    /// Only a past day: today has its own circle, and nothing is done ahead.
    @Test func onlyAPastDay() throws {
        let call = try add("call", .today), walk = try add("walk", .habit(.daily))
        for d in [9, 10] {
            #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: call, on: day(d)) }
            #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: walk, on: day(d)) }
        }
        #expect(store.state.checkIns.isEmpty)
        #expect(try row(call, on: 9)?.canMarkDone == false)
    }

    /// A habit is marked on its make-up days; a goal gets one, until its round is reached.
    @Test func habitsAndGoals() throws {
        let walk = try add("walk", .habit(.daily)), read = try add("read", .goal(target: 2))
        _ = try clew.moveToToday(itemId: read)
        try record()
        clock.set(at(12, 9))
        #expect(try row(walk, on: 9)?.canMarkDone == true && row(read, on: 9)?.canMarkDone == true)
        #expect(try clew.markDone(itemId: read, on: day(9)).amount == 1)
        #expect(try row(read, on: 9).map { $0.done && !$0.canMarkDone && $0.canTakeBack } == true)
        _ = try clew.takeBack(itemId: read, day: day(9))
        _ = try clew.checkIn(itemId: read); _ = try clew.checkIn(itemId: read)
        #expect(try row(read, on: 9)?.canMarkDone == false)
        #expect(throws: ClewError.goalReached) { try clew.markDone(itemId: read, on: day(9)) }
        #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: walk, on: day(8)) }
        #expect(live(read).count == 2 && live(walk).isEmpty)
    }

    /// A habit made in Los Angeles at 2 a.m., still Monday there, is a Tuesday's in New York:
    /// its Monday card can't be marked, as Edit offers no Monday to make up.
    @Test func aDayBeforeItWasMadeWhereTheMacIsNow() throws {
        clock.set(at(10, 5))
        let west = Clew(store: store, clock: clock, zones: FixedZone("America/Los_Angeles"))
        let walk = try west.addItem(NewItem(title: "walk", shape: .habit(.daily))).id
        try west.recordDay(try west.today())
        clock.set(at(12, 9))
        #expect(try west.board(from: day(9), through: day(9)).first?.rows.first?.canMarkDone == true)
        #expect(try row(walk, on: 9).map { !$0.done && !$0.canMarkDone } == true)
    }

    /// Archived since: its past cards can't be marked.
    @Test func anArchivedTaskStaysAsItWas() throws {
        let call = try add("call", .today)
        try record()
        clock.set(at(12, 9)); try clew.archive(itemId: call)
        #expect(try row(call, on: 9).map { !$0.done && !$0.canMarkDone } == true)
        #expect(throws: ClewError.notAllowed) { try clew.markDone(itemId: call, on: day(9)) }
    }

    /// A task moved on to a later day stops waiting for it.
    @Test func aTaskWaitingForALaterDayStopsWaiting() throws {
        let call = try add("call", .today)
        try record()
        clock.set(at(12, 9))
        try clew.moveTask(itemId: call, from: .today, to: .day(day(14)), today: day(12))
        #expect(try clew.today().waiting[call] == day(14))
        _ = try clew.markDone(itemId: call, on: day(9))
        #expect(try clew.today().waiting[call] == nil && clew.today().goalsAndLater.isEmpty && !isOnToday(call))
        _ = try clew.takeBack(itemId: call, day: day(9))
        #expect(try clew.today().waiting[call] == day(14))
    }

    /// Today's block goes with the task and comes back with it, also after an Undo of the
    /// take back; one whose time has passed meanwhile does not, or it would tick at once.
    @Test func todaysBlockGoesAndComesBack() throws {
        let call = try add("call", .today), rent = try add("rent", .today)
        try record()
        clock.set(at(12, 9))
        let b = try clew.placeOnTimeline(itemId: call, start: at(12, 10)).id
        let other = try clew.placeOnTimeline(itemId: rent, start: at(12, 11)).id
        func removed(_ id: UUID) -> Bool { store.state.timeBlocks[id]?.removedAt != nil }
        _ = try clew.markDone(itemId: call, on: day(9))
        #expect(removed(b) && !removed(other))
        clock.set(at(12, 9, 1))
        let taken = try clew.takeBack(itemId: call, day: day(9))
        #expect(!removed(b))
        try clew.putBack(taken)
        #expect(removed(b) && live(call).count == 1)
        clock.set(at(12, 9, 2))
        _ = try clew.takeBack(itemId: call, day: day(9))
        #expect(!removed(b))
        _ = try clew.markDone(itemId: call, on: day(9))
        clock.set(at(12, 12))
        _ = try clew.takeBack(itemId: call, day: day(9))
        try clew.settleBlocks()
        #expect(try removed(b) && live(call).isEmpty && isOnToday(call))
    }
}
