#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_DARUMA_TEST=1`: Settings › History › Daruma (SPEC "Daruma", 2026-12-10) in an
    /// off-screen window: nothing earned says where Daruma come from; earned ones show the
    /// newest first, each with its image; an undone tick takes one away when the pane reads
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

                // Two days ago: the first done and a goal reached; yesterday the goal again
                // (round 2); today the tenth done.
                clock.by = -2 * 86_400
                let read = try clew.addItem(NewItem(title: "Read 2 books", shape: .goal(target: 1))).id
                _ = try clew.checkIn(itemId: read)
                clock.by = -86_400
                try clew.startNextRound(itemId: read)
                _ = try clew.checkIn(itemId: read)
                clock.by = 0
                var ticks: [CheckIn] = []
                for n in 1...8 {
                    ticks.append(try clew.checkIn(itemId: try clew.addItem(NewItem(title: "Task \(n)", shape: .today)).id))
                }
                model.refresh()
                reads.count += 1
                let ten = "done.10", one = "done.1", roundOne = "goal.round.\(read.uuidString).first"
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
                report("every Daruma's image is in the app, and each one shown has it",
                       DarumaArt.all.allSatisfy { NSImage(named: $0.asset) != nil } && NSImage(named: "Daruma/goal-round-begun") != nil
                           && [ten, roundTwo, one, roundOne].allSatisfy { frame("darumaImage:\($0)") != nil })

                // The CLEW_DARUMA_RENDER run renders and stops.
                if ProcessInfo.processInfo.environment["CLEW_DARUMA_RENDER"] != nil {
                    try await renderDaruma(model)
                    exit(0)
                }
                // A tick undone: the tenth done goes when the pane reads again.
                try clew.voidCheckIn(id: ticks[0].id, reason: "undo")
                model.refresh()
                try await waitFor { frame("daruma:\(ten)") == nil }
                report("an undone tick takes its Daruma away", frame("daruma:\(ten)") == nil && frame("daruma:\(one)") != nil)

                // About credits every word.
                window.contentView = NSHostingView(rootView: Form { DarumaCredits() }.formStyle(.grouped)
                    .frame(width: 520, height: 600, alignment: .top))
                // Written out here, so a credit changed or lost in the app shows.
                let credits = ["初心 · 智永《真草千字文》", "起步 · 黃庭堅《千字文》", "百 · 王羲之《集王聖教序》",
                               "千 · 顏真卿《多寶塔碑》", "萬 · 趙孟頫《前後赤壁賦》", "達成 · 文徵明《四體千字文》",
                               "恆心 · 柳公權《金剛經》", "年 · 蘇軾《黃州寒食詩帖》", "福 · 米芾《行書三札卷》", "滿堂 · 懷素《自敘帖》"]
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

/// The clock of the Daruma check: days ago, then now.
private final class DarumaClock: Clock, @unchecked Sendable {
    var by: TimeInterval = 0
    func now() -> Date { Date().addingTimeInterval(by) }
}
#endif
