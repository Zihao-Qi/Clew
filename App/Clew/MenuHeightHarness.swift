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
                /// Another screen height. The list doesn't watch it, so a line comes and goes to draw it again.
                @MainActor func setHeight(_ new: CGFloat) async throws {
                    height = new
                    TodayListView.screenHeightForChecks = new
                    model.notice = "Another screen"
                    try await Task.sleep(for: .milliseconds(100))
                    model.notice = nil
                    try await Task.sleep(for: .milliseconds(600))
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
                    return lists.allSatisfy { frame($0).map { $0.minY >= shown.maxY - 1 } ?? false }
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
                try await setHeight(860)
                try clew.setTimelineShown(true)
                try await settle()
                try await barFits("with the timeline and Reflect")
                // The size asked for before anything is measured, which the menu's window may take.
                model.toggleFeeling()
                let first = NSHostingView(rootView: HeightListHarness(model: model).frame(width: 340)).fittingSize.height
                report("the first layout already leaves room for the timeline (\(Int(first)) of \(Int(height)))", first > 400 && first < height + 150)
                model.toggleFeeling()
                try clew.setTimelineShown(false)
                model.toggleFeeling()
                try await setHeight(640)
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
                PeekController.shared.restForCheck(on: .notes)
                let tall = shown()?.height ?? 0, offset = scroller.offset
                model.notice = "A line that makes the list shorter"
                try await waitFor { (shown()?.height ?? .infinity) < tall - 10 }
                try await Task.sleep(for: .milliseconds(200))
                report("a list that only got shorter leaves it open",
                       (shown()?.height ?? .infinity) < tall - 10 && scroller.offset == offset && PeekController.shared.openForCheck == .notes)
                PeekController.shared.listScrolled()
                model.notice = nil
                try await settle()
                // The Notes row half behind the bar: only its upper half is under the pointer.
                @MainActor func peek(atY y: CGFloat) -> PeekKey? {
                    guard let f = frame("listRow:notes") else { return nil }
                    return PeekController.shared.row(at: window.convertPoint(toScreen: NSPoint(x: f.midX, y: flipped(y))))
                }
                scroller.offset = scroller.maxOffset
                try await Task.sleep(for: .milliseconds(300))
                if let f = frame("listRow:notes"), let list = shown() {
                    scroller.offset -= list.maxY - f.midY
                    try await Task.sleep(for: .milliseconds(300))
                }
                if let f = frame("listRow:notes") {
                    report("a row half out of sight: only the half that shows opens its peek",
                           peek(atY: f.minY + 4) == .notes && peek(atY: f.maxY - 4) == nil)
                } else {
                    report("the Notes row is found half out of sight", false)
                }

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
                /// Presses at `start` and moves to `end`, still held.
                @MainActor func hold(from start: CGFloat, to end: CGFloat) async throws {
                    post(.leftMouseDown, start)
                    try await Task.sleep(for: .milliseconds(60))
                    for i in 1...10 {
                        post(.leftMouseDragged, start + (end - start) * CGFloat(i) / 10)
                        try await Task.sleep(for: .milliseconds(40))
                    }
                }
                // From the list's very end, where YouTube, X and Notes show: it stays there.
                scroller.offset = scroller.maxOffset
                try await Task.sleep(for: .milliseconds(400))
                if let start = frame("circle:\(goal)")?.midY, let list = shown() {
                    let atEnd = scroller.offset
                    try await hold(from: start, to: list.maxY - 6)
                    try await Task.sleep(for: .milliseconds(500))
                    report("a drag begun at the list's end doesn't jump back up",
                           frame("liftedCard") != nil && atEnd > 0 && scroller.offset == atEnd)
                    post(.leftMouseUp, list.maxY - 6)
                    try await Task.sleep(for: .milliseconds(500))
                } else {
                    report("the goal's row is found at the list's end", false)
                }
                /// Holds the 15th row still, just inside the 11th at the list's end, while `goes` takes
                /// a line away; how far the rows then slid, and where the row landed.
                @MainActor func holdStill(while goes: () async throws -> Void) async throws -> (slid: CGFloat, at: Int?) {
                    scroller.offset = scroller.maxOffset
                    try await Task.sleep(for: .milliseconds(300))
                    let ids = model.listRows.map(\.id)
                    guard ids.count > 15, let start = frame("circle:\(ids[14])")?.midY, let over = frame("circle:\(ids[10])")?.midY,
                          let above = frame("circle:\(ids[9])")?.midY else { return (0, nil) }
                    let pointer = (over + above) / 2 + 4
                    try await hold(from: start, to: pointer)
                    try await goes()
                    try await Task.sleep(for: .milliseconds(500))
                    let slid = (frame("circle:\(ids[8])")?.midY ?? 0) - (above - (over - above))
                    post(.leftMouseUp, pointer)
                    try await Task.sleep(for: .milliseconds(500))
                    return (slid, model.listRows.firstIndex { $0.id == ids[14] })
                }
                // A line under the list goes: the rows slide down under the pointer, and the task
                // lands where the pointer then is.
                model.notice = "A line that goes while a task is held"
                try await Task.sleep(for: .milliseconds(700))
                let under = try await holdStill {
                    let from = scroller.offset
                    model.notice = nil
                    try await waitFor { scroller.offset < from - 10 }
                }
                report("a line under the list going while a task is held still: it lands under the pointer (slid \(Int(under.slid)), at \(under.at ?? -1))",
                       under.slid > 10 && under.at == 9)
                // The rows scroll under it and nothing else changes: the same.
                let wheel = try await holdStill { scroller.offset -= 21 }
                report("the list scrolled while a task is held still: it lands under the pointer (slid \(Int(wheel.slid)), at \(wheel.at ?? -1))",
                       wheel.slid > 10 && wheel.at == 9)
                // A line above it goes (the first tick's Daruma): the list moves up and scrolls back
                // as far, so the rows stay, and so does the task's place.
                model.menuOpened(onList: true)
                model.darumaSeconds = 5
                _ = try clew.checkIn(itemId: tasks[17])
                model.refresh()
                @MainActor func moment() -> Bool { DebugFrames.frames.keys.contains { $0.hasPrefix("darumaMoment:") } }
                try await waitFor { moment() }
                try await Task.sleep(for: .milliseconds(400))
                var top: CGFloat = 0, showed = false
                let over = try await holdStill {
                    (top, showed) = (shown()?.minY ?? 0, moment())            // still there, the task held
                    for _ in 0..<3 { try await waitFor { !moment() } }
                }
                let rose = top - (shown()?.minY ?? 0)
                report("a line above the list going while a task is held still: the task keeps its place (rose \(Int(rose)), slid \(Int(over.slid)), at \(over.at ?? -1))",
                       showed && rose > 10 && abs(over.slid) < 2 && over.at == 10)
                // The same at the list's top, where nothing scrolls back: what is above goes (here the
                // timeline), and the task lands on the row that comes under the pointer.
                try clew.setTimelineShown(true)
                try await setHeight(1000)
                scroller.offset = 0
                try await Task.sleep(for: .milliseconds(400))
                let order = model.listRows.map(\.id)
                if let from = frame("circle:\(order[2])")?.midY, let to = frame("circle:\(order[1])")?.midY, let at0 = shown()?.minY {
                    let mids = order.map { frame("circle:\($0)")?.midY ?? .infinity }
                    let step = from - to
                    try await hold(from: from, to: to - 4)
                    let held = frame("liftedCard") != nil
                    try clew.setTimelineShown(false)
                    model.refresh()
                    try await waitFor { (shown()?.minY ?? at0) < at0 - 100 }
                    try await Task.sleep(for: .milliseconds(500))
                    let rose = at0 - (shown()?.minY ?? at0)
                    let under = mids.firstIndex { abs($0 - (to - 4 + rose)) <= step / 2 }
                    post(.leftMouseUp, to - 4)
                    try await Task.sleep(for: .milliseconds(500))
                    let at = model.listRows.firstIndex { $0.id == order[2] }
                    report("the list moving up while a task is held still: it lands under the pointer (rose \(Int(rose)), at \(at ?? -1), \(under ?? -1) under it)",
                           held && rose > 100 && under != nil && under != 1 && at == under)
                } else {
                    report("the first rows are found under the timeline", false)
                }
                try clew.setTimelineShown(false)
                try await setHeight(640)
                // The arrow keys' row at the list's bottom stays in view when a line comes under it.
                @MainActor func key(_ chars: String, _ code: UInt16) async throws {
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, characters: chars,
                                                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(150))
                }
                @MainActor func highlighted() -> CGRect? {
                    DebugFrames.frames.keys.first { $0.hasPrefix("keyRow:") }.flatMap(frame)
                }
                scroller.offset = 0
                for _ in 0..<20 where scroller.offset == 0 { try await key(String(UnicodeScalar(0xF701)!), 125) }
                let room = (shown()?.maxY ?? 0) - (highlighted()?.maxY ?? 0), listBefore = shown()?.height ?? 0
                model.notice = "A line under the highlighted row"
                try await Task.sleep(for: .milliseconds(800))
                let left = (shown()?.maxY ?? 0) - (highlighted()?.maxY ?? 10_000)
                report("a line coming leaves the arrow keys' row in view (\(Int(room)), then \(Int(left)) above the end)",
                       scroller.offset > 0 && (0..<12).contains(room) && listBefore - (shown()?.height ?? 0) > 12 && left >= 0)
                try await key("\u{1b}", 53)
                model.notice = nil
                try await Task.sleep(for: .milliseconds(700))
                // Scrolled away from it, the list stays where it was scrolled to: ↓ takes the first row
                // and the list goes to its end; ↑ takes the last row and the list goes to its top. (A
                // lower screen, so that both rows are well out of sight.)
                try await setHeight(560)
                for (arrow, code, atEnd) in [(0xF701, UInt16(125), true), (0xF700, 126, false)] {
                    scroller.offset = 0
                    try await key(String(UnicodeScalar(arrow)!), code)
                    scroller.offset = atEnd ? scroller.maxOffset - 5 : 0
                    try await Task.sleep(for: .milliseconds(300))
                    let away = scroller.offset, before = shown() ?? .zero, row = highlighted()
                    let beyond = row.map { atEnd ? before.minY - $0.maxY : $0.minY - before.maxY } ?? -10_000
                    model.notice = "A line while the highlighted row is out of sight"
                    try await Task.sleep(for: .milliseconds(800))
                    let lost = before.height - (shown()?.height ?? 0)
                    report("a line coming doesn't take the list to a row scrolled away from, \(atEnd ? "above" : "below") (\(Int(away)), then \(Int(scroller.offset)); the row \(Int(beyond)) out of sight, the line \(Int(lost)))",
                           beyond > 0 && lost > 12 && abs(scroller.offset - away) < 1)
                    try await key("\u{1b}", 53)
                    model.notice = nil
                    try await Task.sleep(for: .milliseconds(700))
                }
                try await setHeight(640)
                // Closed while scrolled down: the next opening starts at the top (SPEC).
                scroller.offset = scroller.maxOffset
                try await Task.sleep(for: .milliseconds(200))
                let down = scroller.offset
                if let y = frame("circle:\(tasks[14])")?.midY { try await hold(from: y, to: y - 10) }
                let held = frame("liftedCard") != nil
                model.menuClosed()
                try await waitFor { scroller.offset == 0 && frame("liftedCard") == nil }
                report("closing the menu takes the list back to its top", down > 10 && scroller.offset == 0)
                report("… and lets go of a held task", held && frame("liftedCard") == nil)
                post(.leftMouseUp, 300)
                try await Task.sleep(for: .milliseconds(400))
                if let start = frame("circle:\(tasks[2])")?.midY, let list = shown() {
                    try await hold(from: start, to: list.maxY - 6)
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
                    try await barFits("with a line while a task is held")
                    post(.leftMouseUp, list.maxY - 6)
                    try await Task.sleep(for: .milliseconds(500))
                    try await barFits("again after the drop")
                    model.notice = nil
                } else {
                    report("the list and its third task are found", false)
                }

                // A short list: nothing scrolls, and the three rows sit right above the bar.
                scroller.offset = 0
                for id in tasks.dropFirst(4) { try clew.deleteItem(itemId: id) }
                try await settle()
                let bar = frame("bottomBar")?.minY ?? 0, notes = frame("listRow:notes")?.maxY ?? 0
                report("a short list doesn't scroll, with the three rows right above the bar", scroller.maxOffset < 1 && abs(bar - notes - 6) < 1.5)
                // The tasks alone would fit; with the three rows they don't.
                try await setHeight((frame("bottomBar")?.maxY ?? 0) - 20)
                _ = try clew.addNote("Call the bank")
                try await settle()
                report("the three rows count toward the height: it scrolls", scroller.maxOffset > 10)
                try await barFits("on that screen")
                // Just enough room, then a line: the list starts to scroll, and is still the
                // same views (a step being typed was lost, a dragged one let go; review).
                try await setHeight(1000)
                try await settle()
                try await setHeight((frame("bottomBar")?.maxY ?? 0) + 14)
                try await settle()
                let finder = window.contentView.map(finders)?.first
                let fitted = scroller.maxOffset < 1
                model.notice = "A line that takes the room"
                try await waitFor { scroller.maxOffset > 5 }
                report("a list that starts to scroll keeps its views (fitted \(fitted), then \(Int(scroller.maxOffset)) over)",
                       fitted && scroller.maxOffset > 5 && finder != nil && window.contentView.map(finders)?.first === finder)
                try await barFits("then too")
                model.notice = nil
                // A list that only just scrolls: dragging its unfolded task folds the steps, and the
                // menu keeps its height under the pointer; once dropped and folded it is shorter.
                for n in 1...4 { _ = try clew.addStep(taskId: tasks[0], title: "Step \(n)") }
                model.refresh()
                model.setUnfolded(tasks[0], true)
                try await setHeight(1000)
                try await setHeight((frame("bottomBar")?.maxY ?? 0) - 10)
                scroller.offset = 0
                try await Task.sleep(for: .milliseconds(300))
                if let start = frame("circle:\(tasks[0])")?.midY, let before = frame("bottomBar")?.maxY {
                    let scrolled = scroller.maxOffset
                    try await hold(from: start, to: start + 8)
                    try await Task.sleep(for: .milliseconds(500))
                    let during = frame("bottomBar")?.maxY ?? 0
                    report("the menu keeps its height while a task with steps is dragged (\(Int(before)), then \(Int(during)))",
                           scrolled > 5 && scroller.maxOffset < 0 && frame("liftedCard") != nil && abs(during - before) < 1.5)
                    post(.leftMouseUp, start + 8)
                    try await Task.sleep(for: .milliseconds(300))
                    model.setUnfolded(tasks[0], false)
                    try await waitFor { (frame("bottomBar")?.maxY ?? before) < before - 20 }
                    report("dropped and folded, it is shorter again", (frame("bottomBar")?.maxY ?? before) < before - 20)
                } else {
                    report("the task with steps is found", false)
                }
                // Every task gone at once: no room is kept for them.
                for id in Array(tasks.prefix(4)) + [goal] { try clew.deleteItem(itemId: id) }
                try await settle()
                try await waitFor { abs((frame("bottomBar")?.minY ?? 0) - (frame("listRow:notes")?.maxY ?? 0) - 6) < 1.5 }
                report("with no tasks the three rows sit right above the bar",
                       abs((frame("bottomBar")?.minY ?? 0) - (frame("listRow:notes")?.maxY ?? 0) - 6) < 1.5)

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
