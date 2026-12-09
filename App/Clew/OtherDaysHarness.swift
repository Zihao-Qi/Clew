#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_OTHERDAYS_TEST=1`: the timeline's other days, step 1 (SPEC "Other days",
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
                clock.by = 0
                let first = try clew.addItem(NewItem(title: "First", shape: .today)).id
                let write = try clew.addItem(NewItem(title: "Write", shape: .today)).id
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-otherdays-test")!
                TodayListView.screenHeightForChecks = 1000
                let model = AppModel(clew: clew, notify: false)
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
                window.contentView = NSHostingView(rootView: OtherDaysListHarness(model: model)
                    .frame(width: 340, height: 760, alignment: .top))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(800))

                var number = 0
                @MainActor func focus() async throws {
                    for _ in 0..<10 {
                        if window.isKeyWindow && NSApp.isActive { return }
                        NSApp.activate(ignoringOtherApps: true)
                        window.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    if !NSApp.isActive { lostFront = true }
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
                    for n in 1...clicks {
                        post(.leftMouseDown, p, clicks: n)
                        try await Task.sleep(for: .milliseconds(30))
                        post(.leftMouseUp, p, clicks: n)
                        try await Task.sleep(for: .milliseconds(60))
                    }
                    try await Task.sleep(for: .milliseconds(400))
                }
                @MainActor func press(_ key: String) async throws {
                    guard let f = frame(key) else { report("found \(key)", false); return }
                    try await click(NSPoint(x: f.midX, y: f.midY))
                }
                @MainActor func drag(from p0: NSPoint, to p1: NSPoint) async throws {
                    try await focus()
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
                if let b = frame("block:\(walked.id)") {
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
                // Nothing is made on its hours.
                var boxed = true
                if let b = frame("block:\(walked.id)") {
                    try await click(NSPoint(x: b.midX, y: b.minY - 150), clicks: 2)
                    boxed = frame("newTaskBox") != nil        // waited: click's own settle
                    for c in "Ghost" { try await key(String(c), 0) }
                    try await key("\r", 36)
                }
                report("a double-click on another day's hours opens no name box and makes nothing",
                       !boxed && !(model.today?.rows ?? []).contains { $0.item.title == "Ghost" }
                       && model.goalsAndLater.allSatisfy { $0.item.title != "Ghost" })
                // A row let go over its hours stays where it was.
                if let circle = frame("circle:\(write)"), let b = frame("block:\(walked.id)") {
                    let from = NSPoint(x: circle.maxX + 80, y: circle.midY)
                    try await drag(from: from, to: NSPoint(x: from.x, y: b.minY - 100))
                }
                report("a row let go over another day's hours stays where it was",
                       model.listRows.map(\.id).filter { $0 == first || $0 == write } == [first, write]
                       && (model.timeline?.blocks.isEmpty ?? false))

                // A swipe moves one day: yesterday → today → tomorrow.
                try await swipe(20)
                report("a swipe (fingers left) shows the next day", shown() == today.day)
                try await press("dayNext")
                report("› shows tomorrow, with its event", shown() == tomorrow && frame("event:dentist") != nil)
                // Tomorrow's event moves, as on today.
                let saved = fake.changes.count
                if let e = frame("event:dentist") {
                    try await drag(from: NSPoint(x: e.midX, y: e.midY),
                                   to: NSPoint(x: e.midX, y: e.midY - 20 * TimelineMetrics.pointsPerMinute))
                }
                report("tomorrow's event moves by a quarter hour",
                       fake.changes.count == saved + 1 && fake.changes.last?.start == dentistStart.addingTimeInterval(900))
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

    private struct OtherDaysListHarness: View {
        let model: AppModel
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in if now != .list { screen = .list } }
        }
    }
}

/// Noon today, give or take whole days.
private final class OtherDaysClock: Clock, @unchecked Sendable {
    private let base = MiddayClock()
    var by: TimeInterval = 0
    func now() -> Date { base.now().addingTimeInterval(by) }
}
#endif
