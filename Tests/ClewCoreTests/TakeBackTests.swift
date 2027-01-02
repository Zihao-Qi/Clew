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

/// SPEC "Board", "Not finished" (*user*, 2027-01-01): what was done on a past day taken
/// back, the task kept, and its Undo. Items are made Monday Nov 9.
@Suite struct TakeBackTests {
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

    /// A once task done on Tuesday: open again on Today, faint on its day, and the day
    /// stays active. Undo: done that day again, just as it was.
    @Test func aTaskDoneOnAPastDayIsOpenAgainAndUndoPutsItBack() throws {
        let call = try add("call", .today)
        let rent = try add("rent", .today)
        clock.set(at(10, 9))
        let own = try clew.checkIn(itemId: call)
        _ = try clew.checkIn(itemId: rent)
        try clew.rate(checkInId: own.id, rating: 5)
        try record()
        clock.set(at(13, 9))
        #expect(try row(call, on: 10)?.canTakeBack == true && !clew.today().rows.contains { $0.id == call })
        let before = live(call)[0]
        let taken = try clew.takeBack(itemId: call, day: day(10))
        #expect(taken.ticks.map(\.id) == [own.id] && live(call).isEmpty && live(rent).count == 1)
        #expect(try row(call, on: 10).map { !$0.done && !$0.canTakeBack } == true)
        #expect(try clew.board(from: day(10), through: day(10)).first?.counts == DayCounts(done: 1, total: 2, gold: 0))
        #expect(try clew.today().rows.contains { $0.id == call && !$0.isDone })
        #expect(try clew.activeDays().last7 == 1)
        try clew.putBack(taken)
        let back = try #require(live(call).first)
        #expect(live(call).count == 1 && back.id != own.id && back.localDay == day(10) && back.at == before.at)
        #expect(back.rating == 5 && back.ratedAt == before.ratedAt && back.source == .user && back.amount == 1)
        #expect(try !clew.today().rows.contains { $0.id == call })
        #expect(try row(call, on: 10)?.done == true)
    }

    /// Every live tick of a habit that day, made on it or added later, and only that day's.
    @Test func aHabitLosesThatDayOnly() throws {
        let walk = try add("walk", .habit(.daily))
        clock.set(at(10, 9))
        let own = try clew.checkIn(itemId: walk)
        clock.set(at(13, 9))
        let late = try clew.makeUp(itemId: walk, day: day(11))
        #expect(try clew.takeBack(itemId: walk, day: day(10)).ticks.map(\.id) == [own.id])
        #expect(live(walk).map(\.id) == [late.id])
        #expect(store.state.checkIns[own.id]?.isVoided == true)            // voided, never deleted
        #expect(throws: ClewError.checkInNotFound) { try clew.takeBack(itemId: walk, day: day(10)) }
        _ = try clew.makeUp(itemId: walk, day: day(10))
        #expect(live(walk).map(\.localDay).sorted() == [day(10), day(11)])
        // Archived since: what was done can still be taken back.
        try clew.archive(itemId: walk)
        #expect(try clew.takeBack(itemId: walk, day: day(11)).ticks.map(\.id) == [late.id])
    }

