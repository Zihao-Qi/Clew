#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_BOARD_TEST=1`: the Board (SPEC "Board", step 2) with real clicks in an
    /// off-screen window: it opens on today's week, Monday to Sunday; a day shows its face,
    /// words, tasks, notes and focus; the parts show only theirs; ‹ › move a week, ‹ stops
    /// at the first month with anything, Today comes back; a later day shows what waits
    /// for it; a change in the menu shows at once; the menu has the calendar button.
    /// In-memory data, its own check.
    static func startBoardTest() {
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
                // A week ago: a priority done, a task not, a face, words, a note, focus.
                // Today: a habit done, words, a note. Two days on: a task waiting for it.
                let clock = BoardClock()
                // Two habits from two days before: one ticked the next day, one not (step 4).
                clock.by = -9 * 86_400
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let model = AppModel(clew: clew, notify: false)
                let stretch = try clew.addItem(NewItem(title: "Stretch", shape: .habit(.daily))).id
                let reading = try clew.addItem(NewItem(title: "Read", shape: .habit(.daily))).id
                // Stretch ticked alone the day before: taken back later, that day stays active.
                clock.by = -8 * 86_400
                _ = try clew.checkIn(itemId: stretch)
                model.refresh()  // Dec 8's day record: the habits on its list
                clock.by = -7 * 86_400
                let plan = try clew.addItem(NewItem(title: "Plan the trip", shape: .today, priority: true)).id
                let bank = try clew.addItem(NewItem(title: "Call the bank", shape: .today)).id
                // Done after an undone one, so "done first" moves it up (review).
                let post = try clew.addItem(NewItem(title: "Post the letter", shape: .today)).id
                _ = try clew.checkIn(itemId: plan)
                _ = try clew.checkIn(itemId: post)
                model.refresh()
                let past = clew.currentDay()
                _ = try clew.addNote("Ask about the folder")
                _ = try clew.setFeeling(4, on: past)
                _ = try clew.setDiary("Long walk by the river.", on: past)
                _ = try clew.addFocusTime(itemId: plan, day: past, minutes: 30)
                clock.by = 0
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
                _ = try clew.checkIn(itemId: walk)
                model.refresh()
                let today = clew.currentDay()
                _ = try clew.addNote("Check train times")
                _ = try clew.setDiary("Rain\nSun", on: today)
                let ahead = today.adding(days: 2)
                _ = try clew.addItem(NewItem(title: "Dentist", shape: .later, laterDay: ahead))
                model.refresh()

                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 1180, height: 700),
                                      styleMask: [.titled, .resizable], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: BoardView(model: model).frame(width: 1180, height: 700))
                try await focus(window)
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 600))
                // Quick motion for the other steps; the motion's own steps slow it down.
                BoardView.motionScale = 0.25

                @MainActor func click(_ p: NSPoint) async throws {
                    try await focus(window)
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
                @MainActor func press(_ key: String) async throws {
                    guard let r = DebugFrames.frames[key] else { report("found \(key)", false); return }
                    try await click(NSPoint(x: r.midX, y: window.frame.height - r.midY))
                }
                /// The parts' control: four equal segments, Diary to All.
                @MainActor func show(_ part: BoardPart) async throws {
                    guard let r = DebugFrames.frames["boardParts"],
                          let i = BoardPart.allCases.firstIndex(of: part) else { report("found the parts", false); return }
                    let x = r.minX + r.width * (CGFloat(i) + 0.5) / CGFloat(BoardPart.allCases.count)
                    try await click(NSPoint(x: x, y: window.frame.height - r.midY))
                }
                @MainActor func has(_ key: String) -> Bool { DebugFrames.frames[key] != nil }
                @MainActor func columns() -> [String] {
                    DebugFrames.frames.keys.filter { $0.hasPrefix("boardColumn:") }.sorted()
                }
                @MainActor func week(of day: LocalDay) -> [String] {
                    (0..<7).map { "boardColumn:\(day.weekStart.adding(days: $0))" }
                }
                @MainActor func shows(_ day: LocalDay) -> Bool { columns() == week(of: day) }

                report("it opens on today's week, Monday to Sunday", shows(today) && has("boardHead:\(today)"))
                report("today shows its habit done, its words box and its note",
                       has("boardTask:\(today):Walk") && has("boardDiaryBox") && has("boardNote:\(today):Check train times"))
                try await capture(window, "board-week")
                // A later day this week or next: what waits for it, nothing else.
                let nextWeek = !shows(ahead)
                if nextWeek { try await press("boardNext") }
                report("a later day shows the task waiting for it", shows(ahead) && has("boardTask:\(ahead):Dentist"))
                if nextWeek { try await press("boardPrev") }
                try await press("boardPrev")
                report("‹ shows the week before", shows(past))
                report("a past day shows its tasks, done and not, its words, note, focus and face",
                       has("boardTask:\(past):Plan the trip") && has("boardTask:\(past):Call the bank")
                           && has("boardDiary:\(past)") && has("boardNote:\(past):Ask about the folder")
                           && has("boardFocus:\(past)") && has("boardFace:\(past)") && has("boardCount:\(past)"))
                try await capture(window, "board-past")

                // The parts (SPEC "Board": Diary | Notes | Tasks | All).
                try await show(.diary)
                report("Diary shows the face and the words only",
                       model.boardPart == .diary && has("boardDiary:\(past)") && has("boardFace:\(past)")
                           && !has("boardTask:\(past):Plan the trip") && !has("boardNote:\(past):Ask about the folder")
                           && !has("boardFocus:\(past)") && !has("boardCount:\(past)") && !has("boardRing:\(past)"))
                try await capture(window, "board-diary")
                try await show(.notes)
                report("Notes shows the notes only, no face",
                       has("boardNote:\(past):Ask about the folder") && !has("boardDiary:\(past)")
                           && !has("boardTask:\(past):Plan the trip") && !has("boardFace:\(past)"))
                try await show(.tasks)
                report("Tasks shows the tasks, count, ring and focus only, no face",
                       has("boardTask:\(past):Plan the trip") && has("boardFocus:\(past)") && has("boardCount:\(past)")
                           && has("boardRing:\(past)") && !has("boardFace:\(past)")
                           && !has("boardDiary:\(past)") && !has("boardNote:\(past):Ask about the folder"))
                try await show(.all)
                report("All shows everything again, the face inside the ring",
                       has("boardTask:\(past):Plan the trip") && has("boardDiary:\(past)") && has("boardNote:\(past):Ask about the folder")
                           && has("boardRing:\(past)") && has("boardFace:\(past)"))
                try await press("boardNext")
                report("› shows the week after", model.boardWeek == past.weekStart.adding(days: 7))

                // ‹ stops at the week holding the first of the first month with anything.
                // The first day with a list: the day before `past`, Stretch's (review: on
                // the 8th that is the month before; the day before it has an empty list).
                let first = MonthGrid.month(of: past.adding(days: -1))
                for _ in 0..<8 { try await press("boardPrev") }
                report("‹ stops at the first month with anything", shows(first))
                try await press("boardToday")
                report("Today comes back to today's week", shows(today))

                // An older note moves the first month while the Board is open (review): ‹
                // reaches its week; no reopening.
                clock.by = -45 * 86_400
                let older = clew.currentDay()
                _ = try clew.addNote("Long ago")
                clock.by = 0
                model.refresh()
                let olderFirst = MonthGrid.month(of: older)
                for _ in 0..<14 where !shows(olderFirst) { try await press("boardPrev") }
                report("an older note moves ‹'s stop at once", shows(olderFirst))
                try await press("boardToday")

                // A change in the menu shows at once (SPEC "Board": Fresh).
                let milk = try clew.addItem(NewItem(title: "Buy milk", shape: .today)).id
                model.refresh()
                for _ in 0..<20 where !has("boardTask:\(today):Buy milk") { try await Task.sleep(for: .milliseconds(100)) }
                report("a task added in the menu shows on today's column", has("boardTask:\(today):Buy milk"))
                _ = milk

                // Working on it (SPEC "Board", step 4): today's circle, a goal's +1.
                @MainActor func done(_ id: UUID) -> Bool { model.row(id)?.isDone == true }
                @MainActor func pastRow(_ id: UUID, on day: LocalDay? = nil) -> DayDetail.Row? {
                    let day = day ?? past
                    return model.board(from: day, through: day)?.first?.rows.first { $0.item.id == id }
                }
                /// Keys typed into the window's focused field.
                @MainActor func type(_ text: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = [],
                                     settle: Bool = true) async throws {
                    for c in text {
                        for kind in [NSEvent.EventType.keyDown, .keyUp] {
                            NSApp.postEvent(NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags,
                                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil,
                                                             characters: String(c), charactersIgnoringModifiers: String(c),
                                                             isARepeat: false, keyCode: code)!, atStart: false)
                        }
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    if settle { try await Task.sleep(for: .milliseconds(400)) }
                }
                @MainActor func words() -> String? { model.board(from: today, through: today)?.first?.diary }
                let pages = try clew.addItem(NewItem(title: "Pages", shape: .goal(target: 10))).id
                _ = try clew.checkIn(itemId: pages)
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                try await press("boardCircle:\(today):Buy milk")
                let milkDone = done(milk)
                try await press("boardCircle:\(today):Buy milk")
                report("today's circle ticks and unticks, as the menu's", milkDone && !done(milk))
                try await press("boardCircle:\(today):Pages")
                report("a goal's circle adds one", model.row(pages)?.progressAmount == 2)

                // The rest of the check is a function in here, and the rest of that one in it: the time
                // GitHub's compiler needs for one async function grows much faster than its length (545 s
                // for the Board's in one piece; 2026-12-27). Not indented, as the steps run straight down.
                @MainActor func rest1() async throws {
                // Today's face: picked, then cleared by a second click.
                try await press("boardPick:3")
                let picked = model.feeling?.level == 3 && has("boardPick:3:on")
                try await press("boardPick:3:on")
                report("today's face is picked, and cleared again", picked && model.feeling?.level == nil)
                // Today's words, typed in the box: saved once typing stops.
                try await press("boardDiaryBox")
                try await type(String(UnicodeScalar(0xF701)!), code: 125, flags: [.command, .numericPad, .function])
                try await type("!")
                try await Task.sleep(for: .milliseconds(900))
                report("today's words typed on the Board are saved", words() == "Rain\nSun!")
                // Then changed in Reflect: the box going away writes nothing over them (review).
                _ = try clew.setDiary("Evening", on: today)
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                try await show(.notes)
                try await show(.all)
                report("words saved elsewhere later are not written over", words() == "Evening")
                // Today's words box, as in the real window (sized by SwiftUI, today's column
                // long enough to scroll; *user*, 2026-12-17: "trembling when I am typing"):
                // the text never scrolls inside the box as it wraps, the box grows instead.
                do {
                    let errands = try (1...14).map { try clew.addItem(NewItem(title: "Errand \($0)", shape: .today)).id }
                    model.boardScope = .week
                    model.boardPart = .all
                    model.boardWeek = today.weekStart
                    model.refresh()
                    let host = NSHostingController(rootView: BoardView(model: model))
                    host.sizingOptions = [.minSize]
                    window.contentViewController = host
                    window.setContentSize(NSSize(width: 1180, height: 700))
                    try await Task.sleep(for: .milliseconds(800))
                    let walkBefore = DebugFrames.frames["boardTask:\(today):Walk"]  // waited: 0.8 s after the window was set
                    try await press("boardDiaryBox")
                    let walkFocused = DebugFrames.frames["boardTask:\(today):Walk"]
                    let firstHint = has("boardDiaryHint:typing") && !has("boardDiaryHint:saved")
                    try await type(String(UnicodeScalar(0xF701)!), code: 125, flags: [.command, .numericPad, .function])  // to the end
                    var maxClip: CGFloat = 0
                    let startHeight = DebugFrames.frames["boardDiaryBox"]?.height ?? 0
                    for c in " The river was high today and we walked the long way round by the old mill" {
                        try await type(String(c), settle: false)
                        for _ in 0..<6 {
                            let clip = ((window.firstResponder as? NSTextView)?.enclosingScrollView?.contentView.bounds.origin.y) ?? 0
                            maxClip = max(maxClip, abs(clip))
                            try await Task.sleep(for: .milliseconds(5))
                        }
                    }
                    let grew = (DebugFrames.frames["boardDiaryBox"]?.height ?? 0) > startHeight + 10
                    report("typing in today's words box: the box grows as the words wrap, the text never jumps (scrolled \(maxClip))",
                           grew && maxClip == 0)
                    // While typing: "Esc to finish", then "Saved · Esc to finish"; Esc finishes at
                    // once: the words saved, the box lets go of the keyboard (*user*, 2026-12-17).
                    let typingHint = has("boardDiaryHint:typing")
                    try await Task.sleep(for: .milliseconds(900))
                    let savedHint = has("boardDiaryHint:saved")
                    try await type("!", settle: false)
                    try await Task.sleep(for: .milliseconds(200))
                    let walkTyped = DebugFrames.frames["boardTask:\(today):Walk"]  // waited: laid out, before the 0.5 s save
                    try await type("\u{1B}", code: 53, settle: false)
                    try await Task.sleep(for: .milliseconds(150))
                    let walkAfter = DebugFrames.frames["boardTask:\(today):Walk"]  // waited: Esc lays out in its own turn
                    report("taking and letting go of the keyboard moves nothing below the box",
                           walkBefore != nil && walkBefore == walkFocused && walkTyped != nil && walkTyped == walkAfter)
                    report("while typing it says how to finish (\"Saved\" only once saved); Esc saves at once and lets go",
                           firstHint && typingHint && savedHint && words()?.hasSuffix("mill!") == true
                               && !(window.firstResponder is NSTextView) && !has("boardDiaryHint:typing") && !has("boardDiaryHint:saved"))
                    // A click anywhere else finishes too, saving at once (well before the 0.5 s save).
                    try await press("boardDiaryBox")
                    try await type("?", settle: false)
                    if let r = DebugFrames.frames["boardPeriod"] {
                        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                            number += 1
                            NSApp.postEvent(NSEvent.mouseEvent(with: kind, location: NSPoint(x: r.midX, y: window.frame.height - r.midY),
                                                               modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                               windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                               clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!, atStart: false)
                        }
                    }
                    try await Task.sleep(for: .milliseconds(120))
                    // (The click put the caret where it landed: the "?" is inside the words.)
                    report("a click elsewhere saves at once and lets go",
                           words()?.contains("?") == true && !(window.firstResponder is NSTextView))
                    // As it was, for the steps after.
                    for id in errands { try clew.deleteItem(itemId: id) }
                    _ = try clew.setDiary("Evening", on: today)
                    window.contentViewController = nil
                    window.contentView = NSHostingView(rootView: BoardView(model: model).frame(width: 1180, height: 700))
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(800))
                }

                // Typed, then All → Diary: the box is taller there, the words kept (review).
                try await press("boardDiaryBox")
                try await type(String(UnicodeScalar(0xF701)!), code: 125, flags: [.command, .numericPad, .function])
                try await type(".", settle: false)
                let shortBox = DebugFrames.frames["boardDiaryBox"]?.height ?? 0
                try await show(.diary)
                let tallBox: CGFloat = DebugFrames.frames["boardDiaryBox"]?.height ?? 0
                let typed: String = words() ?? "nil"
                report("switching to Diary keeps the words typed and makes the box taller (\(typed), \(shortBox) → \(tallBox))",
                       typed == "Evening." && tallBox > shortBox)
                try await show(.all)
                try await Task.sleep(for: .milliseconds(600))

                @MainActor func rest2() async throws {
                // + Add task, typed: Return adds and keeps the box, Escape closes it.
                @MainActor func titled(_ title: String) -> Bool { model.today?.rows.contains { $0.item.title == title } == true }
                try await press("boardAdd:\(today)")
                try await type("Water the plants")
                try await type("\r", code: 36)
                report("Return adds today's task to Today and keeps the box open",
                       titled("Water the plants") && has("boardTask:\(today):Water the plants") && has("boardAddField:\(today)"))
                try await type("\u{1b}", code: 53)
                report("Escape closes the box", model.boardAdding == nil && !has("boardAddField:\(today)"))
                // One box at a time (next week's Monday, then Tuesday: any weekday, review);
                // a later day's task waits for it.
                let nextMonday = today.weekStart.adding(days: 7), nextTuesday = nextMonday.adding(days: 1)
                try await press("boardNext")
                try await press("boardAdd:\(nextMonday)")
                let mondayBox = has("boardAddField:\(nextMonday)")
                try await press("boardAdd:\(nextTuesday)")
                report("+ Add task opens one box at a time",
                       mondayBox && model.boardAdding == nextTuesday && has("boardAddField:\(nextTuesday)")
                           && !has("boardAddField:\(nextMonday)"))
                try await type("Ring Sam")
                try await type("\r", code: 36)
                report("added on a later day it waits for that day, not on Today",
                       has("boardTask:\(nextTuesday):Ring Sam") && !titled("Ring Sam"))
                try await type("\u{1b}", code: 53)
                try await press("boardPrev")

                // A refusal: a short line at the foot that goes by itself.
                model.boardAdd(String(repeating: "a", count: 300), on: today)
                try await Task.sleep(for: .milliseconds(300))
                let said = has("boardRefusal") && model.boardRefusal != nil
                try await Task.sleep(for: .milliseconds(3_300))
                report("a refusal shows at the foot, then goes", said && model.boardRefusal == nil && !has("boardRefusal"))

                // The rollover while typing: the words stay their day's, never the next day's;
                // an open + Add task box closes (SPEC "Board", step 4).
                let tomorrow = today.adding(days: 1)
                try await press("boardDiaryBox")
                try await type("?", settle: false)
                clock.by = 90_000  // at once, before the 0.5 s save; 25 h: past 4 a.m. on a DST day too
                try await Task.sleep(for: .milliseconds(900))
                report("words typed before the rollover never go onto the next day",
                       model.board(from: tomorrow, through: tomorrow)?.first?.diary == nil && model.boardRefusal != nil)
                // Back to today, read again (a save above may have read the next day).
                clock.by = 0
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                try await press("boardAdd:\(today)")
                clock.by = 90_000
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                report("the rollover closes an open + Add task box", model.boardAdding == nil)
                clock.by = 0
                model.refresh()
                try await Task.sleep(for: .milliseconds(3_300))

                // A note's right-click, as the Notes page's (user, 2026-12-17): Add to Today
                // makes a task on Today, and the note then reads → Today; no → Task button.
                @MainActor func pick(_ key: String, _ item: String) async throws {
                    model.boardMenuOffered = []
                    model.boardMenuPick = .init(key: key, item: item)
                    try await Task.sleep(for: .milliseconds(500))
                }
                @MainActor func note(_ text: String, on day: LocalDay) -> UUID? {
                    model.board(from: day, through: day)?.first?.notes.first { $0.text == text }?.id
                }
                let train = note("Check train times", on: today)
                try await pick("\(today):\(train?.uuidString ?? "")", "Add to Today")
                let trainOffered = model.boardMenuOffered
                report("a note's right-click: Add to Today, Add to Later, Delete; Add to Today makes a task on Today",
                       trainOffered == ["Add to Today", "Add to Later", "— Delete !"]
                           && model.today?.rows.contains { $0.item.title == "Check train times" } == true
                           && has("boardNoteState:Check train times"))
                // Add to Later: a task in Later; the note reads → Later.
                _ = try clew.addNote("Pack the bag")
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                try await pick("\(today):\(note("Pack the bag", on: today)?.uuidString ?? "")", "Add to Later")
                report("a note's Add to Later makes a task in Later",
                       model.board(from: today, through: today)?.first?.notes.first { $0.text == "Pack the bag" }?.madeTo == .later
                           && model.today?.rows.contains { $0.item.title == "Pack the bag" } == false)
                @MainActor func rest3() async throws {
                // A note made a task: only Delete; deleted, "Deleted note · Undo", and Undo brings it back.
                try await pick("\(today):\(train?.uuidString ?? "")", "Delete")
                let trainGone = model.boardMenuOffered == ["Delete !"] && !has("boardNote:\(today):Check train times") && has("boardUndoNote")
                try await press("boardUndoNote")
                report("a note made a task offers Delete only; deleted, then Undo at the foot brings it back",
                       trainGone && has("boardNote:\(today):Check train times"))
                // Every task card has Delete, as the menu's Edit, a done habit's too (no place):
                // "Deleted “Walk” · Undo" at the foot, and Undo brings it back.
                try await pick("\(today):\(walk)", "Delete")
                let walkGone = model.boardMenuOffered == ["Not finished", "— Delete !"] && !has("boardTask:\(today):Walk") && has("boardUndo:Walk")
                try await press("boardUndo:Walk")
                let walkBack = try clew.item(id: walk)
                report("a done habit's card offers Delete; deleted, then Undo at the foot brings it back",
                       walkGone && has("boardTask:\(today):Walk") && walkBack != nil && walkBack?.deletedAt == nil)
                // Restored elsewhere first (Settings › Trash): Undo's refusal shows on the Board.
                for _ in 0..<40 where model.boardRefusal != nil { try await Task.sleep(for: .milliseconds(100)) }
                try await pick("\(today):\(walk)", "Delete")
                try clew.undeleteItem(itemId: walk)
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                try await press("boardUndo:Walk")
                report("an Undo that cannot be done says why on the Board",
                       model.boardRefusal != nil && has("boardRefusal") && has("boardTask:\(today):Walk"))
                try await Task.sleep(for: .milliseconds(3_300))
                // A note changed first elsewhere: refused, and the board reads again (SPEC).
                let gone = try clew.addNote("Book the table")
                try clew.setNoteDone(id: gone.id, true)
                try await Task.sleep(for: .milliseconds(400))
                let readsBefore = model.refreshes
                model.boardMakeTask(fromNote: gone.id, in: .today)
                report("a note changed elsewhere: \"This note has changed.\", and the board reads again",
                       model.boardRefusal == String(localized: "This note has changed.") && model.refreshes == readsBefore + 1)
                try await Task.sleep(for: .milliseconds(3_300))

                // Today's goal: its circle adds one, so its right-click takes the last one back.
                try await pick("\(today):\(pages)", "Not finished")
                let goalMenu = model.boardMenuOffered
                report("today's goal: Not finished takes its last +1 back (\(goalMenu), \(model.row(pages)?.progressAmount ?? -1))",
                       goalMenu == ["Not finished", "— Delete !"] && model.row(pages)?.progressAmount == 1)

                // A past day's habit: made up, taken back; ticked on the day: taken back too.
                try await press("boardPrev")
                try await press("boardCircle:\(past):Read")
                let madeUp = pastRow(reading)?.done == true
                try await press("boardCircle:\(past):Read")
                report("a past habit is made up, and taken back", madeUp && pastRow(reading)?.done == false)
                // A task not done that day: a click marks it done for that day, off Today; another
                // opens it again (*user*, 2027-01-02). Done today, its past circle can't be clicked.
                @MainActor func onToday(_ id: UUID) -> Bool { model.today?.rows.contains { $0.item.id == id } == true }
                try await press("boardCircle:\(past):Call the bank")
                let bankDone = pastRow(bank)?.done == true && !onToday(bank) && pastRow(reading)?.done == false
                try await press("boardCircle:\(past):Call the bank")
                report("a past task's empty circle marks it done that day, and open again",
                       bankDone && pastRow(bank)?.done == false && onToday(bank))
                model.boardTap(bank)
                try await Task.sleep(for: .milliseconds(400))
                let bankFixed = pastRow(bank)?.done == false && has("boardTask:\(past):Call the bank") && !has("boardCircle:\(past):Call the bank")
                model.boardTap(bank)
                try await Task.sleep(for: .milliseconds(400))
                report("a task done on another day: its past circle can't be clicked",
                       bankFixed && has("boardCircle:\(past):Call the bank"))
                // A task done that day: its circle takes it back, it is open again on Today, and
                // Undo at the foot finishes it again (*user*, 2027-01-01). So does its circle,
                // just as it was: its own tick, not one added later.
                try await press("boardCircle:\(past):Plan the trip")
                let planOff = pastRow(plan)?.done == false
                try await press("boardCircle:\(past):Plan the trip")
                report("clicked again at once, a past task has the tick it had",
                       try planOff && pastRow(plan)?.done == true && clew.missedDay(itemId: plan, day: past).tickedOnTheDay == 1
                           && !has("boardUndoTake:Plan the trip"))
                try await press("boardCircle:\(past):Plan the trip")
                let openAgain = pastRow(plan)?.done == false && model.today?.rows.contains { $0.item.id == plan && !$0.isDone } == true
                    && has("boardTask:\(past):Plan the trip")
                try await press("boardUndoTake:Plan the trip")
                report("a past task's blue circle makes it not finished; Undo at the foot puts it back",
                       openAgain && pastRow(plan)?.done == true && !has("boardUndoTake:Plan the trip")
                           && model.today?.rows.contains { $0.item.id == plan } != true)
                // The same by right-click, above Delete; one not done that day has no such item.
                try await pick("\(past):\(plan)", "Not finished")
                let planMenu = model.boardMenuOffered, planOpen = pastRow(plan)?.done == false
                try await press("boardUndoTake:Plan the trip")
                try await pick("\(past):\(bank)", "")
                report("a past task's right-click: Not finished, then Delete (\(planMenu))",
                       planMenu == ["Not finished", "— Delete !"] && planOpen && pastRow(plan)?.done == true
                           && !model.boardMenuOffered.isEmpty && !model.boardMenuOffered.contains("Not finished"))
                try await capture(window, "board-edit-past")
                // Stretch, ticked alone on its day: taken back, and that day stays active.
                let lone = past.adding(days: -1)
                if !shows(lone) { try await press("boardPrev") }
                let activeBefore = try clew.activeDays().last14
                try await press("boardCircle:\(lone):Stretch")
                report("a past habit ticked on the day is taken back; the day stays active",
                       try pastRow(stretch, on: lone)?.done == false && clew.activeDays().last14 == activeBefore)
                // Another day's circle is that day's own, not the Undo of this one.
                if let row = pastRow(stretch) {
                    model.boardMarkDone(row.item, day: past)
                    let own = pastRow(stretch)?.done == true && pastRow(stretch, on: lone)?.done == false
                    model.boardTakeBack(row.item, day: past)
                    report("right after a take back, another day's circle marks that day", own && pastRow(stretch)?.done == false)
                } else { report("found Stretch on its second day", false) }
                // A goal's made-up +4 taken back, then two more today: +4 has no room left, one has.
                clock.by = -8 * 86_400
                let book = try clew.addItem(NewItem(title: "Read the book", shape: .goal(target: 5)))
                clock.by = 0
                _ = try clew.makeUp(itemId: book.id, day: past, amount: 4)
                model.boardTakeBack(book, day: past)
                for _ in 0..<2 { _ = try clew.checkIn(itemId: book.id) }
                model.boardMarkDone(book, day: past)
                report("right after a take back, a goal with no room for it gets one",
                       try clew.missedDay(itemId: book.id, day: past).added.map(\.amount) == [1] && model.boardRefusal == nil)
                try clew.deleteItem(itemId: book.id)
                model.refresh()
                try await press("boardToday")
                try await capture(window, "board-edit-today")

                // Moving (SPEC "Board", step 5). The window shows two days before today to
                // four after, so today, past and later days are side by side on any weekday.
                @MainActor func drag(_ key: String, to target: String, held: (@MainActor () async throws -> Void)? = nil,
                                     released: (@MainActor () async throws -> Void)? = nil) async throws {
                    guard let a = DebugFrames.frames[key], let b = DebugFrames.frames[target] else {
                        report("found \(key) and \(target)", false); return
                    }
                    try await focus(window)
                    let h = window.frame.height
                    let p0 = NSPoint(x: a.minX + 30, y: h - a.midY), p1 = NSPoint(x: b.midX, y: h - (b.minY + 60))
                    @MainActor func post(_ type: NSEvent.EventType, _ p: NSPoint) {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                           clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                    }
                    post(.leftMouseDown, p0)
                    try await Task.sleep(for: .milliseconds(60))
                    for i in 1...10 {
                        let f = CGFloat(i) / 10
                        post(.leftMouseDragged, NSPoint(x: p0.x + (p1.x - p0.x) * f, y: p0.y + (p1.y - p0.y) * f))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    try await Task.sleep(for: .milliseconds(200))
                    try await held?()
                    post(.leftMouseUp, p1)
                    try await released?()
                    try await Task.sleep(for: .milliseconds(700))
                }
                @MainActor func showDays(from first: LocalDay) async throws {
                    model.boardScope = .week
                    model.boardWeek = first
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(400))
                }
                let (p1, l1, l2, l3) = (today.adding(days: -1), today.adding(days: 1), today.adding(days: 2), today.adding(days: 3))
                let flights = try clew.addItem(NewItem(title: "Book flights", shape: .later)).id
                try clew.setLaterDay(itemId: flights, day: l2)
                try await showDays(from: today.adding(days: -2))
                // A later day's card onto today: lifted, tilted, today lit with a slot.
                var mid = (lit: false, slot: false, lifted: false, named: false, otherLit: false)
                try await drag("boardTask:\(l2):Book flights", to: "boardColumn:\(today)") {
                    mid = (has("boardLanding:\(today)"), has("boardSlot:\(today)"), has("boardLifted"),
                           has("boardLiftedTo:\(BoardDayName.short(.today, today: today))"), has("boardLanding:\(l1)"))
                    try await capture(window, "board-dragging")
                }
                report("dragged over today, the card shows → Today and today lights up with a slot",
                       mid.lit && mid.slot && mid.lifted && mid.named && !mid.otherLit)
                report("dropped on today, it comes to Today", titled("Book flights") && has("boardTask:\(today):Book flights")
                       && !has("boardLifted") && !has("boardTask:\(l2):Book flights"))
                // Today's card onto a later day: it waits for that day.
                try await drag("boardTask:\(today):Buy milk", to: "boardColumn:\(l3)") {
                    mid.named = has("boardLiftedTo:\(BoardDayName.short(.day(l3), today: today))")
                }
                report("dropped on a later day, today's task waits for it",
                       mid.named && has("boardTask:\(l3):Buy milk") && !titled("Buy milk")
                           && model.today?.waiting[milk] == l3)
                // Over a past day, or its own: nothing lights up; dropped there, it slides back.
                try await drag("boardTask:\(l3):Buy milk", to: "boardColumn:\(p1)") {
                    mid.lit = has("boardLanding:\(p1)") || has("boardSlot:\(p1)")
                }
                let pastRefused = !mid.lit && has("boardTask:\(l3):Buy milk")
                try await drag("boardTask:\(l3):Buy milk", to: "boardColumn:\(l3)") { mid.lit = has("boardLanding:\(l3)") }
                report("a past day or its own day takes nothing and lights nothing", pastRefused && !mid.lit
                       && has("boardTask:\(l3):Buy milk") && model.today?.waiting[milk] == l3)
                // Changed elsewhere while dragged (ticked in the menu): refused, read again.
                let plants = model.today?.rows.first { $0.item.title == "Water the plants" }?.id ?? UUID()
                try await drag("boardTask:\(today):Water the plants", to: "boardColumn:\(l1)") {
                    _ = try? clew.checkIn(itemId: plants)
                    // The store's refresh drops the held card (up to 5 s on a slow CI).
                    for _ in 0..<50 where has("boardLifted") { try await Task.sleep(for: .milliseconds(100)) }
                    mid.lifted = has("boardLifted")
                }
                report("a task changed while dragged is not moved: \"This task has changed.\", no card left lifted",
                       model.boardRefusal == String(localized: "This task has changed.") && model.today?.waiting[plants] == nil
                           && !mid.lifted && !has("boardLifted")
                           && model.row(plants)?.isDone == true)
                // The rollover while dragged: refused too.
                try await Task.sleep(for: .milliseconds(3_200))
                // 25 hours: past the next 4 a.m. even on the 25-hour day of a DST change (review).
                try await drag("boardTask:\(today):Book flights", to: "boardColumn:\(l1)") { clock.by = 90_000 }
                let rolled = model.boardRefusal == String(localized: "This task has changed.")
                clock.by = 0
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                report("a drop after the rollover is refused", rolled && titled("Book flights"))
                @MainActor func rest4() async throws {
                // The menu's items: never where it is now (SPEC "Board": Right-click).
                let tomorrowPlace = TaskPlace.day(l1)
                // On the card: the moves, then Delete below a line.
                try await pick("\(today):\(flights)", "")
                let cardOffered = model.boardMenuOffered
                report("a task card's right-click: its moves, then Delete",
                       cardOffered == ["Move to Tomorrow", "Move to a Day…", "Move to Later", "— Delete !"])
                report("the Move menu leaves out where the task is",
                       BoardMoveItem.items(from: .today, seen: today) == [.tomorrow, .aDay, .later]
                           && BoardMoveItem.items(from: tomorrowPlace, seen: today) == [.today, .aDay, .later]
                           && BoardMoveItem.items(from: .later, seen: today) == [.today, .tomorrow, .aDay]
                           && BoardMoveItem.items(from: .day(l3), seen: today) == [.today, .tomorrow, .aDay, .later])
                try await capture(window, "board-move")

                // A past "Not done" card whose task is on Today: "→ Today"; dragged to another
                // past day, nothing.
                try await showDays(from: past.weekStart)
                let pastOther = past == past.weekStart ? past.adding(days: 1) : past.weekStart
                report("a past Not done card shows where its task is now",
                       has("boardMovedOn:\(past):Call the bank:\(BoardDayName.short(.today, today: today))")
                           && !DebugFrames.frames.keys.contains { $0.hasPrefix("boardMovedOn:\(past):Plan the trip") })
                try await drag("boardTask:\(past):Call the bank", to: "boardColumn:\(pastOther)") {
                    mid.lit = has("boardLanding:\(pastOther)")
                    mid.lifted = has("boardLifted")
                }
                report("a past card lifts, but no past day takes it", mid.lifted && !mid.lit && titled("Call the bank"))
                // Its task moved elsewhere while the past card is held: it drops out.
                let bank = model.today?.rows.first { $0.item.title == "Call the bank" }?.id ?? UUID()
                try await Task.sleep(for: .milliseconds(3_200))
                try await drag("boardTask:\(past):Call the bank", to: "boardColumn:\(pastOther)") {
                    try clew.setLaterDay(itemId: bank, day: l2)
                    // Still held: the store's refresh drops it (up to 5 s on a slow CI, as above).
                    for _ in 0..<50 where has("boardLifted") { try await Task.sleep(for: .milliseconds(100)) }
                    mid.lifted = has("boardLifted")
                }
                report("a past card whose task moved elsewhere while held drops out, and shows its new day",
                       !mid.lifted && model.boardRefusal == String(localized: "This task has changed.")
                           && has("boardMovedOn:\(past):Call the bank:\(BoardDayName.short(.day(l2), today: today))"))

                // Month: a task line drags to another day; a click on a line still shows its week.
                let next = MonthGrid.adding(1, to: MonthGrid.month(of: today))
                let (m2, m3) = (next.adding(days: 1), next.adding(days: 2))
                let haircut = try clew.addItem(NewItem(title: "Haircut", shape: .later)).id
                try clew.setLaterDay(itemId: haircut, day: m2)
                model.boardScope = .month
                model.boardMonth = next
                model.boardPart = .tasks
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                var settle = (lit: false, there: false), seen = ""
                BoardDragger.settle = 3                                  // long enough to look mid-flight anywhere
                try await drag("boardLine:\(m2):Haircut", to: "boardCell:\(m3)", held: {
                    mid = (has("boardLanding:\(m3)"), has("boardSlot:\(m3)"), has("boardLifted"),
                           has("boardLiftedTo:\(BoardDayName.short(.day(m3), today: today))"), false)
                }, released: {
                    // Just dropped (settling, slowed to 3 s here): still lit, and the card where
                    // it was dropped, not flying back to its day (review).
                    try await Task.sleep(for: .milliseconds(300))
                    let early = DebugFrames.frames["boardLifted"]  // waited: mid-settle (3 s here)
                    try await Task.sleep(for: .milliseconds(900))
                    let cell = DebugFrames.frames["boardCell:\(m3)"], card = DebugFrames.frames["boardLifted"]  // waited: mid-settle (3 s here)
                    // Still in m3, and not moving (flying back, it would have moved on).
                    seen = "early \(early.map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "none"), then \(card.map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "none"), cell \(cell.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "none")"
                    settle = (has("boardLanding:\(m3)"),
                              early.flatMap { e in card.map { abs(e.minX - $0.minX) < 3 && abs(e.minY - $0.minY) < 3 } } == true
                                  && (cell.flatMap { c in card.map { c.insetBy(dx: -20, dy: -20).contains(CGPoint(x: $0.minX + 30, y: $0.midY)) } } ?? false))
                    for _ in 0..<60 where has("boardLifted") { try await Task.sleep(for: .milliseconds(100)) }  // the rest of the flight
                })
                BoardDragger.settle = 0.25
                // With Reduce Motion (CI's Mac has it on) a drop lands at once: no flight to see.
                let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                report("a Month drop settles where it was dropped, the day still lit (lit \(settle.lit), \(seen), reduce motion \(calm))",
                       calm ? seen.hasPrefix("early none") : settle.lit && settle.there)
                let hairDay = try clew.laterDay(itemId: haircut)
                report("in Month a task line drags to another day (no slot there)", mid.lit && !mid.slot && mid.lifted && mid.named
                       && has("boardLine:\(m3):Haircut") && hairDay == m3)
                try await press("boardLine:\(m3):Haircut")
                report("a click on a Month line still shows its week", model.boardScope == .week && model.boardWeek == m3.weekStart)
                model.boardPart = .all
                try await press("boardToday")

                // Move to a Day…: no day marked for a task on Today; a day picks and closes;
                // reopened on its day, that day is marked and does nothing.
                @MainActor func popover() -> NSWindow? {
                    NSApp.windows.first { $0.isVisible && String(describing: Swift.type(of: $0)).contains("Popover") }
                }
                @MainActor func pressInPopover(_ key: String) async throws {
                    guard let w = popover(), let r = DebugFrames.frames[key] else { report("found \(key) in the popover", false); return }
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: r.midX, y: w.frame.height - r.midY),
                                                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: w.windowNumber, context: nil, eventNumber: number,
                                                           clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                        if type == .leftMouseDown { try await Task.sleep(for: .milliseconds(120)) }
                    }
                    try await Task.sleep(for: .milliseconds(600))
                }
                @MainActor func chosen() -> [String] { DebugFrames.frames.keys.filter { $0.hasPrefix("calendarChosen:") }.sorted() }
                try await showDays(from: today.adding(days: -2))
                model.boardMenuPick = .init(key: "\(today):\(flights)", item: "Move to a Day…")
                try await Task.sleep(for: .milliseconds(800))
                let opened = popover() != nil && has("boardDayPicker") && chosen().isEmpty
                try await pressInPopover("calendarDay:\(l1)")
                let pickedDay = try clew.laterDay(itemId: flights)
                report("Move to a Day… marks no day for a task on Today; a day moves it and closes",
                       opened && pickedDay == l1 && popover() == nil)
                model.boardMenuPick = .init(key: "\(l1):\(flights)", item: "Move to a Day…")
                try await Task.sleep(for: .milliseconds(800))
                let marked = chosen() == ["calendarChosen:\(l1)"]
                try await pressInPopover("calendarDay:\(l1)")
                let still = popover() != nil
                model.boardPart = .tasks                               // a change of part closes it
                try await Task.sleep(for: .milliseconds(600))
                let closed = popover() == nil
                model.boardPart = .all
                let keptDay = try clew.laterDay(itemId: flights)
                report("its own day is marked and does nothing; a change of part closes it",
                       marked && still && closed && keptDay == l1)
                try await press("boardToday")

                @MainActor func rest5() async throws {
                // Month's lines have the same right-click: a later day's task line deletes,
                // and Undo brings it back; a note line offers the note's items.
                // Read again after each change: the Board reads on its own controls and on
                // refreshes, not on these settings (review: a weekend or a month's end failed).
                model.boardScope = .month
                model.boardPart = .all
                model.boardMonth = MonthGrid.month(of: ahead)
                model.refresh()
                try await Task.sleep(for: .milliseconds(700))
                let dentist = model.board(from: ahead, through: ahead)?.first?.rows.first { $0.item.title == "Dentist" }?.item.id
                try await pick("\(ahead):\(dentist?.uuidString ?? "")", "Delete")
                let dentistGone = model.boardMenuOffered.last == "— Delete !" && !has("boardLine:\(ahead):Dentist") && has("boardUndo:Dentist")
                try await press("boardUndo:Dentist")
                report("a Month task line's right-click deletes it; Undo brings it back",
                       dentistGone && has("boardLine:\(ahead):Dentist"))
                model.boardPart = .notes
                model.boardMonth = MonthGrid.month(of: past)
                model.refresh()
                try await Task.sleep(for: .milliseconds(700))
                try await pick("\(today):\(note("Ask about the folder", on: past)?.uuidString ?? "")", "")
                let pastNoteMenu = model.boardMenuOffered
                try await pick("\(past):\(note("Ask about the folder", on: past)?.uuidString ?? "")", "")
                report("a Month note line's right-click: the note's items", pastNoteMenu.isEmpty
                       && model.boardMenuOffered == ["Add to Today", "Add to Later", "— Delete !"])
                // A deleted task leaves its past days here too, and their count; restored, it
                // is back (*user*, 2027-01-01).
                model.boardScope = .week
                model.boardPart = .all
                try await showDays(from: past)
                func pastCount() -> DayCounts? { model.board(from: past, through: past)?.first?.counts }
                let withPost = pastCount(), shownBefore = has("boardTask:\(past):Post the letter")
                try clew.deleteItem(itemId: post)                     // elsewhere: no Undo here
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                let withoutPost = pastCount()
                let cardGone = !has("boardTask:\(past):Post the letter") && has("boardTask:\(past):Call the bank")
                model.boardScope = .month
                model.boardPart = .tasks   // a past cell lists its tasks only there
                model.boardMonth = MonthGrid.month(of: past)
                model.refresh()
                try await Task.sleep(for: .milliseconds(700))
                let lineGone = !has("boardLine:\(past):Post the letter") && has("boardLine:\(past):Call the bank")
                report("a deleted task leaves its past day, in Week and Month, and its count (\(withPost.map { "\($0.done)/\($0.total)" } ?? "-") → \(withoutPost.map { "\($0.done)/\($0.total)" } ?? "-"))",
                       shownBefore && cardGone && lineGone
                           && withPost.flatMap { w in withoutPost.map { $0.done == w.done - 1 && $0.total == w.total - 1 } } == true)
                try clew.undeleteItem(itemId: post)
                model.refresh()
                try await Task.sleep(for: .milliseconds(700))
                report("restored, it is back on its past day", has("boardLine:\(past):Post the letter") && pastCount() == withPost)
                model.boardScope = .week
                model.boardPart = .all
                try await press("boardToday")

                // Month's cells show more text when there is room (user, 2026-12-17): the
                // diary fills its cell; the words and notes wrap to three lines; what does not
                // fit, "+N more". A cell on its own, 160 points square, so any month works.
                do {
                    let river = Array(repeating: "A long day by the river, then the town and the train home late.", count: 6).joined(separator: " ")
                    @MainActor func cellWindow(_ d: BoardDay, _ part: BoardPart, height: CGFloat = 160) async throws -> NSWindow {
                        let w = NSWindow(contentRect: NSRect(x: -10_000, y: -9_000, width: 160, height: height),
                                         styleMask: [.titled], backing: .buffered, defer: false)
                        w.isReleasedWhenClosed = false
                        w.contentView = NSHostingView(rootView: BoardMonthCell(model: model, dragger: BoardDragger(), day: d,
                                                                               part: part, today: today) {}.frame(width: 160, height: height))
                        w.orderFront(nil)
                        try await Task.sleep(for: .milliseconds(600))
                        return w
                    }
                    let d1 = LocalDay(year: 2030, month: 1, day: 15)!, d2 = LocalDay(year: 2030, month: 1, day: 16)!
                    var w = try await cellWindow(BoardDay(day: d1, when: .past, diary: river), .diary)
                    let words = DebugFrames.frames["boardCellWords:\(d1)"], box = DebugFrames.frames["boardCellWordsBox:\(d1)"]
                    w.close()
                    report("Month Diary: the words fill the cell, not four lines (\(words.map { "\($0)" } ?? "none"))",
                           (words.flatMap { t in box.map { t.maxY <= $0.maxY + 0.5 && t.height > $0.height - BoardMonthCell.fontLine } } ?? false))
                    w = try await cellWindow(BoardDay(day: d1, when: .past, diary: river), .all)
                    let allWords = DebugFrames.frames["boardLineText:\(d1):words"]
                    w.close()
                    let notes = (0..<4).map { QuickNote(id: UUID(), text: "Note \($0): " + river, createdAt: Date(), updatedAt: Date()) }
                    let short = QuickNote(id: UUID(), text: "Milk", createdAt: Date(), updatedAt: Date())
                    let two = QuickNote(id: UUID(), text: "Ask Sam about the train on Friday", createdAt: Date(), updatedAt: Date())
                    w = try await cellWindow(BoardDay(day: d2, when: .past, notes: [short, two] + notes), .notes)
                    let shortLine = DebugFrames.frames["boardLine:\(d2):Milk"]
                    let twoLine = DebugFrames.frames["boardLine:\(d2):\(two.text)"]
                    let longLine = DebugFrames.frames["boardLineText:\(d2):\(notes[0].text)"]
                    let moreNotes = DebugFrames.frames.keys.first { $0.hasPrefix("boardMore:\(d2):") }
                    let moreInside = moreNotes.flatMap { DebugFrames.frames[$0] }.flatMap { m in
                        DebugFrames.frames["boardCell:\(d2)"].map { m.maxY <= $0.maxY + 0.5 } } ?? false
                    w.close()
                    report("Month: the words and a note wrap to three lines, a short note one, then +N more",
                           (allWords?.height ?? 0) > 2.5 * BoardMonthCell.fontLine && (longLine?.height ?? 0) > 2.5 * BoardMonthCell.fontLine
                               && shortLine?.height == BoardMonthCell.lineHeight && twoLine?.height == 2 * BoardMonthCell.lineHeight
                               && moreNotes == "boardMore:\(d2):2" && moreInside)
                    // A short cell: a long note shows its start, not only "+1 more" (review).
                    let d3 = LocalDay(year: 2030, month: 1, day: 17)!
                    let lone = QuickNote(id: UUID(), text: "Lone: " + river, createdAt: Date(), updatedAt: Date())
                    w = try await cellWindow(BoardDay(day: d3, when: .past, notes: [lone]), .notes, height: 75)
                    let loneText = DebugFrames.frames["boardLineText:\(d3):\(lone.text)"]
                    let loneMore = DebugFrames.frames.keys.contains { $0.hasPrefix("boardMore:\(d3):") }
                    w.close()
                    report("a short cell shows the start of a long note, cut, not +1 more",
                           (loneText?.height ?? 0) > 1.5 * BoardMonthCell.fontLine && !loneMore)
                }

                // The menu's calendar button, right before the gear.
                let menu = NSWindow(contentRect: NSRect(x: -10_000, y: -5_000, width: 340, height: 900),
                                    styleMask: [.titled], backing: .buffered, defer: false)
                menu.contentView = NSHostingView(rootView: BoardMenuHarness(model: model).frame(width: 340, height: 900))
                try await focus(menu)
                try await Task.sleep(for: .milliseconds(600))
                try await capture(menu, "board-menu")
                let button = DebugFrames.frames["boardButton"], note = DebugFrames.frames["noteButton"]
                report("the menu has the Board button, in the bar's right group",
                       button.map { b in note.map { b.minX > $0.maxX + 60 && abs(b.midY - $0.midY) < 4 } ?? false } ?? false)
                // Every button on one line, inside the menu, Next shown too (labels wrapped
                // once the calendar joined, 2026-12-15).
                let bar = ["addButton", "noteButton", "whatNextButton", "feelingButton", "boardButton", "settingsButton"]
                    .compactMap { DebugFrames.frames[$0] }
                let line = bar.first?.midY ?? 0
                print("bar:", bar.map { "\(Int($0.minX))-\(Int($0.maxX))x\(Int($0.height))" }.joined(separator: " "))
                report("the bar fits on one line in the 340 pt menu, Next shown",
                       bar.count == 6 && bar.allSatisfy { $0.height < 24 && abs($0.midY - line) < 3 }
                           && (bar.last?.maxX ?? 999) <= 340 - 12 + 0.5
                           && zip(bar, bar.dropFirst()).allSatisfy { $0.maxX + 11.5 <= $1.minX })

                @MainActor func rest6() async throws {
                // Month (SPEC "Board": Month, step 3).
                @MainActor func scope(_ to: BoardScope) async throws {
                    guard let r = DebugFrames.frames["boardScope"],
                          let i = BoardScope.allCases.firstIndex(of: to) else { report("found the view switch", false); return }
                    let x = r.minX + r.width * (CGFloat(i) + 0.5) / CGFloat(BoardScope.allCases.count)
                    try await click(NSPoint(x: x, y: window.frame.height - r.midY))
                }
                @MainActor func cells() -> [String] {
                    DebugFrames.frames.keys.filter { $0.hasPrefix("boardCell:") }.sorted()
                }
                @MainActor func lines(_ day: LocalDay) -> [String] {
                    DebugFrames.frames.keys.filter { $0.hasPrefix("boardLine:\(day):") }
                }
                try await focus(window)
                try await show(.all)
                try await scope(.month)
                let thisMonth = MonthGrid.month(of: today)
                let daysInMonth = LocalDay.daysIn(month: today.month, year: today.year)
                report("Month shows today's month, its days only",
                       model.boardScope == .month && model.boardMonth == thisMonth && cells().count == daysInMonth
                           && has("boardCell:\(thisMonth)") && has("boardCell:\(today)"))
                // Each weekday's name over its column: Monday's over the month's first Monday.
                let monthDays: [LocalDay] = (0..<7).map { thisMonth.adding(days: $0) }
                let monday: LocalDay = monthDays.first(where: { $0.weekStart == $0 }) ?? thisMonth
                let mondayName: String = BoardMonthGrid.weekdayNames[0]
                var overColumn = false
                if let n = DebugFrames.frames["boardWeekday:\(mondayName)"], let c = DebugFrames.frames["boardCell:\(monday)"] {
                    overColumn = abs(n.minX - c.minX) < 1
                }
                report("the weekday names sit over their columns, Monday first", overColumn)
                let pastMonth = MonthGrid.month(of: past)
                if pastMonth != thisMonth { try await press("boardPrev") }
                // In the top bar, so the grid stays put when the part changes (user, 2026-12-17).
                let pastCellAll = DebugFrames.frames["boardCell:\(past)"]
                report("the month's line, as History's, in the top bar",
                       model.boardMonth == pastMonth
                           && (DebugFrames.frames["boardMonthLine"].flatMap { l in DebugFrames.frames["boardPeriod"].map { abs(l.midY - $0.midY) < 4 && l.minX > $0.maxX } } ?? false))
                report("All: the ring with the face, the words' first line, the counts",
                       has("boardCellRing:\(past)") && has("boardCellFace:\(past)") && has("boardLine:\(past):words")
                           && has("boardCellCounts:\(past)") && !has("boardLine:\(past):Plan the trip"))
                try await capture(window, "board-month-all")
                try await show(.tasks)
                let postLine = DebugFrames.frames["boardLine:\(past):Post the letter"]
                let bankLine = DebugFrames.frames["boardLine:\(past):Call the bank"]
                report("Tasks: the ring alone, each task, done first",
                       has("boardCellRing:\(past)") && !has("boardCellFace:\(past)") && !has("boardLine:\(past):words")
                           && (postLine.flatMap { p in bankLine.map { p.minY < $0.minY } } ?? false)
                           && has("boardMonthLine") && !has("boardCellCounts:\(past)"))
                try await show(.diary)
                // Within half a point: a row's height can be fractional (rounding differs).
                report("the grid does not move when the part changes",
                       pastCellAll.flatMap { a in DebugFrames.frames["boardCell:\(past)"].map { b in
                           abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5
                               && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5 } } ?? false)
                report("Diary: the face alone and the words",
                       has("boardCellWords:\(past)") && has("boardCellFace:\(past)") && !has("boardCellRing:\(past)")
                           && lines(past).isEmpty && !has("boardMonthLine"))
                try await show(.notes)
                report("Notes: each note's first line, no mark",
                       has("boardLine:\(past):Ask about the folder") && !has("boardCellFace:\(past)")
                           && !has("boardCellRing:\(past)") && !has("boardCellCounts:\(past)"))

                // ‹ stops at the first month with anything (the older note's), Today comes back.
                for _ in 0..<4 { try await press("boardPrev") }
                report("Month: ‹ stops at the first month with anything", model.boardMonth == MonthGrid.month(of: older))
                try await press("boardToday")
                report("Month: Today comes back to today's month", model.boardMonth == thisMonth)
                try await press("boardNext")
                // Every day of a month: this one's or the next's has more than 28 (review).
                let nextMonth = MonthGrid.adding(1, to: thisMonth)
                // Waited for, not read at once: under load (the mutation runs) it once came late.
                for _ in 0..<20 where !(model.boardMonth == nextMonth && cells().count == LocalDay.daysIn(month: nextMonth.month, year: nextMonth.year)) {
                    try await Task.sleep(for: .milliseconds(100))
                }
                report("Month: › shows the next month, all its days (\(model.boardMonth.map(String.init(describing:)) ?? "nil"), \(cells().count) cells: \(cells().filter { !$0.hasPrefix("boardCell:\(nextMonth.year)-\(String(format: "%02d", nextMonth.month))") }.prefix(3)))",
                       model.boardMonth == nextMonth && cells().count == LocalDay.daysIn(month: nextMonth.month, year: nextMonth.year))
                try await press("boardToday")

                // A full cell: what fits, then "+N more" (user, 2026-12-16).
                try await show(.tasks)
                for i in 1...12 { _ = try clew.addItem(NewItem(title: "Errand \(i)", shape: .today)) }
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                let total = model.board(from: today, through: today)?.first?.rows.count ?? 0
                let more = DebugFrames.frames.keys.first { $0.hasPrefix("boardMore:\(today):") }
                    .flatMap { Int($0.split(separator: ":").last ?? "") } ?? 0
                let cell = DebugFrames.frames["boardCell:\(today)"]
                let moreKey = DebugFrames.frames.keys.first { $0.hasPrefix("boardMore:\(today):") }
                let inside = (lines(today) + [moreKey].compactMap { $0 }).compactMap { DebugFrames.frames[$0] }
                    .allSatisfy { line in cell.map { line.maxY <= $0.maxY - 2 } ?? false }
                print("month cell: \(lines(today).count) lines + \(more) more of \(total)")
                report("a full cell shows what fits, then +N more",
                       more > 0 && lines(today).count + more == total && lines(today).count >= 2 && inside)
                try await capture(window, "board-month-tasks")

                @MainActor func rest7() async throws {
                // A day's cell shows its week.
                let last = thisMonth.adding(days: daysInMonth - 1)
                let other = thisMonth.weekStart != today.weekStart ? thisMonth : last
                try await press("boardCell:\(other)")
                report("a day's cell shows its week", model.boardScope == .week && shows(other))
                // Week ⇄ Month away from today: the shown week's Monday's month, and back
                // that month's first week (six weeks back is always another month).
                try await press("boardToday")
                for _ in 0..<6 { try await press("boardPrev") }
                let away = model.boardWeek ?? today
                try await scope(.month)
                report("Week → Month shows the shown week's month", model.boardMonth == MonthGrid.month(of: away) && away < thisMonth)
                try await scope(.week)
                report("Month → Week shows that month's first week", shows(MonthGrid.month(of: away)))
                // Motion (SPEC "Board": Motion), slowed 8× to look mid-flight. With Reduce Motion
                // (CI's Mac) every switch is a plain fade: nothing moves, and the swipe does not
                // follow the fingers.
                do {
                    let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    try await press("boardToday")
                    try await Task.sleep(for: .milliseconds(600))
                    BoardView.motionScale = 8
                    @MainActor func colX(_ d: LocalDay) -> CGFloat? { DebugFrames.frames["boardColumn:\(d)"]?.minX }
                    @MainActor func near(_ a: CGFloat?, _ b: CGFloat) -> Bool { a.map { abs($0 - b) < 1 } ?? false }
                    // The parts glide and the ink drop: a function of its own, so the compiler
                    // checks it apart from this long closure.
                    @MainActor func glideAndInk() async throws {
                        // The parts glide: a part that goes fades and drifts down, not gone at once.
                        _ = try clew.addNote("Glide")
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(600))
                        try await show(.notes)   // the notes at the top: all in the window
                        try await Task.sleep(for: .milliseconds(3000))
                        // The top note: further down, the shrink toward the top cancels the drift (review).
                        let noteKeys: [String] = DebugFrames.frames.keys.filter { $0.hasPrefix("boardNote:\(today):") }
                        let noteKey: String = noteKeys.min { (DebugFrames.frames[$0]?.minY ?? 0) < (DebugFrames.frames[$1]?.minY ?? 0) } ?? "boardNote:\(today):Glide"
                        let noteY: CGFloat = DebugFrames.frames[noteKey]?.minY ?? -99  // waited: settled 3 s
                        BoardView.motionLog = []
                        try await show(.tasks)
                        let midY: CGFloat? = DebugFrames.frames[noteKey]?.minY  // waited: mid-glide (2.6 s at 8×)
                        try await Task.sleep(for: .milliseconds(3000))
                        var drifted = false
                        if let midY {
                            let moved: CGFloat = midY - noteY
                            if calm { drifted = abs(moved) < 1 } else { drifted = moved > 0.5 }
                        }
                        let gone: Bool = !has(noteKey)
                        let oneGlide: Bool = BoardView.motionLog == ["part"]
                        report("Notes → Tasks: the notes fade and drift down, then go (\(noteY) → \(String(describing: midY)), reduce motion \(calm))",
                               drifted && gone && oneGlide)
                        try await show(.all)
                        try await Task.sleep(for: .milliseconds(3000))
                        // All → Diary, then a click into today's box at once: it keeps the
                        // keyboard (review: the old box fading out let go of it as it went).
                        try await show(.diary)
                        try await press("boardDiaryBox")
                        try await Task.sleep(for: .milliseconds(3500))
                        let keeps: Bool = has("boardDiaryHint:typing") || has("boardDiaryHint:saved")
                        let editing: Bool = window.firstResponder is NSTextView
                        report("All → Diary, a click into the box at once: it keeps the keyboard", keeps && editing)
                        try await type("\u{1B}", code: 53, settle: false)
                        try await show(.all)
                        try await Task.sleep(for: .milliseconds(3000))
                        // The ink drop: a ticked card turns the menu's blue, all of it; unticked, not.
                        // Its card stays put here (`cardsGlide` has both).
                        BoardView.glideAnyway = false
                        defer { BoardView.glideAnyway = nil }
                        _ = try clew.addItem(NewItem(title: "Ink", shape: .today))
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(600))
                        let inkKey = "boardInk:\(today):Ink"
                        let before = has(inkKey)
                        let inkRow: TodayRow? = model.today?.rows.first(where: { $0.item.title == "Ink" })
                        let inkId: UUID = inkRow?.item.id ?? UUID()
                        let dropKey = inkKey + ":drop"
                        let cardKey = "boardTask:\(today):Ink"
                        BoardInkSpread.log[inkKey] = []
                        _ = try clew.checkIn(itemId: inkId)   // as from the menu: the card may be below the window
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(5600))  // the spread takes 4.5 s at 8×
                        let steps: [CGFloat] = BoardInkSpread.log[inkKey] ?? []
                        let full: CGRect? = DebugFrames.frames[dropKey]  // waited: settled
                        let card: CGRect? = DebugFrames.frames[cardKey]  // waited: settled
                        let ink: CGRect? = DebugFrames.frames[inkKey]  // waited: settled
                        var fills = false
                        if let full, let card, let ink {
                            // From the circle's middle, over all the card.
                            let fromCircle: Bool = abs(full.midX - (card.minX + 14.5)) < 3 && abs(full.midY - (card.minY + 13)) < 3
                            fills = fromCircle && full.contains(card) && abs(ink.width - card.width) < 1 && abs(ink.height - card.height) < 1
                        }
                        let between: [CGFloat] = steps.filter { $0 > 0.05 && $0 < 0.95 }
                        // With Reduce Motion the drop is always whole: nothing to log, nothing between.
                        let spreads: Bool = calm ? between.isEmpty : between.count >= 3 && steps.last == 1
                        BoardInkSpread.log[inkKey] = []
                        _ = try clew.undoToday(itemId: inkId)
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(1000))  // the fade takes 1.4 s at 8×
                        // Unticked, the blue fades whole: it never shrinks back to the circle.
                        let fading: [CGFloat] = BoardInkSpread.log[inkKey] ?? []
                        let noShrink: Bool = fading.allSatisfy { $0 >= 0.95 }
                        try await Task.sleep(for: .milliseconds(2500))
                        let inkGone: Bool = !has(inkKey)
                        BoardInkSpread.log[inkKey] = nil
                        report("ticking a card spreads the blue from its circle over all of it; unticked it fades whole (\(between.count) steps between, last \(steps.last ?? -1), fading min \(fading.min() ?? -1), fills \(fills): \(String(describing: full)) on \(String(describing: card)), ink \(String(describing: ink)), reduce motion \(calm))",
                               !before && spreads && fills && noShrink && inkGone)
                    }
                    try await glideAndInk()
                    // A finished task's card glides up to the done ones, and back down. The
                    // glide runs though CI's Mac has Reduce Motion on, then doesn't.
                    @MainActor func cardsGlide() async throws {
                        _ = try clew.addItem(NewItem(title: "Glide over", shape: .today))
                        let id = try clew.addItem(NewItem(title: "Glide up", shape: .today)).id
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(600))
                        @MainActor func cardY(_ title: String) -> CGFloat { DebugFrames.frames["boardTask:\(today):\(title)"]?.minY ?? -99 }  // waited: watched as it moves, then settled
                        /// Where the two cards are over most of a glide (3.6 s at 8×; a slow Mac draws
                        /// few frames a second), then settled.
                        @MainActor func watch(_ change: () throws -> Void) async throws -> (mid: [CGFloat], midOther: [CGFloat], end: CGFloat, endOther: CGFloat, blueOff: CGFloat) {
                            BoardView.motionLog = []
                            try change()
                            model.refresh()
                            var mid: [CGFloat] = [], midOther: [CGFloat] = [], blueOff: CGFloat = 0
                            for _ in 0..<150 {
                                try await Task.sleep(for: .milliseconds(20))
                                mid.append(cardY("Glide up")); midOther.append(cardY("Glide over"))
                                // The blue's middle is the circle's, 13 pt down the card.
                                let blue: CGFloat = DebugFrames.frames["boardInk:\(today):Glide up:drop"]?.midY ?? -999  // waited: watched as it moves
                                blueOff = max(blueOff, abs(blue - cardY("Glide up") - 13))
                            }
                            try await Task.sleep(for: .milliseconds(3000))
                            return (mid, midOther, cardY("Glide up"), cardY("Glide over"), blueOff)
                        }
                        /// How many places it was seen at on the way, neither end: three show a glide.
                        @MainActor func places(_ seen: [CGFloat], _ from: CGFloat, _ to: CGFloat) -> Int {
                            let low = min(from, to) + 1, high = max(from, to) - 1
                            return Set(seen.filter { $0 > low && $0 < high }).count
                        }
                        BoardView.glideAnyway = true
                        defer { BoardView.glideAnyway = nil }
                        let low = cardY("Glide up"), otherHigh = cardY("Glide over")
                        let up = try await watch { _ = try clew.checkIn(itemId: id) }
                        let upOnce: Bool = BoardView.motionLog == ["cards"]
                        let rose: Bool = up.end < otherHigh + 1 && up.endOther > otherHigh + 1
                        let upPlaces = places(up.mid, low, up.end), otherPlaces = places(up.midOther, otherHigh, up.endOther)
                        let upGlides: Bool = upPlaces >= 3 && otherPlaces >= 3
                        report("finished, a card glides up past the others, which make room (\(low) → \(up.end) by \(upPlaces) places, the other \(otherHigh) → \(up.endOther) by \(otherPlaces), log \(upOnce))",
                               upOnce && rose && upGlides)
                        report("its blue travels with it (at most \(up.blueOff) away)", up.blueOff < 3)
                        let down = try await watch { _ = try clew.undoToday(itemId: id) }
                        let back: Bool = abs(down.end - low) < 1 && abs(down.endOther - otherHigh) < 1
                        let downPlaces = places(down.mid, up.end, low)
                        report("taken back, it glides down again (\(up.end) → \(down.end) by \(downPlaces) places, the other to \(down.endOther))",
                               back && downPlaces >= 3)
                        // A new card, or one that leaves, moves nothing by gliding.
                        let new = try await watch { _ = try clew.addItem(NewItem(title: "Glide new", shape: .today)) }
                        report("a new task glides nothing", BoardView.motionLog.isEmpty && abs(new.end - low) < 1)
                        BoardView.glideAnyway = false
                        let still = try await watch { _ = try clew.checkIn(itemId: id) }
                        report("with Reduce Motion it is there at once",
                               BoardView.motionLog.isEmpty && places(still.mid, low, still.end) < 3 && abs(still.end - up.end) < 1)
                        _ = try clew.undoToday(itemId: id)
                        for done in model.today?.rows.map(\.item) ?? [] where done.title.hasPrefix("Glide ") { try clew.deleteItem(itemId: done.id) }
                        model.refresh()
                        try await Task.sleep(for: .milliseconds(600))
                    }
                    try await cardsGlide()
                    let w0 = model.boardWeek ?? today.weekStart
                    let x0 = colX(w0) ?? -99  // waited: settled
                    // ›: the week drifts left and fades, the next comes in from the right.
                    BoardView.motionLog = []
                    try await press("boardNext")
                    let outX = colX(w0)  // waited: mid-slide (out takes 1.1 s at 8×)
                    var seen: [CGFloat] = []
                    for _ in 0..<200 {
                        if let x = colX(w0.adding(days: 7)) { seen.append(x) }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    try await Task.sleep(for: .milliseconds(1500))
                    let slid = calm ? near(outX, x0) && seen.allSatisfy { abs($0 - x0) < 1 }
                                    : near(outX, x0 - 28) && seen.contains { abs($0 - (x0 + 28)) < 1 } && near(seen.last, x0)
                    report("› slides: out to the left, in from the right; with Reduce Motion a fade (out \(outX ?? -1), in \(seen.first ?? -1), reduce motion \(calm))",
                           slid && model.boardWeek == w0.adding(days: 7) && near(colX(w0.adding(days: 7)), x0)
                               && BoardView.motionLog == ["out +", "in"])
                    // Three quick › never queue: one slide, to the third week.
                    BoardView.motionLog = []
                    for _ in 0..<3 { try await press("boardNext") }
                    try await Task.sleep(for: .milliseconds(3500))
                    report("three quick › end on the third week, in one slide",
                           model.boardWeek == w0.adding(days: 28) && BoardView.motionLog.filter { $0 == "in" }.count == 1
                               && BoardView.motionLog.filter { $0 == "out +" }.count == 3)
                    @MainActor func rest8() async throws {
                    // Week → Month zooms: the week's days shrink into their row. Month → Week
                    // grows them back.
                    let monday = w0.adding(days: 28)
                    try await scope(.month)
                    let midCell = DebugFrames.frames["boardCell:\(monday)"]?.height ?? -1  // waited: mid-zoom (3.2 s at 8×)
                    try await Task.sleep(for: .milliseconds(3500))
                    let cell = DebugFrames.frames["boardCell:\(monday)"]?.height ?? -1  // waited: settled
                    report("Week → Month zooms each day of the week into its cell (cell \(midCell) → \(cell), reduce motion \(calm))",
                           model.boardScope == .month && cell > 0 && (calm ? abs(midCell - cell) < 1 : midCell > cell + 100))
                    try await scope(.week)
                    let shownMonday = model.boardWeek ?? today.weekStart
                    let midColumn = DebugFrames.frames["boardColumn:\(shownMonday)"]?.height ?? -1  // waited: mid-zoom
                    try await Task.sleep(for: .milliseconds(3500))
                    let column = DebugFrames.frames["boardColumn:\(shownMonday)"]?.height ?? -1  // waited: settled
                    report("Month → Week grows them back into the columns (column \(midColumn) → \(column))",
                           model.boardScope == .week && column > 0 && (calm ? abs(midColumn - column) < 1 : midColumn < column - 100))
                    // The swipe: the days follow two fingers, spring back when let go early,
                    // turn past 90 pt, and give a little where ‹ stops.
                    @MainActor func swipe(_ moves: [Int32], end: Bool, line: Int = #line) async throws {
                        // Any column of the week on screen: a slide can have just swapped the week,
                        // whose columns come with the next layout (CI's slower Mac, Reduce Motion on).
                        var found: CGRect?
                        for _ in 0..<20 {
                            let week = turnedWeek()
                            found = (0..<7).lazy.compactMap { DebugFrames.frames["boardColumn:\(week.adding(days: $0))"] }.first  // waited: polled
                            if found != nil { break }
                            try await Task.sleep(for: .milliseconds(100))
                        }
                        guard let col = found else {
                            report("found a column for the swipe at line \(line) (\(DebugFrames.frames.keys.filter { $0.hasPrefix("boardColumn:") }.sorted().prefix(2)))", false)
                            return
                        }
                        let screen = window.convertPoint(toScreen: NSPoint(x: col.maxX + 40, y: window.frame.height - col.midY))
                        let top = NSScreen.screens.first?.frame.height ?? 0
                        let phases: [(Int64, Int32)] = moves.enumerated().map { ($0.offset == 0 ? 1 : 2, $0.element) } + (end ? [(4, 0)] : [])
                        for (phase, dx) in phases {
                            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                                   wheel1: 0, wheel2: dx, wheel3: 0) else { continue }
                            cg.location = CGPoint(x: screen.x, y: top - screen.y)
                            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                            if let e = NSEvent(cgEvent: cg) { NSApp.postEvent(e, atStart: false) }
                            try await Task.sleep(for: .milliseconds(30))
                        }
                        try await Task.sleep(for: .milliseconds(150))
                    }
                    @MainActor func turnedWeek() -> LocalDay { model.boardWeek ?? today.weekStart }
                    try await focus(window)
                    let w1 = model.boardWeek ?? today.weekStart
                    let x1 = colX(w1) ?? -99  // waited: settled 3.5 s
                    BoardView.motionLog = []
                    try await swipe(Array(repeating: 10, count: 5), end: false)          // fingers 50 pt left
                    let following = colX(w1)  // waited: the days follow at once, unanimated
                    try await swipe([], end: true)
                    try await Task.sleep(for: .milliseconds(3200))
                    report("a short swipe: the days follow the fingers, then spring back (at \(following ?? -1))",
                           (calm ? near(following, x1) : near(following, x1 - 50)) && near(colX(w1), x1)
                               && model.boardWeek == w1 && !BoardView.motionLog.contains("in"))
                    try await swipe(Array(repeating: 12, count: 9), end: true)          // 108 pt left
                    try await Task.sleep(for: .milliseconds(3500))
                    report("a swipe past 90 pt turns one week", model.boardWeek == w1.adding(days: 7)
                           && BoardView.motionLog.filter { $0 == "in" }.count == 1 && near(colX(w1.adding(days: 7)), x1))
                    @MainActor func rest9() async throws {
                    // Where ‹ stops: toward earlier days it gives at most 44 pt, and springs back.
                    let first = (model.boardFirstMonth() ?? today).weekStart
                    model.boardWeek = first
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(800))
                    let xf = colX(first) ?? -99  // waited: 0.8 s after the read
                    BoardView.motionLog = []
                    try await swipe(Array(repeating: -15, count: 8), end: false)        // 120 pt right
                    let gave = (colX(first) ?? -99) - xf  // waited: the days follow at once
                    try await swipe([], end: true)
                    try await Task.sleep(for: .milliseconds(3200))
                    report("where ‹ stops, a swipe gives a little and springs back (gave \(gave))",
                           model.boardWeek == first && (calm ? abs(gave) < 1 : gave > 20 && gave <= 44) && near(colX(first), xf))
                    // A swipe whose end never came (⌘Tab, a lost event) ends with the next one.
                    try await swipe(Array(repeating: 10, count: 5), end: false)
                    try await swipe([0], end: true)
                    try await Task.sleep(for: .milliseconds(3200))
                    report("a swipe whose end was lost springs back at the next swipe", near(colX(first), xf))
                    // Today during a slide away from today goes back (review: it stayed dimmed).
                    try await press("boardToday")
                    try await Task.sleep(for: .milliseconds(3500))
                    let home = today.weekStart
                    BoardView.motionLog = []
                    try await press("boardNext")
                    try await press("boardToday")
                    try await Task.sleep(for: .milliseconds(3500))
                    report("Today during a slide away goes back to today's week",
                           model.boardWeek == home && BoardView.motionLog.filter { $0 == "in" }.count == 1)
                    // ›, ›, ‹ ends a week on: it comes in from the right (review).
                    let xh = colX(home) ?? -99  // waited: settled 3.5 s
                    var fromRight: [CGFloat] = []
                    for key in ["boardNext", "boardNext", "boardPrev"] { try await press(key) }
                    for _ in 0..<150 {
                        if let x = colX(home.adding(days: 7)) { fromRight.append(x) }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    try await Task.sleep(for: .milliseconds(2500))
                    report("›, ›, ‹ quickly: one week on, in from the right",
                           model.boardWeek == home.adding(days: 7)
                               && (calm || fromRight.contains { abs($0 - (xh + 28)) < 1 }))
                    // No swipe acts while a slide comes in, nor one begun during a slide.
                    let w2 = model.boardWeek ?? home
                    try await press("boardNext")
                    try await Task.sleep(for: .milliseconds(900))              // the days swapped, coming in
                    try await swipe(Array(repeating: 12, count: 9), end: true)
                    try await Task.sleep(for: .milliseconds(3500))
                    report("a swipe while a slide comes in does nothing", model.boardWeek == w2.adding(days: 7))
                    BoardView.motionScale = 2
                    let w3 = model.boardWeek ?? home
                    try await press("boardNext")
                    try await swipe(Array(repeating: 12, count: 40), end: true)  // on past the slide's end
                    try await Task.sleep(for: .milliseconds(1500))
                    report("a swipe begun during a slide does nothing, even after it", model.boardWeek == w3.adding(days: 7))
                    BoardView.motionScale = 0.25
                    try await press("boardToday")
                    }
                    try await rest9()
                    }
                    try await rest8()
                }

                }
                try await rest7()
                }
                try await rest6()
                }
                try await rest5()
                }
                try await rest4()
                }
                try await rest3()
                }
                try await rest2()
                }
                try await rest1()
                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("board test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_BOARD_RENDER=1`: the window as shown, light then dark, printed as PNG for a
    /// visual review.
    @MainActor private static func capture(_ w: NSWindow, _ name: String) async throws {
        guard ProcessInfo.processInfo.environment["CLEW_BOARD_RENDER"] != nil, let v = w.contentView else { return }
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
                print("PNG \(name)-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                fflush(stdout)
            }
        }
        w.appearance = nil
    }

    private struct BoardMenuHarness: View {
        let model: AppModel
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in if now != .list { screen = .list } }
        }
    }
}

private final class BoardClock: Clock, @unchecked Sendable {
    var by: TimeInterval = 0
    func now() -> Date { Date().addingTimeInterval(by) }
}
#endif
