#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_STEPS_TEST=1`: steps in a task (SPEC 2026-11-21) in the real list, with real
    /// mouse and key events in an off-screen window: a click unfolds at once (no wait for a
    /// second click), a double-click opens the details and leaves the fold as it was, a
    /// plain row's click does nothing, circles keep their own clicks, and Add Step…'s line
    /// (reached through its VoiceOver action). In-memory data. Hover (the held step, the
    /// Delete key) and the right-click menu are checked by hand.
    static func startStepsTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            // Clicks and drags need Clew in front; macOS may keep another app there while
            // the person uses it. Such failures say so, rather than look like bugs (2026-11-22).
            var lostFront = false
            var gaveUp = false   // focus(): another app kept the front
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                if !NSApp.isActive { lostFront = true }
                print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : "")
                fflush(stdout)
            }
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setTimelineShown(false)
                let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
                let steps = try ["slides", "notes", "practice"].map { try clew.addStep(taskId: talk, title: $0).id }
                let milk = try clew.addItem(NewItem(title: "Buy milk", shape: .today)).id
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-steps-test")!
                TodayListView.screenHeightForChecks = ProcessInfo.processInfo.environment["CLEW_SCREEN_HEIGHT"]
                    .flatMap(Double.init).map { CGFloat($0) } ?? 1000
                let model = AppModel(clew: clew, notify: false)
                // AI signed in, as on a Mac that uses Suggest steps: its row action must not
                // change any click (2026-11-22).
                if ProcessInfo.processInfo.environment["CLEW_STEPS_AI"] != nil {
                    let ai = testAI(MemorySession.signedIn(), RecordedAI(), "steps")
                    await ai.refreshModels()
                    model.useAI(ai)
                    print("AI signed in:", model.canSuggestSteps(talk)); fflush(stdout)
                }
                model.setUnfolded(talk, false)
                model.refresh()
                let probe = StepsProbe()
                // A fixed window with the list at its top, as the menu grows downward: rows above
                // a task that unfolds stay where they are between two clicks.
                let host = NSHostingView(rootView: StepsListHarness(model: model, probe: probe)
                    .frame(width: 340, height: 500, alignment: .top))
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(600))

                /// A probed view's frame in the window (bottom-left origin). The probes'
                /// global frames are measured from the window's top, title bar included.
                @MainActor func frame(_ key: String) -> NSRect? {
                    guard let r = DebugFrames.frames[key] else { return nil }
                    return NSRect(x: r.minX, y: window.frame.height - r.maxY, width: r.width, height: r.height)
                }
                var number = 0
                /// `clicks` clicks at a point in the window, 60 ms apart, like a person's.
                /// The Mac may be in use while this runs: the test window takes the keyboard
                /// back before each action, or its events go nowhere.
                @MainActor func focus(_ w: NSWindow) async throws {
                    // Once another app has kept the front (the Mac in use), one quick try a click:
                    // waiting 2 s before each pushed a check past its limit (2026-12-15).
                    for attempt in 0..<(gaveUp ? 1 : 10) {
                        if w.isKeyWindow && NSApp.isActive { return }
                        if attempt == 0, !NSApp.isActive, number > 0 { lostFront = true }   // taken after the first click
                        NSApp.activate(ignoringOtherApps: true)
                        w.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    // Only another app in front counts; a window that won't take key is a real failure.
                    if !NSApp.isActive { lostFront = true; gaveUp = true }
                }
                @MainActor func mouse(_ p: NSPoint, clicks: Int = 1, settle: Int = 120) async throws {
                    try await focus(window)
                    // Every press and release posted at once, stamped from one moment: posted
                    // with pauses, a busy main thread on CI spread a double-click over two single
                    // clicks (2026-12-11).
                    let start = ProcessInfo.processInfo.systemUptime
                    for n in 1...clicks {
                        for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                            number += 1
                            let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                       timestamp: start + Double((n - 1) * 3 + i) * 0.03,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: n, pressure: type == .leftMouseDown ? 1 : 0)!
                            NSApp.postEvent(e, atStart: false)
                        }
                    }
                    try await Task.sleep(for: .milliseconds(90 * clicks))
                    try await Task.sleep(for: .milliseconds(settle))
                }
                @MainActor func key(_ chars: String, code: UInt16 = 0) async throws {
                    try await focus(window)
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, characters: chars,
                                                 charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
                        NSApp.postEvent(e, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(40))
                }
                @MainActor func type(_ text: String) async throws {
                    for c in text { try await key(String(c)) }
                    try await Task.sleep(for: .milliseconds(200))
                }
                @MainActor func shown() -> [String] {
                    (model.steps(of: talk)?.entries ?? []).map { ($0.isDone ? "✓" : "") + $0.step.title }
                }
                @MainActor func waitForDoubleClickToPass() async throws {
                    try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 150))
                }

                guard let circle = frame("circle:\(talk)"), let milkCircle = frame("circle:\(milk)") else {
                    print("FAIL: rows not found", DebugFrames.frames.keys.sorted()); exit(1)
                }
                // Measured again before each click: unfolding grows the list, which moves
                // the rows in the window.
                var row: NSPoint { NSPoint(x: 200, y: (frame("circle:\(talk)") ?? circle).midY) }
                var milkRow: NSPoint { NSPoint(x: 200, y: (frame("circle:\(milk)") ?? milkCircle).midY) }
                print("talk row y:", row.y, "milk row y:", milkRow.y, "double-click interval:", NSEvent.doubleClickInterval,
                      "host:", host.frame, "raw:", DebugFrames.frames["circle:\(talk)"] as Any, "key:", window.isKeyWindow)

                // The off-screen window sometimes drops the first click after it opens: one
                // on empty space below the list first.
                try await mouse(NSPoint(x: 200, y: 20))
                try await waitForDoubleClickToPass()
                try await mouse(row, settle: 100)
                let atOnce = model.isUnfolded(talk)
                try await Task.sleep(for: .milliseconds(600))
                print("  after 100 ms:", atOnce, "after 700 ms:", model.isUnfolded(talk), "row:", row)
                report("a click unfolds a task with steps at once (100 ms)", atOnce && probe.opened.isEmpty)
                try await waitForDoubleClickToPass()
                try await mouse(row)
                report("a second click folds it", !model.isUnfolded(talk))
                try await waitForDoubleClickToPass()

                try await mouse(row, clicks: 2)
                report("a double-click opens the details and leaves it folded",
                       probe.opened == [talk] && !model.isUnfolded(talk))
                try await waitForDoubleClickToPass()
                model.setUnfolded(talk, true)
                try await Task.sleep(for: .milliseconds(200))
                try await mouse(row, clicks: 2)
                report("… and an unfolded one unfolded", probe.opened == [talk, talk] && model.isUnfolded(talk))
                try await waitForDoubleClickToPass()

                try await mouse(milkRow)
                try await waitForDoubleClickToPass()
                report("a click on a row without steps does nothing", probe.opened == [talk, talk])
                try await mouse(milkRow, clicks: 2)
                report("a double-click on it opens its details", probe.opened == [talk, talk, milk])
                try await waitForDoubleClickToPass()

                guard let practice = frame("circle:\(steps[2])") else { print("FAIL: step not found"); exit(1) }
                try await mouse(NSPoint(x: practice.midX, y: practice.midY))
                report("a step's circle ticks that step and not the task, and does not fold it",
                       shown() == ["✓practice", "slides", "notes"] && model.row(talk)?.isDone == false
                       && model.isUnfolded(talk))
                try await waitForDoubleClickToPass()
                let taskCircle = frame("circle:\(talk)") ?? circle
                try await mouse(NSPoint(x: taskCircle.midX, y: taskCircle.midY))
                report("the task's circle finishes it at once, steps and all, without folding it",
                       model.row(talk)?.isDone == true && shown().allSatisfy { $0.hasPrefix("✓") } && model.isUnfolded(talk))
                try await waitForDoubleClickToPass()
                let undoCircle = frame("circle:\(talk)") ?? taskCircle
                try await mouse(NSPoint(x: undoCircle.midX, y: undoCircle.midY))
                report("unticking it puts the steps back", shown() == ["✓practice", "slides", "notes"])
                try await waitForDoubleClickToPass()

                if let slides = frame("step:\(steps[0])") {
                    try await mouse(NSPoint(x: slides.midX, y: slides.midY))
                    try await waitForDoubleClickToPass()
                    let afterOne = probe.opened.count
                    try await mouse(NSPoint(x: slides.midX, y: slides.midY), clicks: 2)
                    report("a click on a step does nothing; a double-click opens its task's details",
                           afterOne == 3 && probe.opened.last == talk && probe.opened.count == 4)
                } else {
                    report("a step's row is found", false)
                }
                try await waitForDoubleClickToPass()

                // Add Step… through its VoiceOver action.
                model.setUnfolded(talk, false)
                try await Task.sleep(for: .milliseconds(200))
                DebugFrames.addStep?(talk)
                try await Task.sleep(for: .milliseconds(400))
                report("Add Step… unfolds the task", model.isUnfolded(talk))
                try await type("rest")
                try await key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(300))
                report("Return adds the step after the others", shown() == ["✓practice", "slides", "notes", "rest"])
                try await type("stretch")
                try await key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(300))
                report("… and the next line is open for another", shown().last == "stretch")
                try await key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(300))
                report("Return on an empty line closes it", frame("newStep:\(talk)") == nil)
                DebugFrames.addStep?(talk)
                try await Task.sleep(for: .milliseconds(400))
                try await type("dropped")
                try await key("\u{1b}", code: 53)
                try await Task.sleep(for: .milliseconds(300))
                report("Esc closes it and drops what was typed",
                       frame("newStep:\(talk)") == nil && !shown().contains("dropped"))
                // The rest of the check is a function in here, and the rest of that one in it: the time
                // GitHub's compiler needs for one async function grows much faster than its length (545 s
                // for the Board's in one piece; 2026-12-27). Not indented, as the steps run straight down.
                @MainActor func rest1() async throws {
                // Suggestions shown with nothing typed: no empty line above them, ✨ beside
                // Dismiss; Dismiss closes the line (user, 2026-12-08).
                SuggestionAsk.preset = .shown(["Book a room", "Print handouts"])
                DebugFrames.addStep?(talk)
                try await Task.sleep(for: .milliseconds(400))
                SuggestionAsk.preset = nil
                let onlySuggestions = frame("newStep:\(talk)") != nil && frame("newStepField:\(talk)") == nil
                if let dismiss = frame("suggestDismiss") {
                    try await mouse(NSPoint(x: dismiss.midX, y: dismiss.midY))
                    try await Task.sleep(for: .milliseconds(300))
                }
                // Still the key window: a lost keyboard closes the line by itself (review).
                report("suggestions show without an empty line, and Dismiss closes it",
                       onlySuggestions && frame("newStep:\(talk)") == nil && window.isKeyWindow)
                SuggestionAsk.preset = .shown(["Book a room"])
                DebugFrames.addStep?(talk)
                try await Task.sleep(for: .milliseconds(400))
                SuggestionAsk.preset = nil
                let escShown = frame("suggestDismiss") != nil
                try await key("\u{1b}", code: 53)
                try await Task.sleep(for: .milliseconds(300))
                report("Esc dismisses them and closes the line",
                       escShown && frame("newStep:\(talk)") == nil && frame("suggestDismiss") == nil && window.isKeyWindow)
                // Rename in place (SPEC 2026-11-22): Return saves, Esc keeps the old title.
                if let rest = model.allSteps(of: talk).first(where: { $0.step.title == "rest" }) {
                    model.renamingStep = rest.id
                    try await Task.sleep(for: .milliseconds(400))
                    report("Rename turns the step into an edit line", frame("rename:\(rest.id)") != nil)
                    try await type("Rest well")
                    try await key("\r", code: 36)
                    try await Task.sleep(for: .milliseconds(300))
                    report("Return saves the new title", shown().contains("Rest well") && !shown().contains("rest")
                           && model.renamingStep == nil)
                    model.renamingStep = rest.id
                    try await Task.sleep(for: .milliseconds(400))
                    try await type("nope")
                    try await key("\u{1b}", code: 53)
                    try await Task.sleep(for: .milliseconds(300))
                    report("Esc keeps the old title", shown().contains("Rest well") && !shown().contains("nope")
                           && frame("rename:\(rest.id)") == nil)
                    // Backspace edits the title, never deletes the step; an empty title is not saved.
                    model.renamingStep = rest.id
                    DebugFrames.hoverStep?(rest.id)   // the pointer stays over the step, as after a right-click
                    try await Task.sleep(for: .milliseconds(400))
                    try await key("\u{7f}", code: 51)
                    try await key("\r", code: 36)
                    try await Task.sleep(for: .milliseconds(300))
                    report("Backspace and an empty title keep the step and its title",
                           shown().contains("Rest well") && model.allSteps(of: talk).contains { $0.id == rest.id }
                           && model.renamingStep == nil && model.notice == nil)
                    DebugFrames.hoverStep?(nil)
                    // A click elsewhere saves (review).
                    model.renamingStep = rest.id
                    try await Task.sleep(for: .milliseconds(400))
                    try await type("Rested")
                    try await mouse(NSPoint(x: 200, y: 20))
                    try await Task.sleep(for: .milliseconds(400))
                    report("a click elsewhere saves", shown().contains("Rested") && model.renamingStep == nil)
                } else {
                    report("a step to rename", false)
                }
                // A task done today takes a new step and is open again (SPEC 2026-11-22).
                if let row = model.row(talk), !row.isDone { model.tap(row) }
                try await Task.sleep(for: .milliseconds(300))
                let wasDone = model.row(talk)?.isDone == true
                report("Add Step… is offered on a task done today", wasDone && model.row(talk).map(model.canAddStep) == true)
                DebugFrames.addStep?(talk)
                try await Task.sleep(for: .milliseconds(400))
                try await type("more")
                try await key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(300))
                report("Add Step… on a done task adds the step and reopens it",
                       wasDone && model.row(talk)?.isDone == false && shown().last == "more")
                try await key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(300))
                @MainActor func rest2() async throws {
                // On the timeline (SPEC 2026-11-21): a step dragged up onto the hours becomes
                // a block "Task - Step" and leaves the list; dragged back down, it returns.
                try clew.setTimelineShown(true)
                model.refresh()
                model.setUnfolded(talk, true)
                try await Task.sleep(for: .milliseconds(600))
                @MainActor func drag(from p0: NSPoint, to p1: NSPoint) async throws {
                    try await focus(window)
                    func post(_ type: NSEvent.EventType, _ p: NSPoint) {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                    }
                    post(.leftMouseDown, p0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...8 {
                        let f = CGFloat(i) / 8
                        post(.leftMouseDragged, NSPoint(x: p0.x + (p1.x - p0.x) * f, y: p0.y + (p1.y - p0.y) * f))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    post(.leftMouseUp, p1)
                    try await Task.sleep(for: .milliseconds(500))
                }
                let open = model.steps(of: talk)?.open.first
                if let open, let stepFrame = frame("step:\(open.id)") {
                    // Window points: the hours are near the top, above the list.
                    let target = NSPoint(x: 200, y: window.frame.height - 28 - 90)
                    try await drag(from: NSPoint(x: stepFrame.midX, y: stepFrame.midY), to: target)
                    let block = model.timeline?.blocks.first { $0.block.stepId == open.id }
                    report("a step dragged onto the hours becomes its block, named \"Task - Step\"",
                           block?.title == "Prepare the talk - \(open.step.title)" && block?.block.itemId == talk)
                    report("… and stays listed with its time while its task stays (SPEC 2026-11-22)",
                           frame("step:\(open.id)") != nil
                           // The time shows until the block ends (a drop on a past hour ends it at once).
                           && (frame("stepTime:\(open.id)") != nil) == ((block?.block.end ?? .distantPast) > model.now())
                           && model.listRows.contains { $0.id == talk })
                    if let block, let blockFrame = frame("block:\(block.id)") {
                        let back = frame("circle:\(milk)") ?? milkCircle
                        try await drag(from: NSPoint(x: blockFrame.midX, y: blockFrame.midY),
                                       to: NSPoint(x: 200, y: back.midY))
                        report("dragged back onto the list, its block goes",
                               model.timeline?.blocks.contains { $0.block.stepId == open.id } == false
                               && frame("step:\(open.id)") != nil && frame("stepTime:\(open.id)") == nil)
                    } else {
                        report("the step's block is shown", false)
                    }
                    // Done things onto the hours (user, 2026-11-22): a done step and a done task.
                    let hours = NSPoint(x: 200, y: window.frame.height - 28 - 90)
                    if let doneStep = model.allSteps(of: talk).first(where: \.isDone),
                       let f = frame("step:\(doneStep.id)") {
                        try await drag(from: NSPoint(x: f.midX, y: f.midY), to: hours)
                        let b = model.timeline?.blocks.first { $0.block.stepId == doneStep.id }
                        if let b { _ = model.removeBlock(b.id) }
                        report("a done step dragged onto the hours gets a block that ticks nothing; it stays done and listed",
                               b != nil && b?.block.stepTickId == nil && b?.block.tickId == nil
                               && model.allSteps(of: talk).first { $0.id == doneStep.id }?.isDone == true
                               && frame("step:\(doneStep.id)") != nil)
                    } else {
                        report("a done step is shown", false)
                    }
                    if let milkRow = model.row(milk), !milkRow.isDone { model.tap(milkRow) }
                    model.setUnfolded(talk, false)                // so "Buy milk" is in view
                    try await Task.sleep(for: .milliseconds(400))
                    if let c = frame("circle:\(milk)"), c.minY > 0 {
                        try await drag(from: NSPoint(x: 200, y: c.midY), to: hours)
                        let b = model.timeline?.blocks.first { $0.block.itemId == milk }
                        if let b { _ = model.removeBlock(b.id) }
                        report("a done task dragged onto the hours gets a block that ticks nothing; it stays done",
                               b != nil && b?.block.tickId == nil && model.row(milk)?.isDone == true
                               && model.row(milk)?.todayAmount == 1)
                        if let milkRow = model.row(milk), milkRow.isDone { model.tap(milkRow) }
                    } else {
                        report("a done task is shown", false)
                    }
                    model.setUnfolded(talk, true)
                    try await Task.sleep(for: .milliseconds(400))
                    // A block later today: the step shows its start beside it.
                    model.placeStepAtNextQuarter(open.id)
                    try await Task.sleep(for: .milliseconds(400))
                    report("a step placed later today shows its time", frame("stepTime:\(open.id)") != nil
                           && frame("step:\(open.id)") != nil)
                    // A 15-minute block (user, 2026-11-22): dragged from its middle it moves;
                    // its bottom edge still resizes it.
                    if let short = model.timeline?.blocks.first(where: { $0.block.stepId == open.id }) {
                        model.resizeBlock(short.id, minutes: 15)
                        try await Task.sleep(for: .milliseconds(400))
                        if let f = frame("block:\(short.id)"), let before = model.timeline?.blocks.first(where: { $0.id == short.id }) {
                            try await drag(from: NSPoint(x: f.midX, y: f.midY), to: NSPoint(x: f.midX, y: f.midY - 60))
                            let moved = model.timeline?.blocks.first { $0.id == short.id }
                            report("a 15-minute block dragged from its middle moves, keeping its length",
                                   moved?.block.minutes == 15 && (moved?.block.start ?? before.block.start) > before.block.start)
                            try await Task.sleep(for: .milliseconds(300))
                            let g = frame("block:\(short.id)") ?? f
                            try await drag(from: NSPoint(x: g.midX, y: g.minY + 1), to: NSPoint(x: g.midX, y: g.minY - 29))
                            report("… and its bottom edge resizes it",
                                   (model.timeline?.blocks.first { $0.id == short.id }?.block.minutes ?? 15) > 15)
                            // The top edge (user, 2026-12-01): it moves the start and keeps the end.
                            try await Task.sleep(for: .milliseconds(300))
                            if let t = frame("block:\(short.id)"),
                               let was = model.timeline?.blocks.first(where: { $0.id == short.id })?.block {
                                try await drag(from: NSPoint(x: t.midX, y: t.maxY - 1), to: NSPoint(x: t.midX, y: t.maxY + 29))
                                let up = model.timeline?.blocks.first { $0.id == short.id }?.block
                                report("its top edge dragged up starts it 30 minutes earlier and keeps its end",
                                       up?.start == was.start.addingTimeInterval(-30 * 60) && up?.end == was.end)
                                try await Task.sleep(for: .milliseconds(300))
                                if let u = frame("block:\(short.id)"), let up {
                                    try await drag(from: NSPoint(x: u.midX, y: u.maxY - 1),
                                                   to: NSPoint(x: u.midX, y: u.maxY - 1 - 120))
                                    let down = model.timeline?.blocks.first { $0.id == short.id }?.block
                                    report("… dragged down past its end, it keeps 15 minutes and its end",
                                           down?.minutes == 15 && down?.end == up.end)
                                    // One click on a block opens nothing; a double-click opens its
                                    // task's details, as on a row (user, 2026-12-01).
                                    try await waitForDoubleClickToPass()
                                    if let c = frame("block:\(short.id)") {
                                        let before = probe.opened.count
                                        try await mouse(NSPoint(x: c.midX, y: c.midY))
                                        try await waitForDoubleClickToPass()
                                        let afterOne = probe.opened.count
                                        try await mouse(NSPoint(x: c.midX, y: c.midY), clicks: 2)
                                        report("one click on a block opens nothing; a double-click opens its task's details",
                                               afterOne == before && probe.opened.count == before + 1 && probe.opened.last == talk)
                                    } else {
                                        report("one click on a block opens nothing; a double-click opens its task's details", false)
                                    }
                                } else {
                                    report("… dragged down past its end, it keeps 15 minutes and its end", false)
                                }
                            } else {
                                report("its top edge dragged up starts it 30 minutes earlier and keeps its end", false)
                            }
                        } else {
                            report("a 15-minute block is shown", false)
                        }
                    }
                    // Every open step on the timeline: the task's row leaves; one back, it returns.
                    for entry in model.steps(of: talk)?.open ?? [] { model.placeStepAtNextQuarter(entry.id) }
                    try await Task.sleep(for: .milliseconds(400))
                    report("with every open step placed, the task leaves the list",
                           !model.listRows.contains { $0.id == talk } && frame("circle:\(talk)") == nil)
                    let one = model.timeline?.blocks.first(where: { $0.block.itemId == talk && $0.block.stepId != nil })
                    if let one { _ = model.removeBlock(one.id) }
                    try await Task.sleep(for: .milliseconds(400))
                    report("one step back, the task and its steps return",
                           model.listRows.contains { $0.id == talk } && frame("circle:\(talk)") != nil
                           && one.flatMap(\.block.stepId).map { frame("step:\($0)") != nil } == true)
                    for b in model.timeline?.blocks ?? [] where b.block.itemId == talk { _ = model.removeBlock(b.id) }
                } else {
                    report("an open step is shown", false)
                }
                try clew.setTimelineShown(false)
                model.refresh()
                // Dragging a task folds its steps until it is dropped (user, 2026-11-22): the
                // rows below close up, and it can be dropped past them.
                model.setUnfolded(talk, true)
                try await Task.sleep(for: .milliseconds(400))
                let firstStep = model.steps(of: talk)?.entries.first?.id
                if let c = frame("circle:\(talk)"), let m = frame("circle:\(milk)"), let firstStep,
                   frame("step:\(firstStep)") != nil, m.midY < c.midY {
                    func post(_ type: NSEvent.EventType, _ p: NSPoint) {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                    }
                    try await focus(window)
                    post(.leftMouseDown, NSPoint(x: 200, y: c.midY))
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...3 { post(.leftMouseDragged, NSPoint(x: 200, y: c.midY - CGFloat(i) * 2)); try await Task.sleep(for: .milliseconds(40)) }
                    try await Task.sleep(for: .milliseconds(300))
                    let foldedWhileDragged = frame("step:\(firstStep)") == nil
                    let closedUp = (frame("circle:\(milk)")?.midY ?? m.midY) > m.midY + 20
                    // Down past "Buy milk", then let go.
                    let target = (frame("circle:\(milk)")?.minY ?? m.minY) - 6
                    for i in 1...6 {
                        let y = c.midY - 6 + (target - (c.midY - 6)) * CGFloat(i) / 6
                        post(.leftMouseDragged, NSPoint(x: 200, y: y)); try await Task.sleep(for: .milliseconds(40))
                    }
                    post(.leftMouseUp, NSPoint(x: 200, y: target))
                    try await Task.sleep(for: .milliseconds(600))
                    let order = model.listRows.map(\.id)
                    report("a dragged task's steps fold while it moves and the rows below close up",
                           foldedWhileDragged && closedUp)
                    report("… it drops past them, and its steps come back",
                           (order.firstIndex(of: milk) ?? 0) < (order.firstIndex(of: talk) ?? 0)
                           && frame("step:\(firstStep)") != nil && model.isUnfolded(talk))
                } else {
                    report("an unfolded task with steps above another row is shown", false)
                }

                @MainActor func rest3() async throws {
                // Details: Esc closes the step line before it leaves the page (review).
                var backs = 0
                let detailHost = NSHostingView(rootView: DetailView(model: model, itemId: talk, onEdit: { _ in },
                                                                    onBack: { backs += 1 })
                    .frame(width: 340, height: 600, alignment: .top))
                let detailWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -9_000, width: 340, height: 600),
                                            styleMask: [.titled], backing: .buffered, defer: false)
                detailWindow.contentView = detailHost
                detailWindow.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 400))
                @MainActor func detailClick(_ key: String) async throws {
                    try await focus(detailWindow)
                    guard let r = DebugFrames.frames[key] else { report("found \(key)", false); return }
                    let p = NSPoint(x: r.midX, y: detailWindow.frame.height - r.midY)
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.03,
                                                           windowNumber: detailWindow.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(400))
                }
                @MainActor func detailKey(_ chars: String, code: UInt16) async throws {
                    try await focus(detailWindow)
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: detailWindow.windowNumber, context: nil,
                                                         characters: chars, charactersIgnoringModifiers: chars,
                                                         isARepeat: false, keyCode: code)!, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(300))
                }
                report("Details open with no step line", DebugFrames.frames["detailNew:\(talk)"] == nil && backs == 0)
                try await detailClick("detailAdd:\(talk)")
                report("Add Step opens the line", DebugFrames.frames["detailNew:\(talk)"] != nil)
                try await detailKey("\u{1b}", code: 53)
                report("Esc closes the line and stays on the page",
                       DebugFrames.frames["detailNew:\(talk)"] == nil && backs == 0)
                try await detailKey("\u{1b}", code: 53)
                report("then Esc goes back", backs == 1)

                // Back from details the timeline shows the hours it showed; after the menu
                // closed, now again (user, 2026-12-01). The real screens, in their own window.
                let paper = try clew.addItem(NewItem(title: "Read the paper", shape: .today)).id
                try clew.setTimelineShown(true)
                model.refresh()
                let rootWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -8_000, width: 340, height: 700),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                rootWindow.contentView = NSHostingView(rootView: RootView(model: model)
                    .frame(width: 340, height: 700, alignment: .top))
                try await focus(rootWindow)
                try await Task.sleep(for: .milliseconds(800))
                /// The hours' scroll view (the day is 1440 points tall), as it is now.
                @MainActor func hours() -> NSScrollView? {
                    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                    return rootWindow.contentView.map(all)?.compactMap { $0 as? NSScrollView }
                        .first { ($0.documentView?.frame.height ?? 0) >= 1000 }
                }
                @MainActor func rootPost(_ events: [NSEvent]) async throws {
                    try await focus(rootWindow)
                    for e in events { NSApp.postEvent(e, atStart: false) }
                    try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 400))
                }
                /// Double-clicks the paper's block and presses Esc on its details; `onDetails`
                /// runs while they show.
                @MainActor func openAndBack(onDetails hook: () async throws -> Void = {}) async throws -> Bool {
                    guard let b = model.timeline?.blocks.first(where: { $0.block.itemId == paper }),
                          let r = DebugFrames.frames["block:\(b.id)"] else { return false }
                    let p = NSPoint(x: r.midX, y: rootWindow.frame.height - r.midY)
                    var clicks: [NSEvent] = []
                    for n in 1...2 {
                        for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                            number += 1
                            clicks.append(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                             timestamp: ProcessInfo.processInfo.systemUptime + Double(n * 2 + i) * 0.03,
                                                             windowNumber: rootWindow.windowNumber, context: nil,
                                                             eventNumber: number, clickCount: n,
                                                             pressure: type == .leftMouseDown ? 1 : 0)!)
                        }
                    }
                    try await rootPost(clicks)
                    let onDetails = hours() == nil
                    try await hook()
                    try await rootPost([NSEvent.EventType.keyDown, .keyUp].map {
                        NSEvent.keyEvent(with: $0, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: rootWindow.windowNumber, context: nil, characters: "\u{1b}",
                                         charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
                    })
                    return onDetails && hours() != nil
                }
                @MainActor func menu(_ name: NSNotification.Name) async throws {
                    NotificationCenter.default.post(name: name, object: rootWindow)
                    try await Task.sleep(for: .milliseconds(300))
                }
                if let sv = hours(), let day = model.timeline {
                    let centred = sv.contentView.bounds.origin.y
                    // Three quarter hours earlier (or later, near the day's start): the paper's
                    // block an hour below the top of both views, so it shows at any time of day.
                    let target = centred >= 45 ? centred - 45 : centred + 45
                    _ = model.place(paper, at: day.start.addingTimeInterval(Double(max(centred, target) + 60) * 60), minutes: 60)
                    try await Task.sleep(for: .milliseconds(400))
                    /// Scrolled by the wheel, as a person scrolls (setting the clip view's
                    /// bounds is not seen as a scroll).
                    @MainActor func scrollAway() async throws -> CGFloat {
                        guard let now = hours() else { return -1 }
                        let from = now.contentView.bounds.origin.y
                        if let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                               wheel1: Int32(from - target), wheel2: 0, wheel3: 0),
                           let e = NSEvent(cgEvent: wheel) {
                            now.scrollWheel(with: e)
                        }
                        try await Task.sleep(for: .milliseconds(600))
                        return hours()?.contentView.bounds.origin.y ?? -1
                    }
                    func atNow(_ y: CGFloat) -> Bool { abs(y - centred) < 16 }
                    var scrolled = try await scrollAway()
                    let went = try await openAndBack()
                    let back = hours()?.contentView.bounds.origin.y ?? -1
                    report("back from details the timeline shows the hours it showed (\(centred) → \(scrolled) → \(back))",
                           went && !atNow(scrolled) && abs(back - scrolled) < 1)
                    let wentAgain = try await openAndBack { try await menu(NSWindow.didResignKeyNotification) }
                    let reopened = hours()?.contentView.bounds.origin.y ?? -1
                    report("after the menu closed, back from details it shows now again (\(reopened))",
                           wentAgain && atNow(reopened) && abs(reopened - scrolled) >= 1)
                    // Open again: a rollover while on details shows the new day at now.
                    try await menu(NSWindow.didBecomeKeyNotification)
                    scrolled = try await scrollAway()
                    let wentOver = try await openAndBack {
                        if let saved = model.timelineTopOnReturn {
                            model.timelineTopOnReturn = (saved.day.adding(days: -1), saved.quarter)
                        }
                    }
                    let newDay = hours()?.contentView.bounds.origin.y ?? -1
                    report("hours saved on another day are not shown: now again (\(scrolled) → \(newDay))",
                           wentOver && !atNow(scrolled) && atNow(newDay))
                    // The menu closed while on the list: leaving it then saves nothing.
                    scrolled = try await scrollAway()
                    try await menu(NSWindow.didResignKeyNotification)
                    let wentClosed = try await openAndBack()
                    let closedBack = hours()?.contentView.bounds.origin.y ?? -1
                    report("the list left after the menu closed saves no hours (\(scrolled) → \(closedBack))",
                           wentClosed && !atNow(scrolled) && atNow(closedBack))
                    // A clicked notification (SPEC 2026-12-08): today's reminder on its item's
                    // details, any other on the list; the request is taken once.
                    model.notificationClick = .item(paper)
                    for _ in 0..<20 where DebugFrames.frames["details:\(paper)"] == nil {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    let onItem = DebugFrames.frames["details:\(paper)"] != nil && model.notificationClick == nil
                    model.notificationClick = .list
                    for _ in 0..<20 where hours() == nil { try await Task.sleep(for: .milliseconds(100)) }
                    report("a clicked reminder opens its item; any other notification, the list",
                           onItem && hours() != nil && model.notificationClick == nil)
                } else {
                    report("the timeline's hours are found", false)
                }
                rootWindow.orderOut(nil)
                _ = steps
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
                print("steps test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_STEPS_RENDER=1`: the list with tasks that have steps (folded, unfolded, a
    /// link's), a goal and a plain task for comparison, and a task's details, in light
    /// and dark, to the temporary folder's ClewSnapshots (stdout as in CLEW_RENDER_PNG).
    static func renderStepsAndExit() -> Never {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ClewSnapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
            try clew.closeCalendarPrompt()
            try clew.setTimelineShown(false)
            let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
            let talkSteps = try ["Make slides", "Speech notes", "Practice"].map { try clew.addStep(taskId: talk, title: $0).id }
            try clew.tickStep(id: talkSteps[0])
            let move = try clew.addItem(NewItem(title: "Move flat", shape: .today)).id
            let moveSteps = try ["Boxes", "Van", "Pack", "Clean", "Keys"].map { try clew.addStep(taskId: move, title: $0).id }
            try clew.tickStep(id: moveSteps[0]); try clew.tickStep(id: moveSteps[1])
            _ = try clew.addItem(NewItem(title: "Buy milk", shape: .today))
            let read = try clew.addItem(NewItem(title: "Swift concurrency guide", url: URL(string: "https://www.swift.org/documentation/"),
                                                shape: .today)).id
            try clew.addStep(taskId: read, title: "Read part 1")
            try clew.addStep(taskId: read, title: "Try the examples")
            let books = try clew.addItem(NewItem(title: "Read 30 books", shape: .goal(target: 30))).id
            for _ in 0..<10 { try clew.checkIn(itemId: books) }
            AppModel.foldDefaults = UserDefaults(suiteName: "clew-steps-render")!
            let model = AppModel(clew: clew, notify: false)
            for id in [talk, move, read] { model.setUnfolded(id, id == talk) }
            model.refresh()
            for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                render(RootView(model: model), appearance: look, to: dir.appendingPathComponent("steps-list-\(name).png"))
            }
            // On the timeline (SPEC 2026-11-21): a step's block "Task - Step" at the next
            // quarter hour, the task's own block with its count an hour later; the step
            // stays in the unfolded list with its time (SPEC 2026-11-22).
            try clew.setTimelineShown(true)
            let day = try clew.timeline()
            let quarter = day.start.addingTimeInterval((Date().timeIntervalSince(day.start) / 900).rounded(.down) * 900 + 900)
            if quarter.addingTimeInterval(6300) <= day.end {
                try clew.placeStepOnTimeline(stepId: talkSteps[1], start: quarter, minutes: 45)
                try clew.placeOnTimeline(itemId: move, start: quarter.addingTimeInterval(3600), minutes: 30)
                // A done step put on the timeline later today looks done (SPEC 2026-11-22).
                try clew.placeStepOnTimeline(stepId: talkSteps[0], start: quarter.addingTimeInterval(5400), minutes: 15)
            }
            model.setUnfolded(move, false)
            model.refresh()
            for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                render(RootView(model: model), appearance: look, to: dir.appendingPathComponent("steps-timeline-\(name).png"))
                render(RootView(model: model, screen: .detail(talk)), appearance: look,
                       to: dir.appendingPathComponent("steps-detail-\(name).png"))
            }
            exit(0)
        } catch {
            print("render failed:", error)
            exit(1)
        }
    }

    @MainActor final class StepsProbe {
        var opened: [UUID] = []
    }

    /// The real list, its screen changes reported (a details page is noted, then the
    /// list comes back).
    private struct StepsListHarness: View {
        let model: AppModel
        let probe: StepsProbe
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in
                    if case .detail(let id) = now { probe.opened.append(id) }
                    if now != .list { screen = .list }
                }
        }
    }
}
#endif
