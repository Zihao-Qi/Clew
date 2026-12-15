#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_TRASH_TEST=1`: Settings › Trash (SPEC 2026-12-08) with real clicks in an
    /// off-screen window: what was deleted in the last 30 days is listed, the newest
    /// first; Restore brings a task back to Today and a note back to Notes, and takes it
    /// off the list; the pane reads again when Settings opens it. In-memory data.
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
                let model = AppModel(clew: clew, notify: false)
                // Deleted 31 days ago (past Trash), 3 days ago, and today.
                clock.by = -40 * 86_400
                let old = try clew.addItem(NewItem(title: "Old receipt", shape: .today)).id
                clock.by = -31 * 86_400
                try clew.deleteItem(itemId: old)
                clock.by = -3 * 86_400
                let flights = try clew.addItem(NewItem(title: "Book flights", shape: .today)).id
                try clew.deleteItem(itemId: flights)
                clock.by = 0
                let charger = try clew.addNote("Pack the charger").id
                try clew.deleteNote(id: charger)
                let walk = try clew.addItem(NewItem(title: "Walk", shape: .habit(.daily))).id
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
