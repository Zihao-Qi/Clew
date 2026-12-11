#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_DARUMA_MOMENT_TEST=1`: the Daruma moment and the eye rite (SPEC "Daruma",
    /// 2026-12-10) on the real list and details, off screen, in-memory data. The first
    /// launch is quiet; a Daruma earned with the list open shows in the top line, then
    /// leaves; never twice; a goal's details show its round's Daruma, one eye, then both;
    /// a round reached while the details show waits for the list, where the row paints the
    /// right eye; one reached while the menu is closed waits for its next opening.
    /// `CLEW_DARUMA_RENDER=1` also prints the moment, the congratulation and the details
    /// as PNG, for a visual review.
    static func startDarumaMomentTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                // Earned before the first launch with Daruma: today's first done.
                _ = try clew.checkIn(itemId: try clew.addItem(NewItem(title: "Task 1", shape: .today)).id)
                let read = try clew.addItem(NewItem(title: "Read 2 books", shape: .goal(target: 1))).id
                let render = ProcessInfo.processInfo.environment["CLEW_DARUMA_RENDER"] != nil
                // Rendered, the whole list shows: the goal's row is below the tasks.
                if render { TodayListView.screenHeightForChecks = 2400 }
                let model = AppModel(clew: clew, notify: false)
                model.darumaSeconds = 1.5
                let probe = MomentProbe()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -8_000, width: 340, height: 1200),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: MomentScreens(model: model, probe: probe)
                    .frame(width: 340, height: 1200, alignment: .top))
                window.orderFront(nil)
                model.menuOpened(onList: true)
                @MainActor func frame(_ key: String) -> CGRect? { DebugFrames.frames[key] }
                @MainActor func moment() -> Bool { DebugFrames.frames.keys.contains { $0.hasPrefix("darumaMoment:") } }
                /// Waits up to `seconds` for it.
                @MainActor func waitFor(_ seconds: Double = 3, _ ok: () -> Bool) async throws {
                    for _ in 0..<Int(seconds * 20) where !ok() { try await Task.sleep(for: .milliseconds(50)) }
                }
                @MainActor func tick(_ title: String) throws -> CheckIn {
                    try clew.checkIn(itemId: try clew.addItem(NewItem(title: title, shape: .today)).id)
                }

                /// The goal's Daruma as it is first seen from here, then whether both eyes come
                /// within 4 s. On a slow machine the painting can be over before the first look,
                /// so "left first" is read from `GoalDaruma.appeared` (CI, 2026-12-11).
                @MainActor func goalDarumaShows() async throws -> (first: String?, both: Bool) {
                    var first: String?
                    for _ in 0..<400 {
                        if first == nil {
                            if frame("goalDaruma:left") != nil { first = "left" } else if frame("goalDaruma:both") != nil { first = "both" }
                        }
                        if first != nil, frame("goalDaruma:both") != nil { return (first, true) }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    return (first, false)
                }

                try await Task.sleep(for: .milliseconds(800))
                report("the first launch with Daruma adds what was earned quietly",
                       !moment() && frame("todayList") != nil)
                for n in 2...9 { _ = try tick("Task \(n)") }
                model.refresh()

                // The goal's details: its round's Daruma, the left eye; reached, both. Its
                // tick is also the tenth done: nothing is celebrated on the details.
                probe.screen = .detail(read)
                try await waitFor { frame("goalDaruma:left") != nil }
                report("a goal's details show its round's Daruma, the left eye painted", frame("goalDaruma:left") != nil)
                if render { try await capture(window, "daruma-details-begun") }
                let goalTick = try clew.checkIn(itemId: read)
                model.refresh()
                try await waitFor { frame("goalDaruma:both") != nil }
                report("reached, both eyes are painted", frame("goalDaruma:both") != nil && frame("goalDaruma:left") == nil)
                if render { try await capture(window, "daruma-details-reached") }
                // Longer than the line's time: what was earned waits for the list.
                try await Task.sleep(for: .seconds(model.darumaSeconds + 0.5))

                // Back on the list: the tenth done in the top line, and at the same time the
                // row's Daruma has its right eye painted in front of you.
                GoalDaruma.appeared = []
                probe.screen = .list
                try await waitFor { frame("todayList") != nil && frame("details:\(read)") == nil }
                let painted = try await goalDarumaShows()
                report("earned on the details, the tenth done shows in the line above Today's rows on the list",
                       frame("darumaMoment:done.10") != nil)
                report("and the goal round's right eye is painted in front of you, at the same time",
                       painted.both && GoalDaruma.appeared.first == "left")
                if render { try await capture(window, "daruma-moment") }
                try await waitFor(4) { !moment() }
                report("the line lets go after its time", !moment())
                if render { try await capture(window, "daruma-congratulation") }

                // Undone and done again: neither is celebrated a second time.
                try clew.voidCheckIn(id: goalTick.id, reason: "undo")
                model.refresh()
                try await waitFor { frame("goalDaruma:both") == nil }
                _ = try clew.checkIn(itemId: read)
                model.refresh()
                let again = try await goalDarumaShows()
                try await Task.sleep(for: .milliseconds(400))
                report("a Daruma is celebrated once, even undone and earned again", !moment() && again.first == "both")

                // Round 2, reached with the list open: painted at once.
                try clew.startNextRound(itemId: read)
                model.refresh()
                try await waitFor { frame("goalDaruma:both") == nil }
                GoalDaruma.appeared = []
                _ = try clew.checkIn(itemId: read)
                model.refresh()
                let second = try await goalDarumaShows()
                report("a round reached with the list open is painted at once, never both eyes first",
                       second.both && GoalDaruma.appeared.first == "left")

                // Round 3, reached while the menu is closed: it waits for the next opening.
                model.menuClosed()
                try clew.startNextRound(itemId: read)
                model.refresh()
                _ = try clew.checkIn(itemId: read)
                model.refresh()
                try await waitFor { frame("goalDaruma:left") != nil }
                try await Task.sleep(for: .milliseconds(800))
                let waitedWhileClosed = frame("goalDaruma:left") != nil && frame("goalDaruma:both") == nil
                model.menuOpened(onList: true)
                try await waitFor { frame("goalDaruma:both") != nil }
                report("one reached while the menu is closed waits, and is painted at its next opening",
                       waitedWhileClosed && frame("goalDaruma:both") != nil)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("daruma moment test failed:", error)
                exit(1)
            }
        }
    }

    /// The window, light, as PNG on standard output.
    @MainActor private static func capture(_ w: NSWindow, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(700))
        guard let v = w.contentView, let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            print("PNG \(name).png \(png.base64EncodedString())")
            fflush(stdout)
        }
    }
}

/// Which page of the menu the check shows.
@MainActor @Observable private final class MomentProbe { var screen: Screen = .list }

private struct MomentScreens: View {
    let model: AppModel
    let probe: MomentProbe
    var body: some View {
        switch probe.screen {
        case .detail(let id):
            DetailView(model: model, itemId: id, onEdit: { _ in }, onBack: {})
        default:
            TodayListView(model: model, screen: Binding(get: { probe.screen }, set: { probe.screen = $0 }))
                .debugFrame("todayList")
        }
    }
}
#endif
