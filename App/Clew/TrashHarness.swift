#if DEBUG
import AppKit
import ClewAgent
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_TRASH_TEST=1`: Settings › Trash (SPEC 2026-12-08) with real clicks in an
    /// off-screen window: what was deleted in the last 30 days is listed, the newest
    /// first; Restore brings a task back to Today and a note back to Notes, and takes it
    /// off the list; the pane reads again when Settings opens it. Delete for good (SPEC
    /// 2026-12-26) asks first; Cancel leaves it; then it is gone from Trash, from the AI's
    /// record and by name from History. Empty Trash asks about all of it, what left the list
    /// too, and leaves what was deleted since. In-memory data, and a temporary file with a backup
    /// for the copies on disk.
    /// `CLEW_TRASH_RENDER=1` also prints the real Settings pane as PNG, for a visual review.
    static func startTrashTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            var lostFront = false
            var gaveUp = false   // focus(): another app kept the front
            var number = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                if !NSApp.isActive { lostFront = true }
                print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : "")
                fflush(stdout)
            }
            @MainActor func focus(_ w: NSWindow) async throws {
                // Once another app has kept the front (the Mac in use), one quick try a click:
                // waiting 2 s before each pushed a check past its limit (2026-12-15).
                for attempt in 0..<(gaveUp ? 1 : 10) {
                    if w.isKeyWindow && NSApp.isActive { return }
                    if attempt == 0, !NSApp.isActive, number > 0 { lostFront = true }
                    NSApp.activate(ignoringOtherApps: true)
                    w.makeKeyAndOrderFront(nil)
                    try await Task.sleep(for: .milliseconds(200))
                }
                if !NSApp.isActive { lostFront = true; gaveUp = true }
            }
            do {
                let clock = TrashClock()
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                // Deleted 31 days ago (past Trash), 3 days ago, and today.
                clock.by = -40 * 86_400
                let old = try clew.addItem(NewItem(title: "Old receipt", shape: .today)).id
                clock.by = -31 * 86_400
                try clew.deleteItem(itemId: old)
                clock.by = -3 * 86_400
                let flights = try clew.addItem(NewItem(title: "Book flights", shape: .today)).id
                try clew.deleteItem(itemId: flights)
                // Done yesterday, and deleted later on.
                clock.by = -86_400
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
                _ = try clew.checkIn(itemId: walk)
                try clew.recordDay(try clew.today())   // before the model records today: a past list is fixed then
                let yesterday = clew.currentDay()
                clock.by = 0
                let model = AppModel(clew: clew, notify: false)
                let charger = try clew.addNote("Pack the charger").id
                try clew.deleteNote(id: charger)
                model.refresh()

                let reads = TrashReads()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 520, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: TrashTestPane(model: model, reads: reads)
                    .frame(width: 520, height: 500, alignment: .top))
                try await focus(window)

                @MainActor func frame(_ key: String) -> CGRect? { DebugFrames.frames[key] }
                /// Waits up to 3 s for the pane to show it.
                @MainActor func waitFor(_ ok: () -> Bool) async throws {
                    for _ in 0..<30 where !ok() { try await Task.sleep(for: .milliseconds(100)) }
                }
                try await waitFor { frame("restore:\(flights)") != nil }
                @MainActor func press(_ key: String) async throws {
                    guard let r = frame(key) else { report("found \(key)", false); return }
                    try await focus(window)
                    let p = NSPoint(x: r.midX, y: window.frame.height - r.midY)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                        if type == .leftMouseDown { try await Task.sleep(for: .milliseconds(120)) }
                    }
                    try await Task.sleep(for: .milliseconds(400))
                }

                if let note = frame("restore:\(charger)"), let task = frame("restore:\(flights)") {
                    report("the last 30 days are listed, the newest first",
                           note.minY < task.minY && frame("restore:\(old)") == nil && frame("restore:\(walk)") == nil)
                } else {
                    report("the last 30 days are listed, the newest first", false)
                }
                // A render run renders and stops: its window shares the rows' frame keys.
                if ProcessInfo.processInfo.environment["CLEW_TRASH_RENDER"] != nil {
                    try await renderTrash(model)
                    exit(0)
                }
                try await press("restore:\(flights)")
                report("Restore brings a task back to Today and takes it off the list",
                       model.row(flights) != nil && frame("restore:\(flights)") == nil && frame("restore:\(charger)") != nil)
                try await press("restore:\(charger)")
                report("Restore brings a note back to Notes; nothing left says so",
                       model.openNotes.contains { $0.id == charger } && frame("restore:\(charger)") == nil
                       && frame("trashEmpty") != nil)
                // Deleted while Settings was open elsewhere: listed when it opens Trash again.
                try clew.deleteItem(itemId: walk)
                model.refresh()
                reads.count += 1
                try await waitFor { frame("restore:\(walk)") != nil }
                report("the pane reads again when Settings opens it",
                       frame("restore:\(walk)") != nil && frame("trashEmpty") == nil)

                // Delete for good: the question, Cancel, then the button itself.
                let ai = testAI(MemorySession.signedIn(), RecordedAI(), "trash")
                model.useAI(ai)
                for (title, id) in [("Walk", walk), ("Read", flights)] {
                    ai.memory.record(.make(.taskTicked, at: Date(), calendar: .current, task: title, typed: true, item: id))
                }
                // Restored and deleted again since the question: refused, before anything goes.
                if let earlier = model.trash()?.first(where: { $0.id == walk }) {
                    _ = model.restore(earlier)
                    try await Task.sleep(for: .milliseconds(5))
                    try clew.deleteItem(itemId: walk)
                    let refused = model.deleteForGood([earlier])
                    report("a question about an earlier delete is refused, and the AI's record stays",
                           refused != nil && model.trash()?.map(\.title) == ["Walk"] && ai.memory.activity.events.count == 2)
                    reads.count += 1   // as Settings coming forward
                    try await Task.sleep(for: .milliseconds(300))
                }
                @MainActor func inSheet<V: NSView>(_ type: V.Type) -> [V] {
                    func all(_ v: NSView) -> [V] { (v as? V).map { [$0] } ?? v.subviews.flatMap(all) }
                    return window.attachedSheet?.contentView.map(all) ?? []
                }
                @MainActor func answer(_ button: String) async throws {
                    try await waitFor { !inSheet(NSButton.self).isEmpty }
                    inSheet(NSButton.self).first { $0.title == button }?.performClick(nil)
                    try await waitFor { window.attachedSheet == nil }
                    try await Task.sleep(for: .milliseconds(300))
                }
                try await press("deleteForGood:\(walk)")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                let asked = inSheet(NSTextField.self).map(\.stringValue), choices = inSheet(NSButton.self)
                report("Delete for good asks first, and says what stays (\(asked))",
                       asked.contains("Delete “Walk” for good?")
                       && asked.contains { $0.contains("Its name is removed") && $0.contains("The day you did it still counts") }
                       && Set(choices.map(\.title)) == ["Delete for Good", "Cancel"]
                       && choices.first { $0.title == "Delete for Good" }?.hasDestructiveAction == true)
                try await answer("Cancel")
                report("Cancel leaves it in Trash", frame("restore:\(walk)") != nil && model.trash()?.map(\.title) == ["Walk"])
                try await press("deleteForGood:\(walk)")
                try await answer("Delete for Good")
                report("Delete for Good takes it off the list for good",
                       frame("restore:\(walk)") == nil && frame("trashEmpty") != nil && model.trash()?.isEmpty == true)
                report("the AI's record no longer names it", ai.memory.activity.events.map(\.task) == ["Read"])
                // Its day still counts it, with no name.
                if let detail = try clew.dayDetail(yesterday), let row = detail.rows.first(where: { $0.item.id == walk }) {
                    let w = NSWindow(contentRect: NSRect(x: -10_000, y: -5_000, width: 420, height: 300),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                    w.isReleasedWhenClosed = false
                    w.contentView = NSHostingView(rootView: DayDetailView(detail: detail, today: clew.currentDay()).frame(width: 420, height: 300))
                    w.orderFront(nil)
                    try await waitFor { frame("daysRow:Deleted habit") != nil }
                    report("History keeps the tick and says Deleted habit",
                           row.done && detail.counts.done == 1 && frame("daysRow:Deleted habit") != nil && DayDetailView.spokenRow(row).hasPrefix("Deleted habit"))
                    w.close()
                } else {
                    report("History keeps the tick and says Deleted habit", false)
                }
                report("each kind has words for one with no name",
                       try [ItemKind.once, .goal, .link].map { kind -> String in
                           var item = try clew.addItem(NewItem(title: "x", shape: .today))
                           item.kind = kind; item.title = ""; item.deletedAt = Date()
                           return item.shownTitle
                       } == ["Deleted task", "Deleted goal", "Deleted link"])
                func made(_ days: Int, _ title: String = "x") -> TrashEntry {
                    TrashEntry(id: UUID(), kind: .item(.once), title: title, deletedAt: Date(), daysDone: days)
                }
                func says(_ days: Int) -> String { TrashQuestion.one(made(days)).warning }
                report("the question counts the days it was done",
                       !says(0).contains("history") && says(35).contains("The 35 days you did it still count in your history."))

                // Empty Trash: "Old receipt" left the list long ago and is still there. Alone,
                // it is asked about by name, as nothing else on screen says which one it is.
                report("what left the list is still counted", frame("emptyTrash:1") != nil && frame("restore:\(old)") == nil
                       && frame("trashWhich:Deleted more than 30 days ago") != nil)
                try await press("emptyTrash:1")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                let alone = inSheet(NSTextField.self).map(\.stringValue)
                try await answer("Cancel")
                report("one alone is asked about by its name, listed or not (\(alone))",
                       alone.contains("Delete “Old receipt” for good?") && model.wholeTrash()?.all.map(\.title) == ["Old receipt"])

                ai.memory.record(.make(.taskTicked, at: Date(), calendar: .current, task: "Old receipt", typed: true, item: old))
                let stamps = try clew.addItem(NewItem(title: "Buy stamps", shape: .today)).id
                try clew.deleteItem(itemId: flights)
                try await Task.sleep(for: .milliseconds(5))
                try clew.deleteItem(itemId: stamps)
                reads.count += 1
                try await waitFor { frame("emptyTrash:3") != nil }
                report("the row says which ones it is about", frame("trashWhich:2 listed above and 1 older one") != nil)
                try await press("emptyTrash:3")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                let all = inSheet(NSTextField.self).map(\.stringValue), buttons = inSheet(NSButton.self)
                report("Empty Trash asks first, and says the older one goes too (\(all))",
                       all.contains("Empty Trash?")
                       && all.contains("3 things are removed from Clew and its backups on this Mac, 1 of them deleted more than 30 days ago. You can't undo this.")
                       && Set(buttons.map(\.title)) == ["Empty Trash", "Cancel"]
                       && buttons.first { $0.title == "Empty Trash" }?.hasDestructiveAction == true)
                try await answer("Cancel")
                let names = ["Buy stamps", "Book flights", "Old receipt"]
                report("Cancel leaves all of it", model.wholeTrash()?.all.map(\.title) == names)

                // One restored while the question is open: none goes, and it says so. Settings
                // reads again as the question closes: the reason must still be there.
                let why = "trashFailure:That can't be done right now."
                try await press("emptyTrash:3")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                try clew.undeleteItem(itemId: stamps)
                try await answer("Empty Trash")
                try await waitFor { frame(why) != nil }
                var said = frame(why) != nil
                for _ in 0..<2 {
                    reads.count += 1
                    try await Task.sleep(for: .milliseconds(300))
                    said = said && frame(why) != nil
                }
                report("one restored meanwhile: none goes, the AI's record stays, and Trash says why",
                       said && model.wholeTrash()?.all.map(\.title) == Array(names.dropFirst())
                       && ai.memory.activity.events.count == 2)

                // Deleted while the question is open, and the list behind it read again.
                try clew.deleteItem(itemId: stamps)
                reads.count += 1
                try await waitFor { frame("emptyTrash:3") != nil }
                try await press("emptyTrash:3")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                try await waitFor { frame(why) == nil }
                report("the next question drops the reason", frame(why) == nil)
                try clew.deleteNote(id: charger)
                reads.count += 1
                try await waitFor { frame("emptyTrash:4") != nil }
                let readAgain = frame("emptyTrash:4") != nil
                try await answer("Empty Trash")
                report("Empty Trash clears what it asked about, and leaves what was deleted since",
                       readAgain && model.wholeTrash()?.all.map(\.title) == ["Pack the charger"] && frame("restore:\(charger)") != nil
                       && frame("restore:\(flights)") == nil && ai.memory.activity.events.isEmpty)
                // The only one left, restored while the question is open: no button is left to
                // drop the reason, so the next reading does, once the question is long closed.
                try await press("emptyTrash:1")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                try clew.undeleteNote(id: charger)
                try await answer("Delete for Good")
                try await waitFor { frame(why) != nil }
                let left = frame(why) != nil && frame("emptyTrash:1") == nil
                try await Task.sleep(for: .milliseconds(5_100))
                reads.count += 1
                try await waitFor { frame(why) == nil }
                report("with no button left, the next reading drops the reason", left && frame(why) == nil)
                try clew.deleteNote(id: charger)
                reads.count += 1
                try await waitFor { frame("emptyTrash:1") != nil }
                model.lastDeletedNote = charger   // its Undo, still on screen
                try await press("emptyTrash:1")
                try await answer("Delete for Good")
                report("then there is nothing to empty, and no Undo for the note",
                       model.wholeTrash()?.all.isEmpty == true && model.lastDeletedNote == nil
                       && !DebugFrames.frames.keys.contains { $0.hasPrefix("emptyTrash") } && frame("trashEmpty") != nil)
                // A step deleted from a task that is kept: only Empty Trash knows it.
                let house = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
                let call = try clew.addStep(taskId: house, title: "Call the landlord")
                try clew.addStep(taskId: house, title: "Pack")
                model.refresh()
                for step in ["Call the landlord", nil] {
                    ai.memory.record(.make(.stepTicked, at: Date(), calendar: .current, task: "Move house", typed: true, step: step, item: house))
                }
                try clew.deleteStep(id: call.id)
                reads.count += 1
                try await waitFor { frame("emptyTrash:1") != nil && frame("trashWhich:A step deleted from a task you keep") != nil }
                let counted = frame("trashWhich:A step deleted from a task you keep") != nil && frame("trashEmpty") != nil
                try await press("emptyTrash:1")
                try await waitFor { !inSheet(NSButton.self).isEmpty }
                let step = inSheet(NSTextField.self).map(\.stringValue)
                try await answer("Delete for Good")
                try await waitFor { frame("emptyTrash:1") == nil }
                report("Empty Trash clears a step deleted from a task that is kept",
                       counted && step.contains("Delete “Call the landlord” for good?") && model.wholeTrash()?.all.isEmpty == true
                       && frame("emptyTrash:1") == nil && model.row(house) != nil && model.allSteps(of: house).map(\.step.title) == ["Pack"])
                report("the AI's record no longer names the step", ai.memory.activity.events.map(\.step) == [nil])

                // The Undo on screen may be for any of them. No waiting in between: it goes by
                // itself after 6 seconds.
                let pair = try ["Sweep", "Mop"].map { try clew.addItem(NewItem(title: $0, shape: .today)).id }
                model.refresh()
                try clew.deleteItem(itemId: pair[0])
                model.boardDelete(pair[1])
                let both = pair.compactMap { id in model.trash()?.first { $0.id == id } }
                let undo = both.count == 2 && model.lastDeleted?.id == pair[1]
                report("the Undo of any of them goes", undo && model.deleteForGood(both) == nil && model.lastDeleted == nil)
                if let pack = model.allSteps(of: house).first?.step {
                    model.deleteStep(pack)
                    let undo = model.lastDeleted?.id == pack.id, entries = model.wholeTrash()?.steps ?? []
                    report("and the Undo of a step", undo && entries.count == 1 && model.deleteForGood(entries) == nil && model.lastDeleted == nil)
                } else {
                    report("and the Undo of a step", false)
                }

                func trash(_ listed: Int, _ older: Int, _ steps: Int = 0, done: Int = 0, days: Int = 0) -> TrashContents {
                    TrashContents(listed: (0..<listed).map { _ in made(done) }, older: (0..<older).map { _ in made(days) },
                                  steps: (0..<steps).map { _ in
                                      TrashEntry(id: UUID(), kind: .step(of: UUID()), title: "s", deletedAt: Date(), daysDone: 0)
                                  })
                }
                let rows = [trash(4, 0), trash(0, 3), trash(4, 1), trash(4, 38), trash(0, 0, 1), trash(0, 0, 5), trash(4, 0, 1), trash(0, 1, 5), trash(4, 38, 5)]
                    .map(TrashSection.summary)
                report("the row says which ones (\(rows))",
                       rows == ["Listed above", "Deleted more than 30 days ago", "4 listed above and 1 older one", "4 listed above and 38 older ones",
                                "A step deleted from a task you keep", "Steps deleted from tasks you keep", "4 listed above and 1 step",
                                "1 older one and 5 steps", "4 listed above, 38 older ones and 5 steps"])
                let from = "removed from Clew and its backups on this Mac", never = "You can't undo this."
                let stays = "What you did still counts in your history, without the names."
                let asks = [trash(4, 0), trash(4, 0, done: 1), trash(0, 3, days: 2), trash(4, 38, 5), trash(1, 0, 1, done: 1), trash(0, 1, 2), trash(0, 0, 5)]
                    .map { TrashQuestion.empty($0).warning }
                report("the question says how many of each, and what stays when any was done (\(asks))",
                       asks == ["4 things are \(from). \(never)",
                                "4 things are \(from). \(stays) \(never)",
                                "3 things are \(from), all deleted more than 30 days ago. \(stays) \(never)",
                                "42 things are \(from), 38 of them deleted more than 30 days ago. 5 steps you deleted from tasks go too. \(never)",
                                "“x” is \(from). A step you deleted from a task goes too. \(stays) \(never)",
                                "“x” is \(from). 2 steps you deleted from tasks go too. \(never)",
                                "5 steps you deleted from tasks are \(from). \(never)"])

                try await eraseOnDisk(report, waitFor)
                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("trash test failed:", error)
                exit(1)
            }
        }
    }

    /// The copies on disk: cleared after the button, a copy that fails said and kept for
    /// later, and tried again at the next launch.
    @MainActor private static func eraseOnDisk(_ report: @MainActor (String, Bool) -> Void,
                                               _ waitFor: @MainActor (() -> Bool) async throws -> Void) async throws {
        let kept = AppModel.foldDefaults
        AppModel.foldDefaults = UserDefaults(suiteName: "clew-trash-test")!
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("clew-trash-test-\(UUID().uuidString)")
        defer {
            AppModel.foldDefaults = kept
            UserDefaults(suiteName: "clew-trash-test")?.removePersistentDomain(forName: "clew-trash-test")
            try? fm.removeItem(at: root)
        }
        let url = root.appendingPathComponent("clew.sqlite"), backups = Backups(databaseURL: url)
        let store = try SQLiteStore.open(at: url, copyBeforeUpdate: nil)
        let clew = Clew(store: store, clock: SystemClock(), zones: SystemTimeZone())
        try clew.closeCalendarPrompt()
        for title in ["Zqxfirst", "Zqxsecond"] {
            try clew.deleteItem(itemId: try clew.addItem(NewItem(title: title, shape: .today)).id)
        }
        // And a step deleted from a task that is kept.
        let house = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        try clew.deleteStep(id: try clew.addStep(taskId: house, title: "Zqxstep").id)
        guard let first = try backups.backUpIfNeeded(store, today: clew.currentDay().adding(days: -1))?.url else {
            return report("a backup from yesterday", false)
        }
        try store.close()
        @MainActor func holds(_ word: String) -> Bool {
            ["", "-wal"].contains { (try? Data(contentsOf: URL(fileURLWithPath: url.path + $0)))?.range(of: Data(word.utf8)) != nil }
        }
        /// Whether the backup, unpacked, still holds the word; nil when it can't be unpacked.
        @MainActor func backupHolds(_ word: String) -> Bool? {
            guard let raw = try? (NSData(contentsOf: first) as NSData).decompressed(using: .lzfse) as Data,
                  raw.starts(with: Data("SQLite format 3".utf8)) else { return nil }
            return raw.range(of: Data(word.utf8)) != nil
        }
        let inBackup = backupHolds("Zqxfirst") == true && backupHolds("Zqxsecond") == true && backupHolds("Zqxstep") == true

        let model = AppModel(databaseAt: url, notify: false)
        await model.backupSettled()
        guard let old = model.trash()?.first(where: { $0.title == "Zqxfirst" }),
              let two = model.trash()?.first(where: { $0.title == "Zqxsecond" }) else { return report("both are in Trash", false) }
        // Its Undo is still on screen, as right after a delete on the Board.
        _ = model.restore(old)
        model.boardDelete(old.id)
        guard let one = model.trash()?.first(where: { $0.id == old.id }) else { return report("it is in Trash again", false) }
        let stale = model.deleteForGood([old])
        await model.erasingSettled()
        report("a question about the first time is refused, and nothing goes",
               stale != nil && model.trash()?.contains { $0.id == old.id } == true && backupHolds("Zqxfirst") == true)
        let undo = model.lastDeleted?.id == one.id
        let had = holds("Zqxfirst")
        let failed = model.deleteForGood([one])
        report("it says it is still removing it from the backups", failed == nil && model.erasing == .running)
        report("an Undo still on screen goes", undo && model.lastDeleted == nil)
        await model.erasingSettled()
        let after = try Data(contentsOf: first)
        report("the words are gone from the data file, and the backups are rewritten",
               had && inBackup && !holds("Zqxfirst") && holds("Zqxsecond") && backupHolds("Zqxfirst") == false
               && backupHolds("Zqxsecond") == true && model.erasing == .done && !backups.owesErasing)

        try Data("not a backup".utf8).write(to: first)
        _ = model.deleteForGood([two] + (model.wholeTrash()?.steps ?? []))
        await model.erasingSettled()
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -4_000, width: 520, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TrashTestPane(model: model, reads: TrashReads()).frame(width: 520, height: 400))
        window.orderFront(nil)
        try await waitFor { DebugFrames.frames["eraseLeft"] != nil }
        report("a backup that can't be cleared is said, and still owed",
               model.erasing == .left(1) && DebugFrames.frames["eraseLeft"] != nil && backups.owesErasing)
        window.close()
        try after.write(to: first)
        let relaunched = AppModel(databaseAt: url, notify: false)
        await relaunched.erasingSettled()
        report("the next launch finishes it",
               relaunched.erasing == .done && !backups.owesErasing && !holds("Zqxsecond") && backupHolds("Zqxsecond") == false
               && !holds("Zqxstep") && backupHolds("Zqxstep") == false)
        let line = NSWindow(contentRect: NSRect(x: -10_000, y: -4_000, width: 420, height: 60),
                            styleMask: [.titled], backing: .buffered, defer: false)
        line.isReleasedWhenClosed = false
        line.contentView = NSHostingView(rootView: ErasingLine(state: .running))
        line.orderFront(nil)
        try await waitFor { DebugFrames.frames["erasing"] != nil }
        report("while it works, Trash says so", DebugFrames.frames["erasing"] != nil)
        line.close()

        // Nothing written down and nothing deleted (a folder that can't be written): that is
        // said, and Trash doesn't claim that words are left.
        let again = try SQLiteStore.open(at: url, copyBeforeUpdate: nil)
        let id = try Clew(store: again, clock: SystemClock(), zones: SystemTimeZone()).addItem(NewItem(title: "Zqxthird", shape: .today)).id
        try again.close()
        let last = AppModel(databaseAt: url, notify: false)
        await last.backupSettled()
        last.boardDelete(id)
        let third = last.trash()?.first { $0.id == id }
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        let refused = third.flatMap { last.deleteForGood([$0]) }
        await last.erasingSettled()
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        report("one that can't be written down is not deleted, and says so",
               refused != nil && last.erasing == .done && last.trash()?.contains { $0.id == id } == true)
    }

    /// `CLEW_TRASH_RENDER=1`: the real Settings window on Trash, light then dark, printed
    /// as PNG for a visual review.
    @MainActor private static func renderTrash(_ model: AppModel) async throws {
        let w = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 720, height: 520),
                         styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: SettingsView(model: model, pane: .trash))
        w.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(800))
        guard let v = w.contentView else { return }
        for look in [NSAppearance.Name.aqua, .darkAqua] {
            w.appearance = NSAppearance(named: look)
            v.wantsLayer = true
            v.effectiveAppearance.performAsCurrentDrawingAppearance {
                v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            }
            try await Task.sleep(for: .milliseconds(500))
            guard let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: bitmap)
            if let png = bitmap.representation(using: .png, properties: [:]) {
                print("PNG trash-pane-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                fflush(stdout)
            }
        }
        w.orderOut(nil)
    }
}

/// Settings' "read the pane again", from the check.
@MainActor @Observable private final class TrashReads { var count = 0 }

private struct TrashTestPane: View {
    let model: AppModel
    let reads: TrashReads
    var body: some View {
        Form { TrashSection(model: model, reads: reads.count) }.formStyle(.grouped)
    }
}

/// The clock of the Trash check: days ago, then now.
private final class TrashClock: Clock, @unchecked Sendable {
    var by: TimeInterval = 0
    func now() -> Date { Date().addingTimeInterval(by) }
}
#endif
