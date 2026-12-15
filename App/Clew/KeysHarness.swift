#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_KEYS_TEST=1`: the keyboard in the menu (SPEC "Keyboard in the menu", *user*
    /// 2026-12-09) in the real list, with real key events in an off-screen window: nothing
    /// is highlighted until an arrow key; ↓/↑ walk Today then Goals & Later and stop at
    /// the ends; Space ticks; → and ← unfold and fold steps; Return opens the details;
    /// Delete deletes the highlighted row and moves on; Esc clears; the menu closing
    /// clears; the keys stay off while a step is typed. In-memory data. The mouse clearing
    /// the highlight, and the hardware Delete key, are checked by hand.
    static func startKeysTest() {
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
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setTimelineShown(false)
                let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
                _ = try ["slides", "notes"].map { try clew.addStep(taskId: talk, title: $0).id }
                let milk = try clew.addItem(NewItem(title: "Buy milk", shape: .today)).id
                let read = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 3))).id
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-keys-test")!
                TodayListView.screenHeightForChecks = 1000
                let model = AppModel(clew: clew, notify: false)
                model.setUnfolded(talk, false)
                model.refresh()
                let probe = KeysProbe()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: KeysListHarness(model: model, probe: probe)
                    .frame(width: 340, height: 500, alignment: .top))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(600))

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
                func arrow(_ scalar: Int) -> String { String(UnicodeScalar(scalar)!) }
                @MainActor func down() async throws { try await key(arrow(0xF701), 125) }
                @MainActor func up() async throws { try await key(arrow(0xF700), 126) }
                /// The highlighted row, if any.
                @MainActor func highlighted() -> [String] {
                    DebugFrames.frames.keys.filter { $0.hasPrefix("keyRow:") }.map { String($0.dropFirst(7)) }
                }
                @MainActor func isHighlighted(_ id: UUID) -> Bool { highlighted() == [id.uuidString] }

                report("nothing is highlighted before an arrow key", highlighted().isEmpty)
                try await down()
                report("↓ highlights the first row", isHighlighted(talk))
                try await down()
                try await down()
                report("↓ walks Today, then Goals & Later", isHighlighted(read))
                try await down()
                report("… and stops at the last row", isHighlighted(read))
                try await up()
                report("↑ goes back", isHighlighted(milk))
                try await key(" ", 49)
                report("Space ticks the highlighted row", model.row(milk)?.isDone == true && isHighlighted(milk))
                try await up()
                try await key(arrow(0xF703), 124)
                report("→ shows its steps", model.isUnfolded(talk))
                try await key(arrow(0xF702), 123)
                report("← hides them", !model.isUnfolded(talk))
                try await key("\r", 36)
                report("Return opens its details", probe.opened == [talk])
                try await key("\u{1b}", 53)
                report("Esc clears the highlight", highlighted().isEmpty)
                try await up()
                report("with nothing highlighted, ↑ starts at the last row", isHighlighted(read))
                try await up()
                // SwiftUI's Delete shortcut is U+0008; a posted event with the hardware key's
                // U+007F does not trigger it (2026-12-09), so the real key is tried by hand.
                try await key("\u{8}", 51)
                report("Delete deletes the highlighted row and the next is highlighted",
                       model.row(milk) == nil && isHighlighted(read))
                model.menuClosed()
                try await Task.sleep(for: .milliseconds(300))
                report("the menu closing clears it", highlighted().isEmpty)
                // While a step is typed, the keys are the line's.
                DebugFrames.addStep?(talk)
                for _ in 0..<20 where DebugFrames.frames["newStep:\(talk)"] == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                let lineOpen = DebugFrames.frames["newStep:\(talk)"] != nil
                try await down()
                report("no highlight while a step is typed", lineOpen && highlighted().isEmpty && window.isKeyWindow)
                try await key("\u{1b}", 53)
                report("… and Esc still closes the line", DebugFrames.frames["newStep:\(talk)"] == nil)
                // → on a row without steps does nothing (Gemini review).
                try await up()
                try await key(arrow(0xF703), 124)
                report("→ on a row without steps does nothing", isHighlighted(read) && !model.isUnfolded(read))
                // A reached goal takes no tick, as its circle (Gemini review).
                let walked = try clew.addItem(NewItem(title: "Walk 10 km", shape: .goal(target: 1))).id
                _ = try clew.checkIn(itemId: walked)
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                try await down()
                try await key(" ", 49)
                report("Space on a reached goal does nothing",
                       isHighlighted(walked) && model.notice == nil && model.row(walked)?.isGoalReached == true)
                // Its row leaving the list (deleted elsewhere) ends the highlight.
                try clew.deleteItem(itemId: walked)
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                // Undo brings the row back, but not the highlight.
                try clew.undeleteItem(itemId: walked)
                model.refresh()
                try await Task.sleep(for: .milliseconds(300))
                report("a highlighted row deleted elsewhere takes the highlight with it; Undo does not bring it back",
                       highlighted().isEmpty && model.row(walked) != nil)

                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("keys test failed:", error)
                exit(1)
            }
        }
    }

    @MainActor final class KeysProbe {
        var opened: [UUID] = []
    }

    /// The real list; a details page is noted, then the list comes back.
    private struct KeysListHarness: View {
        let model: AppModel
        let probe: KeysProbe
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
