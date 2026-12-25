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

/// SPEC 2026-11-21, "Steps in a task", on the timeline: a step's block reads
/// "Task - Step", leaves the task in the list, asks "Done?" about the step at its end
/// (*changed* 2026-12-25: it ticked it), and follows a task block's rules for the step.
@Suite struct StepBlockTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func talk(_ shape: NewItemShape = .today) throws -> (task: UUID, steps: [UUID]) {
        let id = try clew.addItem(NewItem(title: "Prepare the talk", shape: shape)).id
        let steps = try ["slides", "notes", "practice"].map { try clew.addStep(taskId: id, title: $0).id }
        return (id, steps)
    }
    func shown(_ id: UUID) throws -> [String] {
        try clew.steps(taskId: id).entries.map { ($0.isDone ? "✓" : "") + $0.step.title }
    }
    func settle(at time: Date) throws { clock.set(time); try clew.settleBlocks() }
    func taskDone(_ id: UUID) throws -> Bool { try clew.today().rows.first { $0.id == id }?.isDone == true }
    func shownBlock(_ id: UUID) throws -> TimelineBlock? { try clew.timeline().blocks.first { $0.id == id } }

    @Test func aStepsBlockReadsTaskAndStepAndLeavesTheTaskInTheList() throws {
        let (id, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 10))
        #expect(b.minutes == 30 && b.stepId == steps[1] && b.itemId == id)
        let day = try clew.timeline()
        #expect(day.blocks.first?.title == "Prepare the talk - notes")
        #expect(!day.placedItems.contains(id) && day.placedSteps == [steps[1]])
        #expect(day.nextStart(of: id, now: at(10, 9)) == nil)
        // Dropped again elsewhere, the same block moves.
        let moved = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 11))
        #expect(moved.id == b.id && store.state.timeBlocks.count == 1)
        // The task's own drop is its own block; Edit's open block is the task's, never a step's.
        #expect(try clew.openBlock(itemId: id) == nil)
        let own = try clew.placeOnTimeline(itemId: id, start: at(10, 12))
        #expect(try own.id != b.id && own.stepId == nil && clew.openBlock(itemId: id)?.id == own.id)
        // So say the drags' previews: the row's drop moves the task's block, a step's its own.
        let now = at(10, 9), both = try clew.timeline()
        #expect(both.blockToMove(of: id, now: now)?.id == own.id)
        #expect(both.blockToMove(of: id, step: steps[1], now: now)?.id == b.id)
        #expect(both.blockToMove(of: id, step: steps[0], now: now) == nil)
    }

    @Test func itsEndAsksAndTheLastStepsAnswerFinishesTheTask() throws {
        let (id, steps) = try talk()
        try clew.tickStep(id: steps[0])
        let b = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 10))
        let last = try clew.placeStepOnTimeline(stepId: steps[2], start: at(10, 11))
        try settle(at: at(10, 10, 20))
        #expect(try shownBlock(b.id)?.state == .pending)
        try settle(at: at(10, 10, 30))
        #expect(try shown(id) == ["✓slides", "notes", "practice"] && shownBlock(b.id)?.state == .asking)
        #expect(try clew.askingBlockIds() == [b.id])
        // Answered: that step is ticked, by hand; the task has one more.
        #expect(try clew.answerBlock(id: b.id) == nil)
        #expect(try shown(id) == ["✓slides", "✓notes", "practice"] && !taskDone(id))
        #expect(try shownBlock(b.id)?.state == .done && clew.askingBlockIds().isEmpty)
        #expect(try clew.answerBlock(id: b.id) == nil
                && store.state.stepTicks.values.filter { $0.stepId == steps[1] }.count == 1)
        // The last one's answer finishes the task, and returns its tick.
        try settle(at: at(10, 11, 30))
        let finished = try clew.answerBlock(id: last.id, source: .notification)
        #expect(try taskDone(id) && finished?.itemId == id && finished?.source == .notification)
        let tick = try #require(store.state.stepTicks.values.first { $0.stepId == steps[2] })
        #expect(tick.source == .notification && tick.localDay == LocalDay(string: "2026-11-10")!)
        #expect(tick.finishedCheckInId == finished?.id && store.state.timeBlocks[last.id]?.stepTickId == tick.id)
    }

    /// Ticked by hand between the question and the click: one tick, not two.
    @Test func answeringAfterTheStepWasTickedAddsNothing() throws {
        let (id, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.tickStep(id: steps[0])
        #expect(try clew.answerBlock(id: b.id) == nil && clew.askingBlockIds().isEmpty)
        #expect(try clew.tickStep(id: steps[0]) == nil)         // nor does its own circle, late
        #expect(store.state.stepTicks.values.filter { $0.stepId == steps[0] && $0.voidedAt == nil }.count == 1)
        #expect(try shown(id) == ["✓slides", "notes", "practice"])
    }

    /// Its notification names the step, only while the step is open.
    @Test func itsQuestionNamesTheStepWhileItIsOpen() throws {
        let (id, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 10))
        try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 11))
        try clew.tickStep(id: steps[0])
        let asks = try clew.plannedNotifications().filter { $0.id.hasPrefix("clew.ask.") }
        #expect(asks.map(\.content) == [.blockAsks(blockId: b.id, itemId: id, title: "Prepare the talk - notes", isGoal: false)])
        #expect(asks.first?.fireAt == at(10, 10, 30))
    }

    @Test func itSkipsWhenTheStepOrItsTaskIsAlreadyDone() throws {
        let (id, steps) = try talk()
        let first = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        try clew.tickStep(id: steps[0])                      // by hand, before its end
        try settle(at: at(10, 10, 30))
        #expect(try shownBlock(first.id)?.state == .skipped)
        let second = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 11))
        try clew.checkIn(itemId: id)                         // the task finished at once
        try settle(at: at(10, 11, 30))
        #expect(try shownBlock(second.id)?.state == .skipped)
        #expect(store.state.stepTicks.values.filter { $0.source == .timeline }.isEmpty)
    }

    /// Undo is the step's (its block's menu, or the list). The block stays, quiet.
    @Test func undoneItStaysQuietAndMovedItAsksAgain() throws {
        let (id, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)
        try clew.untickStep(id: steps[0])
        try settle(at: at(10, 10))
        #expect(try shown(id) == ["slides", "notes", "practice"] && shownBlock(b.id)?.state == .undone)
        #expect(try clew.askingBlockIds().isEmpty)
        // Dropped on another hour, the asking block of a step moves too, and asks there.
        try clew.moveBlock(id: b.id, start: at(10, 9, 15))
        #expect(try shownBlock(b.id)?.state == .asking)
        let moved = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 11))
        #expect(try moved.id == b.id && shownBlock(b.id)?.state == .pending)
        try settle(at: at(10, 11, 30))
        #expect(try clew.askingBlockIds() == [b.id])
    }

    @Test func movingOrRemovingItNeverUnticksTheStep() throws {
        let (id, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)
        try clew.moveBlock(id: b.id, start: at(10, 11))
        #expect(try shown(id).first == "✓slides")
        try settle(at: at(10, 11, 30))                         // done already: it asks nothing
        #expect(try shownBlock(b.id)?.state == .skipped)
        try clew.removeBlock(id: b.id)
        #expect(try shown(id).first == "✓slides" && clew.timeline().blocks.isEmpty)
        // Removed as answered, without a move before.
        let next = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 11))
        try clew.answerBlock(id: next.id)
        try clew.removeBlock(id: next.id)
        #expect(try shown(id) == ["✓slides", "✓notes", "practice"])
    }

    @Test func aDeletedStepTakesItsBlockAndAnotherBlockKeepsItsStep() throws {
        let (_, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        let next = try clew.addBlock(after: b.id)
        #expect(next.stepId == steps[0] && next.start == at(10, 10, 30))
        try clew.deleteStep(id: steps[0])
        #expect(try clew.timeline().blocks.isEmpty)
        try clew.settleBlocks()
        #expect(store.state.timeBlocks.values.allSatisfy { $0.removedAt != nil })
    }

    @Test func deletingAStepTakesItsBlocksAtOnceAndUndoBringsThemBack() throws {
        let (_, steps) = try talk()
        let gone = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 9))
        try clew.removeBlock(id: gone.id)                     // taken off before the delete
        clock.set(at(10, 9, 5))
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        let other = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 11))
        try clew.deleteStep(id: steps[0])                     // no settle in between
        #expect(store.state.timeBlocks[b.id]?.removedAt != nil)
        try clew.undeleteStep(id: steps[0])
        // Its own block back (user, 2026-12-01); the one removed before stays off.
        #expect(try clew.timeline().blocks.map(\.id) == [b.id, other.id])
        #expect(store.state.timeBlocks[gone.id]?.removedAt != nil)
    }

    @Test func undoingATasksDeleteLeavesADeletedStepsBlockOff() throws {
        let (task, steps) = try talk()
        let kept = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        let deleted = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 11))
        clock.set(at(10, 9, 5))
        try clew.deleteItem(itemId: task)
        try clew.settleBlocks()
        try clew.deleteStep(id: steps[1])                     // after the task's delete
        try clew.undeleteItem(itemId: task)
        #expect(try clew.timeline().blocks.map(\.id) == [kept.id])
        #expect(store.state.timeBlocks[deleted.id]?.removedAt != nil)
    }

    @Test func anExportKeepsAStepsBlockAsTheStepsAndItsTick() throws {
        let (_, steps) = try talk()
        let b = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)
        let data = try clew.exportDocument().encoded()
        let back = try ExportDocument.decode(data).records.timeBlocks
        #expect(back.first?.stepId == steps[0] && back.first?.stepTickId != nil)
    }

    /// SPEC 2026-12-25: overnight nothing is ticked. Yesterday's timeline shows what was done.
    @Test func overnightNothingIsTickedAndYesterdayShowsTheStepsDone() throws {
        let (id, steps) = try talk()
        let first = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        let second = try clew.placeStepOnTimeline(stepId: steps[1], start: at(11, 3))   // still the 10th's day
        try clew.tickStep(id: steps[0])                       // by hand, before its block's end
        try settle(at: at(11, 9))                             // asleep past 4 a.m.
        #expect(try shown(id) == ["✓slides", "notes", "practice"] && !taskDone(id))
        let yesterday = try clew.timeline(on: LocalDay(string: "2026-11-10")!).blocks
        #expect(yesterday.map(\.id) == [first.id, second.id] && yesterday.map(\.state) == [.done, .skipped])
    }

    @Test func aStepOfAGoalsAndLaterTaskBringsItsTaskToToday() throws {
        let (id, steps) = try talk(.later)
        try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 10))
        #expect(try clew.today().moved.contains(id))
        #expect(try clew.today().rows.contains { $0.id == id })
    }

    @Test func itsStartAlertNamesTheStepWhileItIsOpen() throws {
        let (_, steps) = try talk()
        try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 10))
        try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 11))
        try clew.tickStep(id: steps[0])                      // done: no alert for its block
        let titles = try clew.plannedNotifications().compactMap { n -> String? in
            if case .blockStarts(_, let title, _) = n.content { return title }
            return nil
        }
        #expect(titles == ["Prepare the talk - notes"])
    }

    /// SPEC 2026-11-22: a task its last step's block finished, reopened by a new step: the
    /// step stays done, and its block still reads done.
    @Test func reopeningKeepsTheFinishingStepsBlockDone() throws {
        let (id, steps) = try talk()
        try clew.tickStep(id: steps[0])
        try clew.tickStep(id: steps[1])
        let b = try clew.placeStepOnTimeline(stepId: steps[2], start: at(10, 10))
        try settle(at: at(10, 10, 30))
        try clew.answerBlock(id: b.id)
        let finishing = try #require(store.state.stepTicks.values.first { $0.stepId == steps[2] && $0.voidedAt == nil })
        clock.set(at(10, 11))                                     // later: the tick keeps its own time
        try clew.addStep(taskId: id, title: "rehearse")
        #expect(try !taskDone(id) && shown(id) == ["✓slides", "✓notes", "✓practice", "rehearse"])
        let live = store.state.stepTicks.values.filter { $0.stepId == steps[2] && $0.voidedAt == nil }
        #expect(live.count == 1 && live.first?.at == finishing.at && live.first?.finishedCheckInId == nil)
        #expect(store.state.stepTicks[finishing.id]?.voidedAt != nil)
        #expect(try shownBlock(b.id)?.state == .done)
        try clew.untickStep(id: steps[2])
        #expect(try shown(id) == ["✓slides", "✓notes", "practice", "rehearse"] && shownBlock(b.id)?.state == .undone)
    }

    /// SPEC 2026-11-22: placed steps stay listed; once every open step is on the timeline
    /// the task's row leaves the list, and comes back when one returns.
    @Test func theTaskLeavesTheListOnlyWhenEveryOpenStepIsPlaced() throws {
        let (id, steps) = try talk()
        try clew.tickStep(id: steps[0])
        func hidden() throws -> Bool {
            try clew.timeline().tasksWithAllStepsPlaced(clew.steps(taskIds: [id])).contains(id)
        }
        let first = try clew.placeStepOnTimeline(stepId: steps[1], start: at(10, 10))
        #expect(try !hidden())                                     // "practice" is still open, unplaced
        #expect(try clew.timeline().nextStart(ofStep: steps[1], now: at(10, 9)) == at(10, 10))
        #expect(try clew.timeline().nextStart(ofStep: steps[1], now: at(10, 10, 30)) == nil)
        try clew.placeStepOnTimeline(stepId: steps[2], start: at(10, 11))
        #expect(try hidden())                                      // every open step is placed
        try clew.removeBlock(id: first.id)                         // back onto the list
        #expect(try !hidden())
        // Done: no open step, so it stays in the list.
        try clew.checkIn(itemId: id)
        #expect(try !hidden())
    }

    /// Review: a step whose block asks has nothing planned: its task is in the list again.
    /// A step's time is its own earliest block still to come.
    @Test func onlyBlocksStillToComeHideTheTaskAndTimeIsTheStepsOwnEarliest() throws {
        let (id, steps) = try talk()
        try clew.tickStep(id: steps[0])
        try clew.tickStep(id: steps[1])
        let b = try clew.placeStepOnTimeline(stepId: steps[2], start: at(10, 10))
        func hidden() throws -> Bool {
            try clew.timeline().tasksWithAllStepsPlaced(clew.steps(taskIds: [id])).contains(id)
        }
        #expect(try hidden())
        try settle(at: at(10, 10, 30))
        #expect(try shownBlock(b.id)?.state == .asking && !hidden())

        let (other, more) = try talk()
        let later = try clew.placeStepOnTimeline(stepId: more[0], start: at(10, 14))
        let second = try clew.addBlock(after: later.id)
        try clew.placeStepOnTimeline(stepId: more[1], start: at(10, 11))
        try clew.placeOnTimeline(itemId: other, start: at(10, 12))
        let day = try clew.timeline()
        #expect(second.start > later.start)
        #expect(day.nextStart(ofStep: more[0], now: at(10, 11)) == at(10, 14))   // its own, the earliest
        #expect(day.nextStart(ofStep: more[1], now: at(10, 11, 30)) == nil)      // ended
    }

    /// SPEC 2026-11-22: a done step's block shows when it was done; it asks nothing, and
    /// never ticks or unticks anything, at its end or when removed.
    @Test func aDoneStepsBlockAsksNothing() throws {
        let (id, steps) = try talk()
        try clew.tickStep(id: steps[0])
        let ticksBefore = store.state.stepTicks.values.filter { $0.voidedAt == nil }.count
        let past = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 8))     // already ended
        let later = try clew.placeStepOnTimeline(stepId: steps[0], start: at(10, 11)) // a second block, still to come
        #expect(later.id != past.id)
        #expect(try shownBlock(later.id)?.state == .pending)
        #expect(try shownBlock(past.id)?.state == .skipped)
        try settle(at: at(10, 11, 30))
        #expect(try shownBlock(later.id)?.state == .skipped)
        #expect(try shown(id) == ["✓slides", "notes", "practice"])
        #expect(store.state.stepTicks.values.filter { $0.voidedAt == nil }.count == ticksBefore)
        #expect(store.state.timeBlocks.values.allSatisfy { $0.stepTickId == nil && $0.askedAt == nil })
        try clew.removeBlock(id: past.id)
        #expect(try shown(id) == ["✓slides", "notes", "practice"] && !taskDone(id))
    }
}
