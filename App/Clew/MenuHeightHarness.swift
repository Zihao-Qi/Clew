#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_HEIGHT_TEST=1`: a long menu (*user* 2026-12-28) in the real list, on a screen of
    /// a fixed height: the bottom bar is always wholly on it, with a line, the timeline or
    /// Reflect's panel too; YouTube, X and Notes scroll with the tasks instead of staying
    /// above the panel; a dragged task stops at the last task; the peek knows what is
    /// scrolled out of sight. In-memory data, an off-screen window.
    static func startHeightTest() {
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
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setTimelineShown(false)
                let tasks = try (1...18).map { try clew.addItem(NewItem(title: "Task \($0)", shape: .today)).id }
                let goal = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 3))).id
                func scan(_ version: String = "t") -> ScanReport { ScanReport(found: 1, parsed: 1, selectorVersion: version) }
                try clew.importExternal(ImportBatch(source: .extensionYouTube, entries: [ExternalEntry(externalRef: "aaaaaaaaaaa", title: "A video")],
                                                    listTotal: 1, scan: scan()))
                try clew.importExternal(ImportBatch(source: .extensionX, entries: [ExternalEntry(externalRef: "1850000000000000001", title: "A post")],
                                                    listTotal: nil, scan: scan(), fromTop: 1))
                _ = try clew.addNote("Ask Sam about the venue")
                UserDefaults().removePersistentDomain(forName: "clew-height-test")
                AppModel.foldDefaults = UserDefaults(suiteName: "clew-height-test")!
                var height: CGFloat = 640
                TodayListView.screenHeightForChecks = height
                let model = AppModel(clew: clew, notify: false)
                model.refresh()
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 1100),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: HeightListHarness(model: model)
                    .frame(width: 340, height: 1100, alignment: .top))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(900))

                @MainActor func waitFor(_ ok: () -> Bool) async throws {
                    for _ in 0..<60 where !ok() { try await Task.sleep(for: .milliseconds(50)) }
                }
                /// Frames from the menu's top left (the reported ones may start at the title bar).
                @MainActor func frame(_ key: String) -> CGRect? {
                    guard let top = DebugFrames.frames["menuTop"]?.minY else { return nil }
                    return DebugFrames.frames[key]?.offsetBy(dx: 0, dy: -top)
                }
                /// A height from the menu's top, in the window's points (from the bottom); its own inverse.
                @MainActor func flipped(_ y: CGFloat) -> CGFloat { (window.contentView?.bounds.height ?? 0) - y }
                @MainActor func finders(_ v: NSView) -> [NSView] {
                    (v is ScrollViewFinder.FinderView ? [v] : []) + v.subviews.flatMap(finders)
                }
                @MainActor func scroll() -> NSScrollView? {
                    window.contentView.map(finders)?.compactMap(\.enclosingScrollView).first
                }
                /// The part of the list that shows, while it scrolls.
                @MainActor func shown() -> CGRect? {
                    guard let scroll = scroll() else { return nil }
                    let r = scroll.convert(scroll.bounds, to: nil)
                    return CGRect(x: r.minX, y: flipped(r.maxY), width: r.width, height: r.height)
                }
                @MainActor func settle() async throws {
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(500))
                }
                /// The bar ends 12 points above the screen's bottom: all of it shows, and no room is lost.
                @MainActor func barFits(_ what: String) async throws {
                    try await waitFor { abs((frame("bottomBar")?.maxY ?? -1) - (height - 12)) < 1.5 }
                    let bottom = frame("bottomBar")?.maxY ?? -1
                    report("the bottom bar ends at the screen's bottom \(what) (\(Int(bottom)) of \(Int(height)))", abs(bottom - (height - 12)) < 1.5)
                }
                let lists = ["listRow:extension.youtube", "listRow:extension.x", "listRow:notes"]
                @MainActor func listsInView() -> [Bool] {
                    lists.map { key in frame(key).flatMap { f in shown().map { $0.insetBy(dx: -1, dy: -1).contains(f) } } ?? false }
                }
                @MainActor func listsOutOfView() -> Bool {
                    guard let shown = shown() else { return false }
                    return lists.allSatisfy { frame($0).map { $0.minY >= shown.maxY - 1 } ?? true }
                }

                // A long list.
                try await barFits("with a long list")
                report("YouTube, X and Notes are scrolled out of sight, not kept above the bar", listsOutOfView())
                model.notice = "A line that takes room"
                try await Task.sleep(for: .milliseconds(700))
                try await barFits("with a line under the list")
                model.notice = nil
                try await Task.sleep(for: .milliseconds(700))

                // Reflect's panel, as in the user's picture; then the timeline above as well.
                model.toggleFeeling()
                try await settle()
                try await barFits("with Reflect open")
                report("Reflect opens without YouTube, X and Notes above it", listsOutOfView()
                       && (frame("feelingPanel").flatMap { p in shown().map { p.minY >= $0.maxY } } ?? false))
                height = 860
                TodayListView.screenHeightForChecks = height
                try clew.setTimelineShown(true)
                try await settle()
                try await barFits("with the timeline and Reflect")
                try clew.setTimelineShown(false)
                model.toggleFeeling()
                height = 640
                TodayListView.screenHeightForChecks = height
                try await settle()

                // The peek: a row out of sight isn't under the pointer; scrolled into view it is.
                @MainActor func peekAtNotes() -> PeekKey? {
                    guard let f = frame("listRow:notes") else { return nil }
                    return PeekController.shared.row(at: window.convertPoint(toScreen: NSPoint(x: f.midX, y: flipped(f.midY))))
                }
                report("a row scrolled out of sight opens no peek", frame("listRow:notes") != nil && listsOutOfView() && peekAtNotes() == nil)
                let scroller = ListScroller()
                scroller.scrollView = scroll()
                scroller.offset = scroller.maxOffset
                try await Task.sleep(for: .milliseconds(400))
                report("scrolled to the end, all three show", listsInView() == [true, true, true])
                report("and the peek finds them", peekAtNotes() == .notes)
                PeekController.shared.restForCheck(on: .notes)
                let opened = PeekController.shared.openForCheck == .notes
                scroller.offset -= 20
                try await Task.sleep(for: .milliseconds(200))
                report("scrolling closes an open peek", opened && PeekController.shared.openForCheck == nil)
                scroller.offset = 0
                try await Task.sleep(for: .milliseconds(400))

                // A task held at the list's bottom edge: it scrolls to the last task, no further.
                var number = 0
                @MainActor func post(_ type: NSEvent.EventType, _ y: CGFloat) {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: 200, y: flipped(y)), modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil,
                                                       eventNumber: number, clickCount: 1,
                                                       pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                }
                for _ in 0..<10 where !(window.isKeyWindow && NSApp.isActive) {
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeKeyAndOrderFront(nil)
                    try await Task.sleep(for: .milliseconds(200))
                }
                if let start = frame("circle:\(tasks[2])")?.midY, let list = shown() {
                    post(.leftMouseDown, start)
                    try await Task.sleep(for: .milliseconds(60))
                    for i in 1...10 {
                        post(.leftMouseDragged, start + (list.maxY - 6 - start) * CGFloat(i) / 10)
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    for _ in 0..<20 where scroller.offset == 0 { try await Task.sleep(for: .milliseconds(100)) }
                    var last: CGFloat = -1
                    for _ in 0..<30 where scroller.offset != last {
                        last = scroller.offset
                        try await Task.sleep(for: .milliseconds(300))
                    }
                    let first = frame(lists[0])?.minY ?? 0, end = frame("circle:\(goal)")?.maxY ?? .infinity
                    report("a dragged task scrolls the list to the last task, not to YouTube (\(Int(scroller.offset)) of \(Int(scroller.maxOffset)))",
                           scroller.offset > 0 && end <= list.maxY && first >= list.maxY - 1)
                    model.notice = "A line while a task is held"
                    try await Task.sleep(for: .milliseconds(700))
                    report("a line coming then leaves the list as it is", shown()?.height == list.height)
                    post(.leftMouseUp, list.maxY - 6)
                    try await Task.sleep(for: .milliseconds(500))
                    try await barFits("again after the drop")
                    model.notice = nil
                } else {
                    report("the list and its third task are found", false)
                }

                // A short list: nothing scrolls, and the three rows sit right above the bar.
                for id in tasks.dropFirst(4) { try clew.deleteItem(itemId: id) }
                try await settle()
                let bar = frame("bottomBar")?.minY ?? 0, notes = frame("listRow:notes")?.maxY ?? 0
                report("a short list doesn't scroll, with the three rows right above the bar", scroll() == nil && abs(bar - notes - 6) < 1.5)
                // The tasks alone would fit; with the three rows they don't.
                height = (frame("bottomBar")?.maxY ?? 0) - 20
                TodayListView.screenHeightForChecks = height
                _ = try clew.addNote("Call the bank")
                try await settle()
                report("the three rows count toward the height: it scrolls", scroll() != nil)
                try await barFits("on that screen")

                if failures > 0 && lostFront {
                    print("Clew could not stay in front: run again with no other app in use."); fflush(stdout)
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("height test failed:", error)
                exit(1)
            }
        }
    }

    /// The real list; any other screen comes straight back.
    private struct HeightListHarness: View {
        let model: AppModel
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .debugFrame("menuTop")
                .onChange(of: screen) { _, now in if now != .list { screen = .list } }
        }
    }
}
#endif
