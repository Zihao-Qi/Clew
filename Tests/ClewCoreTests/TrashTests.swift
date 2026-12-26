import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, month: Int = 11) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h))!
}

/// SPEC 2026-12-08, Settings › Trash.
@Suite struct TrashTests {
    let store = FakeStore()
    let clock = TestClock(at(1, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    @Test func listsWhatWasDeletedInTheLast30DaysNewestFirst() throws {
        let old = try clew.addItem(NewItem(title: "Old task", shape: .today)).id
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let goal = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 30))).id
        let kept = try clew.addItem(NewItem(title: "Still here", shape: .today)).id
        let note = try clew.addNote("Call the bank\nabout the card").id
        clock.set(at(2, 9)); try clew.deleteItem(itemId: old)               // Nov 2: 30 days before Dec 2, 10:00
        clock.set(at(20, 9)); try clew.deleteItem(itemId: task)
        clock.set(at(25, 9)); try clew.deleteNote(id: note)
        clock.set(at(28, 9)); try clew.deleteItem(itemId: goal)
        clock.set(at(2, 10, month: 12))
        let trash = try clew.trash()
        #expect(trash.map(\.id) == [goal, note, task])
        #expect(trash.map(\.kind) == [.item(.goal), .note, .item(.once)])
        #expect(trash.map(\.title) == ["Read", "Call the bank", "Write intro"])
        #expect(!trash.contains { $0.id == kept || $0.id == old })
    }

    @Test func anImportedVideoIsNotInTrash() throws {
        var video = Item(id: UUID(), kind: .link, title: "A video", url: URL(string: "https://youtu.be/x"),
                         schedule: .unscheduled, progress: .none, state: .active, sortKey: 1,
                         source: .extensionYouTube, createdAt: at(1, 9), updatedAt: at(1, 9))
        video.deletedAt = at(1, 9)
        try store.write { try $0.insert(video) }
        #expect(try clew.trash().isEmpty)
    }

    @Test func restoreBringsItBackAndTakesItOutOfTrash() throws {
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        try clew.deleteItem(itemId: task)
        try clew.deleteNote(id: note)
        for entry in try clew.trash() { try clew.restore(entry) }
        #expect(try clew.item(id: task) != nil)
        #expect(try clew.today().rows.contains { $0.id == task })
        #expect(try clew.notes().open.contains { $0.id == note })
        #expect(try clew.trash().isEmpty)
    }

    // MARK: Delete for good (SPEC 2026-12-26)

    private func entry(_ id: UUID) throws -> TrashEntry { try #require(try clew.trash().first { $0.id == id }) }

    @Test func deleteForGoodClearsTheWordsAndKeepsTheTicks() throws {
        let habit = try clew.addItem(NewItem(title: "Stretch", url: URL(string: "https://a.example"), shape: .habit(.daily))).id
        for d in [1, 2, 4] {
            clock.set(at(d, 9))
            try clew.recordDay(try clew.today())
            _ = try clew.checkIn(itemId: habit)
        }
        try clew.setFeeling(4, on: LocalDay(string: "2026-11-04")!)
        try clew.setBest(habit, on: LocalDay(string: "2026-11-04")!)
        clock.set(at(6, 9))
        try clew.deleteItem(itemId: habit)
        #expect(try clew.dayDetail(LocalDay(string: "2026-11-04")!)?.best == "Stretch")
        let facts = try store.read { try $0.allRecords() }
        #expect(try entry(habit).daysDone == 3)
        try clew.deleteForGood([try entry(habit)])
        let item = try #require(try store.read { try $0.item(id: habit) })
        #expect(item.isErased && item.title == "" && item.url == nil && item.deletedAt != nil && item.kind == .habit)
        #expect(try clew.trash().isEmpty)
        let after = try store.read { try $0.allRecords() }
        #expect(after.checkIns == facts.checkIns && after.dayRecords == facts.dayRecords && after.dayReflections == facts.dayReflections)
        // The past day keeps its row and count, with no name; it isn't named as the best.
        let past = try #require(try clew.dayDetail(LocalDay(string: "2026-11-04")!))
        #expect(past.counts.done == 1 && past.rows.map(\.item.id) == [habit] && past.level == 4 && past.best == nil)
        #expect(try clew.daysMonth(year: 2026, month: 11).bests.isEmpty)
    }

    @Test func daysDoneCountsEachDayOnceAndNoUndoneTick() throws {
        let goal = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 30))).id
        _ = try clew.checkIn(itemId: goal); _ = try clew.checkIn(itemId: goal)
        clock.set(at(2, 9))
        _ = try clew.checkIn(itemId: goal)
        _ = try clew.undoToday(itemId: goal)
        try clew.deleteItem(itemId: goal)
        #expect(try entry(goal).daysDone == 1)
    }

    @Test func aNoteDeletedForGoodLeavesNothingAndOtherNotesStay() throws {
        let task = try clew.addItem(NewItem(title: "Book flights", shape: .today)).id
        let during = try clew.addNote("Window seat", during: (task, "Book flights")).id
        let own = try clew.addNote("Ask Dr. Lin", during: (task, "Book flights")).id
        let other = try clew.addNote("Unrelated", during: (UUID(), "Walk")).id
        try clew.deleteNote(id: own)
        try clew.deleteForGood([try entry(own)])
        let gone = try store.read { try $0.quickNote(id: own) }
        #expect(gone?.isErased == true && gone?.duringTitle == nil)
        #expect(try clew.trash().isEmpty)
        #expect(try store.read { try $0.quickNote(id: during) }?.duringTitle == "Book flights")   // the task is still there
        try clew.deleteItem(itemId: task)
        try clew.deleteForGood([try entry(task)])
        let kept = try #require(try store.read { try $0.quickNote(id: during) })
        #expect(kept.text == "Window seat" && kept.duringTitle == nil)
        #expect(try store.read { try $0.quickNote(id: other) }?.duringTitle == "Walk")
    }

    @Test func aTasksStepsLoseTheirWordsToo() throws {
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        try clew.addStep(taskId: task, title: "Call the landlord")
        let step = try #require(try store.read { try $0.steps(taskIds: [task]) }.first)
        try clew.deleteStep(id: step.id)
        try clew.deleteItem(itemId: task)
        try clew.deleteForGood([try entry(task)])
        #expect(try store.read { try $0.step(id: step.id) }?.title == "")
        #expect(throws: ClewError.notAllowed) { try clew.undeleteStep(id: step.id) }
    }

    @Test func nothingComesBackAfterDeleteForGood() throws {
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        try clew.deleteItem(itemId: task)
        try clew.deleteNote(id: note)
        let entries = try clew.trash()
        for e in entries { try clew.deleteForGood([e]) }
        // Undo and Restore still on screen.
        for e in entries { #expect(throws: ClewError.notAllowed) { try clew.restore(e) } }
        #expect(try clew.item(id: task) == nil && clew.notes().open.isEmpty)
    }

    @Test func onlyWhatIsInTrashCanBeDeletedForGood() throws {
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        try clew.deleteItem(itemId: task); try clew.deleteNote(id: note)
        let entries = try clew.trash()
        for e in entries { try clew.restore(e) }
        for e in entries { #expect(throws: ClewError.notAllowed) { try clew.deleteForGood([e]) } }
        #expect(try clew.item(id: task)?.title == "Write intro" && clew.notes().open.map(\.text) == ["Call the bank"])
        // A list's video: its own list decides (SPEC "Trash").
        var video = Item(id: task, kind: .link, title: "A video", schedule: .unscheduled, progress: .none, state: .active,
                         sortKey: 1, source: .extensionYouTube, createdAt: at(1, 9), updatedAt: at(1, 9))
        video.deletedAt = at(1, 9)
        try store.write { try $0.update(video) }
        #expect(throws: ClewError.notAllowed) { try clew.deleteForGood([try #require(entries.first { $0.id == task })]) }
    }

    /// The question was about what Trash showed: restored, changed and deleted again since,
    /// it is refused (GPT review 2026-12-26).
    @Test func onlyWhatWasAskedAboutIsDeletedForGood() throws {
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        try clew.deleteItem(itemId: task); try clew.deleteNote(id: note)
        let asked = try clew.trash()
        for e in asked { try clew.restore(e) }
        clock.set(at(1, 10))
        try clew.deleteItem(itemId: task); try clew.deleteNote(id: note)
        for e in asked { #expect(throws: ClewError.notAllowed) { try clew.deleteForGood([e]) } }
        #expect(Set(try clew.trash().map(\.title)) == ["Write intro", "Call the bank"])
    }

    /// Something typed before the delete and saved after it writes no name back.
    @Test func nothingSavedLateBringsTheNameBack() throws {
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let step = try clew.addStep(taskId: task, title: "Call the landlord")
        try clew.deleteItem(itemId: task)
        #expect(try !clew.isDeletedForGood(task))
        try clew.deleteForGood([try entry(task)])
        #expect(try clew.isDeletedForGood(task) && !clew.isDeletedForGood(UUID()))
        #expect(throws: ClewError.itemNotFound) { try clew.renameStep(id: step.id, title: "Call the landlord today") }
        let late = try clew.addNote("Boxes", during: (task, "Move house"))
        #expect(late.duringTitle == nil && late.duringItemId == task && late.text == "Boxes")
        #expect(try store.read { try $0.quickNote(id: late.id) } == late)
        let walk = try clew.addItem(NewItem(title: "Walk", shape: .today)).id
        #expect(try clew.addNote("Hat", during: (walk, "Walk")).duringTitle == "Walk")
    }

    // MARK: Empty Trash (SPEC 2026-12-26)

    /// What left the list after 30 days is still there: Clew never erases by itself.
    @Test func allOfTrashHasWhatLeftTheListToo() throws {
        let old = try clew.addItem(NewItem(title: "Old task", shape: .today)).id
        let oldNote = try clew.addNote("Old note").id
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let erased = try clew.addItem(NewItem(title: "Gone", shape: .today)).id
        try clew.deleteItem(itemId: old)
        try clew.deleteItem(itemId: erased); try clew.deleteForGood([try entry(erased)])
        var video = Item(id: UUID(), kind: .link, title: "A video", schedule: .unscheduled, progress: .none, state: .active,
                         sortKey: 1, source: .extensionYouTube, createdAt: at(1, 9), updatedAt: at(1, 9))
        video.deletedAt = at(1, 9)
        try store.write { try $0.insert(video) }
        clock.set(at(2, 9)); try clew.deleteNote(id: oldNote)
        clock.set(at(20, 9)); try clew.deleteItem(itemId: task)
        clock.set(at(2, 9, month: 12))   // the note: 30 days ago to the second, by the same clock
        let trash = try clew.wholeTrash()
        #expect(trash.listed.map(\.id) == [task, oldNote] && trash.older.map(\.id) == [old])
        #expect(trash.all.map(\.title) == ["Write intro", "Old note", "Old task"])
        #expect(try clew.trash() == trash.listed)
        clock.set(at(2, 10, month: 12))
        #expect(try clew.wholeTrash().older.map(\.id) == [oldNote, old])
    }

    @Test func emptyingItClearsAllThatWasAskedAboutAndKeepsTheTicks() throws {
        let old = try clew.addItem(NewItem(title: "Old habit", shape: .habit(.daily))).id
        try clew.recordDay(try clew.today())
        _ = try clew.checkIn(itemId: old)
        try clew.deleteItem(itemId: old)
        clock.set(at(10, 9, month: 12))
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        let kept = try clew.addItem(NewItem(title: "Still here", shape: .today)).id
        try clew.deleteItem(itemId: task); try clew.deleteNote(id: note)
        let asked = try clew.wholeTrash()
        #expect(Set(asked.all.map(\.id)) == [old, task, note] && asked.older.map(\.daysDone) == [1])
        // Deleted while the question was open: not asked about.
        let since = try clew.addItem(NewItem(title: "Since", shape: .today)).id
        try clew.deleteItem(itemId: since)
        let facts = try store.read { try $0.allRecords() }
        try clew.deleteForGood(asked.all)
        #expect(try clew.wholeTrash().all.map(\.id) == [since])
        #expect(try clew.isDeletedForGood(old) && clew.isDeletedForGood(task))
        #expect(try store.read { try $0.quickNote(id: note) }?.isErased == true)
        #expect(try clew.item(id: kept)?.title == "Still here")
        #expect(try store.read { try $0.allRecords() }.checkIns == facts.checkIns && facts.checkIns.count == 1)
        let past = try #require(try clew.dayDetail(LocalDay(string: "2026-11-01")!))
        #expect(past.counts.done == 1 && past.rows.contains { $0.item.id == old && $0.item.isErased })
    }

    /// One of them restored while the question was open: none goes, and Trash asks again.
    @Test func emptyingItIsAllOrNothing() throws {
        let tasks = try ["One", "Two"].map { try clew.addItem(NewItem(title: $0, shape: .today)).id }
        let notes = try ["Three", "Four"].map { try clew.addNote($0).id }
        for id in tasks { try clew.deleteItem(itemId: id) }
        for id in notes { try clew.deleteNote(id: id) }
        let asked = try clew.wholeTrash().all
        for id in [tasks[1], notes[1]] {
            let one = try #require(asked.first { $0.id == id })
            try clew.restore(one)
            for order in [asked, asked.reversed()] {
                #expect(throws: ClewError.notAllowed) { try clew.deleteForGood(order) }
            }
            #expect(Set(try clew.wholeTrash().all.map(\.title)) == Set(asked.map(\.title)).subtracting([one.title]))
            if one.kind == .note { try clew.deleteNote(id: id) } else { try clew.deleteItem(itemId: id) }
        }
        #expect(try clew.wholeTrash().all.count == 4)
    }

    // MARK: Steps deleted from tasks that are kept

    @Test func emptyTrashCountsStepsDeletedFromTasksThatAreKept() throws {
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let gone = try clew.addItem(NewItem(title: "Old plan", shape: .today)).id
        let call = try clew.addStep(taskId: task, title: "Call the landlord").id
        let boxes = try clew.addStep(taskId: task, title: "Buy boxes").id
        try clew.addStep(taskId: task, title: "Pack")
        let itsOwn = try clew.addStep(taskId: gone, title: "Its own").id
        try clew.deleteStep(id: call)
        clock.set(at(1, 10)); try clew.deleteStep(id: boxes)
        try clew.deleteStep(id: itsOwn); try clew.deleteItem(itemId: gone)
        clock.set(at(20, 9, month: 12))   // a step has no 30 days: the list never showed it
        let trash = try clew.wholeTrash()
        #expect(trash.steps.map(\.id) == [boxes, call] && trash.steps.map(\.title) == ["Buy boxes", "Call the landlord"])
        #expect(trash.steps.allSatisfy { $0.kind == .step(of: task) })
        #expect(trash.older.map(\.id) == [gone] && trash.listed.isEmpty)   // its own step goes with it
        #expect(Set(trash.all.map(\.id)) == [boxes, call, gone])
        #expect(try clew.trash().isEmpty)
    }

    @Test func emptyingItClearsStepsAndKeepsTheirTask() throws {
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let call = try clew.addStep(taskId: task, title: "Call the landlord").id
        let boxes = try clew.addStep(taskId: task, title: "Buy boxes").id
        try clew.addStep(taskId: task, title: "Pack")
        try clew.tickStep(id: call)
        try clew.deleteStep(id: call); try clew.deleteStep(id: boxes)
        let facts = try store.read { try $0.allRecords() }
        let asked = try clew.wholeTrash().all
        // One brought back by its Undo while the question was open: none goes.
        try clew.undeleteStep(id: boxes)
        for order in [asked, asked.reversed()] {
            #expect(throws: ClewError.notAllowed) { try clew.deleteForGood(order) }
        }
        #expect(try store.read { try $0.step(id: call) }?.title == "Call the landlord")
        clock.set(at(1, 11)); try clew.deleteStep(id: boxes)
        #expect(throws: ClewError.notAllowed) { try clew.deleteForGood(asked) }   // deleted again since
        // Their task deleted meanwhile: they go with it now.
        let kept = try clew.wholeTrash().all
        try clew.deleteItem(itemId: task)
        #expect(throws: ClewError.notAllowed) { try clew.deleteForGood(kept) }
        #expect(try store.read { try $0.step(id: call) }?.title == "Call the landlord")
        try clew.undeleteItem(itemId: task)
        try clew.deleteForGood(try clew.wholeTrash().all)
        #expect(try clew.wholeTrash().all.isEmpty)
        for id in [call, boxes] {
            #expect(try store.read { try $0.step(id: id) }?.title == "")
            #expect(throws: ClewError.notAllowed) { try clew.undeleteStep(id: id) }
        }
        #expect(try clew.item(id: task)?.title == "Move house")
        #expect(try clew.steps(taskId: task).entries.map(\.step.title) == ["Pack"])
        #expect(try store.read { try $0.allRecords() }.stepTicks == facts.stepTicks && !facts.stepTicks.isEmpty)
    }

    /// A step's block names it in a note written then and in its alert.
    @Test func whatElseNamesAStepIsFound() throws {
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let call = try clew.addStep(taskId: task, title: "Call the landlord").id
        let pack = try clew.addStep(taskId: task, title: "Pack").id
        let its = try clew.placeStepOnTimeline(stepId: call, start: at(1, 10)).id
        let other = try clew.placeStepOnTimeline(stepId: pack, start: at(1, 11)).id
        let own = try clew.placeOnTimeline(itemId: task, start: at(1, 12)).id
        let note = try clew.addNote("Ask about the deposit", during: (task, "Move house - Call the landlord")).id
        try clew.deleteStep(id: call)
        #expect(try !clew.isDeletedForGood(task, block: its))   // deleted only: its alert may stay
        try clew.deleteForGood(try clew.wholeTrash().all)
        #expect(try clew.isDeletedForGood(task, block: its))
        for block in [other, own, UUID()] { #expect(try !clew.isDeletedForGood(task, block: block)) }
        #expect(try !clew.isDeletedForGood(task))
        let kept = try #require(try store.read { try $0.quickNote(id: note) })
        #expect(kept.duringTitle == "Move house" && kept.duringItemId == task && kept.text == "Ask about the deposit")
        // One being typed since before writes the name back no more; another step's stays.
        #expect(try clew.addNote("Keys", during: (task, "Move house - Call the landlord"), step: call).duringTitle == "Move house")
        #expect(try clew.addNote("Tape", during: (task, "Move house - Pack"), step: pack).duringTitle == "Move house - Pack")
        // The block is in the alert's id; other alerts have none.
        #expect(NotificationPlanner.block("clew.block.\(its.uuidString)") == its)
        for id in ["clew.ask.\(its.uuidString)", "clew.focus", "clew.block.x", its.uuidString] { #expect(NotificationPlanner.block(id) == nil) }
    }
}