    /// A goal: one count at a time, the latest first; a round that Next round closed stays.
    @Test func aGoalLosesItsLatestCountOfThatDay() throws {
        let read = try add("read", .goal(target: 4))
        clock.set(at(10, 9)); _ = try clew.checkIn(itemId: read)
        clock.set(at(10, 11)); let second = try clew.checkIn(itemId: read)
        try record()
        clock.set(at(11, 9)); _ = try clew.checkIn(itemId: read)
        clock.set(at(12, 9))
        let taken = try clew.takeBack(itemId: read, day: day(10))
        #expect(taken.ticks.map(\.id) == [second.id] && live(read).count == 2)
        #expect(try row(read, on: 10).map { $0.done && $0.canTakeBack } == true)     // one left that day
        try clew.putBack(taken)
        #expect(live(read).count == 3)
        // No room left since: refused, nothing written.
        let again = try clew.takeBack(itemId: read, day: day(10))
        _ = try clew.checkIn(itemId: read); _ = try clew.checkIn(itemId: read)
        #expect(throws: ClewError.taskChanged) { try clew.putBack(again) }
        #expect(live(read).count == 4)
        // Reached, and a next round begun: the old round is as it was.
        clock.set(at(12, 10)); _ = try clew.startNextRound(itemId: read)
        #expect(try row(read, on: 10).map { $0.done && !$0.canTakeBack } == true)
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: read, day: day(10)) }
        #expect(live(read).count == 4)
    }

    /// A tick made by that day's timeline goes too: its block stays there, not finished,
    /// never ticks again, and Undo gives it its tick back.
    @Test func aBlocksTickIsTakenBackAndItsBlockStays() throws {
        let call = try add("call", .today)
        let b = try clew.placeOnTimeline(itemId: call, start: at(9, 10))
        clock.set(at(9, 11)); try clew.settleBlocks()
        #expect(live(call).map(\.source) == [.timeline])
        clock.set(at(10, 9)); try clew.settleBlocks()
        let taken = try clew.takeBack(itemId: call, day: day(9))
        try clew.settleBlocks()
        #expect(live(call).isEmpty && taken.removedBlocks.isEmpty)
        #expect(store.state.timeBlocks[b.id]?.removedAt == nil)
        #expect(try clew.timeline(on: day(9)).blocks.map(\.state) == [.undone])
        try clew.putBack(taken)
        #expect(store.state.timeBlocks[b.id]?.tickId == live(call).first?.id)
        #expect(try clew.timeline(on: day(9)).blocks.map(\.state) == [.ticked])
    }

    /// The step whose tick finished the task is open again with it, the others stay done;
    /// Undo finishes it again.
    @Test func theLastStepGoesWithItsTask() throws {
        let trip = try add("trip", .today)
        let steps = try ["pack", "lock"].map { try clew.addStep(taskId: trip, title: $0).id }
        _ = try clew.tickStep(id: steps[0]); _ = try clew.tickStep(id: steps[1])
        func done() throws -> [Bool] { try clew.steps(taskId: trip).entries.map(\.isDone) }
        func standing() throws -> Int {
            try store.read { r in try r.stepTicks(taskIds: [trip]).filter { t in
                try t.voidedAt == nil && (t.finishedCheckInId == nil || r.checkIn(id: t.finishedCheckInId!)?.isVoided == false) }.count }
        }
        clock.set(at(10, 9))
        let taken = try clew.takeBack(itemId: trip, day: day(9))
        #expect(try done() == [true, false] && standing() == 1)
        try clew.putBack(taken)
        #expect(try standing() == 2 && live(trip).count == 1)
    }

    /// A step's own block that finished the task: not finished with it, ticked again by Undo.
    @Test func aStepsBlockGoesAndComesBackWithItsTask() throws {
        let trip = try add("trip", .today)
        let step = try clew.addStep(taskId: trip, title: "pack").id
        let b = try clew.placeStepOnTimeline(stepId: step, start: at(9, 10))
        clock.set(at(9, 11)); try clew.settleBlocks()
        #expect(live(trip).count == 1)
        clock.set(at(10, 9))
        func state() throws -> BlockState? { try clew.timeline(on: day(9)).blocks.first { $0.id == b.id }?.state }
        #expect(try state() == .ticked)
        let taken = try clew.takeBack(itemId: trip, day: day(9))
        #expect(try state() == .undone)
        try clew.putBack(taken)
        #expect(try state() == .ticked && live(trip).count == 1)
    }

    /// A block that a tick by hand covered is covered again after Undo.
    @Test func aCoveredBlockIsCoveredAgainAfterUndo() throws {
        let read = try add("read", .goal(target: 5))
        _ = try clew.placeOnTimeline(itemId: read, start: at(9, 10))
        clock.set(at(9, 10, 10)); _ = try clew.checkIn(itemId: read)
        clock.set(at(9, 11)); try clew.settleBlocks()
        clock.set(at(10, 9))
        func states() throws -> [BlockState] { try clew.timeline(on: day(9)).blocks.map(\.state) }
        #expect(try states() == [.covered])
        let taken = try clew.takeBack(itemId: read, day: day(9))
        #expect(try states() == [.skipped])
        try clew.putBack(taken)
        #expect(try states() == [.covered])
    }

    /// Undo goes back to what was there even above a total lowered since; never twice.
    @Test func aGoalsUndoReturnsExactlyOnce() throws {
        let read = try add("read", .goal(target: 5))
        for m in 1...4 { clock.set(at(9, 10, m)); _ = try clew.checkIn(itemId: read) }
        try clew.editItem(id: read, ItemEdit(title: "read", url: nil, target: 2))
        clock.set(at(10, 9))
        let over = try clew.takeBack(itemId: read, day: day(9))
        try clew.putBack(over)
        #expect(live(read).count == 4)
        try clew.editItem(id: read, ItemEdit(title: "read", url: nil, target: 9))
        #expect(throws: ClewError.taskChanged) { try clew.putBack(over) }
        #expect(live(read).count == 4)
    }

    /// Two blocks that ended while the Mac slept tick at one instant: taking one back can
    /// still be undone, once.
    @Test func aGoalsUndoIsNotStoppedByATickOfTheSameInstant() throws {
        let read = try add("read", .goal(target: 30))
        let first = try clew.placeOnTimeline(itemId: read, start: at(9, 14))
        _ = try clew.addBlock(after: first.id)
        clock.set(at(9, 16)); try clew.settleBlocks()
        #expect(live(read).count == 2 && Set(live(read).map(\.at)).count == 1)
        clock.set(at(10, 9))
        let taken = try clew.takeBack(itemId: read, day: day(9))
        try clew.putBack(taken)
        #expect(live(read).count == 2)
        #expect(throws: ClewError.taskChanged) { try clew.putBack(taken) }
        #expect(live(read).count == 2)
        // The next day's block ticked at that instant too (a time zone crossed east).
        let next = CheckIn(id: UUID(), itemId: read, localDay: day(10), at: live(read)[0].at, timeZoneId: "America/New_York", source: .timeline)
        try store.write { try $0.insert(next) }
        try clew.putBack(try clew.takeBack(itemId: read, day: day(9)))
        #expect(live(read).count == 3)
    }

    /// A next round begun after the take back closes the old one to Undo.
    @Test func aGoalsUndoIsRefusedOnceANextRoundBegan() throws {
        let read = try add("read", .goal(target: 2))
        _ = try clew.checkIn(itemId: read)
        clock.set(at(10, 9))
        let taken = try clew.takeBack(itemId: read, day: day(9))
        for m in 1...2 { clock.set(at(10, 9, m)); _ = try clew.checkIn(itemId: read) }
        clock.set(at(10, 10)); _ = try clew.startNextRound(itemId: read)
        #expect(throws: ClewError.taskChanged) { try clew.putBack(taken) }
        #expect(live(read).count == 2)
    }

    /// One done from Goals & Later is back there, not on Today.
    @Test func aLaterTaskGoesBackToLater() throws {
        let book = try add("book", .later)
        _ = try clew.checkIn(itemId: book)
        clock.set(at(10, 9))
        #expect(try !clew.today().goalsAndLater.contains { $0.id == book })
        _ = try clew.takeBack(itemId: book, day: day(9))
        #expect(try clew.today().goalsAndLater.contains { $0.id == book && !$0.isDone })
        #expect(try !clew.today().rows.contains { $0.id == book })
    }

    /// "Ticked for yesterday", closed this morning, stays closed after Undo.
    @Test func aClosedLateLineStaysClosedAfterUndo() throws {
        let call = try add("call", .today), rent = try add("rent", .today)
        for id in [call, rent] { _ = try clew.placeOnTimeline(itemId: id, start: at(9, 22)) }
        clock.set(at(10, 9)); try clew.settleBlocks()
        try clew.dismissLateTicks(itemId: call)
        #expect(try clew.lateTicks().map(\.itemId) == [rent])
        try clew.putBack(try clew.takeBack(itemId: call, day: day(9)))
        try clew.putBack(try clew.takeBack(itemId: rent, day: day(9)))
        #expect(try clew.lateTicks().map(\.itemId) == [rent])                 // the one left open stays open
    }

    @Test func todayDeletedAndCollectionItemsAreRefused() throws {
        let call = try add("call", .today)
        _ = try clew.checkIn(itemId: call)
        try record()
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: call, day: day(9)) }    // today: the menu's undo
        clock.set(at(10, 9))
        try store.write { w in
            var item = try #require(try w.item(id: call)); item.source = .extensionX
            try w.update(item)
        }
        #expect(throws: ClewError.notAllowed) { try clew.takeBack(itemId: call, day: day(9)) }
        #expect(try row(call, on: 9).map { $0.done && !$0.canTakeBack } == true)
        try store.write { w in
            var item = try #require(try w.item(id: call)); item.source = .user
            try w.update(item)
        }
        try clew.deleteItem(itemId: call)
        #expect(throws: ClewError.itemNotFound) { try clew.takeBack(itemId: call, day: day(9)) }
        #expect(live(call).count == 1)
    }

    /// Undo after the task changed: done again, deleted, or undone twice. Nothing written.
    @Test func undoIsRefusedOnceTheTaskHasChanged() throws {
        let call = try add("call", .today), walk = try add("walk", .habit(.daily))
        for id in [call, walk] { _ = try clew.checkIn(itemId: id) }
        clock.set(at(10, 9))
        let task = try clew.takeBack(itemId: call, day: day(9)), habit = try clew.takeBack(itemId: walk, day: day(9))
        _ = try clew.checkIn(itemId: call)
        _ = try clew.makeUp(itemId: walk, day: day(9))
        #expect(throws: ClewError.taskChanged) { try clew.putBack(task) }
        #expect(throws: ClewError.taskChanged) { try clew.putBack(habit) }
        #expect(live(call).count == 1 && live(walk).count == 1)
        try clew.undoToday(itemId: call)
        try clew.deleteItem(itemId: call)
        #expect(throws: ClewError.taskChanged) { try clew.putBack(task) }
        #expect(live(call).isEmpty)
    }
}
