import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
}

/// SPEC 2026-11-15, "Today and Goals & Later": moving between the lists for today only,
/// each list's order, ticking below, blocks and reminders of moved items.
@Suite struct GoalsAndLaterTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape) throws -> UUID { try clew.addItem(NewItem(title: title, shape: shape)).id }
    func today() throws -> [String] { try clew.today().rows.map(\.item.title) }
    func below() throws -> [String] { try clew.today().goalsAndLater.map(\.item.title) }
    func livePlans(_ id: UUID) -> [Plan] { store.state.plans.values.filter { $0.itemId == id && $0.voidedAt == nil } }

    /// A total lowered in Edit to what is done reaches the goal: that day its row stands
    /// in Goals & Later with its choices (off Today if moved there), then hides; a rename
    /// keeping the total never brings a hidden goal back (user, 2026-12-07).
    @Test func aGoalReachedByEditIsCelebratedThatDay() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 9))                                  // the next day, nothing ticked
        try clew.moveToToday(itemId: id)
        #expect(try today() == ["Read 30 pages"])
        _ = try clew.editItem(id: id, ItemEdit(title: "Read 30 pages", url: nil, target: 10))
        let list = try clew.today()
        #expect(list.rows.isEmpty && list.total == 0)         // off Today, not an undone row
        let row = try #require(list.goalsAndLater.first { $0.id == id })
        #expect(row.isGoalReached && !row.isDone)
        clock.set(at(12, 9))
        #expect(try below().isEmpty)                          // hidden from the next day
        _ = try clew.editItem(id: id, ItemEdit(title: "Read ten pages", url: nil, target: 10))
        #expect(try below().isEmpty)                          // a rename brings nothing back
        _ = try clew.editItem(id: id, ItemEdit(title: "Read ten pages", url: nil, target: 8))
        #expect(try below() == ["Read ten pages"])            // lowered again: reached today
        clock.set(at(12, 9, 1)); try clew.startNextRound(itemId: id)
        #expect(try clew.today().goalsAndLater.first { $0.id == id }?.isGoalReached == false)
    }

    /// A lowering marks its own round only: a next round reached on another day, with the
    /// clock then back on the lowering's day, is not celebrated (GPT review).
    @Test func aReachByEditBelongsToItsRound() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 9))
        _ = try clew.editItem(id: id, ItemEdit(title: "Read", url: nil, target: 1))   // reached by Edit
        clock.set(at(11, 9, 1)); try clew.startNextRound(itemId: id)
        clock.set(at(12, 9)); try clew.checkIn(itemId: id)   // the new round reached, on the 12th
        clock.set(at(11, 10))                                 // the clock goes back to the 11th
        #expect(try below().isEmpty)
    }

    /// The same with the next round started at an earlier instant than the lowering (the
    /// clock set back): it is still another round (GPT review).
    @Test func aReachByEditIsNotARoundStartedEarlierOnTheClock() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 10))
        _ = try clew.editItem(id: id, ItemEdit(title: "Read", url: nil, target: 1))
        clock.set(at(11, 9)); try clew.startNextRound(itemId: id)   // the clock set back
        clock.set(at(12, 9)); try clew.checkIn(itemId: id)
        clock.set(at(11, 11))
        #expect(try below().isEmpty)
    }

    /// A raise after the lowering clears the mark: reached again by a tick dated another
    /// day, it is not celebrated as the lowering (GPT review).
    @Test func aChangedTotalClearsTheReachByEdit() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 9))
        _ = try clew.editItem(id: id, ItemEdit(title: "Read", url: nil, target: 10))
        _ = try clew.editItem(id: id, ItemEdit(title: "Read", url: nil, target: 11))
        clock.set(at(12, 9)); try clew.checkIn(itemId: id)   // 11 of 11, on the 12th
        clock.set(at(11, 10))
        #expect(try below().isEmpty)
    }

    /// Priority turned on in the same Edit as the lowering, on a goal moved to Today: the
    /// Edit saves (the priority check comes first) (GPT review).
    @Test func aLoweringWithPriorityOnSaves() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 9))
        try clew.moveToToday(itemId: id)
        _ = try clew.editItem(id: id, ItemEdit(title: "Read", url: nil, target: 10, priority: true))
        #expect(try clew.today().goalsAndLater.first { $0.id == id }?.isGoalReached == true)
    }

    /// Raising a total that is still reached is no new reach (GPT review).
    @Test func raisingAReachedTotalIsNotCelebrated() throws {
        let id = try add("Read 30 pages", .goal(target: 30))
        for _ in 0..<10 { try clew.checkIn(itemId: id) }
        clock.set(at(11, 9))
        _ = try clew.editItem(id: id, ItemEdit(title: "Read 30 pages", url: nil, target: 8))
        clock.set(at(12, 9))
        #expect(try below().isEmpty)
        _ = try clew.editItem(id: id, ItemEdit(title: "Read 30 pages", url: nil, target: 9))
        #expect(try below().isEmpty)
    }

    @Test func movedToTodayForTodayOnlyThenBackAtItsOldPlace() throws {
        _ = try add("task", .today)
        _ = try add("first", .later)
        let goal = try add("goal", .goal(target: 30))
        _ = try add("last", .later)
        try clew.moveToToday(itemId: goal)
        #expect(try today() == ["task", "goal"] && below() == ["first", "last"])
        let item = try #require(store.state.items[goal])
        #expect(item.state == .active && item.schedule == .unscheduled)   // nothing else changed
        clock.set(at(11, 9))                                         // the next day
        #expect(try today() == ["task"] && below() == ["first", "goal", "last"])
    }

    @Test func movingBackUndoesTodaysMove() throws {
        let later = try add("later", .later)
        try clew.moveToToday(itemId: later)
        let block = try clew.placeOnTimeline(itemId: later, start: at(10, 11))
        try clew.moveBack(itemId: later)
        #expect(try today().isEmpty && below() == ["later"] && livePlans(later).isEmpty)
        #expect(store.state.timeBlocks[block.id]?.removedAt == at(10, 9))   // its block leaves with it
        #expect(throws: ClewError.notAllowed) { try clew.moveBack(itemId: later) }
    }

    @Test func reorderingAMovedRowReplacesItsPlan() throws {
        let a = try add("a", .today)
        let b = try add("b", .today)
        let later = try add("later", .later)
        try clew.moveToToday(itemId: later)                          // a, b, later
        let first = try #require(livePlans(later).first)
        try clew.place(itemId: later, in: .today, after: a, before: b)
        #expect(try today() == ["a", "later", "b"])
        // Plans are facts: the old one is voided and a new one placed (§4.2).
        #expect(store.state.plans[first.id]?.voidedAt != nil && livePlans(later).count == 1)
        // One of Today's own moves by its sort key, no plan.
        try clew.place(itemId: b, in: .today, after: nil, before: a)
        #expect(try today() == ["b", "a", "later"] && livePlans(b).isEmpty)
    }

    @Test func goalsAndLaterHasItsOwnOrder() throws {
        let one = try add("one", .later)
        let two = try add("two", .goal(target: 5))
        let three = try add("three", .later)
        try clew.place(itemId: three, in: .goalsAndLater, after: nil, before: one)
        #expect(try below() == ["three", "one", "two"])
        try clew.place(itemId: one, in: .goalsAndLater, after: two, before: nil)
        #expect(try below() == ["three", "two", "one"])
    }

    @Test func draggingAcrossTheLabel() throws {
        let a = try add("a", .today)
        let b = try add("b", .today)
        let habit = try add("habit", .habit(.daily))
        let x = try add("x", .later)
        let y = try add("y", .later)
        // Up into a gap of Today.
        try clew.place(itemId: y, in: .today, after: a, before: b)
        #expect(try today() == ["a", "y", "b", "habit"] && clew.today().moved == [y])
        // A once task of Today's own, with no tick, down into a gap: it is a Later item now.
        try clew.place(itemId: b, in: .goalsAndLater, after: nil, before: x)
        #expect(try below() == ["b", "x"] && store.state.items[b]?.state == .later
                && store.state.items[b]?.plannedDay == nil)
        // A moved row down: back below, where it was dropped.
        try clew.place(itemId: y, in: .goalsAndLater, after: b, before: x)
        #expect(try below() == ["b", "y", "x"] && clew.today().moved.isEmpty)
        // Habits stay on Today; a ticked once task too.
        #expect(throws: ClewError.notAllowed) { try clew.place(itemId: habit, in: .goalsAndLater, after: nil, before: nil) }
        try clew.checkIn(itemId: a)
        #expect(throws: ClewError.notAllowed) { try clew.place(itemId: a, in: .goalsAndLater, after: nil, before: nil) }
    }

    /// SPEC 2026-11-17: the hint for a refused drag down names why.
    @Test func whyARowStaysOnToday() throws {
        let task = try add("task", .today)
        let habit = try add("habit", .habit(.daily))
        let later = try add("later", .later)
        _ = try add("goal", .goal(target: 30))
        try clew.moveToToday(itemId: later)
        func reason(_ id: UUID) throws -> StaysOnToday? {
            let list = try clew.today()
            let row = try #require(list.rows.first { $0.id == id })
            return StaysOnToday.reason(for: row, moved: list.moved.contains(id))
        }
        // Unticked: a habit stays; a task and a moved row may go down, so no hint.
        #expect(try reason(habit) == .habit && reason(task) == nil && reason(later) == nil)
        try clew.checkIn(itemId: task)
        try clew.checkIn(itemId: habit)
        try clew.checkIn(itemId: later)
        // Ticked: the task is done today; a ticked habit still gets the habit hint; a
        // moved row ticked today can still go back (SPEC 2026-11-15).
        #expect(try reason(task) == .doneToday && reason(habit) == .habit && reason(later) == nil)
        try clew.moveToToday(itemId: try #require(clew.today().goalsAndLater.first { $0.item.kind == .goal }).id)
        let goalRow = try #require(clew.today().rows.first { $0.item.kind == .goal })
        try clew.checkIn(itemId: goalRow.id)
        #expect(try reason(goalRow.id) == nil)                       // moved, ticked: goes back
        #expect(StaysOnToday.reason(for: try #require(clew.today().rows.first { $0.id == goalRow.id }), moved: false) == nil)
        // A moved row never gets a hint, whatever it is; a Later item ticked in place is
        // not one of Today's own.
        let taskRow = try #require(clew.today().rows.first { $0.id == task })
        #expect(StaysOnToday.reason(for: taskRow, moved: true) == nil)
        let inPlace = try add("in place", .later)
        try clew.checkIn(itemId: inPlace)
        let inPlaceRow = try #require(clew.today().goalsAndLater.first { $0.id == inPlace })
        #expect(StaysOnToday.reason(for: inPlaceRow, moved: false) == nil)
    }

    /// The rows the list itself does not make today: a link of Today's own (picked from
    /// Later before 2026-11-15), a habit asked about as moved, a tick on an earlier day.
    @Test func whyARowStaysOnTodayForEveryKind() throws {
        func row(_ kind: ItemKind, today: Int, progress: Int) -> TodayRow {
            let item = Item(id: UUID(), kind: kind, title: "x", schedule: kind == .habit ? .daily : .unscheduled,
                            progress: .none, state: .active, sortKey: 1, source: .user, createdAt: at(10, 9), updatedAt: at(10, 9))
            return TodayRow(item: item, state: today > 0 ? .doneToday : .due, todayAmount: today,
                            progressAmount: progress, lastTickToday: nil)
        }
        #expect(StaysOnToday.reason(for: row(.link, today: 1, progress: 1), moved: false) == .doneToday)
        #expect(StaysOnToday.reason(for: row(.link, today: 0, progress: 0), moved: false) == nil)
        #expect(StaysOnToday.reason(for: row(.habit, today: 0, progress: 0), moved: true) == nil)
        // Ticked on an earlier day only: not "done today".
        #expect(StaysOnToday.reason(for: row(.once, today: 0, progress: 1), moved: false) == nil)
        #expect(StaysOnToday.reason(for: row(.once, today: 2, progress: 2), moved: false) == .doneToday)
    }

    @Test func droppingAMovedRowBelowTakesItsBlocksOff() throws {
        let later = try add("later", .later)
        let block = try clew.placeOnTimeline(itemId: later, start: at(10, 11))
        try clew.place(itemId: later, in: .goalsAndLater, after: nil, before: nil)
        #expect(try store.state.timeBlocks[block.id]?.removedAt != nil && clew.today().moved.isEmpty)
    }

    @Test func twoRowsWithTheSameKeyStillTakeARowBetween() throws {
        let a = try add("a", .later)
        clock.set(at(10, 9, 1))
        let b = try add("b", .later)
        let c = try add("c", .later)
        // Same sort key for a and b (then ordered by creation: a first).
        try store.write { w in
            var item = try #require(try w.item(id: b))
            item.sortKey = try #require(try w.item(id: a)).sortKey
            try w.update(item)
        }
        try clew.place(itemId: c, in: .goalsAndLater, after: a, before: b)
        #expect(try below() == ["a", "c", "b"])
    }

    @Test func aReachedGoalCannotMoveUp() throws {
        let goal = try add("goal", .goal(target: 1))
        try clew.checkIn(itemId: goal)
        #expect(throws: ClewError.notAllowed) { try clew.moveToToday(itemId: goal) }
    }

    @Test func manyMovesIntoOneGapRenumberTheList() throws {
        let a = try add("a", .today)
        let b = try add("b", .today)
        let later = try add("later", .later)
        try clew.moveToToday(itemId: later)
        var above = a
        for i in 0..<60 {
            let id = try add("t\(i)", .today)
            try clew.place(itemId: id, in: .today, after: above, before: b)
            above = id
        }
        let titles = try today()
        #expect(titles.first == "a" && titles.dropLast().last == "b" && titles.last == "later" && titles.count == 63)
        #expect(Array(titles[1...60]) == (0..<60).map { "t\($0)" })
        // Below too.
        let x = try add("x", .later), y = try add("y", .later)
        var prev = x
        for i in 0..<60 {
            let id = try add("l\(i)", .later)
            try clew.place(itemId: id, in: .goalsAndLater, after: prev, before: y)
            prev = id
        }
        let rest = try below()
        #expect(rest.first == "x" && rest.last == "y" && rest.count == 62)
    }

    @Test func aMovedLaterItemTicksAndItsBlockAsksAtItsEnd() throws {
        let later = try add("later", .later)
        try clew.checkIn(itemId: later)                              // ticked below: counts, stays
        #expect(try clew.today().total == 1 && below() == ["later"])
        let other = try add("read", .later)
        try clew.placeOnTimeline(itemId: other, start: at(10, 10))   // dropped on an hour: moved up
        #expect(try today() == ["read"])
        clock.set(at(10, 10, 31)); try clew.settleBlocks()
        let asks = try clew.askingBlockIds()
        #expect(asks.count == 1 && store.state.checkIns.values.allSatisfy { $0.itemId != other })
        try clew.answerBlock(id: try #require(asks.first))
        #expect(try clew.today().rows.first { $0.id == other }?.isDone == true)
        // Asleep past the rollover: its block stays on its day, though it is Later's again.
        let late = try add("late", .later)
        let b = try clew.placeOnTimeline(itemId: late, start: at(10, 22, 30))
        clock.set(at(11, 9)); try clew.settleBlocks()
        #expect(try clew.timeline(on: LocalDay(string: "2026-11-10")!).blocks.contains { $0.id == b.id })
        #expect(store.state.checkIns.values.allSatisfy { $0.itemId != late })
    }

    @Test func movingToLaterGoesToTheEndAndOffTodaysTimeline() throws {
        // The task is older than the Later item, so only the move can put it last.
        let task = try add("task", .today)
        let one = try add("one", .later)
        let block = try clew.placeOnTimeline(itemId: task, start: at(10, 11))
        try clew.moveToLater(itemId: task)
        #expect(try below() == ["one", "task"] && today().isEmpty)
        #expect(store.state.timeBlocks[block.id]?.removedAt != nil)
        // On a moved item it moves it back.
        try clew.moveToToday(itemId: one)
        try clew.moveToLater(itemId: one)
        #expect(try clew.today().moved.isEmpty && below() == ["one", "task"])
    }

    @Test func remindersFireInBothLists() throws {
        let goal = try add("goal", .goal(target: 30))
        _ = try clew.setReminder(itemId: goal, time: TimeOfDay(hour: 18, minute: 0)!)
        let reminders = try clew.plannedNotifications().filter { if case .reminder = $0.content { true } else { false } }
        #expect(reminders.first?.fireAt == at(10, 18))
        // Done today: none today.
        try clew.checkIn(itemId: goal)
        let after = try clew.plannedNotifications().filter { if case .reminder = $0.content { true } else { false } }
        #expect(after.first?.fireAt == at(11, 18))
    }

    /// A saved link's site beside its title in Goals & Later (as Pick showed it).
    @Test func aSavedLinkShowsItsSite() throws {
        func site(_ link: String?) throws -> String? {
            try clew.addItem(NewItem(title: "t", url: link.flatMap(URL.init(string:)), shape: .later)).siteLabel
        }
        #expect(try site("https://www.medium.com/a") == "medium.com")
        #expect(try site("https://Blog.Example.org/x") == "blog.example.org")
        #expect(try site("https://www.youtube.com/watch?v=x") == nil)   // a video: the title says it
        #expect(try site("https://youtu.be/x") == nil && site("https://m.youtube.com/x") == nil)
        #expect(try site(nil) == nil)                                    // a once task, no link
    }
}
