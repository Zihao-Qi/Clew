#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_MAKEUP_TEST=1`: making up a missed day (SPEC 2026-12-02) with real mouse and
    /// key events in off-screen windows: a habit's details heatmap (today's square does
    /// nothing, a past square opens its panel, another switches it, Mark done and Remove,
    /// Esc before Back, a click elsewhere) and a goal's Edit (Return in the amount adds and
    /// does not save; another day shows that day's entries). In-memory data, its own check
    /// so a change here runs only these (user, 2026-12-02).
    static func startMakeUpTest() {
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
            // Making up a missed day (SPEC 2026-12-02): a habit and a goal made three
            // days ago; the habit's heatmap panel, and Return in Edit's amount.
            let past = HarnessClock()
            let older = Clew(store: try SQLiteStore.inMemory(), clock: past, zones: SystemTimeZone())
            try older.closeCalendarPrompt()
            let walk = try older.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
            let read = try older.addItem(NewItem(title: "Read", shape: .goal(target: 30))).id
            past.by = 0
            let late = AppModel(clew: older, notify: false)
            late.refresh()
            let today = older.currentDay(), yesterday = today.adding(days: -1), before = today.adding(days: -2)
            var lateBacks = 0
            let walkWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 340, height: 600),
                                      styleMask: [.titled], backing: .buffered, defer: false)
            walkWindow.contentView = NSHostingView(rootView: DetailView(model: late, itemId: walk, onEdit: { _ in },
                                                                        onBack: { lateBacks += 1 })
                .frame(width: 340, height: 600, alignment: .top))
            try await focus(walkWindow)
            try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 400))
            @MainActor func press(_ w: NSWindow, at p: NSPoint) async throws {
                try await focus(w)
                // Held as a person holds it, so mouse-down's work runs before mouse-up
                // (review: posted together, the close-on-down reopen bug never showed).
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: w.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                    if type == .leftMouseDown { try await Task.sleep(for: .milliseconds(120)) }
                }
                try await Task.sleep(for: .milliseconds(400))
            }
            @MainActor func press(_ w: NSWindow, _ key: String) async throws {
                guard let r = DebugFrames.frames[key] else { report("found \(key)", false); return }
                try await press(w, at: NSPoint(x: r.midX, y: w.frame.height - r.midY))
            }
            /// Edit scrolls when it is taller than the screen allows (GitHub's is small): scrolls down
            /// to what is below, as a person would before pressing it. Returns how far it was below.
            @MainActor func reveal(_ w: NSWindow, _ key: String) async throws -> CGFloat {
                func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                guard let r = DebugFrames.frames[key],
                      let scroll = w.contentView.map(all)?.compactMap({ $0 as? NSScrollView })
                          .max(by: { $0.frame.height < $1.frame.height }) else { return 0 }
                let below = scroll.convert(scroll.bounds, to: nil).minY - (w.frame.height - r.maxY)
                guard below > 0 else { return below }
                let clip = scroll.contentView
                let end = (scroll.documentView?.frame.height ?? 0) - clip.bounds.height
                clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(clip.bounds.minY + below + 8, end)))
                scroll.reflectScrolledClipView(clip)
                try await Task.sleep(for: .milliseconds(300))
                return below
            }
            @MainActor func keyIn(_ w: NSWindow, _ chars: String, code: UInt16 = 0,
                                  flags: NSEvent.ModifierFlags = []) async throws {
                try await focus(w)
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                                     timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: w.windowNumber, context: nil, characters: chars,
                                                     charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!,
                                    atStart: false)
                }
                try await Task.sleep(for: .milliseconds(300))
            }
            /// `CLEW_MAKEUP_RENDER=1`: the window as shown, light then dark, printed as PNG
            /// for a visual review.
            @MainActor func capture(_ w: NSWindow, _ name: String) async throws {
                guard ProcessInfo.processInfo.environment["CLEW_MAKEUP_RENDER"] != nil, let v = w.contentView else { return }
                for look in [NSAppearance.Name.aqua, .darkAqua] {
                    w.appearance = NSAppearance(named: look)
                    // The menu's own background (these windows draw none of their own).
                    v.wantsLayer = true
                    v.effectiveAppearance.performAsCurrentDrawingAppearance {
                        v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
                    }
                    try await Task.sleep(for: .milliseconds(400))
                    guard let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                    v.cacheDisplay(in: v.bounds, to: bitmap)
                    if let png = bitmap.representation(using: .png, properties: [:]) {
                        print("PNG \(name)-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                        fflush(stdout)
                    }
                }
                w.appearance = nil
            }
            @MainActor func panels() -> [String] { DebugFrames.frames.keys.filter { $0.hasPrefix("makeUpPanel:") }.sorted() }
            try await press(walkWindow, "heat:\(today)")
            report("today's square opens no make-up panel", panels().isEmpty)
            try await press(walkWindow, "heat:\(yesterday)")
            report("a past square opens its day's panel", panels() == ["makeUpPanel:\(yesterday)"])
            try await press(walkWindow, "heat:\(yesterday)")
            report("the same square again closes it", panels().isEmpty)
            try await press(walkWindow, "heat:\(yesterday)")
            try await press(walkWindow, "heat:\(before)")
            report("another past square shows that day", panels() == ["makeUpPanel:\(before)"])
            try await press(walkWindow, "makeUpMark:\(before)")
            let added = try older.missedDay(itemId: walk, day: before).added
            report("Mark done adds it for that day, the panel stays open",
                   added.count == 1 && panels() == ["makeUpPanel:\(before)"]
                   && added.first.map { DebugFrames.frames["makeUpRemove:\($0.id)"] != nil } == true)
            try await capture(walkWindow, "makeup-panel")
            if let tick = added.first { try await press(walkWindow, "makeUpRemove:\(tick.id)") }
            report("Remove takes it back, and Mark done shows again",
                   try older.missedDay(itemId: walk, day: before).added.isEmpty
                   && DebugFrames.frames["makeUpMark:\(before)"] != nil)
            try await keyIn(walkWindow, "\u{1b}", code: 53)
            report("Esc closes the panel and stays on the page", panels().isEmpty && lateBacks == 0)
            try await press(walkWindow, "heat:\(yesterday)")
            try await press(walkWindow, at: NSPoint(x: 4, y: 4))         // the page's corner
            report("a click elsewhere closes it", panels().isEmpty && lateBacks == 0)
            try await press(walkWindow, "heat:\(yesterday)")
            late.menuClosed()
            try await Task.sleep(for: .milliseconds(300))
            report("the menu closing closes it", panels().isEmpty)
            try await keyIn(walkWindow, "\u{1b}", code: 53)
            report("then Esc goes back", lateBacks == 1)
            walkWindow.orderOut(nil)

            var saves = 0
            guard let readItem = try older.item(id: read) else { report("the goal is there", false); exit(1) }
            let editWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 340, height: 700),
                                      styleMask: [.titled], backing: .buffered, defer: false)
            editWindow.contentView = NSHostingView(rootView: EditView(model: late, item: readItem, done: { saves += 1 })
                .frame(width: 340, height: 700, alignment: .top))
            try await focus(editWindow)
            try await Task.sleep(for: .milliseconds(600))
            try await press(editWindow, "makeUpAmount:\(yesterday)")
            try await keyIn(editWindow, "\r", code: 36)
            let first = try older.missedDay(itemId: read, day: yesterday).added
            report("Return in Edit's amount adds it, and does not save", first.count == 1 && saves == 0)
            // Typed, then Add with no Return: that amount. Emptied: Add does nothing.
            try await press(editWindow, "makeUpAmount:\(yesterday)")
            try await keyIn(editWindow, "a", code: 0, flags: .command)
            try await keyIn(editWindow, "4", code: 21)
            try await press(editWindow, "makeUpAdd:\(yesterday)")
            let typed = try older.missedDay(itemId: read, day: yesterday).added.map(\.amount)
            report("Add takes the amount as typed (\(typed))", typed.count == 2 && typed.last == 4)
            try await capture(editWindow, "makeup-edit")
            try await press(editWindow, "makeUpAmount:\(yesterday)")
            try await keyIn(editWindow, "a", code: 0, flags: .command)
            try await keyIn(editWindow, "\u{7f}", code: 51)                  // Delete: empty
            try await keyIn(editWindow, "\r", code: 36)                      // Return in the field
            try await press(editWindow, "makeUpAdd:\(yesterday)")            // Add is off
            report("an empty amount adds nothing",
                   try older.missedDay(itemId: read, day: yesterday).added.count == 2 && saves == 0)
            // A Total already reached as typed: no timeline choice, which saving would
            // refuse after keeping the Total (GPT review); one more and it is back.
            @MainActor func typeTotal(_ n: Int, in editWindow: NSWindow) async throws {
                let codes: [Character: UInt16] = ["0": 29, "1": 18, "2": 19, "3": 20, "4": 21,
                                                  "5": 23, "6": 22, "7": 26, "8": 28, "9": 25]
                try await press(editWindow, "total")
                try await keyIn(editWindow, "a", code: 0, flags: .command)
                for c in String(n) { try await keyIn(editWindow, String(c), code: codes[c]!) }
                try await keyIn(editWindow, "\t", code: 48)                 // Tab: the value is taken
                try await Task.sleep(for: .milliseconds(300))
            }
            let shownAtFirst = DebugFrames.frames["onTimeline"] != nil
            let done = late.row(read)?.progressAmount ?? 0
            try await typeTotal(done, in: editWindow)
            let hiddenAtReached = DebugFrames.frames["onTimeline"] == nil
            try await typeTotal(done + 1, in: editWindow)
            report("a Total reached as typed hides the timeline choice (\(done) done)",
                   done > 0 && shownAtFirst && hiddenAtReached && DebugFrames.frames["onTimeline"] != nil && saves == 0)
            try await press(editWindow, "makeUpDay")
            if before.month != yesterday.month { try await press(editWindow, "calendarPrev") }
            func r0(_ c: CGRect) -> String { "\(Int(c.width)) by \(Int(c.height))" }
            // TEMPORARY (2026-12-31): what happens around this click on GitHub.
            @MainActor func look(_ when: String) {
                let f = DebugFrames.frames
                func r(_ c: CGRect) -> String { "[\(Int(c.minX)) \(Int(c.minY)) \(Int(c.width)) \(Int(c.height))]" }
                let keys = f.filter { k, _ in k.hasPrefix("makeUp") || k == "editSave" || k == "onTimeline" || k.hasPrefix("calendarChosen")
                    || k.hasSuffix("\(before)") || k.hasSuffix("\(yesterday)") }
                print("FAIL LOOK", when, "key:", editWindow.isKeyWindow, "active:", NSApp.isActive,
                      "responder:", editWindow.firstResponder.map { String(describing: type(of: $0)) } ?? "none", "saves:", saves,
                      "notice:", late.notice ?? "none")
                for (k, v) in keys.sorted(by: { $0.key < $1.key }) { print("FAIL  ", k, r(v)) }
                if let d = f["calendarDay:\(before)"] {
                    let p = CGPoint(x: d.midX, y: d.midY)
                    print("FAIL   under the click:", f.filter { $0.value.contains(p) }.keys.sorted())
                    let hit = editWindow.contentView?.superview?.hitTest(NSPoint(x: p.x, y: editWindow.frame.height - p.y))
                    print("FAIL   hit:", hit.map { String(describing: type(of: $0)) + " " + r($0.frame) } ?? "nothing")
                }
                fflush(stdout)
            }
            print("FAIL now", Date(), "today", today, "days", late.makeUpDays(readItem).map { "\($0)" } ?? "none",
                  "screen", r0(NSScreen.main?.visibleFrame ?? .zero))
            // What makes the click dead: in this window, then the same steps one by one.
            var line = 10
            func say(_ parts: Any...) { line += 1; print("FAIL SCAN", line, parts.map { "\($0)" }.joined(separator: " ")); fflush(stdout) }
            func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
            @MainActor func size(_ w: NSWindow) -> String {
                let s = w.contentView.map(all)?.compactMap { $0 as? NSScrollView }.max { $0.frame.height < $1.frame.height }
                return "scroll \(Int(s?.frame.height ?? -1)) document \(Int(s?.documentView?.frame.height ?? -1)) offset \(Int(s?.contentView.bounds.minY ?? -1))"
            }
            /// Whether pressing the day (at a part of its cell) closes the calendar.
            @MainActor func answers(_ w: NSWindow, _ day: LocalDay, at part: CGPoint = CGPoint(x: 0.5, y: 0.5)) async throws -> Bool {
                guard let r = DebugFrames.frames["calendarDay:\(day)"] else { return false }
                try await press(w, at: NSPoint(x: r.minX + r.width * part.x, y: w.frame.height - r.minY - r.height * part.y))
                return DebugFrames.frames["calendarDay:\(day)"] == nil
            }
            say("this window", size(editWindow))
            for part in [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.5, y: 0.9), CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.9, y: 0.5)] {
                let ok = try await answers(editWindow, before, at: part)
                say("this window", before, part, ok)
                if ok { break }
            }
            try await press(editWindow, "makeUpDay")
            say("closed by its button", DebugFrames.frames["calendarDay:\(before)"] == nil)
            if DebugFrames.frames["calendarDay:\(before)"] == nil { try await press(editWindow, "makeUpDay") }
            for d in [before, yesterday, before.adding(days: -1)] {
                let ok = try await answers(editWindow, d)
                say("this window, reopened", d, ok, size(editWindow))
                if ok { break }
            }
            for variant in ["ticks there before", "ticks added in the window", "ticks there, Total reached and raised", "ticks there, Total raised only"] {
                for back in [5, 2] {
                    past.by = -30 * 86_400
                    let old = try older.addItem(NewItem(title: "Old", shape: .goal(target: 30))).id
                    past.by = 0
                    if variant != "ticks added in the window" {
                        _ = late.makeUp(old, day: yesterday, amount: 1); _ = late.makeUp(old, day: yesterday, amount: 4)
                    }
                    late.refresh()
                    guard let oldItem = try older.item(id: old) else { exit(1) }
                    let w = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 340, height: 700),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                    w.contentView = NSHostingView(rootView: EditView(model: late, item: oldItem, done: {})
                        .frame(width: 340, height: 700, alignment: .top))
                    try await focus(w)
                    try await Task.sleep(for: .milliseconds(500))
                    if variant == "ticks added in the window" {
                        for _ in 0..<2 { try await press(w, "makeUpAdd:\(yesterday)") }
                    }
                    if variant.contains("reached") { try await typeTotal(5, in: w) }
                    if variant.contains("raised") { try await typeTotal(6, in: w) }
                    try await press(w, "makeUpDay")
                    let sizes = size(w), day = today.adding(days: -back)
                    say(variant, day, try await answers(w, day), sizes)
                    w.orderOut(nil)
                }
            }
            report("another day in Edit shows that day's entries",
                   first.first.map { DebugFrames.frames["makeUpRemove:\($0.id)"] == nil } == true
                   && DebugFrames.frames["makeUpAmount:\(before)"] != nil)
            editWindow.orderOut(nil)
            /// A fresh Edit for the goal, as saved now.
            @MainActor func openEdit() async throws -> NSWindow {
                guard let now = try older.item(id: read) else { report("the goal is there", false); exit(1) }
                let w = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 340, height: 700),
                                 styleMask: [.titled], backing: .buffered, defer: false)
                w.contentView = NSHostingView(rootView: EditView(model: late, item: now, done: { saves += 1 })
                    .frame(width: 340, height: 700, alignment: .top))
                try await focus(w)
                try await Task.sleep(for: .milliseconds(600))
                return w
            }
            // GPT review #4: ticked for the timeline, then a Total reached as typed: Save
            // keeps the Total and places nothing, instead of saving half and refusing.
            let reached = late.row(read)?.progressAmount ?? 0
            let first4 = try await openEdit()
            let savesAt4 = saves
            try await press(first4, "onTimeline")                                 // ticked
            try await typeTotal(reached, in: first4)
            try await press(first4, "editSave")
            let savedTotal = try older.item(id: read)?.progress.target
            report("ticked, then a Total reached: Save keeps the Total and places nothing",
                   saves == savesAt4 + 1 && late.openBlock(read) == nil && savedTotal == reached)
            first4.orderOut(nil)
            guard let readNow = try older.item(id: read),
                  late.edit(read, ItemEdit(title: readNow.title, url: readNow.url, target: reached + 1)) else {
                report("the Total is raised again", false); exit(1)
            }
            // On the timeline, unticked, then a Total reached as typed: Save still takes
            // the block off (Gemini review: the hidden choice kept it).
            let quarter = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 900).rounded(.down) * 900)
            let placed = late.place(read, at: quarter)
            let second = try await openEdit()
            let savesBefore = saves
            try await press(second, "onTimeline")                                 // unticked
            try await typeTotal(late.row(read)?.progressAmount ?? 0, in: second)
            let hidden = DebugFrames.frames["onTimeline"] == nil
            try await press(second, "editSave")
            report("unticked, then a Total reached: Save takes the block off",
                   placed && hidden && saves == savesBefore + 1 && late.openBlock(read) == nil)
            second.orderOut(nil)
                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("make-up test failed:", error)
                exit(1)
            }
        }
    }
}

/// The clock of the make-up checks: items made days ago, then now.
private final class HarnessClock: Clock, @unchecked Sendable {
    var by: TimeInterval = -3 * 86_400
    func now() -> Date { Date().addingTimeInterval(by) }
}
#endif
