#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_DAYS_TEST=1`: Settings › History (SPEC 2026-12-07) with real clicks
    /// in an off-screen window: it opens on today's month with today selected, a past day
    /// with a ring shows its tasks, a day without one does nothing, › stops at today's
    /// month and ‹ at the first month with a ring, changing month drops a selection not in
    /// it, and a change on Today keeps the month and the selection. In-memory data, its
    /// own check (user, 2026-12-02: a change here runs only this).
    static func startDaysTest() {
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
                // Thirty-five days ago (always an earlier month): a priority done and a
                // task not; yesterday: one task; today: a habit.
                let clock = DaysClock()
                clock.by = -35 * 86_400
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let model = AppModel(clew: clew, notify: false)
                let plan = try clew.addItem(NewItem(title: "Plan the trip", shape: .today, priority: true)).id
                _ = try clew.addItem(NewItem(title: "Call the bank", shape: .today)).id
                _ = try clew.checkIn(itemId: plan)
                model.refresh()
                let first = clew.currentDay()
                clock.by = -86_400
                _ = try clew.addItem(NewItem(title: "Read 30 pages", shape: .today))
                model.refresh()
                let yesterday = clew.currentDay()
                clock.by = 0
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
                model.refresh()
                let today = clew.currentDay()

                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 520, height: 700),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: Form {
                    Section { DaysSection(model: model, reads: 0) } header: { Text(verbatim: "Days") }
                }
                .formStyle(.grouped)
                .frame(width: 520, height: 700, alignment: .top))
                try await focus(window)
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 600))

                @MainActor func press(_ key: String) async throws {
                    guard let r = DebugFrames.frames[key] else { report("found \(key)", false); return }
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
                /// The day shown under the grid, if any.
                @MainActor func shown() -> [String] {
                    DebugFrames.frames.keys.filter { $0.hasPrefix("daysDetail:") }.sorted()
                }
                @MainActor func showsMonth(of day: LocalDay) -> Bool { DebugFrames.frames["daysCell:\(day)"] != nil }

                report("it opens on today's month with today selected",
                       showsMonth(of: today) && shown() == ["daysDetail:\(today)"])
                try await capture(window, "days-today")
                if yesterday.month != today.month { try await press("daysPrev") }
                try await press("daysCell:\(yesterday)")
                report("a past day with a ring shows its tasks", shown() == ["daysDetail:\(yesterday)"])
                try await press("daysCell:\(yesterday)")
                report("clicking it again keeps it", shown() == ["daysDetail:\(yesterday)"])
                let ringless = yesterday.adding(days: -1)
                if ringless.month == yesterday.month {
                    try await press("daysCell:\(ringless)")
                    report("a day without a ring does nothing", shown() == ["daysDetail:\(yesterday)"])
                }
                if yesterday.month != today.month { try await press("daysNext") }
                try await press("daysNext")
                report("› stops at today's month", showsMonth(of: today))
                for _ in 0..<3 where !showsMonth(of: first) { try await press("daysPrev") }
                report("‹ reaches the first month with a ring, and the selection there is gone",
                       showsMonth(of: first) && shown().isEmpty)
                try await press("daysPrev")
                report("‹ stops at the first month with a ring", showsMonth(of: first))
                try await press("daysCell:\(first)")
                report("its day shows its tasks", shown() == ["daysDetail:\(first)"])
                try await capture(window, "days-past")
                // A tick in the menu changes Today: the section reads again, keeping both.
                _ = try clew.checkIn(itemId: walk)
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                report("a change on Today keeps the month and the selection",
                       showsMonth(of: first) && shown() == ["daysDetail:\(first)"])

                // Goals reached, under the month (SPEC 2026-12-09): a reached goal with
                // Next round; pressed, it is back in Goals & Later and the button goes.
                // Reached yesterday, so hidden from Goals & Later today: the list is the way back.
                clock.by = -86_400
                let goal = try clew.addItem(NewItem(title: "Read 2 books", shape: .goal(target: 2))).id
                _ = try clew.checkIn(itemId: goal)
                _ = try clew.checkIn(itemId: goal)
                clock.by = 0
                model.refresh()
                let hiddenBefore = model.today?.goalsAndLater.contains { $0.id == goal } == false
                window.contentView = NSHostingView(rootView: Form {
                    GoalsReachedSection(model: model, reads: 0)
                }
                .formStyle(.grouped)
                .frame(width: 520, height: 700, alignment: .top))
                for _ in 0..<30 where DebugFrames.frames["goalNextRound:\(goal)"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                report("a goal reached on an earlier day is hidden from the list, and listed here with Next round",
                       hiddenBefore && DebugFrames.frames["goalReached:\(goal)"] != nil
                           && DebugFrames.frames["goalNextRound:\(goal)"] != nil)
                try await press("goalNextRound:\(goal)")
                let back = model.today?.goalsAndLater.first { $0.id == goal }
                report("Next round brings it back to Goals & Later from zero, and the button goes",
                       back.map { !$0.isGoalReached && !$0.isDone } == true && DebugFrames.frames["goalNextRound:\(goal)"] == nil
                           && DebugFrames.frames["goalReached:\(goal)"] != nil)
                // Reached while History stays open: listed without reopening it.
                let run = try clew.addItem(NewItem(title: "Run 1 race", shape: .goal(target: 1))).id
                _ = try clew.checkIn(itemId: run)
                model.refresh()
                for _ in 0..<20 where DebugFrames.frames["goalReached:\(run)"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                report("a goal reached while it shows is listed", DebugFrames.frames["goalReached:\(run)"] != nil)
                // One reached earlier, deleted (on the Board): off the list, though Today is the same.
                clock.by = -86_400
                let row = try clew.addItem(NewItem(title: "Row 1 mile", shape: .goal(target: 1))).id
                _ = try clew.checkIn(itemId: row)
                clock.by = 0
                model.refresh()
                for _ in 0..<20 where DebugFrames.frames["goalReached:\(row)"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                let rowListed = DebugFrames.frames["goalReached:\(row)"] != nil, todayBefore = model.today
                try clew.deleteItem(itemId: row)
                model.refresh()
                for _ in 0..<20 where DebugFrames.frames["goalReached:\(row)"] != nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                report("a goal reached earlier and deleted while it shows is off the list",
                       rowListed && model.today == todayBefore && DebugFrames.frames["goalReached:\(row)"] == nil)

                // The real Settings window on History, for the visual review only.
                if ProcessInfo.processInfo.environment["CLEW_DAYS_RENDER"] != nil {
                    let settings = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 720, height: 520),
                                            styleMask: [.titled], backing: .buffered, defer: false)
                    settings.contentView = NSHostingView(rootView: SettingsView(model: model, pane: .history))
                    try await focus(settings)
                    try await Task.sleep(for: .milliseconds(800))
                    try await capture(settings, "history-pane")
                }
                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("days test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_DAYS_RENDER=1`: the window as shown, light then dark, printed as PNG for a
    /// visual review.
    @MainActor private static func capture(_ w: NSWindow, _ name: String) async throws {
        guard ProcessInfo.processInfo.environment["CLEW_DAYS_RENDER"] != nil, let v = w.contentView else { return }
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
}

/// The clock of the Days check: days ago, then now.
private final class DaysClock: Clock, @unchecked Sendable {
    var by: TimeInterval = 0
    func now() -> Date { Date().addingTimeInterval(by) }
}
#endif
