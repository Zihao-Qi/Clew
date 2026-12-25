import ClewCore
import ClewDomain
import Foundation
import Testing

/// 2026-11-`d` at `h:m:s` in New York (Clew's day rolls over at 4 a.m.).
private func at(_ d: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m, second: s))!
}

private let tuesday = LocalDay(string: "2026-11-10")!

/// SPEC decision 2026-11-10, day timeline. A block's end asks "Done?" and never ticks by
/// itself (*changed* 2026-12-25).
@Suite struct TimelineTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    private func task(_ title: String = "write") throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: .today)).id
    }
    private func goal(_ target: Int = 30) throws -> UUID {
        try clew.addItem(NewItem(title: "read", shape: .goal(target: target))).id
    }
    private func ticks(_ id: UUID, source: Source? = nil) -> [CheckIn] {
        store.state.checkIns.values.filter { $0.itemId == id && !$0.isVoided && (source == nil || $0.source == source) }
            .sorted { $0.at < $1.at }
    }
    private func block(_ id: UUID) -> TimeBlock { store.state.timeBlocks[id]! }
    private func settle(at time: Date) throws { clock.set(time); try clew.settleBlocks() }
    private func row(_ id: UUID) throws -> TodayRow? { try clew.today().rows.first { $0.id == id } }
    private func state(_ id: UUID, on day: LocalDay? = nil) throws -> BlockState? {
        try clew.timeline(on: day).blocks.first { $0.id == id }?.state
    }
    /// Whether the task is in the list: no block of it still holds it on the timeline.
    private func inList(_ id: UUID) throws -> Bool { try !clew.timeline().placedItems.contains(id) }
    private func questions() throws -> [PlannedNotification] {
        try clew.plannedNotifications().filter { $0.id.hasPrefix("clew.ask.") }
    }

    // MARK: Other days (SPEC "Other days", 2026-12-09)

    @Test func anotherDayShowsItsLiveBlocksOfTasksNotDeletedOnTheListOrNot() throws {
        let done = try task("done"), gone = try task("deleted"), off = try task("removed"), later = try task("later")
        let shown = try clew.placeOnTimeline(itemId: done, start: at(10, 10))
        let left = try clew.placeOnTimeline(itemId: later, start: at(10, 10, 30))
        _ = try clew.placeOnTimeline(itemId: gone, start: at(10, 11))
        let removed = try clew.placeOnTimeline(itemId: off, start: at(10, 12))
        try clew.removeBlock(id: removed.id)
        try settle(at: at(10, 13))
        try clew.answerBlock(id: shown.id)             // "later" is not answered
        try clew.deleteItem(itemId: gone)
        // The next day: "done" is no longer on the list, and Wednesday has its own block.
        clock.set(at(11, 9))
        try clew.moveToLater(itemId: later)            // on Wednesday: Tuesday's block stays
        try clew.settleBlocks()
        let wednesday = try clew.placeOnTimeline(itemId: try task("wed"), start: at(11, 10))
        let tue = try clew.timeline(on: tuesday)
        #expect(tue.day == tuesday && tue.start == at(10, 4) && tue.end == at(11, 4))
        // A task off Tuesday's list since (in Later) still shows its Tuesday block.
        #expect(tue.blocks.map(\.block.id) == [shown.id, left.id])
        #expect(tue.blocks.first?.title == "done" && tue.blocks.first?.state == .done)
        #expect(tue.blocks.last?.title == "later" && tue.blocks.last?.state == .skipped)
        // Today's, asked by its day or by none, is today's as before.
        #expect(try clew.timeline(on: tuesday.adding(days: 1)).blocks.map(\.block.id) == [wednesday.id])
        #expect(try clew.timeline().blocks.map(\.block.id) == [wednesday.id])
        // A day with nothing: empty, with its own bounds.
        let next = try clew.timeline(on: tuesday.adding(days: 5))
        #expect(next.blocks.isEmpty && next.start == at(15, 4))
    }

    /// An earlier day has no rows, so its blocks tell what was done that day, however it was
    /// ticked (SPEC 2026-12-25).
    @Test func anEarlierDaysBlocksShowWhatWasDoneThatDay() throws {
        let early = try task("ticked before its end"), again = try task("answered, undone, ticked again")
        let next = try task("done the day after"), read = try goal()
        let habit = try clew.addItem(NewItem(title: "made up later", shape: .habit(.daily))).id
        let e = try clew.placeOnTimeline(itemId: early, start: at(10, 10))
        let a = try clew.placeOnTimeline(itemId: again, start: at(10, 10))
        let n = try clew.placeOnTimeline(itemId: next, start: at(10, 10))
        let h = try clew.placeOnTimeline(itemId: habit, start: at(10, 10))
        let g1 = try clew.placeOnTimeline(itemId: read, start: at(10, 10))
        let g2 = try clew.addBlock(after: g1.id)
        try clew.checkIn(itemId: early)
        try settle(at: at(10, 11))
        try clew.answerBlock(id: a.id)
        try clew.undoToday(itemId: again)
        #expect(try state(a.id) == .undone)
        try clew.checkIn(itemId: again)
        try clew.answerBlock(id: g1.id)
        try settle(at: at(11, 9))
        try clew.checkIn(itemId: next)
        try clew.makeUp(itemId: habit, day: tuesday)
        #expect(try state(e.id, on: tuesday) == .done && state(a.id, on: tuesday) == .done)
        #expect(try state(h.id, on: tuesday) == .done)
        #expect(try state(n.id, on: tuesday) == .skipped)         // ticked on Wednesday
        // A goal's tick is one block's, not both.
        #expect(try state(g1.id, on: tuesday) == .done && state(g2.id, on: tuesday) == .skipped)
    }

    // MARK: Placing

    @Test func aDroppedTaskGetsThirtyMinutesOnAQuarterHourOfToday() throws {
        let id = try task()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        #expect(b.start == at(10, 10) && b.minutes == 30 && b.localDay == tuesday && b.placedAt == at(10, 9))
        #expect(throws: ClewError.notAllowed) { try clew.placeOnTimeline(itemId: id, start: at(10, 10, 5)) }
        #expect(throws: ClewError.notAllowed) { try clew.placeOnTimeline(itemId: id, start: at(10, 3, 45)) }  // yesterday
        #expect(throws: ClewError.notAllowed) { try clew.placeOnTimeline(itemId: id, start: at(11, 4)) }      // tomorrow
        // Near the day's end it is cut to fit: 3:45 leaves 15 minutes.
        let late = try clew.placeOnTimeline(itemId: try task("late"), start: at(11, 3, 45))
        #expect(late.minutes == 15 && late.end == at(11, 4))
        #expect(throws: ClewError.invalidMinutes(max: 15)) {
            try clew.placeOnTimeline(itemId: try task("long"), start: at(11, 3, 45), minutes: 30)
        }
    }

    @Test func onlyTasksOnTodaysListCanBePlaced() throws {
        // A Goals & Later row dropped on an hour is moved to Today with it (SPEC 2026-11-15).
        let later = try clew.addItem(NewItem(title: "someday", shape: .later)).id
        try clew.placeOnTimeline(itemId: later, start: at(10, 10))
        #expect(try clew.today().moved.contains(later) && row(later) != nil)
        try clew.importExternal(ImportBatch(source: .extensionYouTube,
            entries: [ExternalEntry(externalRef: "aaaaaaaaaaa", title: "v")], listTotal: 1))
        let video = try #require(store.state.items.values.first { $0.externalRef == "aaaaaaaaaaa" }).id
        #expect(throws: ClewError.notAllowed) { try clew.placeOnTimeline(itemId: video, start: at(10, 10)) }
    }

    @Test func draggingTheRowAgainMovesItsOpenBlockElseAddsOne() throws {
        let id = try task()
        let first = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let moved = try clew.placeOnTimeline(itemId: id, start: at(10, 14))
        #expect(moved.id == first.id && moved.start == at(10, 14) && store.state.timeBlocks.count == 1)
        // Once every block has been answered, the same drag adds a second one.
        try settle(at: at(10, 15))
        try clew.answerBlock(id: first.id)
        let second = try clew.placeOnTimeline(itemId: id, start: at(10, 16))
        #expect(second.id != first.id && store.state.timeBlocks.count == 2)
        // Dragged near the day's end, a longer block is cut to fit, as the drop shows it.
        try clew.resizeBlock(id: second.id, minutes: 45)
        let cut = try clew.placeOnTimeline(itemId: id, start: at(11, 3, 45))
        #expect(cut.id == second.id && cut.minutes == 15)
    }

    /// SPEC 2026-12-25: dropped again, a task whose block asks "Done?" is planned anew: that
    /// block moves, unless another one is still to come. The drag's preview asks the same.
    @Test func aDropMovesTheBlockThatAsksWhenNoneIsStillToCome() throws {
        let id = try goal()
        try clew.placeOnTimeline(itemId: try task("another's"), start: at(10, 9, 30))
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10), minutes: 45)
        let b = try clew.addBlock(after: a.id)                       // 10:45-11:30
        func moves() throws -> UUID? { try clew.timeline().blockToMove(of: id, now: clock.now())?.id }
        try settle(at: at(10, 11))                                   // a asks, b runs
        #expect(try moves() == b.id)
        try settle(at: at(10, 12))                                   // both ask: the earliest
        #expect(try state(a.id) == .asking && state(b.id) == .asking && moves() == a.id)
        let moved = try clew.placeOnTimeline(itemId: id, start: at(10, 14))
        #expect(moved.id == a.id && moved.minutes == 45 && store.state.timeBlocks.count == 3)
        #expect(moved.askedAt == nil && moved.decidedAt == nil)
        // Answered and done, nothing moves: the next drop adds a block.
        try clew.removeBlock(id: a.id)
        try clew.answerBlock(id: b.id)
        #expect(try moves() == nil)
    }

    @Test func blockLengthsAreWholeQuarterHours() throws {
        let b = try clew.placeOnTimeline(itemId: try task(), start: at(10, 10))
        for bad in [20, 10, 0] {
            #expect(throws: ClewError.self) { try clew.resizeBlock(id: b.id, minutes: bad) }
        }
        #expect(try clew.resizeBlock(id: b.id, minutes: 15).minutes == 15)
    }

    @Test func anotherBlockGoesRightAfterWithTheSameLength() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10), minutes: 45)
        let next = try clew.addBlock(after: b.id)
        #expect(next.start == b.end && next.minutes == 45 && next.itemId == id)
        let late = try clew.placeOnTimeline(itemId: try task("late"), start: at(11, 3, 30))
        #expect(!clew.canAddBlock(after: late))
        #expect(throws: ClewError.invalidMinutes(max: 0)) { try clew.addBlock(after: late.id) }
        clock.set(at(11, 9))                                   // Wednesday: Tuesday's stays as it was
        #expect(throws: ClewError.notAllowed) { try clew.addBlock(after: late.id) }
    }

    // MARK: A new task from the timeline (SPEC 2026-11-13)

    @Test func doubleClickMakesATodayTaskAndItsBlockThere() throws {
        let earlier = try task("earlier")
        let made = try clew.addOnTimeline(title: "  Write intro ", start: at(10, 10, 15))
        let item = made.item
        #expect(item.kind == .once && item.title == "Write intro" && item.plannedDay == tuesday && item.source == .user)
        #expect(made.block.itemId == item.id && made.block.start == at(10, 10, 15) && made.block.minutes == 30
                && made.block.localDay == tuesday && made.block.decidedAt == nil)
        // On Today, after what was there (its row's place, once back in the list, is at the end).
        #expect(try clew.today().rows.map(\.id) == [earlier, item.id])
        // It lives on the timeline, not in the list.
        #expect(try clew.timeline().placedItems == [item.id])
        // A link keeps its fetched title's origin.
        let link = try clew.addOnTimeline(title: "Swift Testing", titleOrigin: .fetched,
                                          url: URL(string: "https://example.com/a"), start: at(10, 11))
        #expect(link.item.kind == .once && link.item.titleOrigin == .fetched && link.item.url?.host == "example.com")
    }

    /// SPEC 2026-11-19: a drag on the timeline gives the block its length.
    @Test func aDragMakesItsOwnLength() throws {
        let made = try clew.addOnTimeline(title: "deep work", start: at(10, 10), minutes: 90)
        #expect(made.block.start == at(10, 10) && made.block.minutes == 90)
        let count = store.state.items.count
        // Not whole quarter hours, none, or past the day's end (4 a.m.): nothing is made.
        for bad in [20, 0, 24 * 60] {
            #expect(throws: ClewError.self) { try clew.addOnTimeline(title: "x", start: at(10, 10), minutes: bad) }
        }
        #expect(store.state.items.count == count)
        #expect(try clew.addOnTimeline(title: "to the end", start: at(11, 3), minutes: 60).block.minutes == 60)
    }

    @Test func aDragCoversThePressedQuarterAndFollowsThePointer() throws {
        let day = try clew.timeline()               // 4:00 to 4:00
        func sweep(_ press: Double, _ pointer: Double) -> [Double] {
            let s = Clew.sweep(pressMinutes: press, pointerMinutes: pointer, day: day)
            return [s.start.timeIntervalSince(day.start) / 60, Double(s.minutes)]
        }
        #expect(sweep(307, 307) == [300, 15])      // pressed inside 9:00–9:15: that quarter
        #expect(sweep(307, 343) == [300, 45])      // down to 9:43: to the nearest quarter, 9:45
        #expect(sweep(307, 336) == [300, 30])      // down to 9:36: 9:30
        #expect(sweep(307, 310) == [300, 15])      // a little down: still the pressed quarter
        #expect(sweep(307, 262) == [255, 60])      // up to 8:22: from 8:15 to the pressed quarter's end
        #expect(sweep(307, 301) == [300, 15])      // a little up, in the same quarter
        #expect(sweep(307, -50) == [0, 315])       // above the day: from its start
        #expect(sweep(1430, 2000) == [1425, 15])   // the last quarter, down past the end
        #expect(sweep(10, 1500) == [0, 1440])      // the whole day at most
    }

    @Test func aRefusedNameOrStartMakesNothing() throws {
        // The box opened before 4 a.m. and Return came after the rollover: 3:30 is yesterday's now.
        for (now, start) in [(at(10, 9), at(10, 10, 5)),      // not on a quarter hour
                             (at(10, 9), at(11, 4)),          // tomorrow
                             (at(11, 4, 1), at(11, 3, 30))] { // after the rollover
            clock.set(now)
            #expect(throws: ClewError.notAllowed) { try clew.addOnTimeline(title: "write", start: start) }
        }
        clock.set(at(10, 9))
        #expect(throws: ClewError.emptyTitle) { try clew.addOnTimeline(title: "   ", start: at(10, 10)) }
        #expect(throws: ClewError.self) {
            try clew.addOnTimeline(title: String(repeating: "x", count: 1000), start: at(10, 10))
        }
        #expect(store.state.items.isEmpty && store.state.timeBlocks.isEmpty)
    }

    @Test func nearFourAMTheNewBlockIsCutToFit() throws {
        let made = try clew.addOnTimeline(title: "late", start: at(11, 3, 45))
        #expect(made.block.minutes == 15 && made.block.end == at(11, 4))
    }

    /// SPEC 2026-12-25: no block ticks by itself, one placed on a past hour neither.
    @Test func aPastHourAsksAtOnceWithoutANotification() throws {
        let made = try clew.addOnTimeline(title: "ran", start: at(10, 8))   // 8:00-8:30, now 9:00
        #expect(ticks(made.item.id).isEmpty && made.block.askedAt == at(10, 9) && made.block.decidedAt == nil)
        #expect(try state(made.block.id) == .asking && inList(made.item.id) && questions().isEmpty)
        let dropped = try task("read")
        let b = try clew.placeOnTimeline(itemId: dropped, start: at(10, 7))
        #expect(try ticks(dropped).isEmpty && state(b.id) == .asking && inList(dropped))
        // A block that has not ended yet asks nothing.
        let open = try clew.addOnTimeline(title: "now", start: at(10, 8, 45))   // until 9:15
        #expect(try open.block.askedAt == nil && !inList(open.item.id))
    }

    // MARK: Its end asks "Done?" (SPEC 2026-12-25)

    @Test func aBlocksEndAsksOnceAndNeverTicks() throws {
        let shapes: [NewItemShape] = [.today, .habit(.daily), .goal(target: 3)]
        for (i, shape) in shapes.enumerated() {
            let id = try clew.addItem(NewItem(title: "t\(i)", shape: shape)).id
            let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10 + i))
            try settle(at: at(10, 10 + i, 29))
            #expect(try state(b.id) == .pending && block(b.id).askedAt == nil)
            // The Mac slept a little past its end: it asks when Clew runs again.
            try settle(at: at(10, 10 + i, 40))
            #expect(try state(b.id) == .asking && block(b.id).askedAt == at(10, 10 + i, 40))
            #expect(try clew.askingBlockIds() == [b.id])
            #expect(try clew.settleBlocks() == false)          // nothing left to do: writes nothing
            #expect(try ticks(id).isEmpty && row(id)?.isDone == false)
            try clew.checkIn(itemId: id)                       // out of the next one's way
            try clew.settleBlocks()
        }
    }

    /// "Done?" answered: a tick by hand, today's, that this block uses.
    @Test func answeringTicksTheTaskByHand() throws {
        for (i, shape) in [NewItemShape.today, .habit(.daily), .goal(target: 3)].enumerated() {
            let id = try clew.addItem(NewItem(title: "t\(i)", shape: shape)).id
            let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10 + i))
            try settle(at: at(10, 10 + i, 30))
            clock.set(at(10, 10 + i, 35))
            let tick = try #require(try clew.answerBlock(id: b.id, source: i == 0 ? .user : .notification))
            #expect(tick.localDay == tuesday && tick.at == at(10, 10 + i, 35)
                    && tick.source == (i == 0 ? .user : .notification))
            #expect(ticks(id).map(\.id) == [tick.id] && block(b.id).coverId == tick.id)
            #expect(try state(b.id) == .done && row(id)?.isDone == true && clew.askingBlockIds().isEmpty)
            // Answered once: a second click, or the notification after it, adds nothing.
            #expect(try clew.answerBlock(id: b.id) == nil)
            #expect(ticks(id).count == 1)
        }
    }

    /// An old notification, or a click that came too late: nothing is ticked, nothing complains.
    @Test func whatAsksNothingIsLeftAlone() throws {
        let id = try goal()
        let off = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: off.id)
        try settle(at: at(10, 11))
        #expect(try clew.askingBlockIds() == [off.id, b.id])
        try clew.removeBlock(id: off.id)
        #expect(try clew.answerBlock(id: off.id) == nil)       // taken off the timeline
        // Moved to 14:00: the question that came at 11:00 is not the new hour's.
        try clew.moveBlock(id: b.id, start: at(10, 14))
        #expect(try clew.answerBlock(id: b.id) == nil && state(b.id) == .pending)
        try settle(at: at(10, 14, 30))
        #expect(try state(b.id) == .asking)
        clock.set(at(11, 7))                                   // Wednesday, before Clew settles
        #expect(try clew.answerBlock(id: b.id) == nil && clew.answerBlock(id: UUID()) == nil)
        #expect(ticks(id).isEmpty)
    }

    /// The notification fires at the block's end; its Done can come before Clew has settled.
    /// The block then counts as asked: its task stays in the list, as after a click on it.
    @Test func aQuickNotificationsDoneAnswersABlockThatHasNotAskedYet() throws {
        let id = try task()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        clock.set(at(10, 10, 30))
        try clew.answerBlock(id: b.id, source: .notification)
        #expect(try ticks(id).count == 1 && block(b.id).askedAt == at(10, 10, 30) && inList(id))
        try clew.settleBlocks()
        #expect(try state(b.id) == .done && ticks(id).count == 1)
    }

    /// Its task deleted just before (the refresh to come): nothing is ticked, nothing complains.
    @Test func anAnswerForADeletedTaskDoesNothing() throws {
        let id = try task(), talk = try task("talk")
        let step = try clew.addStep(taskId: talk, title: "slides").id
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let s = try clew.placeStepOnTimeline(stepId: step, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        for (item, one) in [(id, b), (talk, s)] {
            try clew.deleteItem(itemId: item)
            #expect(try clew.answerBlock(id: one.id, source: .notification) == nil && ticks(item).isEmpty)
        }
        #expect(store.state.stepTicks.isEmpty)
    }

    /// The Mac's clock went back a day: a block of a day to come is not today's to answer.
    @Test func anAnswerForAnotherDaysBlockDoesNothing() throws {
        let id = try clew.addItem(NewItem(title: "read", shape: .habit(.daily))).id
        clock.set(at(11, 9))
        let b = try clew.placeOnTimeline(itemId: id, start: at(11, 10))
        try settle(at: at(11, 10, 30))
        #expect(try state(b.id) == .asking)
        clock.set(at(10, 10, 30))
        #expect(try clew.answerBlock(id: b.id, source: .notification) == nil && ticks(id).isEmpty)
    }

    /// The timeline switched off just before: a question already there can still be answered,
    /// and nothing else begins to ask.
    @Test func anAnswerWhileTheTimelineIsOffStartsNoOtherQuestion() throws {
        let id = try task(), other = try task("other")
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let o = try clew.placeOnTimeline(itemId: other, start: at(10, 10, 30))
        try settle(at: at(10, 10, 30))
        try clew.setTimelineShown(false)
        clock.set(at(10, 11))
        #expect(try clew.answerBlock(id: b.id, source: .notification) != nil && ticks(id).count == 1)
        #expect(try clew.answerBlock(id: o.id) == nil && ticks(other).isEmpty && block(o.id).askedAt == nil)
    }

    /// A +1 made just before, and the notification's Done quicker than the refresh: the +1 has
    /// answered the block, so nothing is added.
    @Test func anAnswerAfterAPlusOneByHandAddsNothing() throws {
        let id = try goal()
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        clock.set(at(10, 10, 29)); let hand = try clew.checkIn(itemId: id)
        clock.set(at(10, 10, 30))
        #expect(try clew.answerBlock(id: a.id, source: .notification) == nil)
        #expect(ticks(id).map(\.id) == [hand.id] && block(a.id).coverId == hand.id && block(a.id).askedAt == nil)
        // The next block is not the +1's: its answer counts.
        clock.set(at(10, 11))
        #expect(try clew.answerBlock(id: b.id) != nil && ticks(id).count == 2)
    }

    /// Two of a goal's blocks ask: the +1 is the clicked one's, not the earliest's.
    @Test func eachBlockOfAGoalIsAnsweredByItsOwnPlusOne() throws {
        let id = try goal()
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        try settle(at: at(10, 11))
        #expect(try clew.askingBlockIds() == [a.id, b.id])
        let second = try #require(try clew.answerBlock(id: b.id))
        try clew.settleBlocks()
        #expect(try clew.askingBlockIds() == [a.id] && block(b.id).coverId == second.id && block(a.id).coverId == nil)
        try clew.answerBlock(id: a.id)
        #expect(ticks(id).count == 2)
    }

    /// The goal's total reached between the question and the click: no tick past it.
    @Test func answeringAReachedGoalAddsNothing() throws {
        let id = try goal(1)
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        try clew.checkIn(itemId: id)
        #expect(try clew.answerBlock(id: b.id) == nil)
        #expect(ticks(id).count == 1 && block(b.id).decidedAt != nil)
    }

    /// Any tick by hand answers an asking block: the row's circle, a reminder's Done.
    @Test func aTickOnTheRowAnswersItsBlock() throws {
        let id = try task(), read = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let g = try clew.placeOnTimeline(itemId: read, start: at(10, 10))
        try settle(at: at(10, 11))
        try clew.checkIn(itemId: id)
        let one = try clew.checkIn(itemId: read)
        try settle(at: at(10, 11, 1))
        #expect(try clew.askingBlockIds().isEmpty && block(b.id).decidedAt != nil && block(g.id).coverId == one.id)
    }

    @Test func aTickByHandBeforeTheEndCountsForTheBlock() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        clock.set(at(10, 10, 10))
        let hand = try clew.checkIn(itemId: id)
        try settle(at: at(10, 10, 30))
        #expect(block(b.id).coverId == hand.id && block(b.id).askedAt == nil)
        #expect(try state(b.id) == .done)
        // One hand tick answers one block: a second block asks for its own.
        let c = try clew.addBlock(after: b.id)
        try settle(at: at(10, 11))
        #expect(try state(c.id) == .asking)
    }

    @Test func aTickFromBeforeItWasPlacedDoesNotCount() throws {
        let id = try goal(3)
        clock.set(at(10, 8)); try clew.checkIn(itemId: id)   // 1/3, before the block was placed
        clock.set(at(10, 9))
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        #expect(try state(a.id) == .asking)
    }

    @Test func itStaysQuietWhenNothingIsLeftToDo() throws {
        // A task and a habit done before the end, a goal whose total is reached.
        let id = try task(), habit = try clew.addItem(NewItem(title: "stretch", shape: .habit(.daily))).id
        let read = try goal(2)
        try clew.checkIn(itemId: read)
        clock.set(at(10, 9, 1))
        let blocks = try [id, habit, read].map { try clew.placeOnTimeline(itemId: $0, start: at(10, 10)) }
        let next = try clew.addBlock(after: blocks[2].id)
        clock.set(at(10, 9, 50))
        for one in [id, habit, read] { try clew.checkIn(itemId: one) }
        try settle(at: at(10, 11))
        for b in blocks + [next] { #expect(block(b.id).askedAt == nil && block(b.id).decidedAt != nil) }
        #expect(try state(blocks[0].id) == .skipped && state(blocks[1].id) == .skipped && state(next.id) == .skipped)
        #expect(ticks(id).count == 1 && ticks(habit).count == 1 && ticks(read).count == 2)
    }

    // MARK: In the list while it asks, and Undo

    /// An open task whose time is over must not be hidden up in the past hours; answered, it
    /// stays where it is until placed again.
    @Test func whileItAsksItsTaskIsBackInTheListAndStaysThere() throws {
        let id = try task()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 29))
        #expect(try !inList(id))
        try settle(at: at(10, 10, 30))
        #expect(try inList(id))
        try clew.answerBlock(id: b.id)
        try clew.settleBlocks()
        #expect(try inList(id))
        // Another block still to come holds it on the timeline.
        try clew.addBlock(after: b.id)
        #expect(try !inList(id))
        // Placed again, the asking block takes it back there.
        let other = try task("other")
        let o = try clew.placeOnTimeline(itemId: other, start: at(10, 10))
        #expect(try state(o.id) == .asking && inList(other))
        try clew.moveBlock(id: o.id, start: at(10, 14))
        #expect(try state(o.id) == .pending && !inList(other))
        // Done before its end, a task stays on the timeline.
        try clew.checkIn(itemId: other)
        try settle(at: at(10, 14, 30))
        #expect(try state(o.id) == .skipped && !inList(other))
    }

    /// A goal whose blocks were released when it reached its total, then raised: one of them
    /// moved and answered by a +1 made ahead does not hide the one that asks.
    @Test func aReleasedBlockThatAsksKeepsItsRowInTheList() throws {
        let id = try goal(1)
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        clock.set(at(10, 9, 10)); try clew.checkIn(itemId: id)              // reached: both released
        try clew.settleBlocks()
        try clew.editItem(id: id, ItemEdit(title: "read", url: nil, target: 3))
        try clew.moveBlock(id: a.id, start: at(10, 10, 15), minutes: 15)
        #expect(try !inList(id))
        try settle(at: at(10, 11))
        #expect(try state(a.id) == .done && state(b.id) == .asking && inList(id))
    }

    /// Undone, a goal's block that ended quietly brings its row back, also with an earlier +1
    /// that day and another block that ended quietly and is still done.
    @Test func anUndonePlusOneBringsTheGoalBackToTheList() throws {
        let id = try goal()
        try clew.checkIn(itemId: id)
        clock.set(at(10, 9, 1))
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        for minute in [50, 51] { clock.set(at(10, 9, minute)); try clew.checkIn(itemId: id) }
        try settle(at: at(10, 11))
        #expect(try state(a.id) == .done && state(b.id) == .done && !inList(id))
        try clew.undoToday(itemId: id)
        try settle(at: at(10, 11, 1))
        #expect(try state(a.id) == .done && state(b.id) == .undone && inList(id) && ticks(id).count == 2)
    }

    @Test func anUndoneTaskIsInTheListAndItsBlockStaysQuiet() throws {
        // Answered, then undone.
        let id = try task()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        try clew.answerBlock(id: b.id)
        try clew.undoToday(itemId: id)
        try settle(at: at(10, 11))
        #expect(try ticks(id).isEmpty && state(b.id) == .undone && inList(id) && clew.askingBlockIds().isEmpty)
        // Ticked before its end, so it never asked, then undone: it is open again, with its
        // time over, so it comes back to the list too.
        let early = try task("early")
        let e = try clew.placeOnTimeline(itemId: early, start: at(10, 12))
        try clew.checkIn(itemId: early)
        try settle(at: at(10, 12, 30))
        #expect(try !inList(early))
        try clew.undoToday(itemId: early)
        try settle(at: at(10, 12, 31))
        #expect(try inList(early) && state(e.id) == .skipped && block(e.id).askedAt == nil)
    }

    // MARK: Moving and removing change no tick

    @Test func movedItAsksAgainAtItsNewEndAndItsTickStays() throws {
        let id = try task(), read = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 9))
        let g = try clew.placeOnTimeline(itemId: read, start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)
        // The done task's block: its tick stays, and there is nothing left to ask.
        try clew.moveBlock(id: b.id, start: at(10, 14))
        #expect(ticks(id).count == 1 && block(b.id).decidedAt == nil && block(b.id).askedAt == nil)
        // The goal's unanswered one asks again when its new end passes.
        try clew.moveBlock(id: g.id, start: at(10, 14))
        #expect(try clew.askingBlockIds().isEmpty)
        try settle(at: at(10, 14, 30))
        #expect(try clew.askingBlockIds() == [g.id] && ticks(id).count == 1 && state(b.id) == .done)
        // Undone, moved: it asks. Resized so it has already ended: at once.
        try clew.undoToday(itemId: id)
        try clew.moveBlock(id: b.id, start: at(10, 14, 15))
        #expect(try state(b.id) == .pending)
        try clew.resizeBlock(id: b.id, minutes: 15)
        #expect(try state(b.id) == .asking && ticks(id).isEmpty)
    }

    @Test func aHandTickAUsedStaysWithItsBlock() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let c = try clew.addBlock(after: b.id)                              // placed before the tick too
        clock.set(at(10, 9, 45)); try clew.checkIn(itemId: id)
        try settle(at: at(10, 10, 30))
        try clew.moveBlock(id: b.id, start: at(10, 14))
        try settle(at: at(10, 14, 30))
        #expect(try state(b.id) == .done && block(b.id).askedAt == nil)     // answered by it again
        // Removing it does not free the hand tick for another block.
        try clew.removeBlock(id: b.id)
        try clew.moveBlock(id: c.id, start: at(10, 15))
        try settle(at: at(10, 15, 30))
        #expect(try state(c.id) == .asking && ticks(id).count == 1)
    }

    @Test func oneHandTickCoversOnlyOneOfTwoBlocks() throws {
        let id = try goal()
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)              // both placed at 9:00
        clock.set(at(10, 10, 10)); try clew.checkIn(itemId: id)
        try settle(at: at(10, 10, 30))
        #expect(try state(a.id) == .done && state(b.id) == .pending && !inList(id))
        // The second asks: the task is in the list, not hidden by the first, quiet one.
        try settle(at: at(10, 11))
        #expect(try state(a.id) == .done && state(b.id) == .asking && inList(id))
    }

    /// The +1 that reaches the total answers the earliest block as any does: the day after,
    /// that one shows done.
    @Test func thePlusOneThatReachesTheTotalAnswersItsBlock() throws {
        let id = try goal(1)
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        try settle(at: at(10, 11))
        let tick = try clew.checkIn(itemId: id)              // on its row
        try clew.settleBlocks()
        #expect(try block(a.id).coverId == tick.id && block(b.id).coverId == nil && clew.askingBlockIds().isEmpty)
        try settle(at: at(11, 9))
        #expect(try state(a.id, on: tuesday) == .done && state(b.id, on: tuesday) == .skipped)
    }

    /// A tick made up later for the block's day is not a hand tick of that day's: it answers
    /// no block (SPEC "Making up a missed day").
    @Test func aTickAddedLaterCoversNoBlock() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        clock.set(at(11, 9))                               // the Mac slept through the block
        try clew.makeUp(itemId: id, day: tuesday)
        try settle(at: at(11, 9, 1))
        #expect(block(b.id).coverId == nil && block(b.id).decidedAt == at(11, 9, 1) && ticks(id).count == 1)
    }

    @Test func anUndoneHandTickCoversNothing() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        clock.set(at(10, 9, 45)); try clew.checkIn(itemId: id)
        clock.set(at(10, 9, 50)); try clew.undoToday(itemId: id)
        try settle(at: at(10, 10, 30))
        #expect(try state(b.id) == .asking)
    }

    @Test func removingABlockKeepsEveryTick() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)
        clock.set(at(10, 9, 40)); try clew.checkIn(itemId: id)
        try clew.removeBlock(id: b.id)
        #expect(ticks(id).count == 2 && block(b.id).removedAt == at(10, 9, 40))
        #expect(try clew.timeline().blocks.isEmpty)
        #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: b.id, start: at(10, 12)) }
    }

    /// A goal's next round closes over an answered block's tick: the block, which no longer
    /// owns that tick, still moves, and the tick stays with its round.
    @Test func aClosedRoundsBlockStillMoves() throws {
        let id = try goal(1)
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 9))
        try settle(at: at(10, 9, 30))
        try clew.answerBlock(id: b.id)                     // 1/1
        clock.set(at(10, 9, 31)); try clew.startNextRound(itemId: id)
        #expect(try clew.timeline().blocks.first?.canChange == true)
        try clew.moveBlock(id: b.id, start: at(10, 12))
        try clew.resizeBlock(id: b.id, minutes: 45)
        #expect(ticks(id).count == 1 && block(b.id).start == at(10, 12) && block(b.id).minutes == 45)
    }

    /// Blocks ticked by themselves until 2026-12-25: those ticks are history. The block shows
    /// done, and moving or removing it leaves them alone.
    @Test func aTickABlockMadeByItselfBeforeStays() throws {
        let id = try goal()
        let made = try clew.placeOnTimeline(itemId: id, start: at(10, 9))
        clock.set(at(10, 9, 30))
        let tick = CheckIn(id: UUID(), itemId: id, localDay: tuesday, at: at(10, 9, 30),
                           timeZoneId: "America/New_York", amount: 1, source: .timeline)
        var b = made
        b.decidedAt = at(10, 9, 30)
        b.tickId = tick.id
        try store.write { w in
            try w.insert(tick)
            try w.save(b)
        }
        try clew.settleBlocks()
        #expect(try state(b.id) == .done && clew.askingBlockIds().isEmpty)
        try clew.moveBlock(id: b.id, start: at(10, 14))
        #expect(ticks(id).map(\.id) == [tick.id])
        // It was the block's own, not one by hand: at its new end the block asks.
        try settle(at: at(10, 14, 30))
        #expect(try state(b.id) == .asking)
        try clew.removeBlock(id: b.id)
        #expect(ticks(id).map(\.id) == [tick.id])
    }

    // MARK: Sleep, rollover, leaving Today

    /// The question ends at the rollover: nothing is ticked late, for a block that asked or
    /// one the Mac slept through; the task rolls forward.
    @Test func afterTheRolloverNothingIsTickedAndTheTaskRollsForward() throws {
        let id = try task(), slept = try task("slept")
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let s = try clew.placeOnTimeline(itemId: slept, start: at(10, 22, 30))
        try settle(at: at(10, 11))
        #expect(try state(b.id) == .asking)
        try settle(at: at(11, 9))                          // Wednesday morning
        for one in [b, s] {
            #expect(block(one.id).decidedAt == at(11, 9) && block(one.id).removedAt == nil)
            #expect(try state(one.id, on: tuesday) == .skipped)
        }
        #expect(block(s.id).askedAt == nil && ticks(id).isEmpty && ticks(slept).isEmpty)
        #expect(try row(id)?.isDone == false && row(slept)?.isDone == false && clew.askingBlockIds().isEmpty)
        #expect(try clew.timeline().blocks.isEmpty)
    }

    /// A tick by hand on the block's day answers it even when Clew settles after the rollover.
    @Test func aHandTickOfItsDayStillAnswersItAfterTheRollover() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 22))
        clock.set(at(10, 22, 10))
        let hand = try clew.checkIn(itemId: id)
        try settle(at: at(11, 9))
        #expect(try block(b.id).coverId == hand.id && state(b.id, on: tuesday) == .done)
    }

    /// Ending at 4:00 it belongs to the day that ends then: its question is over at once.
    @Test func aBlockEndingAtFourNeverAsks() throws {
        let id = try task(), early = try task("early")
        let b = try clew.placeOnTimeline(itemId: id, start: at(11, 3, 30))
        let e = try clew.placeOnTimeline(itemId: early, start: at(11, 3, 15))
        #expect(try questions().map(\.id) == ["clew.ask." + e.id.uuidString])
        try settle(at: at(11, 4))
        #expect(ticks(id).isEmpty && block(b.id).askedAt == nil && block(b.id).decidedAt != nil)
    }

    @Test func theRolloverIsNotLeavingToday() throws {
        // A Tuesday-only habit, block at 23:00, the Mac asleep until Wednesday: the block
        // stays on Tuesday's timeline.
        let id = try clew.addItem(NewItem(title: "bins", shape: .habit(.weekdays([.tuesday])))).id
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 23))
        // A task moved to Later before Clew settled loses its block, even a day later.
        let gone = try task("gone")
        let g = try clew.placeOnTimeline(itemId: gone, start: at(10, 23))
        try clew.moveToLater(itemId: gone)
        try settle(at: at(11, 8))
        #expect(block(b.id).removedAt == nil && block(g.id).removedAt != nil)
        #expect(try clew.timeline(on: tuesday).blocks.map(\.id) == [b.id])
    }

    @Test func aTaskThatLeavesTodayLosesItsBlocksButKeepsItsTicks() throws {
        let a = try task("a")
        let ba = try clew.placeOnTimeline(itemId: a, start: at(10, 11))
        try clew.moveToLater(itemId: a)                    // before its end: removed at once
        #expect(block(ba.id).removedAt == at(10, 9))
        try settle(at: at(10, 12))
        #expect(block(ba.id).askedAt == nil)               // it never asks
        try clew.moveToToday(itemId: a)                    // back the same day, without blocks
        #expect(try clew.timeline().blocks.isEmpty)
        // Before Clew settles, a block of a task gone from Today gets no second block.
        let c = try task("c")
        let bc = try clew.placeOnTimeline(itemId: c, start: at(10, 15))
        try clew.deleteItem(itemId: c)
        #expect(block(bc.id).removedAt == nil)
        #expect(throws: ClewError.notAllowed) { try clew.addBlock(after: bc.id) }
        let b = try task("b")
        let bb = try clew.placeOnTimeline(itemId: b, start: at(10, 13))
        try settle(at: at(10, 13, 30))
        try clew.answerBlock(id: bb.id)
        try clew.deleteItem(itemId: b)
        try settle(at: at(10, 14))
        #expect(block(bb.id).removedAt != nil && ticks(b).count == 1)
        // Undoing the delete brings the task back with its block, where it was (user,
        // 2026-12-01), still answered.
        try clew.undeleteItem(itemId: b)
        try settle(at: at(10, 14, 1))
        #expect(try clew.timeline().blocks.map(\.id) == [bb.id] && state(bb.id) == .done && ticks(b).count == 1)
    }

    @Test func undoingADeleteBringsBackTodaysBlocksButNotOnesRemovedBefore() throws {
        let id = try task()
        let gone = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try clew.removeBlock(id: gone.id)                     // taken off before the delete
        let later = try clew.placeOnTimeline(itemId: id, start: at(10, 11))
        let more = try clew.addBlock(after: later.id)
        try settle(at: at(10, 9, 10))
        let other = try task("other")
        let otherBlock = try clew.placeOnTimeline(itemId: other, start: at(10, 12))
        try clew.deleteItem(itemId: id)
        try clew.moveToLater(itemId: other)               // another task's block, removed after the delete
        try settle(at: at(10, 9, 20))
        #expect(try clew.timeline().blocks.isEmpty)
        try clew.undeleteItem(itemId: id)
        #expect(block(otherBlock.id).removedAt != nil)     // before a settle could hide it
        try settle(at: at(10, 9, 21))
        #expect(try clew.timeline().blocks.map(\.id) == [later.id, more.id])
        #expect(block(gone.id).removedAt != nil)
        // Back on the timeline, it asks at its end as before.
        try settle(at: at(10, 11, 31))
        #expect(try state(later.id) == .asking)
    }

    /// Restored from Trash hours later (SPEC 2026-12-08, Gemini review): a block whose time
    /// passed while the task was deleted stays removed; one still to come is back.
    @Test func aBlockThatEndedWhileDeletedStaysRemovedOnRestore() throws {
        let id = try task()
        let past = try clew.placeOnTimeline(itemId: id, start: at(10, 11))
        let coming = try clew.addBlock(after: past.id)          // 11:30–12:00
        try settle(at: at(10, 9, 10))
        try clew.deleteItem(itemId: id)
        try settle(at: at(10, 9, 20))
        clock.set(at(10, 11, 45))                               // the first ended, the second has not
        try clew.undeleteItem(itemId: id)
        try settle(at: at(10, 11, 46))
        #expect(block(past.id).removedAt != nil)
        #expect(try clew.timeline().blocks.map(\.id) == [coming.id])
    }

    /// One that was asking when its task was deleted had its time before that: Undo brings it
    /// back, still asking.
    @Test func anAskingBlockComesBackWithItsDeletedTask() throws {
        let id = try task()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        try clew.deleteItem(itemId: id)
        try settle(at: at(10, 10, 31))
        #expect(try clew.timeline().blocks.isEmpty && clew.askingBlockIds().isEmpty)
        try clew.undeleteItem(itemId: id)
        try settle(at: at(10, 10, 32))
        #expect(try state(b.id) == .asking && clew.askingBlockIds() == [b.id])
    }

    // MARK: Focus, alerts, display

    /// One sitting, one tick. It matters for a goal, whose every tick adds one.
    @Test func focusDoneAddsNothingWhenABlockWasAnsweredDuringIt() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        clock.set(at(10, 10, 10)); try clew.startFocus(itemId: id, minutes: 25)
        try settle(at: at(10, 10, 30))
        clock.set(at(10, 10, 31)); try clew.answerBlock(id: b.id)   // while the timer runs
        clock.set(at(10, 10, 40))
        #expect(try clew.finishFocus() == nil && ticks(id).count == 1)
        // The next sitting: that answer is not its tick.
        clock.set(at(10, 10, 45)); try clew.startFocus(itemId: id, minutes: 25)
        clock.set(at(10, 11, 10))
        #expect(try clew.finishFocus() != nil && ticks(id).count == 2)
        // Answered, then undone: Done ticks as usual.
        clock.set(at(10, 11, 30))
        let c = try clew.placeOnTimeline(itemId: id, start: at(10, 12))
        clock.set(at(10, 12, 10)); try clew.startFocus(itemId: id, minutes: 25)
        try settle(at: at(10, 12, 30))
        try clew.answerBlock(id: c.id)
        try clew.undoToday(itemId: id)
        clock.set(at(10, 12, 40))
        #expect(try clew.finishFocus() != nil && ticks(id).count == 3)
    }

    /// Answered by its row's +1, or its block moved on or removed since: the sitting is counted
    /// all the same.
    @Test func focusDoneAddsNothingHoweverTheBlockWasAnswered() throws {
        for way in ["on its row", "moved since", "removed since"] {
            let id = try goal()
            let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
            clock.set(at(10, 10, 10)); try clew.startFocus(itemId: id, minutes: 25)
            try settle(at: at(10, 10, 30))
            if way == "on its row" { try clew.checkIn(itemId: id) } else { try clew.answerBlock(id: b.id) }
            try settle(at: at(10, 10, 32))
            if way == "moved since" { try clew.moveBlock(id: b.id, start: at(10, 14)) }
            if way == "removed since" { try clew.removeBlock(id: b.id) }
            clock.set(at(10, 10, 35))
            #expect(try clew.finishFocus() == nil && ticks(id).count == 1, "\(way)")
            clock.set(at(10, 9))
        }
    }

    /// A habit's block answered just before 4 a.m. (its "Done?", or its row), the timer's Done
    /// just after: one sitting, the evening's. The new day is not ticked with it.
    @Test func focusDoneAfterTheRolloverDoesNotTickTheNewDay() throws {
        for onItsRow in [false, true] {
            let id = try clew.addItem(NewItem(title: "read", shape: .habit(.daily))).id
            let b = try clew.placeOnTimeline(itemId: id, start: at(11, 3, 15))
            clock.set(at(11, 3, 40)); try clew.startFocus(itemId: id, minutes: 25)
            try settle(at: at(11, 3, 45))
            if onItsRow { try clew.checkIn(itemId: id) } else { try clew.answerBlock(id: b.id) }
            try settle(at: at(11, 3, 46))
            clock.set(at(11, 4, 5))
            #expect(try clew.finishFocus()?.localDay == tuesday && ticks(id).count == 1, "on its row: \(onItsRow)")
            clock.set(at(10, 9))
        }
    }

    /// A +1 by hand on the row before the block's end is its own tick, not the block's
    /// answer: the block stays quiet, and the timer's Done counts the sitting.
    @Test func focusDoneCountsAfterATickMadeBeforeTheBlocksEnd() throws {
        for removed in [false, true] {
            let id = try goal()
            let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
            clock.set(at(10, 10, 10)); try clew.startFocus(itemId: id, minutes: 25)
            clock.set(at(10, 10, 20)); try clew.checkIn(itemId: id)
            try settle(at: at(10, 10, 30))
            if removed { try clew.removeBlock(id: b.id) }
            clock.set(at(10, 10, 40))
            #expect(try clew.finishFocus() != nil && ticks(id).count == 2, "removed: \(removed)")
            clock.set(at(10, 9))
        }
    }

    /// Two blocks answered in one sitting, the last +1 undone: the first still counts it.
    @Test func focusDoneAddsNothingWhileAnAnswerOfTheSittingStands() throws {
        let id = try goal()
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10), minutes: 15)
        let b = try clew.addBlock(after: a.id)
        clock.set(at(10, 10, 5)); try clew.startFocus(itemId: id, minutes: 45)
        try settle(at: at(10, 10, 15)); try clew.answerBlock(id: a.id)
        try settle(at: at(10, 10, 30)); try clew.answerBlock(id: b.id)
        clock.set(at(10, 10, 31)); try clew.undoToday(itemId: id)
        clock.set(at(10, 10, 50))
        #expect(try clew.finishFocus() == nil && ticks(id).count == 1)
    }

    /// A +1 from before the timer started, found as a block's answer while it runs, is not
    /// this sitting's.
    @Test func focusDoneCountsAfterAnAnswerFromBeforeItStarted() throws {
        let id = try goal()
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try settle(at: at(10, 10, 30))
        clock.set(at(10, 10, 31)); try clew.checkIn(itemId: id)
        clock.set(at(10, 10, 32)); try clew.startFocus(itemId: id, minutes: 10)
        try settle(at: at(10, 10, 33))
        #expect(try state(b.id) == .done)
        clock.set(at(10, 10, 42))
        #expect(try clew.finishFocus() != nil && ticks(id).count == 2)
    }

    /// Another task's block answered while the timer runs is not this sitting's.
    @Test func focusDoneCountsAfterAnotherTasksBlockWasAnswered() throws {
        let id = try goal(), other = try task("other")
        try clew.moveToToday(itemId: id)
        let b = try clew.placeOnTimeline(itemId: other, start: at(10, 10))
        clock.set(at(10, 10, 10)); try clew.startFocus(itemId: id, minutes: 25)
        try settle(at: at(10, 10, 30))
        try clew.answerBlock(id: b.id)
        clock.set(at(10, 10, 35))
        #expect(try clew.finishFocus()?.itemId == id && ticks(id).count == 1)
    }

    @Test func aBlockStartAlertsATaskThatStillNeedsSomething() throws {
        let id = try task()
        let g = try goal()
        try clew.checkIn(itemId: g)                        // a goal ticked once still needs more
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        try clew.placeOnTimeline(itemId: g, start: at(10, 11))
        let done = try task("done")
        try clew.checkIn(itemId: done)
        try clew.placeOnTimeline(itemId: done, start: at(10, 12))
        func alerts() throws -> [PlannedNotification] {
            try clew.plannedNotifications().filter { $0.id.hasPrefix("clew.block.") }
        }
        let planned = try alerts()
        #expect(planned.count == 2 && planned.first?.fireAt == at(10, 10))
        #expect(planned.first?.content == .blockStarts(itemId: id, title: "write", until: b.end))
        #expect(try clew.wantsNotifications())
        try clew.setBlockAlerts(false)
        #expect(try alerts().isEmpty && !clew.wantsNotifications())
        try clew.setBlockAlerts(true)
        clock.set(at(10, 10, 5))                           // started: no alert any more
        #expect(try alerts().count == 1)
    }

    /// "Done with write?" at the end of every block whose task still needs something (SPEC
    /// 2026-12-25; only a habit's set time asked before).
    @Test func everyBlocksEndHasItsQuestion() throws {
        let id = try task(), read = try goal(2), done = try task("done")
        let b = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let g = try clew.placeOnTimeline(itemId: read, start: at(10, 11))
        try clew.checkIn(itemId: done)
        try clew.placeOnTimeline(itemId: done, start: at(10, 9, 30))
        let gone = try clew.placeOnTimeline(itemId: try task("taken off"), start: at(10, 10))
        try clew.removeBlock(id: gone.id)
        #expect(try questions().map(\.fireAt) == [at(10, 10, 30), at(10, 11, 30)])
        #expect(try questions().map(\.content) == [
            .blockAsks(blockId: b.id, itemId: id, title: "write", isGoal: false),
            .blockAsks(blockId: g.id, itemId: read, title: "read", isGoal: true),
        ])
        // The last block runs: its question is still to come, so notifications are wanted.
        clock.set(at(10, 11, 10))
        #expect(try questions().map(\.fireAt) == [at(10, 11, 30)] && clew.wantsNotifications())
        // Its alerts off, or a +1 made ahead (its end will find it answered): none.
        try clew.setBlockAlerts(false)
        #expect(try questions().isEmpty)
        try clew.setBlockAlerts(true)
        try clew.checkIn(itemId: read)
        #expect(try questions().isEmpty && row(read)?.isGoalReached == false)
        // Its end passed: the question is on the block, not planned again.
        try settle(at: at(10, 12, 30))
        #expect(try questions().isEmpty && !clew.wantsNotifications())
    }

    /// One +1 made ahead answers one block, the first to end: only that one has no question.
    @Test func aPlusOneMadeAheadTakesOneQuestionAway() throws {
        let id = try goal()
        let long = try clew.placeOnTimeline(itemId: id, start: at(10, 10), minutes: 120)
        let short = try clew.addBlock(after: long.id)
        try clew.moveBlock(id: short.id, start: at(10, 10, 30), minutes: 30)      // inside it: ends first
        #expect(try questions().map(\.fireAt) == [at(10, 11), at(10, 12)])
        clock.set(at(10, 10, 5)); try clew.checkIn(itemId: id)
        #expect(try questions().map(\.fireAt) == [at(10, 12)])
        // As their ends then find it, also when the Mac slept through both.
        try settle(at: at(10, 12))
        #expect(try state(short.id) == .done && clew.askingBlockIds() == [long.id])
    }

    /// A block answered and undone is over: the next +1 is the next block's.
    @Test func anUndoneBlockTakesNoLaterPlusOne() throws {
        let id = try goal()
        let a = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.addBlock(after: a.id)
        try settle(at: at(10, 10, 30))
        try clew.answerBlock(id: a.id)
        try clew.undoToday(itemId: id)
        clock.set(at(10, 10, 40)); try clew.checkIn(itemId: id)
        #expect(try questions().isEmpty)
        try settle(at: at(10, 11))
        #expect(try state(a.id) == .undone && state(b.id) == .done)
    }

    @Test func theTimelineShowsTodaysBlocksSideBySideWhenTheyOverlap() throws {
        let a = try task("a"), b = try task("b"), c = try task("c"), d = try task("d")
        try clew.placeOnTimeline(itemId: a, start: at(10, 10), minutes: 120)
        clock.set(at(10, 9, 1))                            // placed later: same start, next column
        try clew.placeOnTimeline(itemId: b, start: at(10, 10))
        try clew.placeOnTimeline(itemId: c, start: at(10, 10, 30))   // takes b's column once it is free
        try clew.placeOnTimeline(itemId: d, start: at(10, 12))
        let day = try clew.timeline()
        #expect(day.start == at(10, 4) && day.end == at(11, 4))
        #expect(day.blocks.map(\.title) == ["a", "b", "c", "d"])
        #expect(day.blocks.map(\.lane) == [0, 1, 1, 0] && day.blocks.map(\.lanes) == [2, 2, 2, 1])
        #expect(day.blocks.allSatisfy { $0.state == .pending && $0.canChange })
        #expect(day.placedItems == [a, b, c, d])
        try clew.removeBlock(id: try #require(day.blocks.first { $0.block.itemId == d }).id)
        #expect(try clew.timeline().placedItems == [a, b, c])               // d is back in the list
        #expect(try clew.today().rows.count == 4)                           // all still count
        #expect(day.nextStart(of: c, now: at(10, 9)) == at(10, 10, 30))
        #expect(day.nextStart(of: c, now: at(10, 11)) == nil)
    }

    @Test func aDragLandsOnTheQuarterHourUnderThePointer() throws {
        let day = try clew.timeline()
        #expect(Clew.quarterStart(minutesIn: 6 * 60 + 14, day: day) == at(10, 10))      // 10:14 → 10:00
        #expect(Clew.quarterStart(minutesIn: 6 * 60 + 15, day: day) == at(10, 10, 15))
        #expect(Clew.quarterStart(minutesIn: -40, day: day) == at(10, 4))                 // above the day
        #expect(Clew.quarterStart(minutesIn: 30 * 60, day: day) == at(11, 3, 45))        // below it
        #expect(Clew.snapMinutes(7) == 0 && Clew.snapMinutes(8) == 15 && Clew.snapMinutes(-23) == -30)
    }

    @Test func aDraggedBlockStartsWhereThePointerIsOnTheHours() throws {
        let day = try clew.timeline()
        // Its top 6 h 8 min after 4 a.m. → 10:15 (nearest quarter).
        #expect(Clew.blockStart(minutesIn: 6 * 60 + 8, minutes: 30, day: day) == at(10, 10, 15))
        #expect(Clew.blockStart(minutesIn: 6 * 60 + 7, minutes: 30, day: day) == at(10, 10))
        #expect(Clew.blockStart(minutesIn: -50, minutes: 30, day: day) == at(10, 4))           // above the day
        #expect(Clew.blockStart(minutesIn: 24 * 60, minutes: 60, day: day) == at(11, 3))       // still fits
    }

    @Test func theTimelineCanBeHidden() throws {
        #expect(try clew.timelineShown())
        try clew.setTimelineShown(false)
        #expect(try !clew.timelineShown())
    }

    @Test func blocksAreExported() throws {
        let id = try task()
        try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        #expect(try store.read { try $0.allRecords() }.timeBlocks.map(\.itemId) == [id])
    }
}
