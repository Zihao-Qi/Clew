#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_DARUMA_TEST=1`: Settings › History › Daruma (SPEC "Daruma", 2026-12-10) in an
    /// off-screen window: nothing earned says where Daruma come from; earned ones show the
    /// newest first under their earned years; an undone tick takes one away when the pane reads
    /// again; About credits every word. In-memory data.
    /// `CLEW_DARUMA_RENDER=1` also prints the real History pane as PNG, for a visual review.
    static func startDarumaTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            do {
                let clock = DarumaClock()
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let model = AppModel(clew: clew, notify: false)
                model.refresh()

                let reads = DarumaReads()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 520, height: 600),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: DarumaTestPane(model: model, reads: reads)
                    .frame(width: 520, height: 600, alignment: .top))
                window.orderFront(nil)
                @MainActor func frame(_ key: String) -> CGRect? { DebugFrames.frames[key] }
                /// Waits up to 3 s for the pane to show it.
                @MainActor func waitFor(_ ok: () -> Bool) async throws {
                    for _ in 0..<30 where !ok() { try await Task.sleep(for: .milliseconds(100)) }
                }
                try await waitFor { frame("darumaEmpty") != nil }
                report("nothing earned yet says where Daruma come from", frame("darumaEmpty") != nil)

                @MainActor func year(_ n: Int) -> String {
                    "darumaYear:\(n.formatted(.number.grouping(.never)))"
                }
                @MainActor func under(_ n: Int, _ ids: [String], before older: Int? = nil) -> Bool {
                    guard let heading = frame(year(n)) else { return false }
                    let bottom = older.flatMap { frame(year($0))?.minY } ?? .infinity
                    return ids.allSatisfy { id in
                        guard let cell = frame("daruma:\(id)") else { return false }
                        return heading.maxY <= cell.minY && cell.maxY <= bottom
                    }
                }
                // First done and a goal reached in 2024. No milestones in 2025.
                let read = try clew.addItem(NewItem(title: "Read 2 books", shape: .goal(target: 1))).id
                _ = try clew.checkIn(itemId: read)
                model.refresh()
                reads.count += 1
                let ten = "done.10", one = "done.1", roundOne = "goal.round.\(read.uuidString).first"
                @MainActor func singleYear() -> Bool {
                    frame("daruma:\(one)") != nil && frame("daruma:\(roundOne)") != nil
                        && !DebugFrames.frames.keys.contains { $0.hasPrefix("darumaYear:") }
                }
                try await waitFor { frame("daruma:\(roundOne)") != nil }
                report("a single year shows the dolls without a year heading", singleYear())

                // Round 2 and the tenth done, on different days in 2026.
                clock.day = LocalDay(string: "2026-12-30")!
                try clew.startNextRound(itemId: read)
                let secondRoundTick = try clew.checkIn(itemId: read)
                clock.day = LocalDay(string: "2026-12-31")!
                var ticks: [CheckIn] = []
                for n in 1...8 {
                    ticks.append(try clew.checkIn(itemId: try clew.addItem(NewItem(title: "Task \(n)", shape: .today)).id))
                }
                model.refresh()
                reads.count += 1
                let roundTwo = try clew.darumaShelf().first { if case .goalRound(_, .some) = $0.kind { true } else { false } }?.id ?? "?"
                try await waitFor { frame("daruma:\(ten)") != nil }
                @MainActor func order(_ keys: [String]) -> Bool {
                    let frames = keys.compactMap { frame("daruma:\($0)") }
                    guard frames.count == keys.count else { return false }
                    return zip(frames, frames.dropFirst()).allSatisfy { a, b in
                        a.minY < b.minY - 1 || (abs(a.minY - b.minY) <= 1 && a.minX < b.minX)
                    }
                }
                report("earned Daruma show the newest first", frame("darumaEmpty") == nil && order([ten, roundTwo, one, roundOne]))
                report("each earned year starts a new row, newest year first, skipping the empty year",
                       under(2026, [ten, roundTwo], before: 2024) && under(2024, [one, roundOne]) && frame(year(2025)) == nil)
                report("every Daruma's image is in the app, and each one shown has it",
                       DarumaArt.all.allSatisfy { NSImage(named: $0.asset) != nil } && NSImage(named: "Daruma/goal-round-begun") != nil
                           && [ten, roundTwo, one, roundOne].allSatisfy { frame("darumaImage:\($0)") != nil })

                // The CLEW_DARUMA_RENDER run renders and stops.
                if ProcessInfo.processInfo.environment["CLEW_DARUMA_RENDER"] != nil {
                    try await renderDaruma(model)
                    exit(0)
                }
                // Open the actual shelf button, not a separately constructed card.
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                try await waitFor { window.isKeyWindow && NSApp.isActive }
                if let cell = frame("daruma:\(ten)") {
                    let point = NSPoint(x: cell.midX, y: window.frame.height - cell.midY)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: type == .leftMouseDown ? 1 : 2, clickCount: 1,
                                                           pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                        if type == .leftMouseDown { try await Task.sleep(for: .milliseconds(120)) }
                    }
                }
                let source = "https://images.metmuseum.org/CRDImages/as/original/DP-18548-003.jpg"
                let noon = ticks.last!.localDay.instant(at: TimeOfDay(hour: 12, minute: 0)!, in: .current, rolloverHour: 0)
                var fullDate = Date.FormatStyle.dateTime.month(.abbreviated).day().year()
                fullDate.calendar = Calendar(identifier: .gregorian)
                let date = noon.formatted(fullDate)
                try await waitFor { frame("darumaTitle:10 done") != nil }
                /// A popover window on screen, as a person would see it (not SwiftUI's own frames).
                @MainActor func popoverShown() -> Bool {
                    NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
                }
                report("clicking the tenth opens its card with the full date and enlarged doll",
                       popoverShown() && frame("darumaCard") != nil && frame("darumaTitle:10 done") != nil && frame("darumaDate:\(date)") != nil
                           && (frame("darumaPortrait:Daruma/done-10")?.width ?? 0) > 64)
                report("the card explains the character and links to its actual scan",
                       frame("darumaMeaning:十:Ten") != nil && frame("darumaSource:\(source)") != nil)

                // An eleventh tick tomorrow, then undo an earlier one: the same
                // milestone now falls on a different day while its card is open.
                clock.day = LocalDay(string: "2027-01-01")!
                let next = try clew.checkIn(itemId: try clew.addItem(NewItem(title: "Task 9", shape: .today)).id)
                try clew.voidCheckIn(id: ticks[0].id, reason: "undo")
                model.refresh()
                reads.count += 1
                let moved = next.localDay.instant(at: TimeOfDay(hour: 12, minute: 0)!, in: .current, rolloverHour: 0)
                let newDate = moved.formatted(fullDate)
                try await waitFor { frame("darumaDate:\(newDate)") != nil }
                report("an open card follows its corrected day", frame("darumaDate:\(newDate)") != nil
                       && frame("darumaDate:\(date)") == nil && frame("darumaTitle:10 done") != nil)

                report("a corrected day moves the doll across New Year while its card stays open",
                       under(2027, [ten], before: 2026) && under(2026, [roundTwo], before: 2024)
                           && under(2024, [one, roundOne]) && frame("darumaCard") != nil)

                // A tick undone: the tenth done goes when the pane reads again.
                try clew.voidCheckIn(id: next.id, reason: "undo")
                model.refresh()
                try await waitFor { frame("daruma:\(ten)") == nil }
                report("an undone tick takes its Daruma away", frame("daruma:\(ten)") == nil && frame("daruma:\(one)") != nil)

                report("withdrawing a year's last doll removes only that heading",
                       frame(year(2027)) == nil && under(2026, [roundTwo], before: 2024) && under(2024, [one, roundOne]))
                // Its contents go at once; the popover window gets 10 s to close, since CI's slow
                // Macs took longer than 3 s (2026-12-12). The line says which part failed.
                @MainActor func cardEmpty() -> Bool { !DebugFrames.frames.keys.contains { $0.hasPrefix("darumaTitle:") } }
                try await waitFor { cardEmpty() }
                let emptied = cardEmpty()
                for _ in 0..<100 where popoverShown() { try await Task.sleep(for: .milliseconds(100)) }
                let closed = !popoverShown()
                report("a withdrawn Daruma leaves no open card (contents gone \(emptied), popover closed \(closed))",
                       emptied && closed)

                // Only 2024 remains, even though today is in 2027.
                try clew.voidCheckIn(id: secondRoundTick.id, reason: "undo")
                model.refresh()
                reads.count += 1
                try await waitFor { frame("daruma:\(roundTwo)") == nil && singleYear() }
                report("returning to a single past year removes both headings",
                       frame("daruma:\(roundTwo)") == nil && singleYear())

                let milestones: [(Daruma.Kind, String, String)] = [
                    (.done(500), "Daruma/done-500", "登 · 俞和《篆隸千文》"),
                    (.done(5000), "Daruma/done-5000", "遠 · 康熙《御書千字文》"),
                    (.habitDays(habit: read, days: 7), "Daruma/habit-7", "起 · 祝允明《千字文》"),
                    (.habitDays(habit: read, days: 100), "Daruma/habit-100", "常 · 文彭《千文》"),
                    (.daysAllDone(100), "Daruma/days-all-done-100", "和 · 董其昌《楷書千文》"),
                    (.daysAllDone(365), "Daruma/days-all-done-365", "歲 · 王寵《千字文》"),
                    (.goalRounds(50), "Daruma/goal-rounds-50", "達 · 邊武《千文》"),
                    (.goalRounds(100), "Daruma/goal-rounds-100", "功 · 張照《千字文》"),
                ]
                report("each new milestone selects its own image and calligraphy", milestones.allSatisfy { kind, asset, credit in
                    guard let art = DarumaArt.of(kind) else { return false }
                    return art.asset == asset && art.credit == credit
                })

                // About credits every word.
                window.contentView = NSHostingView(rootView: Form { DarumaCredits() }.formStyle(.grouped)
                    .frame(width: 520, height: 1200, alignment: .top))
                // Written out here, so a credit changed or lost in the app shows.
                let credits = ["初 · 智永《真草千字文》", "十 · 黃庭堅《廉頗藺相如列傳》", "百 · 王羲之《集王聖教序》",
                               "千 · 顏真卿《多寶塔碑》", "萬 · 趙孟頫《前後赤壁賦》", "成 · 文徵明《四體千字文》",
                               "恆 · 柳公權《金剛經》", "年 · 蘇軾《黃州寒食詩帖》", "福 · 米芾《行書三札卷》", "滿 · 懷素《自敘帖》"]
                    + milestones.map { $0.2 }
                try await waitFor { frame("darumaCredit:\(credits.last!)") != nil }
                report("About credits each word's master and work", credits.allSatisfy { frame("darumaCredit:\($0)") != nil })
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("daruma test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_DARUMA_RENDER=1`: History's sections under the month, at the Settings pane's
    /// width (the window is too short to show them without scrolling), and About's credits,
    /// light then dark, printed as PNG for a visual review.
    @MainActor private static func renderDaruma(_ model: AppModel) async throws {
        let w = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 550, height: 900),
                         styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: Form {
            GoalsReachedSection(model: model, reads: 0)
            DarumaShelfSection(model: model, reads: 0)
            DarumaCredits()
        }.formStyle(.grouped).frame(width: 550, height: 900, alignment: .top))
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
                print("PNG daruma-history-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                fflush(stdout)
            }
        }
        w.orderOut(nil)
    }
}

/// Settings' "read the pane again", from the check.
@MainActor @Observable private final class DarumaReads { var count = 0 }

private struct DarumaTestPane: View {
    let model: AppModel
    let reads: DarumaReads
    var body: some View {
        Form { DarumaShelfSection(model: model, reads: reads.count) }.formStyle(.grouped)
    }
}

/// Local noon keeps the year boundaries independent of the Mac's time zone and test run date.
private final class DarumaClock: Clock, @unchecked Sendable {
    var day = LocalDay(string: "2024-12-31")!
    func now() -> Date { day.instant(at: TimeOfDay(hour: 12, minute: 0)!, in: .current, rolloverHour: 0) }
}
#endif
