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

private let sunday = LocalDay(string: "2026-11-08")!
private let monday = LocalDay(string: "2026-11-09")!
private let tuesday = LocalDay(string: "2026-11-10")!

/// SPEC "Other days", step 3 (user, 2026-12-09): what was done on an earlier day is
/// recorded on its timeline.
@Suite struct RecordDoneTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    private func task(_ title: String = "write") throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: .today)).id
    }
    /// An item made on Sunday, so Monday is after its creation day.
    private func madeSunday(_ shape: NewItemShape, _ title: String = "walk") throws -> UUID {
        clock.set(at(8, 9))
        defer { clock.set(at(10, 9)) }
        return try clew.addItem(NewItem(title: title, shape: shape)).id
    }
    private func block(_ id: UUID) -> TimeBlock { store.state.timeBlocks[id]! }
    private func tick(_ b: TimeBlock) -> CheckIn { store.state.checkIns[b.tickId!]! }
    private func live(_ itemId: UUID) -> [CheckIn] {
        store.state.checkIns.values.filter { $0.itemId == itemId && $0.voidedAt == nil }
    }

    @Test func aTaskRecordedOnAnEarlierDayIsDoneThatDayWithItsBlock() throws {
        let id = try task()
        let b = try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10))
        #expect(b.localDay == monday && b.start == at(9, 10) && b.minutes == 30 && b.decidedAt == at(10, 9))
        // Making up's kind: dated that day, `at` when it was recorded.
        let t = tick(b)
        #expect(t.localDay == monday && t.at == at(10, 9) && t.source == .addedLater && t.amount == 1)
        // Done before today: gone from both lists.
        try #expect(try clew.today().rows.allSatisfy { $0.id != id })
        try #expect(try clew.today().goalsAndLater.allSatisfy { $0.id != id })
        let shown = try clew.timeline(on: monday).blocks
        #expect(shown.map(\.block.id) == [b.id] && shown[0].state == .done && shown[0].recorded)
        try #expect(try clew.timeline().blocks.isEmpty)
        // Born decided: it never asks.
        clock.set(at(10, 12))
        try clew.settleBlocks()
        #expect(live(id).count == 1 && block(b.id).tickId == t.id && block(b.id).askedAt == nil)
        // Cut at the day's end; quarter hours only; never today or later.
        let late = try clew.recordOnDay(itemId: try task("late"), day: monday, start: at(10, 3, 45))
        #expect(late.minutes == 15)
        let other = try task("other")
        #expect(throws: ClewError.notAllowed) { try clew.recordOnDay(itemId: other, day: monday, start: at(9, 10, 5)) }
        #expect(throws: ClewError.notAllowed) { try clew.recordOnDay(itemId: other, day: tuesday, start: at(10, 11)) }
        #expect(throws: ClewError.notAllowed) { try clew.recordOnDay(itemId: other, day: monday, start: at(10, 11)) }
    }

    @Test func refusalsFollowMakingUp() throws {
        let ticked = try task("ticked")
        _ = try clew.checkIn(itemId: ticked)
        let newHabit = try clew.addItem(NewItem(title: "new", shape: .habit(.daily))).id
        let habit = try madeSunday(.habit(.daily))
        _ = try clew.makeUp(itemId: habit, day: monday)
        let goal = try madeSunday(.goal(target: 1), "read")
        _ = try clew.checkIn(itemId: goal)
        let archived = try task("archived")
        try clew.archive(itemId: archived)
        let cases: [(UUID, RecordRefusal, ClewError)] = [
            (ticked, .doneToday, .notAllowed), (newHabit, .notYet(tuesday), .notAllowed),
            (habit, .alreadyDone, .alreadyDone), (goal, .roundReached, .goalReached), (archived, .kind, .notAllowed),
        ]
        for (id, refusal, error) in cases {
            try #expect(try clew.recordRefusal(itemId: id, day: monday) == refusal)
            #expect(throws: error) { try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10)) }
        }
        #expect(store.state.timeBlocks.isEmpty)
        // A habit on another day, a task: allowed; a habit before its creation day is not.
        try #expect(try clew.recordRefusal(itemId: habit, day: sunday) == nil)
        try #expect(try clew.recordRefusal(itemId: habit, day: sunday.adding(days: -1)) == .notYet(sunday))
        try #expect(try clew.recordRefusal(itemId: try task(), day: sunday.adding(days: -30)) == nil)
        // A goal with no total (Gemini review).
        let countedId = try madeSunday(.goal(target: 5), "counted")
        var counted = try #require(store.state.items[countedId])
        counted.progress = .none
        try store.write { try $0.update(counted) }
        try #expect(try clew.recordRefusal(itemId: counted.id, day: monday) == .kind)
    }

    @Test func aHabitAndAGoalCountOnThatDay() throws {
        let habit = try madeSunday(.habit(.daily))
        let goal = try madeSunday(.goal(target: 3), "read")
        _ = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        _ = try clew.recordOnDay(itemId: goal, day: monday, start: at(9, 9))
        #expect(live(habit).map(\.localDay) == [monday] && live(goal).map(\.amount) == [1])
        // Both keep their rows, not done today.
        let rows = try clew.today().rows + clew.today().goalsAndLater
        #expect(rows.first { $0.id == habit }?.todayAmount == 0 && rows.first { $0.id == goal }?.progressAmount == 1)
    }

    @Test func movingAndResizingKeepItsTickAndRemovingTakesItBack() throws {
        let id = try task()
        let b = try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10))
        let t = b.tickId
        let moved = try clew.moveBlock(id: b.id, start: at(9, 14))
        let resized = try clew.resizeBlock(id: b.id, minutes: 60)
        #expect(moved.start == at(9, 14) && resized.minutes == 60 && block(b.id).tickId == t && block(b.id).decidedAt != nil)
        #expect(live(id).count == 1)
        // Inside its day only.
        #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: b.id, start: at(10, 9)) }
        try clew.removeBlock(id: b.id)
        #expect(block(b.id).removedAt != nil && live(id).isEmpty)
        try #expect(try clew.today().rows.contains { $0.id == id })
    }

    @Test func aDayOwnBlocksStayReadOnly() throws {
        clock.set(at(9, 9))
        let id = try task()
        let then = try clew.placeOnTimeline(itemId: id, start: at(9, 10))
        // Answered on its day; one that ticked by itself, as blocks did until 2026-12-25.
        let other = try clew.placeOnTimeline(itemId: try task("old"), start: at(9, 10))
        clock.set(at(9, 10, 30))
        try clew.answerBlock(id: then.id)
        let tick = CheckIn(id: UUID(), itemId: other.itemId, localDay: monday, at: at(9, 10, 30),
                           timeZoneId: "America/New_York", amount: 1, source: .timeline)
        var old = other
        old.decidedAt = at(9, 10, 30)
        old.tickId = tick.id
        try store.write { w in
            try w.insert(tick)
            try w.save(old)
        }
        clock.set(at(10, 9))
        try clew.settleBlocks()
        let shown = try clew.timeline(on: monday).blocks
        #expect(shown.count == 2 && shown.allSatisfy { $0.state == .done && !$0.recorded })
        for one in [then.id, other.id] {
            #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: one, start: at(9, 12)) }
            #expect(throws: ClewError.notAllowed) { try clew.removeBlock(id: one) }
        }
    }

    @Test func undoPutsItBackWithTheBlocksItTook() throws {
        let id = try task()
        let todays = try clew.placeOnTimeline(itemId: id, start: at(10, 11))
        let b = try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10))
        #expect(block(todays.id).removedAt != nil)
        clock.set(at(10, 9, 1))
        try clew.undoRecording(blockId: b.id, deleting: false)
        #expect(block(b.id).removedAt != nil && live(id).isEmpty)
        #expect(block(todays.id).removedAt == nil)
        try #expect(try clew.timeline().blocks.map(\.block.id) == [todays.id])
        // A task made there: Undo deletes it, to the Trash.
        let made = try clew.addRecordedOnDay(title: "called mom", day: monday, start: at(9, 18))
        #expect(made.item.state == .active && tick(made.block).localDay == monday)
        try clew.undoRecording(blockId: made.block.id, deleting: true)
        #expect(store.state.items[made.item.id]?.deletedAt != nil)
        try #expect(try clew.trash().contains { $0.title == "called mom" })
        // Deleted meanwhile: Undo does nothing (Gemini review).
        let gone = try clew.recordOnDay(itemId: try task("gone"), day: monday, start: at(9, 12))
        try clew.deleteItem(itemId: gone.itemId)
        #expect(throws: ClewError.notAllowed) { try clew.undoRecording(blockId: gone.id, deleting: false) }
        #expect(store.state.checkIns[gone.tickId!]?.voidedAt == nil)
    }

    /// Only the blocks the recording took come back (Gemini review): one removed after
    /// it stays removed, and a goal it reached is placed again.
    @Test func undoBringsBackOnlyWhatTheRecordingTook() throws {
        let habit = try madeSunday(.habit(.daily))
        let later = try clew.placeOnTimeline(itemId: habit, start: at(10, 11))
        let b = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        clock.set(at(10, 9, 1))
        try clew.removeBlock(id: later.id)
        try clew.undoRecording(blockId: b.id, deleting: false)
        #expect(block(later.id).removedAt != nil && live(habit).isEmpty)
        // A goal one short, on today's timeline: recorded, its round is reached and its
        // block released; Undo places it again.
        let goal = try madeSunday(.goal(target: 2), "read")
        _ = try clew.checkIn(itemId: goal)
        let placed = try clew.placeOnTimeline(itemId: goal, start: at(10, 12))
        let g = try clew.recordOnDay(itemId: goal, day: monday, start: at(9, 9))
        try #expect(block(placed.id).releasedAt != nil && !(try clew.timeline().placedItems.contains(goal)))
        clock.set(at(10, 9, 2))
        try clew.undoRecording(blockId: g.id, deleting: false)
        try #expect(block(placed.id).releasedAt == nil && block(placed.id).removedAt == nil
                    && (try clew.timeline().placedItems.contains(goal)))
    }

    @Test func draggedBackToTheListItLandsWhereLetGo() throws {
        let a = try clew.addItem(NewItem(title: "a", shape: .later)).id
        let c = try clew.addItem(NewItem(title: "c", shape: .later)).id
        let id = try task()
        let b = try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10))
        try clew.putRecordedBack(blockId: b.id, in: .goalsAndLater, after: a, before: c)
        #expect(live(id).isEmpty && block(b.id).removedAt != nil)
        try #expect(try clew.today().goalsAndLater.map(\.id) == [a, id, c])
        // A habit keeps its own row.
        let habit = try madeSunday(.habit(.daily))
        let other = try task("other")
        let hb = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        let before = try clew.today().rows.map(\.id)
        try clew.putRecordedBack(blockId: hb.id, in: .goalsAndLater, after: nil, before: a)
        try #expect(live(habit).isEmpty && (try clew.today().rows.map(\.id)) == before)
        // Let go above the first row of Today: still its own place (Gemini review).
        let hb2 = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        try #require(before == [habit, other] || before == [other, habit])
        try clew.putRecordedBack(blockId: hb2.id, in: .today, after: before[0] == habit ? other : nil,
                                 before: before[0] == habit ? nil : other)
        try #expect(live(habit).isEmpty && (try clew.today().rows.map(\.id)) == before)
    }

    @Test func makingUpRemoveTakesItsBlockToo() throws {
        let habit = try madeSunday(.habit(.daily))
        let b = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        try clew.removeMadeUp(checkInId: b.tickId!)
        try #expect(block(b.id).removedAt != nil && (try clew.timeline(on: monday).blocks.isEmpty))
    }

    /// The Board's take back (SPEC "Board", step 4): a made-up tick's block goes with it,
    /// as Remove.
    @Test func takingBackTakesAMadeUpTicksBlockToo() throws {
        let habit = try madeSunday(.habit(.daily))
        let b = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        let voided = try clew.takeBack(itemId: habit, day: monday)
        #expect(voided.map(\.id) == [b.tickId!])
        try #expect(block(b.id).removedAt != nil && (try clew.timeline(on: monday).blocks.isEmpty) && live(habit).isEmpty)
    }

    @Test func aClosedRoundLeavesAGoalsBlockReadOnly() throws {
        let goal = try madeSunday(.goal(target: 2), "read")
        let b = try clew.recordOnDay(itemId: goal, day: monday, start: at(9, 9))
        _ = try clew.checkIn(itemId: goal)
        clock.set(at(10, 9, 1))
        _ = try clew.startNextRound(itemId: goal)
        try #expect(try clew.timeline(on: monday).blocks.first?.canChange == false)
        #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: b.id, start: at(9, 12)) }
        #expect(throws: ClewError.notAllowed) { try clew.removeBlock(id: b.id) }
        #expect(throws: ClewError.notAllowed) { try clew.undoRecording(blockId: b.id, deleting: false) }
        #expect(block(b.id).removedAt == nil && live(goal).contains { $0.id == b.tickId })
    }

    @Test func aRecordingDuringFocusIsNoBlockTick() throws {
        let habit = try madeSunday(.habit(.daily))
        _ = try clew.startFocus(itemId: habit, minutes: 25)
        clock.set(at(10, 9, 5))
        _ = try clew.recordOnDay(itemId: habit, day: monday, start: at(9, 8))
        clock.set(at(10, 9, 25))
        let done = try clew.finishFocus()
        #expect(done?.localDay == tuesday)
    }

    /// Monday's block asked and nothing settled it since: a tick added for Monday is not its
    /// answer, so it stands for no timer of today.
    @Test func aTickAddedLaterAnswersNoBlock() throws {
        let habit = try madeSunday(.habit(.daily))
        clock.set(at(9, 9)); try clew.placeOnTimeline(itemId: habit, start: at(9, 10))
        clock.set(at(9, 10, 30)); try clew.settleBlocks()
        clock.set(at(10, 9)); _ = try clew.startFocus(itemId: habit, minutes: 25)
        _ = try clew.makeUp(itemId: habit, day: monday)
        try clew.settleBlocks()
        clock.set(at(10, 9, 25))
        #expect(try clew.finishFocus()?.localDay == tuesday)
    }

    @Test func detailsShowItDoneOnThatDay() throws {
        let id = try task()
        _ = try clew.recordOnDay(itemId: id, day: monday, start: at(9, 10))
        let history = try #require(try clew.details(itemId: id)).history
        #expect(history.contains { $0.event == .done(rating: nil) && $0.at == at(9, 4) })
    }
}
