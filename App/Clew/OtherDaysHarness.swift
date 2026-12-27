#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_OTHERDAYS_TEST=1`: the timeline's other days, steps 1 and 2 (SPEC "Other days",
    /// *user* 2026-12-09) in the real list, with real clicks, drags, keys and sideways
    /// swipes in an off-screen window: ‹ › and Today move the card; yesterday's block shows
    /// and is read only (no Delete key, no drag); nothing is made or dropped on another
    /// day's hours; tomorrow's event shows and can be moved; a swipe moves one day; the menu
    /// closing and the rollover bring it back to today. In-memory data, a made-up calendar.
    static func startOtherDaysTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            var lostFront = false
            var gaveUp = false   // focus(): another app kept the front
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                if !NSApp.isActive { lostFront = true }
                print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : "")
                fflush(stdout)
            }
            do {
                let clock = OtherDaysClock()
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setCalendarShown(true)
                // Yesterday: a walk placed at 10:00 and done by its block.
                clock.by = -86_400
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .today)).id
                let yesterday = try clew.timeline()
                let walked = try clew.placeOnTimeline(itemId: walk, start: yesterday.start.addingTimeInterval(6 * 3600))
                try clew.settleBlocks()
                // Not finished: still on today's list, so a Delete there would delete it.
                try clew.blockNotFinished(id: walked.id)
                // A habit there since yesterday, so it can be recorded for yesterday (step 3).
                let reading = try clew.addItem(NewItem(title: "Reading", shape: .habit(.daily))).id
                let pages = try clew.addItem(NewItem(title: "Pages", shape: .goal(target: 1))).id
                clock.by = 0
                let first = try clew.addItem(NewItem(title: "First", shape: .today)).id
                let write = try clew.addItem(NewItem(title: "Write", shape: .today)).id
                let talk = try clew.addItem(NewItem(title: "Talk", shape: .today)).id
                let slides = try clew.addStep(taskId: talk, title: "slides").id
                let notes = try clew.addStep(taskId: talk, title: "notes").id
                let stretch = try clew.addItem(NewItem(title: "Stretch", shape: .habit(.daily))).id
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-otherdays-test")!
                TodayListView.screenHeightForChecks = 1000
                let model = AppModel(clew: clew, notify: false)
                model.setUnfolded(talk, true)
                model.refresh()
                guard let today = model.timeline else { print("no timeline"); exit(1) }
                let fake = FakeCalendar(now: today.start.addingTimeInterval(8 * 3600))
                // Tomorrow at 10:00, an hour: the dentist.
                let dentistStart = today.end.addingTimeInterval(6 * 3600)
                fake.timed.append(CalendarEvent(id: "dentist", calendarId: "work", title: "Dentist", start: dentistStart,
                                                end: dentistStart.addingTimeInterval(3600), isAllDay: false,
                                                color: [0.2, 0.6, 0.3], canEdit: true))
                model.calendarSource = fake
                model.refresh()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 760),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                let opened = OtherDaysProbe()
                window.contentView = NSHostingView(rootView: OtherDaysListHarness(model: model, probe: opened)
                    .frame(width: 340, height: 760, alignment: .top))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(800))

                var number = 0
                @MainActor func focus() async throws {
                    // Once another app has kept the front (the Mac in use), one quick try a click:
                    // waiting 2 s before each pushed a check past its limit (2026-12-15).
                    for _ in 0..<(gaveUp ? 1 : 10) {
                        if window.isKeyWindow && NSApp.isActive { return }
                        NSApp.activate(ignoringOtherApps: true)
                        window.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    if !NSApp.isActive { lostFront = true; gaveUp = true }
                }
                /// A probed view's frame in the window (bottom-left origin).
                @MainActor func frame(_ key: String) -> NSRect? {
                    guard let r = DebugFrames.frames[key] else { return nil }
                    return NSRect(x: r.minX, y: window.frame.height - r.maxY, width: r.width, height: r.height)
                }
                @MainActor func post(_ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1) {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!,
                                    atStart: false)
                }
                @MainActor func click(_ p: NSPoint, clicks: Int = 1) async throws {
                    try await focus()
                    // Every press and release posted at once, stamped 30 ms apart from one
                    // moment: posted one by one with pauses, a busy main thread on CI spread a
                    // double-click over two single clicks (2026-12-11).
                    let start = ProcessInfo.processInfo.systemUptime
                    for n in 1...clicks {
                        for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                            number += 1
                            NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                               timestamp: start + Double((n - 1) * 3 + i) * 0.03,
                                                               windowNumber: window.windowNumber, context: nil,
                                                               eventNumber: number, clickCount: n,
                                                               pressure: type == .leftMouseUp ? 0 : 1)!,
                                            atStart: false)
                        }
                    }
                    try await Task.sleep(for: .milliseconds(400 + 90 * clicks))
                }
                /// A frame the next step needs: its absence fails, never skips the step. Read
                /// after taking the keyboard back: the window becoming key re-centres the
                /// timeline on now, which moved a block read before it (CI flake, 2026-12-11).
                @MainActor func need(_ key: String) async throws -> NSRect? {
                    try await focus()
                    let f = frame(key)
                    // A step row missing: say why, so a failure seen only on one Mac can be
                    // read (2026-12-13: Talk's steps were missing locally, CI green).
                    let why = key.hasPrefix("step:") ? " (Talk unfolded \(model.isUnfolded(talk)), "
                        + "open steps \(model.steps(of: talk)?.open.count ?? -1), row \(frame("circle:\(talk)").map { "\($0)" } ?? "none"), "
                        + "rows \(model.listRows.count), key window \(NSApp.keyWindow?.title ?? "none"))" : ""
                    if f == nil { report("found \(key)\(why)", false) }
                    return f
                }
                @MainActor func press(_ key: String) async throws {
                    guard let f = try await need(key) else { return }
                    try await click(NSPoint(x: f.midX, y: f.midY))
                }
                /// `held`: called while the mouse is still down at `p1`.
                @MainActor func drag(from p0: NSPoint, to p1: NSPoint, held: (@MainActor () -> Void)? = nil) async throws {
                    try await focus()
                    post(.leftMouseDown, p0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...8 {
                        let f = CGFloat(i) / 8
                        post(.leftMouseDragged, NSPoint(x: p0.x + (p1.x - p0.x) * f, y: p0.y + (p1.y - p0.y) * f))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    if let held {
                        try await Task.sleep(for: .milliseconds(150))
                        held()
                    }
                    post(.leftMouseUp, p1)
                    try await Task.sleep(for: .milliseconds(500))
                }
                @MainActor func key(_ chars: String, _ code: UInt16) async throws {
                    try await focus()
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, characters: chars,
                                                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!,
                                        atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(250))
                }
                /// A two-finger sideways swipe over the hours, as a trackpad sends it (a
                /// phase on every event). `dx` > 0: the fingers move left.
                @MainActor func swipe(_ dx: Int32) async throws {
                    try await focus()
                    guard let line = frame("timelineDay") else { report("found the day line", false); return }
                    let screen = window.convertPoint(toScreen: NSPoint(x: line.midX, y: line.minY - 140))
                    let top = NSScreen.screens.first?.frame.height ?? 0
                    for phase: Int64 in [1, 2, 2, 2, 4] {   // began, changed ×3, ended
                        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                               wheel1: 0, wheel2: phase == 4 ? 0 : dx, wheel3: 0) else { continue }
                        cg.location = CGPoint(x: screen.x, y: top - screen.y)
                        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                        if let e = NSEvent(cgEvent: cg) { NSApp.postEvent(e, atStart: false) }
                        try await Task.sleep(for: .milliseconds(30))
                    }
                    try await Task.sleep(for: .milliseconds(400))
                }
                @MainActor func shown() -> LocalDay? { model.shownTimeline?.day }
                // `CLEW_OTHERDAYS_RENDER=1`: today, yesterday and tomorrow, light and dark, as
                // PNG for a visual review; no checks.
                if ProcessInfo.processInfo.environment["CLEW_OTHERDAYS_RENDER"] != nil {
                    for (name, by) in [("today", 0), ("yesterday", -1), ("tomorrow", 2)] {
                        if by != 0 { model.showDay(by: by) }
                        try await Task.sleep(for: .milliseconds(600))
                        try await capture(window, name)
                    }
                    exit(0)
                }
                let tomorrow = today.day.adding(days: 1)

                report("the menu opens on today (Walk, not finished yesterday, is on its list)",
                       model.row(walk) != nil && shown() == today.day && frame("dayToday") == nil
                       && frame("block:\(walked.id)") == nil)
                try await press("dayPrevious")
                report("‹ shows yesterday, with its block and Today",
                       shown() == yesterday.day && frame("block:\(walked.id)") != nil && frame("dayToday") != nil)

                // Yesterday's block is read only.
                DebugFrames.hoverBlock[walked.id]?(true)
                try await Task.sleep(for: .milliseconds(300))   // the Delete key's button is enabled by now
                try await key("\u{8}", 51)
                DebugFrames.hoverBlock[walked.id]?(false)
                report("the Delete key over another day's block deletes nothing", (try clew.item(id: walk)) != nil)
                var lifted = true
                if let b = try await need("block:\(walked.id)") {
                    try await focus()
                    post(.leftMouseDown, NSPoint(x: b.midX, y: b.midY))
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...6 {
                        post(.leftMouseDragged, NSPoint(x: b.midX, y: b.midY - CGFloat(i) * 10))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    try await Task.sleep(for: .milliseconds(150))
                    lifted = frame("liftedCard") != nil       // waited: the drag's card
                    post(.leftMouseUp, NSPoint(x: b.midX, y: b.midY - 60))
                    try await Task.sleep(for: .milliseconds(500))
                }
                let still = try clew.timeline(on: yesterday.day).blocks.first?.block.start == walked.start
                report("… a drag lifts nothing and moves nothing", !lifted && still)
                // Its bottom edge resizes nothing (no grip).
                if let b = try await need("block:\(walked.id)") {
                    try await focus()
                    post(.leftMouseDown, NSPoint(x: b.midX, y: b.minY + 2))
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...6 {
                        post(.leftMouseDragged, NSPoint(x: b.midX, y: b.minY + 2 - CGFloat(i) * 5))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    try await Task.sleep(for: .milliseconds(150))
                    let during = frame("block:\(walked.id)")?.height ?? 0   // waited: the drag above
                    post(.leftMouseUp, NSPoint(x: b.midX, y: b.minY - 28))
                    try await Task.sleep(for: .milliseconds(500))
                    report("its bottom edge resizes nothing, even while held (\(b.height) → \(during))",
                           abs(during - b.height) < 1)
                }
                /// A point on the shown day's hours clear of the dentist (tomorrow's) and of `avoid`.
                @MainActor func emptyHours(avoid: [String] = []) async throws -> NSPoint? {
                    guard let line = try await need("timelineDay") else { return nil }
                    let taken = (["event:dentist"] + avoid).compactMap { frame($0)?.insetBy(dx: 0, dy: -20) }
                    for dy in stride(from: 160, through: 600, by: 40) {
                        let p = NSPoint(x: line.midX + 40, y: line.minY - CGFloat(dy))
                        if !taken.contains(where: { $0.minY <= p.y && p.y <= $0.maxY }) { return p }
                    }
                    report("found empty hours", false)
                    return nil
                }
                // The rest of the check is a function in here, and the rest of that one in it: the time
                // GitHub's compiler needs for one async function grows much faster than its length (545 s
                // for the Board's in one piece; 2026-12-27). Not indented, as the steps run straight down.
                @MainActor func rest1() async throws {
                // Step 3: what was done is recorded there (SPEC "Other days", step 3).
                let away = ["block:\(walked.id)"]
                let record = String(localized: "Only a task, link, habit or goal with a total can be recorded on an earlier day.")
                // A step let go over its hours: the steps keep their order, the notice says why.
                model.notice = nil
                if let step = try await need("step:\(notes)"), let to = try await emptyHours(avoid: away) {
                    try await drag(from: NSPoint(x: step.midX, y: step.midY), to: to)
                }
                report("a step let go over an earlier day's hours keeps the steps' order, with its notice (\(model.notice ?? "none"))",
                       model.steps(of: talk)?.open.map(\.id) == [slides, notes] && model.notice == record)
                model.notice = nil
                // A habit made today has no earlier day: it stays a row, and says why.
                if let circle = try await need("circle:\(stretch)"), let to = try await emptyHours(avoid: away) {
                    try await drag(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to)
                }
                report("a habit made today let go there is refused with its notice (\(model.notice ?? "none"))",
                       try clew.timeline(on: yesterday.day).blocks.count == 1
                       && model.notice == String(localized: "Not in Clew yet on \(yesterday.day.shortLabel)."))
                model.notice = nil
                // A task let go there is done that day, with its block, and Undo shows.
                let listed = model.listRows.map(\.id)
                if let circle = try await need("circle:\(write)"), let to = try await emptyHours(avoid: away) {
                    try await drag(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to)
                }
                var recorded = try clew.timeline(on: yesterday.day).blocks.first { $0.block.itemId == write }
                report("a task let go on an earlier day's hours is done that day, with its block and Undo (\(model.notice ?? "none"), \(recorded?.block.minutes ?? 0))",
                       recorded?.recorded == true && recorded?.block.minutes == 30 && model.row(write) == nil
                       && model.notice == nil && model.lastRecorded?.title == "Write" && frame("undoRecording") != nil)
                // Its block moves there, keeping its tick: 35 minutes of drag is half an hour.
                if let r = recorded, let b = try await need("block:\(r.block.id)") {
                    var card = false
                    try await drag(from: NSPoint(x: b.midX, y: b.midY),
                                   to: NSPoint(x: b.midX, y: b.midY - 35 * TimelineMetrics.pointsPerMinute)) {
                        card = frame("liftedCard") != nil
                    }
                    let now = try clew.timeline(on: yesterday.day).blocks.first { $0.block.id == r.block.id }
                    report("its block moves half an hour and stays done, its card shown while held",
                           card && now?.block.start == r.block.start.addingTimeInterval(1800) && now?.state == .ticked)
                }
                // Undo: the tick and the block go, the task is back in its place.
                if let u = try await need("undoRecording") { try await click(NSPoint(x: u.midX, y: u.midY)) }
                try report("Undo takes the recording back, the task in its place",
                       model.listRows.map(\.id) == listed
                       && (try clew.timeline(on: yesterday.day).blocks.allSatisfy { $0.block.itemId != write }))
                // Recorded again, then dragged back onto the list: its tick goes.
                if let circle = try await need("circle:\(write)"), let to = try await emptyHours(avoid: away) {
                    try await drag(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to)
                }
                recorded = try clew.timeline(on: yesterday.day).blocks.first { $0.block.itemId == write }
                if let r = recorded, let b = try await need("block:\(r.block.id)"), let row = try await need("circle:\(first)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY), to: NSPoint(x: b.midX, y: row.maxY + 4))
                }
                // Let go above First: it lands there, not in its old place below it.
                let order = model.today?.rows.map(\.id) ?? []
                try report("a recorded block dragged onto the list takes its tick back, the task on Today where let go",
                       recorded != nil && model.row(write) != nil
                       && (order.firstIndex(of: write) ?? .max) < (order.firstIndex(of: first) ?? -1)
                       && (try clew.timeline(on: yesterday.day).blocks.allSatisfy { $0.block.itemId != write }))
                // A habit recorded there, then dragged back above the first row: its tick goes,
                // and it keeps its own place in the list (SPEC step 3).
                model.notice = nil
                let habits = model.listRows.map(\.id)
                if let circle = try await need("circle:\(reading)"), let to = try await emptyHours(avoid: away) {
                    try await drag(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to)
                }
                let readBlock = try clew.timeline(on: yesterday.day).blocks.first { $0.block.itemId == reading }
                if let r = readBlock, let b = try await need("block:\(r.block.id)"), let row = try await need("circle:\(first)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY), to: NSPoint(x: b.midX, y: row.maxY + 4))
                }
                try report("a recorded habit dragged onto the list takes its tick back and keeps its place (\(model.notice ?? "none"))",
                       readBlock?.recorded == true && model.listRows.map(\.id) == habits
                       && (try clew.recordRefusal(itemId: reading, day: yesterday.day)) == nil   // tick voided
                       && (try clew.timeline(on: yesterday.day).blocks.allSatisfy { $0.block.itemId != reading }))
                // A double-click on its empty hours: a new task, done that day.
                if let b = try await need("block:\(walked.id)") {
                    try await click(NSPoint(x: b.midX, y: b.minY - 150), clicks: 2)
                    for c in "Called" { try await key(String(c), 0) }
                    try await key("\r", 36)
                }
                let called = try clew.timeline(on: yesterday.day).blocks.first { $0.title == "Called" }
                report("a double-click on an earlier day's hours makes a task done that day",
                       called?.recorded == true && model.listRows.allSatisfy { $0.item.title != "Called" }
                       && model.lastRecorded?.made == true)
                // Its Undo deletes it, to the Trash.
                if let u = try await need("undoRecording") { try await click(NSPoint(x: u.midX, y: u.midY)) }
                try report("Undo deletes a task made there",
                       called != nil && (try called.map { try clew.item(id: $0.block.itemId) }) == .some(nil)
                       && (try clew.trash()).contains { $0.title == "Called" })
                // A drag on its empty hours opens the name box; Escape closes it.
                if let b = try await need("block:\(walked.id)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.minY - 120), to: NSPoint(x: b.midX, y: b.minY - 200))
                }
                let swept = frame("newTaskBox") != nil
                try await key("\u{1b}", 53)
                report("a drag on an earlier day's empty hours opens the name box", swept)
                @MainActor func rest2() async throws {
                // Today's focus timer never shows on that day's recorded block of the same habit.
                if let row = model.row(reading) {
                    model.startFocus(row, minutes: 25)
                    let focused = try clew.recordOnDay(itemId: reading, day: yesterday.day,
                                                       start: yesterday.start.addingTimeInterval(7 * 3600))
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(400))
                    report("today's focus timer shows nowhere on an earlier day's recorded block",
                           model.focus != nil && frame("block:\(focused.id)") != nil && frame("blockTimer:\(focused.id)") == nil)
                    model.stopFocus()
                } else {
                    report("found Reading's row", false)
                }
                // A goal recorded there, then Next round: its block keeps its tick, but the
                // Delete key still deletes the goal (SPEC step 3).
                let pagesBlock = try clew.recordOnDay(itemId: pages, day: yesterday.day,
                                                      start: yesterday.start.addingTimeInterval(7.5 * 3600))
                try await Task.sleep(for: .milliseconds(20))
                _ = try clew.startNextRound(itemId: pages)
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                let closed = try clew.timeline(on: yesterday.day).blocks.first { $0.block.id == pagesBlock.id }
                // It shows no count (the new round's is not that day's), and a drag lifts nothing.
                let noCount = frame("block:\(pagesBlock.id)") != nil && frame("blockCount:\(pagesBlock.id)") == nil
                var pagesLifted = true
                if let b = try await need("block:\(pagesBlock.id)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY), to: NSPoint(x: b.midX, y: b.midY - 60)) {
                        pagesLifted = frame("liftedCard") != nil
                    }
                }
                try report("a closed round's recorded block shows no count and lifts nothing",
                       noCount && !pagesLifted
                       && (try clew.timeline(on: yesterday.day).blocks.first { $0.block.id == pagesBlock.id }?.block.start)
                          == pagesBlock.start)
                DebugFrames.hoverBlock[pagesBlock.id]?(true)
                try await Task.sleep(for: .milliseconds(300))
                try await key("\u{8}", 51)
                DebugFrames.hoverBlock[pagesBlock.id]?(false)
                try report("a closed round's recorded block still takes the Delete key",
                       closed?.canChange == false && (try clew.trash()).contains { $0.title == "Pages" })

                // A double-click on its block opens the task's details; back on the list, the
                // same day shows.
                // The drags between the hours and the list pass the hours' bottom edge, where a drag
                // scrolls them: on a slow Mac by a quarter hour, and this block's middle was just
                // above the hours (about one GitHub run in five; 2026-12-27). So today shows now
                // again, as when the menu opens, and going back keeps those hours; the click waits
                // until the block stands still inside them.
                try await press("dayNext")
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
                try await Task.sleep(for: .milliseconds(200))
                try await press("dayPrevious")
                var walkedAt: NSRect?
                for _ in 0..<30 {
                    let was = walkedAt
                    walkedAt = frame("block:\(walked.id)")
                    if let b = walkedAt, b == was, frame("timelineHours")?.contains(NSPoint(x: b.midX, y: b.midY)) == true { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                if let b = try await need("block:\(walked.id)") { try await click(NSPoint(x: b.midX, y: b.midY), clicks: 2) }
                // Waits up to 3 s for the details: a slow CI runner once missed them in the
                // click's fixed pause, twice in one run (2026-12-12).
                for _ in 0..<30 where opened.ids.last != walk { try await Task.sleep(for: .milliseconds(100)) }
                report("a double-click on another day's block opens its details, and back it shows that day (opened \(opened.ids.last == walk), day \(shown().map { "\($0)" } ?? "none"), block at \(walkedAt.map { "\(Int($0.midX)),\(Int($0.midY))" } ?? "none"), now \(frame("block:\(walked.id)").map { "\(Int($0.midX)),\(Int($0.midY))" } ?? "none"), hours \(frame("timelineHours").map { "\(Int($0.minY)) to \(Int($0.maxY))" } ?? "none"), key \(window.isKeyWindow))",
                       opened.ids.last == walk && shown() == yesterday.day)
                // What next?'s reveal shows today.
                model.requestReveal(write)
                try await Task.sleep(for: .milliseconds(300))
                report("What next?'s reveal brings it to today", shown() == today.day)
                try await press("dayPrevious")
                // A swipe moves one day: yesterday → today → tomorrow.
                try await swipe(20)
                report("a swipe (fingers left) shows the next day", shown() == today.day)
                try await press("dayNext")
                report("› shows tomorrow, with its event", shown() == tomorrow && frame("event:dentist") != nil)
                // Tomorrow's event moves, as on today.
                let saved = fake.changes.count
                if let e = try await need("event:dentist") {
                    try await drag(from: NSPoint(x: e.midX, y: e.midY),
                                   to: NSPoint(x: e.midX, y: e.midY - 20 * TimelineMetrics.pointsPerMinute))
                }
                report("tomorrow's event moves by a quarter hour",
                       fake.changes.count == saved + 1 && fake.changes.last?.start == dentistStart.addingTimeInterval(900))

                // Step 2: a later day plans ahead (SPEC "Other days", step 2).
                /// Presses at `p0`, drags to `p1`, reads `during` while still held, lets go.
                @MainActor func held<T>(from p0: NSPoint, to p1: NSPoint, _ during: () -> T) async throws -> T {
                    try await focus()
                    post(.leftMouseDown, p0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...8 {
                        let f = CGFloat(i) / 8
                        post(.leftMouseDragged, NSPoint(x: p0.x + (p1.x - p0.x) * f, y: p0.y + (p1.y - p0.y) * f))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    try await Task.sleep(for: .milliseconds(200))
                    let seen = during()                         // waited: the drag above
                    post(.leftMouseUp, p1)
                    try await Task.sleep(for: .milliseconds(500))
                    return seen
                }
                /// While held, the refused card stops at the timeline's bottom line (user,
                /// 2026-12-09: as wide as the menu over the hours, it looked broken).
                @MainActor func stoppedBelow() -> Bool {
                    guard let card = frame("liftedCard"), let line = frame("timelineCard") else { return false }
                    return abs(card.maxY - line.minY) < 2
                }
                // A habit is refused: it stays a row, stopped at the bottom line, and the
                // notice says why when let go.
                var stopped = false
                if let circle = try await need("circle:\(stretch)"), let to = try await emptyHours() {
                    stopped = try await held(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to) {
                        stoppedBelow() && model.notice == nil
                    }
                }
                try report("a habit let go on a later day's hours stops below them and is refused with its notice",
                       stopped && (try clew.timeline(on: tomorrow).blocks.isEmpty)
                       && model.notice == String(localized: "Only a task or link can be planned on a later day."))
                model.notice = nil
                @MainActor func rest3() async throws {
                // A step too: its card shows (review: it vanished), stopped at the bottom
                // line, and the notice says why when let go.
                var carded = false
                if let step = try await need("step:\(notes)"), let to = try await emptyHours() {
                    // While held: its card at the bottom line, no notice yet.
                    carded = try await held(from: NSPoint(x: step.midX, y: step.midY), to: to) {
                        stoppedBelow() && model.notice == nil
                    }
                }
                try report("a step let go there shows its card below them, is refused, the steps in their order",
                       carded && model.notice == String(localized: "Only a task or link can be planned on a later day.")
                       && model.steps(of: talk)?.open.map(\.id) == [slides, notes]
                       && (try clew.timeline(on: tomorrow).blocks.isEmpty))
                model.notice = nil
                // A task: it waits for tomorrow, with its block there.
                if let circle = try await need("circle:\(write)"), let to = try await emptyHours() {
                    try await drag(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to)
                }
                var planned = try clew.timeline(on: tomorrow).blocks.first { $0.block.itemId == write }?.block
                try report("a task let go on a later day's hours waits for that day, with a 30-minute block there",
                       planned?.minutes == 30 && (try clew.laterDay(itemId: write)) == tomorrow
                       && model.waitingRow(write) != nil && model.today?.rows.contains { $0.id == write } == false)
                // Its block moves and resizes there: 35 minutes of drag is half an hour.
                if let p = planned, let b = try await need("block:\(p.id)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY),
                                   to: NSPoint(x: b.midX, y: b.midY - 35 * TimelineMetrics.pointsPerMinute))
                    let moved = try clew.timeline(on: tomorrow).blocks.first { $0.block.id == p.id }?.block
                    report("its block moves on that day (\(moved.map { Int($0.start.timeIntervalSince(p.start) / 60) } ?? -1) min)",
                           moved.map { $0.start == p.start.addingTimeInterval(1800) && $0.minutes == 30 } == true)
                    planned = moved
                }
                if let p = planned, let b = try await need("block:\(p.id)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.minY + 2),
                                   to: NSPoint(x: b.midX, y: b.minY + 2 - 35 * TimelineMetrics.pointsPerMinute))
                    let grown = try clew.timeline(on: tomorrow).blocks.first { $0.block.id == p.id }?.block
                    report("its bottom edge resizes it (\(grown?.minutes ?? -1) min)", grown?.minutes == 60)
                    planned = grown
                }
                // A double-click on its empty hours makes a task waiting for that day.
                if let to = try await emptyHours(avoid: planned.map { ["block:\($0.id)"] } ?? []) {
                    try await click(to, clicks: 2)
                    let boxed = frame("newTaskBox") != nil
                    for c in "Call" { try await key(String(c), 0) }
                    try await key("\r", 36)
                    let call = model.goalsAndLater.first { $0.item.title == "Call" }?.id
                    try report("a double-click on a later day's hours makes a task waiting for that day",
                           boxed && (try call.flatMap { try clew.laterDay(itemId: $0) }) == tomorrow
                           && (try clew.timeline(on: tomorrow).blocks.contains { $0.block.itemId == call }))
                    // The Delete key over its block deletes it, as on today.
                    if let call, let b = try clew.timeline(on: tomorrow).blocks.first(where: { $0.block.itemId == call }) {
                        DebugFrames.hoverBlock[b.id]?(true)
                        try await Task.sleep(for: .milliseconds(300))
                        try await key("\u{8}", 51)
                        report("the Delete key over a later day's block deletes its task", (try clew.item(id: call)) == nil)
                    } else {
                        report("found Call's block", false)
                    }
                }
                // Dragged onto Goals & Later, into the gap before Shop: it lands there, no
                // day (review: its own row was counted twice and it landed after Shop).
                let read = try clew.addItem(NewItem(title: "Read", shape: .later)).id
                let shop = try clew.addItem(NewItem(title: "Shop", shape: .later)).id
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                if let p = planned, let b = try await need("block:\(p.id)"), let r = try await need("circle:\(read)"), let sh = try await need("circle:\(shop)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY), to: NSPoint(x: r.maxX + 80, y: (r.minY + sh.maxY) / 2))
                }
                let below = model.goalsAndLater.map(\.id).filter { [write, read, shop].contains($0) }
                try report("its block dragged into a gap in Goals & Later lands there, its day dropped (\(below.count) rows)",
                       below == [read, write, shop] && (try clew.laterDay(itemId: write)) == nil
                       && (try clew.timeline(on: tomorrow).blocks.isEmpty))
                // Planned for an hour on tomorrow, its row dragged onto the day after
                // shows that hour while held, and keeps it (review: the card said 30).
                if let p = planned { _ = try clew.planOnDay(itemId: write, day: tomorrow, start: p.start, minutes: 60) }
                model.refresh()
                try await press("dayNext")
                try await Task.sleep(for: .milliseconds(500))
                let after = tomorrow.adding(days: 1)
                var tall: CGFloat = 0
                if let circle = try await need("circle:\(write)"), let to = try await emptyHours() {
                    tall = try await held(from: NSPoint(x: circle.maxX + 80, y: circle.midY), to: to) {
                        frame("liftedCard")?.height ?? 0
                    }
                }
                let moved = try clew.timeline(on: after).blocks.first { $0.block.itemId == write }?.block
                try report("a row with an hour planned shows an hour on another later day, and keeps it (\(Int(tall)) pt)",
                       abs(tall - 60 * TimelineMetrics.pointsPerMinute) < 3 && moved?.minutes == 60
                       && (try clew.timeline(on: tomorrow).blocks.isEmpty))
                @MainActor func rest4() async throws {
                // Dragged back onto Today's list: on Today now, its day dropped.
                if let m = moved, let b = try await need("block:\(m.id)"), let row = try await need("circle:\(first)") {
                    try await drag(from: NSPoint(x: b.midX, y: b.midY), to: NSPoint(x: row.maxX + 80, y: row.minY + 2))
                }
                try report("its block dragged back onto Today's list puts it on Today, its day dropped",
                       model.today?.rows.contains { $0.id == write } == true && (try clew.laterDay(itemId: write)) == nil
                       && (try clew.timeline(on: after).blocks.allSatisfy { $0.block.itemId != write }))
                try await press("dayPrevious")

                try await swipe(-20)
                report("a swipe the other way shows the day before", shown() == today.day)
                try await press("dayNext")
                try await press("dayToday")
                report("Today brings it back", shown() == today.day && frame("dayToday") == nil)

                // The menu closing, and the rollover, bring it back to today.
                try await press("dayNext")
                model.menuClosed()
                try await Task.sleep(for: .milliseconds(300))
                report("the menu closing brings it back to today", shown() == today.day)
                // Tomorrow's event page, left open while the card went back to today, edits
                // tomorrow (Gemini review: it saved on today).
                if let dentist = fake.timed.first(where: { $0.id == "dentist" }) {
                    let page = NSWindow(contentRect: NSRect(x: -10_000, y: -9_000, width: 340, height: 300),
                                        styleMask: [.titled], backing: .buffered, defer: false)
                    page.contentView = NSHostingView(rootView: EventEditView(model: model, event: dentist, onDone: {})
                        .frame(width: 340, height: 300))
                    for _ in 0..<(gaveUp ? 1 : 10) where !(page.isKeyWindow && NSApp.isActive) {
                        NSApp.activate(ignoringOtherApps: true)
                        page.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    try await Task.sleep(for: .milliseconds(1000))   // waited: the page takes clicks after a moment
                    func pickers(_ v: NSView) -> [NSDatePicker] { (v as? NSDatePicker).map { [$0] } ?? v.subviews.flatMap(pickers) }
                    if let start = page.contentView.map(pickers)?.first {
                        var c = Calendar.current.dateComponents([.year, .month, .day], from: start.dateValue)
                        c.hour = 10
                        c.minute = 30
                        start.dateValue = Calendar.current.date(from: c)!
                        _ = start.sendAction(start.action, to: start.target)
                    }
                    let before = fake.changes.count
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: page.windowNumber, context: nil, characters: "\r",
                                                         charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!,
                                        atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(500))
                    report("tomorrow's event page, the card back on today, saves on tomorrow",
                           fake.changes.count == before + 1 && fake.changes.last?.start == dentistStart.addingTimeInterval(1800)
                           && fake.changes.last?.end == dentist.end)
                    page.orderOut(nil)
                    window.makeKeyAndOrderFront(nil)
                } else {
                    report("found the dentist", false)
                }
                try await press("dayPrevious")
                clock.by = 86_400
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                report("the rollover brings it back to the new today", shown() == tomorrow && model.shownDay == nil)
                // The control: on today, the same hover and Delete do delete (so the steps
                // above would see it).
                let probe = try clew.addItem(NewItem(title: "Probe", shape: .today)).id
                let probeBlock = try clew.placeOnTimeline(itemId: probe, start: try clew.timeline().start.addingTimeInterval(10 * 3600))
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                DebugFrames.hoverBlock[probeBlock.id]?(true)
                try await Task.sleep(for: .milliseconds(300))
                try await key("\u{8}", 51)
                report("control: on today, the Delete key over a block deletes its task", (try clew.item(id: probe)) == nil)
                // The controls for the steps above: on today the same double-click opens the
                // name box, and the same row drag places the row.
                if let line = try await need("timelineDay") {
                    // After visiting other days, the first drag on today's empty hours still
                    // opens the box (Gemini review: a visit ate it).
                    try await drag(from: NSPoint(x: line.midX, y: line.minY - 180), to: NSPoint(x: line.midX, y: line.minY - 230))
                    report("control: after other days, a drag on today's empty hours opens the name box",
                           frame("newTaskBox") != nil)
                    try await key("\u{1b}", 53)
                    try await click(NSPoint(x: line.midX, y: line.minY - 200), clicks: 2)
                    report("control: on today, a double-click on empty hours opens the name box", frame("newTaskBox") != nil)
                    try await key("\u{1b}", 53)
                    // First, not Write: the reveal above remade Write's row, and its old view's
                    // exit removed the new frame's entry.
                    if let circle = try await need("circle:\(first)") {
                        let from = NSPoint(x: circle.maxX + 80, y: circle.midY)
                        try await drag(from: from, to: NSPoint(x: from.x, y: line.minY - 200))
                    }
                    report("control: on today, a row let go over the hours is placed there",
                           model.timeline?.blocks.contains { $0.block.itemId == first } == true)
                }
                // A block's end that passes inside a refresh, after it decided the blocks and
                // before it sets the timer for the next end: the block stayed as it was until
                // something else changed (2026-12-25).
                let end = try clew.timeline().start.addingTimeInterval(11 * 3600 + 900)       // 15:15
                let plants = try clew.addItem(NewItem(title: "Water the plants", shape: .today)).id
                let watering = try clew.placeOnTimeline(itemId: plants, start: end.addingTimeInterval(-900), minutes: 15).id
                @MainActor func state() -> BlockState? { model.timeline?.blocks.first { $0.id == watering }?.state }
                // Earlier blocks are decided first; their writes refresh again: waited out.
                clock.by += end.timeIntervalSince(clock.now()) - 60
                model.refresh()
                for _ in 0..<10 {
                    let before = model.refreshes
                    try await Task.sleep(for: .milliseconds(700))
                    if model.refreshes == before { break }
                }
                clock.by += end.timeIntervalSince(clock.now()) - 5
                clock.perLook = 1
                model.refresh()
                clock.perLook = 0
                let passedInside = state() == .pending && clock.now() > end
                for _ in 0..<30 where state() == .pending { try await Task.sleep(for: .milliseconds(100)) }
                report("a block whose end passes while the list refreshes ticks its task a moment later",
                       passedInside && state() == .ticked && model.row(plants)?.isDone == true)
                }
                try await rest4()
                }
                try await rest3()
                }
                try await rest2()
                }
                try await rest1()
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("other days test failed:", error)
                exit(1)
            }
        }
    }

    /// The window as shown, light then dark, printed as base64 PNG lines.
    @MainActor private static func capture(_ w: NSWindow, _ name: String) async throws {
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
                print("PNG \(name)-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                fflush(stdout)
            }
        }
        w.appearance = nil
    }

    @MainActor final class OtherDaysProbe {
        var ids: [UUID] = []
    }

    private struct OtherDaysListHarness: View {
        let model: AppModel
        let probe: OtherDaysProbe
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in
                    if case .detail(let id) = now { probe.ids.append(id) }
                    if now != .list { screen = .list }
                }
        }
    }
}

/// Noon today, give or take whole days.
private final class OtherDaysClock: Clock, @unchecked Sendable {
    private let base = MiddayClock()
    var by: TimeInterval = 0
    /// Moves it on at each look of the main thread, so that time passes inside a refresh, and
    /// not when something it left to the background looks (Gemini review).
    var perLook: TimeInterval = 0
    func now() -> Date {
        if Thread.isMainThread { by += perLook }
        return base.now().addingTimeInterval(by)
    }
}
#endif
