#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_FEELING_TEST=1`: "How did today feel?" (SPEC, *user* 2026-12-13) in the real
    /// list, with real clicks and keys in an off-screen window: the Reflect button sits right
    /// after Next (after Note without it); it opens and closes the panel, one panel at a time with What next?;
    /// the keys are off while it shows; a face sets the level and again clears it; Today's
    /// best? stars, moves and unstars; Esc, the menu closing and the rollover close it; a
    /// click after the day ended writes nothing; the evening dot waits for a first answer,
    /// comes at its hour with the menu open, and opening the panel clears it; History draws
    /// the faces. In-memory data; the clock starts at 12:05 and is moved.
    static func startFeelingTest() {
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
                let clock = MiddayClock()
                let store = try SQLiteStore.inMemory()
                let clew = Clew(store: store, clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setTimelineShown(false)
                let talk = try clew.addItem(NewItem(title: "Talk", shape: .today, priority: true)).id
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
                let read = try clew.addItem(NewItem(title: "Read", shape: .today)).id
                let milk = try clew.addItem(NewItem(title: "Buy milk", shape: .today)).id
                let tidy = try clew.addItem(NewItem(title: "Tidy", shape: .today)).id
                // A long title, to see it truncate.
                let letter = try clew.addItem(NewItem(title: "Write the quarterly letter to everyone about the plan for next year",
                                                      shape: .today)).id
                for id in [letter, talk, walk, read] { _ = try clew.checkIn(itemId: id) }
                let first = clew.currentDay()
                // A fresh start each run: the evening the panel was opened in is kept there.
                UserDefaults().removePersistentDomain(forName: "clew-feeling-test")
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-feeling-test")!
                // The window's own height: the list makes room for the panel within it.
                TodayListView.screenHeightForChecks = 600
                let model = AppModel(clew: clew, notify: false)
                model.refresh()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 600),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: FeelingListHarness(model: model)
                    .frame(width: 340, height: 600, alignment: .top))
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
                @MainActor func click(_ key: String) async throws {
                    try await focus()
                    guard let f = frame(key) else { return report("found \(key)", false) }
                    let p = NSPoint(x: f.midX, y: f.midY)
                    let start = ProcessInfo.processInfo.systemUptime
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: start + Double(i) * 0.03,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseUp ? 0 : 1)!,
                                        atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(450))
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
                    try await Task.sleep(for: .milliseconds(300))
                }
                @MainActor func settle() async throws {
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(400))
                }
                func stored(_ day: LocalDay) throws -> DayReflection? {
                    try store.read { try $0.dayReflections(from: day, through: day).first }
                }
                let panelOpen = { frame("feelingPanel") != nil }
                let dot = { frame("feelingDot") != nil }
                /// Exactly `hour`:`minute`:`second` on the calendar day `days` after the first, by
                /// Clew's clock (which then runs on as time does).
                @MainActor func setClock(days: Int, _ hour: Int, _ minute: Int = 5, second: Int = 0) {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = .current
                    let start = calendar.date(from: DateComponents(year: first.year, month: first.month, day: first.day))!
                    let day = calendar.date(byAdding: .day, value: days, to: start)!
                    let target = calendar.date(bySettingHour: hour, minute: minute, second: second, of: day)!
                    clock.shift = 0
                    clock.shift = target.timeIntervalSince(clock.now())
                }

                // The button: right after Next (user), a bar gap (16 pt) away.
                /// `b` starts just right of `a`: one bar gap, give or take.
                func justAfter(_ a: NSRect?, _ b: NSRect?) -> Bool {
                    guard let a, let b else { return false }
                    return b.minX > a.maxX && b.minX - a.maxX < 24
                }
                let button = frame("feelingButton")
                report("the Reflect button sits right after Next (button \(button.map { "\($0)" } ?? "none"))",
                       justAfter(frame("whatNextButton"), button))
                report("no evening dot before the first answer, even at 9 PM",
                       { setClock(days: 0, 21); model.refresh(); return !dot() && model.feeling?.level == nil }())
                setClock(days: 0, 12)
                try await settle()

                try await click("feelingButton")
                report("the button opens the panel", panelOpen() && model.feelingOpen)
                try await key(String(UnicodeScalar(0xF701)!), 125)
                report("the keys are off while it shows", !DebugFrames.frames.keys.contains { $0.hasPrefix("keyRow:") })
                try await click("whatNextButton")
                report("What next? opening closes it (one panel at a time)", !panelOpen() && model.whatNext.isOpen)
                try await click("feelingButton")
                report("… and it opening closes What next?'s", panelOpen() && !model.whatNext.isOpen)
                try await click("feelingButton")
                report("the button again closes it", !panelOpen())

                // Next's two lengths, by their buttons (user, 2027-01-01).
                for (button, minutes) in [("whatNextFocus", 30), ("whatNextFocusShort", 15)] {
                    try await click("whatNextButton")
                    try await click(button)
                    report("Next's \(minutes) min button starts \(minutes) minutes (\(model.focus.map { "\($0.length / 60)" } ?? "none"))",
                           model.focus?.length == TimeInterval(minutes * 60) && !model.whatNext.isOpen)
                    model.stopFocus()
                    try await settle()
                }

                try await click("feelingButton")
                report("Today's best? waits for a level", frame("feelingBest:\(walk)") == nil)
                let question = "feelingCaption:" + String(localized: "How did today feel?")
                report("the caption asks the question", frame(question) != nil)
                try await click("feelingFace:4")
                report("a face sets today's level", try stored(first)?.level == 4 && model.feeling?.level == 4)
                // Never a face's name (user, 2026-12-15): it flickered as the mouse crossed the gaps.
                report("… and the caption still asks, naming no face", frame(question) != nil)
                report("… and Today's best? shows what was done today, the priority first",
                       { () -> Bool in
                           guard let t = frame("feelingBest:\(talk)"), let w = frame("feelingBest:\(walk)"),
                                 frame("feelingBest:\(read)") != nil else { return false }
                           return frame("feelingBest:\(milk)") == nil && (t.minY > w.minY || t.minX < w.minX)
                       }())
                try await click("feelingBest:\(walk)")
                report("an item clicked is today's best", try stored(first)?.bestItemId == walk)
                try await click("feelingBest:\(read)")
                report("another moves the star", try stored(first)?.bestItemId == read)
                try await click("feelingBest:\(read)")
                report("the starred one clicked unstars it", try stored(first)?.bestItemId == nil)
                try await click("feelingBest:\(walk)")
                try await click("feelingFace:4")
                report("the marked face clicked again clears the level and keeps the best, hidden",
                       try stored(first).map { $0.level == nil && $0.bestItemId == walk } == true
                       && frame("feelingBest:\(walk)") == nil && panelOpen())
                try await click("feelingFace:2")
                report("another face: the level, and the best is back", model.feeling?.level == 2 && model.feeling?.best == walk)

                // A few words (SPEC, *user* 2026-12-15): typed keys, saved as typed with no
                // Save button; Return a new line; closing keeps what was just typed.
                func diary() throws -> String? { try store.read { try $0.dayDiaries(from: first, through: first).first?.text } }
                report("the diary box shows under the faces, empty", frame("feelingDiary") != nil && model.diaryText.isEmpty)
                try await click("feelingDiary")
                for c in "Rain" { try await key(String(c), 0) }
                try await key("\r", 36)
                for c in "Sun" { try await key(String(c), 0) }
                for _ in 0..<20 where try diary() != "Rain\nSun" { try await Task.sleep(for: .milliseconds(100)) }
                report("typing saves it; Return makes a new line, the panel stays (\(String(reflecting: try diary())))",
                       try diary() == "Rain\nSun" && panelOpen())
                report("… and the level is untouched", try stored(first)?.level == 2)
                try await capture(window, "panel")
                try await key("!", 0)          // and Esc at once, before it would save by itself
                try await key("\u{1b}", 53)
                report("Esc closes it, keeping what was just typed (\(String(reflecting: try diary())))",
                       try !panelOpen() && diary() == "Rain\nSun!")
                try await click("feelingButton")
                report("opened again, the box shows it", model.diaryText == "Rain\nSun!")
                // Closed and opened again before any refresh: the words just saved, not older.
                model.editDiary("Rain\nSun!?")
                model.toggleFeeling()
                model.toggleFeeling()
                report("closed and opened at once, it shows what was just typed (\(String(reflecting: model.diaryText)))",
                       try panelOpen() && model.diaryText == "Rain\nSun!?" && diary() == "Rain\nSun!?")
                model.editDiary(String(repeating: "a", count: 950))
                for _ in 0..<20 where frame("feelingDiaryCount") == nil { try await Task.sleep(for: .milliseconds(100)) }
                report("near 1,000 characters a count shows", frame("feelingDiaryCount") != nil)
                model.editDiary(String(repeating: "a", count: 1001))
                report("… and no more than 1,000 are taken", model.diaryText.count == 950)
                model.menuClosed()
                try await Task.sleep(for: .milliseconds(300))
                report("the menu closing closes it", !panelOpen())

                // Settings: Off reads back as Off, not 9 PM.
                model.setLookBackInviteHour(nil)
                report("Invite me to look back: Off stays Off", model.lookBackInviteHour == nil)
                model.setLookBackInviteHour(21)

                // Many done: More… shows them all, scrolling past a few rows.
                for n in 1...30 { _ = try clew.checkIn(itemId: try clew.addItem(NewItem(title: "Done \(n)", shape: .today)).id) }
                try await settle()
                try await click("feelingButton")
                report("more than 6: More… shows", frame("feelingMore") != nil)
                try await click("feelingMore")
                try await capture(window, "more")
                // 330 before the diary; its box, full (6 lines, the 950 characters above), adds about 65.
                report("… and all of them scroll, the panel short enough to fit (\(frame("feelingPanel").map { "\($0.height)" } ?? "none"))",
                       frame("feelingScroll") != nil && (frame("feelingPanel")?.height ?? 999) < 410)
                try await key("\u{1b}", 53)

                // Without Next, it sits right after Note.
                _ = try clew.checkIn(itemId: milk)
                _ = try clew.checkIn(itemId: tidy)
                try await settle()
                report("without Next it sits right after Note (\(frame("feelingButton").map { "\($0.minX)" } ?? "none"))",
                       frame("whatNextButton") == nil && justAfter(frame("noteButton"), frame("feelingButton")))

                // The evening dot, the next day: something done, no answer.
                setClock(days: 1, 12)
                _ = try clew.checkIn(itemId: walk)
                try await settle()
                report("no dot before its hour", !dot())
                setClock(days: 1, 20, 59, second: 58)
                try await settle()
                try await Task.sleep(for: .seconds(3))
                report("the dot comes at 9 PM with the menu open", dot())
                try await capture(window, "dot")
                try await click("feelingButton")
                report("opening the panel clears it", !dot() && panelOpen())
                try await click("feelingButton")
                try await settle()
                report("… for the evening", !dot())

                // Open when the hour comes: no dot, then or after.
                setClock(days: 2, 12)
                _ = try clew.checkIn(itemId: walk)
                try await settle()
                setClock(days: 2, 20, 59, second: 58)
                try await settle()
                try await click("feelingButton")
                try await Task.sleep(for: .seconds(3))
                report("with the panel open when the hour comes, no dot", panelOpen() && !dot())
                try await click("feelingButton")
                try await settle()
                report("… nor after it closes", !dot())

                // The rollover closes it; a click in a panel opened before it writes nothing.
                setClock(days: 3, 3, 59)
                try await settle()
                try await click("feelingButton")
                setClock(days: 3, 4, 1)
                try await settle()
                report("the rollover closes it", !panelOpen() && !model.feelingOpen)
                setClock(days: 4, 3, 59)
                try await settle()
                try await click("feelingButton")
                setClock(days: 4, 4, 1)
                try await click("feelingFace:5")
                report("a face clicked after the day ended changes nothing and closes the panel",
                       try stored(first.adding(days: 3)) == nil && stored(first.adding(days: 4)) == nil && !panelOpen())

                // History, on its own data with a fixed clock in mid-December, so the days
                // shown never span two months: the 13th a face and no ring, the 14th all
                // done with a face (the closed ring), the 15th part done with one, the 16th
                // (today) not answered until the menu answers it while History shows.
                let hClock = HistoryClock()
                hClock.set(day: 14)        // before the model, which records the day it starts on
                let hStore = try SQLiteStore.inMemory()
                let hClew = Clew(store: hStore, clock: hClock, zones: SystemTimeZone())
                try hClew.closeCalendarPrompt()
                try hClew.setTimelineShown(false)
                func dec(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 12, day: d)! }
                let hModel = AppModel(clew: hClew, notify: false)
                hClock.set(day: 14)
                _ = try hClew.checkIn(itemId: try hClew.addItem(NewItem(title: "A", shape: .today)).id)
                hModel.refresh()
                try hClew.setFeeling(5, on: dec(14))
                hClock.set(day: 15)
                _ = try hClew.checkIn(itemId: try hClew.addItem(NewItem(title: "B", shape: .today)).id)
                _ = try hClew.addItem(NewItem(title: "C", shape: .today))
                hModel.refresh()
                try hClew.setFeeling(3, on: dec(15))
                hClock.set(day: 16)
                _ = try hClew.checkIn(itemId: try hClew.addItem(NewItem(title: "D", shape: .today)).id)
                try hClew.setDiary("Snow all day.\nTea.", on: dec(16))
                try hStore.write { try $0.save(DayReflection(day: dec(13), level: 2, bestItemId: nil, updatedAt: hClock.now())) }
                hModel.refresh()
                let hostWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 520, height: 700),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                hostWindow.contentView = NSHostingView(rootView: Form {
                    Section { DaysSection(model: hModel, reads: 0) }
                }.formStyle(.grouped).frame(width: 520, height: 700))
                hostWindow.orderFront(nil)
                for _ in 0..<30 where DebugFrames.frames["daysFace:\(dec(15))"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                var f = DebugFrames.frames
                report("History draws an all-done day with a face as the closed ring with the face inside",
                       f["daysClosedRing:\(dec(14))"] != nil)
                report("… a part-done day's face inside its ring",
                       f["daysFace:\(dec(15))"] != nil && f["daysClosedRing:\(dec(15))"] == nil && f["daysFaceOnly:\(dec(15))"] == nil)
                report("… a day with a face but no ring as the face", f["daysFaceOnly:\(dec(13))"] != nil)
                report("… and today, not answered, without one", f["daysFace:\(dec(16))"] == nil)
                report("the selected day shows its few words", f["daysDiary:\(dec(16))"] != nil)
                try await capture(hostWindow, "history")
                hModel.toggleFeeling()
                hModel.pickFeeling(4)
                for _ in 0..<20 where DebugFrames.frames["daysFace:\(dec(16))"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                f = DebugFrames.frames
                report("a face given in the menu shows in History at once", f["daysFace:\(dec(16))"] != nil)
                hostWindow.orderOut(nil)

                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("feeling test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_FEELING_RENDER=1`: the window as shown, light then dark, printed as PNG for a
    /// visual review.
    @MainActor private static func capture(_ w: NSWindow, _ name: String) async throws {
        guard ProcessInfo.processInfo.environment["CLEW_FEELING_RENDER"] != nil, let v = w.contentView else { return }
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

    /// The real list; any other screen comes straight back.
    private struct FeelingListHarness: View {
        let model: AppModel
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in if now != .list { screen = .list } }
        }
    }
}
/// The History part's clock: 09:00 on a chosen day of December 2026, standing still.
private final class HistoryClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date()
    func set(day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        lock.withLock { date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 9))! }
    }
    func now() -> Date { lock.withLock { date } }
}
#endif
