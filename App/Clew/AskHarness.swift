#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_ASK_TEST=1`: a block's end asks "Done?" (SPEC "Day timeline", *user* 2026-12-25), in
    /// the real list with real clicks and drags in an off-screen window. Nothing ticks by
    /// itself, and the row is back in the list; one click on "Done?" ticks, a double-click no
    /// more than once and without opening the details, on the very edge of a 15-minute block
    /// too; a goal's +1 (the button's or the right-click menu's) and a step's tick go to the
    /// block clicked, and its ✓ shows; the block still moves by its title and resizes by the
    /// edge under it, and its row placed again moves it at its length. In-memory data. It
    /// never takes the front, so it runs while the Mac is used, or locked.
    static func startAskTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            do {
                let clock = MiddayClock()      // 12:05
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                func task(_ title: String, _ shape: NewItemShape = .today) throws -> UUID {
                    try clew.addItem(NewItem(title: title, shape: shape)).id
                }
                let day = try clew.timeline()
                func at(_ hour: Int, _ minute: Int = 0) -> Date {
                    day.start.addingTimeInterval(TimeInterval((hour - 4) * 3600 + minute * 60))
                }
                // Made from the past on: each is over but the gym's.
                clock.shift = -8 * 3600
                let intro = try task("Write the intro"), anna = try task("Reply to Anna"), gym = try task("Gym", .habit(.daily))
                let pages = try task("Read pages", .goal(target: 5)), talk = try task("Prepare the talk")
                let rent = try task("Pay the rent"), train = try task("Book the train"), plants = try task("Water the plants")
                try clew.moveToToday(itemId: pages)
                let slides = try clew.addStep(taskId: talk, title: "Slides").id
                let notes = try clew.addStep(taskId: talk, title: "Notes").id
                let rentBlock = try clew.placeOnTimeline(itemId: rent, start: at(6), minutes: 45).id       // three side by side
                let trainBlock = try clew.placeOnTimeline(itemId: train, start: at(6), minutes: 30).id
                let plantsBlock = try clew.placeOnTimeline(itemId: plants, start: at(6), minutes: 60).id
                let first = try clew.placeOnTimeline(itemId: pages, start: at(10), minutes: 15)
                let second = try clew.addBlock(after: first.id)
                let introBlock = try clew.placeOnTimeline(itemId: intro, start: at(10, 30), minutes: 60).id
                let annaBlock = try clew.placeOnTimeline(itemId: anna, start: at(11, 30), minutes: 15).id
                let slidesBlock = try clew.placeStepOnTimeline(stepId: slides, start: at(11, 45), minutes: 15).id
                let notesBlock = try clew.placeStepOnTimeline(stepId: notes, start: at(8), minutes: 45).id
                let gymBlock = try clew.placeOnTimeline(itemId: gym, start: at(14), minutes: 30).id
                clock.shift = 0

                AppModel.foldDefaults = UserDefaults(suiteName: "clew-ask-test")!
                TodayListView.screenHeightForChecks = 1000
                let model = AppModel(clew: clew, notify: false)
                model.setRatingsEnabled(true)
                model.refresh()
                let window = AlwaysKeyWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 820),
                                             styleMask: [.titled], backing: .buffered, defer: false)
                let opened = AskProbe()
                window.contentView = NSHostingView(rootView: AskListHarness(model: model, probe: opened)
                    .frame(width: 340, height: 820, alignment: .top))
                Self.countAsActive()
                window.orderFrontRegardless()
                try await Task.sleep(for: .milliseconds(800))

                var number = 0
                /// A probed view's frame in the window (bottom-left origin).
                @MainActor func frame(_ key: String) -> NSRect? {
                    DebugFrames.frames[key].map {
                        NSRect(x: $0.minX, y: window.frame.height - $0.maxY, width: $0.width, height: $0.height)
                    }
                }
                /// One the next step needs: its absence fails, never skips the step.
                @MainActor func need(_ key: String, _ what: String) -> NSRect? {
                    let f = frame(key)
                    if f == nil { report("found \(what)", false) }
                    return f
                }
                @MainActor func post(_ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1, at time: TimeInterval? = nil) {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                       timestamp: time ?? ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                }
                /// Posted at once, stamped 30 ms apart (or really that far apart); then long
                /// enough for the next to be a click of its own.
                @MainActor func click(_ p: NSPoint, clicks: Int = 1, apart: Duration? = nil) async throws {
                    let start = ProcessInfo.processInfo.systemUptime
                    for n in 1...clicks {
                        if let apart, n > 1 { try await Task.sleep(for: apart) }
                        let at = apart == nil ? start + Double(n * 3) * 0.03 : ProcessInfo.processInfo.systemUptime
                        post(.leftMouseDown, p, clicks: n, at: at)
                        post(.leftMouseUp, p, clicks: n, at: at + 0.03)
                    }
                    try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.4))
                }
                /// `aim`: where to let go, read again once there. Up from the list the pointer crosses
                /// the hours' bottom edge, where they scroll by themselves: on a slow Mac, by a quarter.
                @MainActor func drag(from p0: NSPoint, to p1: NSPoint, held: () -> Void = {},
                                     aim: () -> NSPoint? = { nil }) async throws {
                    post(.leftMouseDown, p0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...8 {
                        let f = CGFloat(i) / 8
                        post(.leftMouseDragged, NSPoint(x: p0.x + (p1.x - p0.x) * f, y: p0.y + (p1.y - p0.y) * f))
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    try await Task.sleep(for: .milliseconds(250))
                    let end = aim() ?? p1
                    if end != p1 {
                        post(.leftMouseDragged, end)
                        try await Task.sleep(for: .milliseconds(250))
                    }
                    held()
                    post(.leftMouseUp, end)
                    try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.4))
                }
                /// Picks an item of the right-click menu at a point: the real one, which the
                /// hosting view gives without showing it. False when it has no such item.
                @MainActor func pick(_ title: String, at p: NSPoint) async throws -> Bool {
                    number += 1
                    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: number, clickCount: 1, pressure: 1)!
                    guard let menu = window.contentView?.menu(for: event) else { return false }
                    let i = menu.indexOfItem(withTitle: title)
                    guard i >= 0 else { return false }
                    menu.performActionForItem(at: i)
                    try await Task.sleep(for: .milliseconds(300))
                    return true
                }
                @MainActor func block(_ id: UUID) -> TimelineBlock? { model.timeline?.blocks.first { $0.id == id } }
                @MainActor func listed(_ id: UUID) -> Bool { model.listRows.contains { $0.id == id } }

                // Its time is up: it asks, ticks nothing, and its row is back.
                @MainActor func ticked(_ id: UUID) -> Bool { frame("blockTick:\(id)") != nil }
                let over = [rentBlock, trainBlock, plantsBlock, first.id, second.id, introBlock, annaBlock, slidesBlock, notesBlock]
                report("every block whose time is up asks \"Done?\"; the gym at 14:00 does not",
                       over.allSatisfy { block($0)?.state == .asking && frame("ask:\($0)") != nil && !ticked($0) }
                       && block(gymBlock)?.state == .pending && frame("ask:\(gymBlock)") == nil)
                report("nothing is ticked, and their rows are back in the list; the gym's is not",
                       [intro, anna, pages, rent].allSatisfy { listed($0) && model.row($0)?.todayAmount == 0 } && !listed(gym))
                report("\"Done?\" is inside its block, in 15, 30, 45 and 60 minutes and three side by side",
                       over.allSatisfy { id in
                           guard let b = frame("block:\(id)"), let a = frame("ask:\(id)") else { return false }
                           return b.insetBy(dx: 2, dy: 0.5).contains(a)
                       })

                /// The first ends before the second begins, on one line.
                @MainActor func before(_ first: String, _ second: String) -> Bool {
                    guard let a = frame(first), let b = frame(second) else { return false }
                    return a.maxX < b.minX && abs(a.midY - b.midY) < b.height / 2
                }
                report("after the time where there is room, alone in a narrow column (never a time cut short)",
                       before("blockTime:\(introBlock)", "ask:\(introBlock)") && frame("blockTime:\(rentBlock)") == nil)
                // Pressed and let go beside it: nothing, and the block stays where it is.
                if let a = need("ask:\(introBlock)", "the intro's Done?") {
                    try await drag(from: NSPoint(x: a.midX, y: a.midY), to: NSPoint(x: a.midX - 90, y: a.midY - 40))
                    report("pressed and let go beside \"Done?\": nothing is ticked, and the block has not moved",
                           block(introBlock)?.state == .asking && model.row(intro)?.todayAmount == 0
                           && block(introBlock)?.block.start == at(10, 30))
                }
                // One click.
                if let a = need("ask:\(introBlock)", "the intro's Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY))
                    report("one click on \"Done?\" ticks the task: its ✓ for the question, and its row stays in the list",
                           block(introBlock)?.state == .done && model.row(intro)?.isDone == true
                           && model.row(intro)?.todayAmount == 1 && listed(intro) && frame("ask:\(introBlock)") == nil
                           && ticked(introBlock))
                    report("… and offers its rating dots, as a click on the circle does", model.ratingPrompt?.itemId == intro)
                }
                // A double-click, on the top edge of a 15-minute block, where its grip is.
                if let a = need("ask:\(annaBlock)", "Anna's Done?"), let b = need("block:\(annaBlock)", "Anna's block") {
                    try await click(NSPoint(x: a.midX, y: b.maxY - 1.5), clicks: 2)
                    report("a double-click on the edge of a 15-minute block's \"Done?\" ticks it, once",
                           block(annaBlock)?.state == .done && model.row(anna)?.isDone == true && model.row(anna)?.todayAmount == 1)
                    report("… and opens no details", opened.ids.isEmpty)
                }
                // A goal's two blocks: the +1 answers the one clicked, and a double-click adds one.
                if let a = need("ask:\(second.id)", "the second Read pages' Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY))
                    report("a goal's +1 answers the block clicked, not the earlier one",
                           model.row(pages)?.progressAmount == 1 && block(second.id)?.state == .done && block(first.id)?.state == .asking
                           && ticked(second.id) && !ticked(first.id))
                }
                if let a = need("ask:\(first.id)", "the first Read pages' Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY), clicks: 2)
                    report("a double-click on a goal's \"Done?\" adds one, not two",
                           model.row(pages)?.progressAmount == 2 && block(first.id)?.state == .done && opened.ids.isEmpty)
                }
                // A step's.
                if let a = need("ask:\(slidesBlock)", "the slides' Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY))
                    report("a step's \"Done?\" ticks the step; its task has another one open",
                           model.stepEntry(slides)?.isDone == true && model.row(talk)?.isDone == false
                           && block(slidesBlock)?.state == .done
                           && frame("ask:\(slidesBlock)") == nil && ticked(slidesBlock) && !ticked(notesBlock))
                }
                // Ticked in the list: the same ✓, and no question.
                if let row = model.row(plants) { model.tap(row) }
                try await Task.sleep(for: .milliseconds(300))
                report("ticked by its row's circle, its block shows ✓ and asks no more",
                       ticked(plantsBlock) && frame("ask:\(plantsBlock)") == nil && model.row(plants)?.todayAmount == 1)
                // Undone: quiet, its row open in the list. Dragged by its title to 13:30, it is on
                // the timeline alone again, and asks later.
                if let row = model.row(intro) { model.undo(row) }
                try await Task.sleep(for: .milliseconds(300))
                report("undone, its block has no ✓ and asks no more, and its row is open in the list",
                       block(introBlock)?.state == .undone && frame("ask:\(introBlock)") == nil && !ticked(introBlock)
                       && listed(intro) && model.row(intro)?.isDone == false)
                if let b = need("block:\(introBlock)", "the intro's block") {
                    try await drag(from: NSPoint(x: b.minX + 40, y: b.midY), to: NSPoint(x: b.minX + 40, y: b.midY - 180))
                    report("dragged by its title it moves 3 hours on, and its row leaves the list",
                           block(introBlock)?.block.start == at(13, 30) && block(introBlock)?.state == .pending && !listed(intro))
                }
                // The row of one that asks, dragged to 15:00: that block goes there, at its length.
                if let circle = need("circle:\(rent)", "Pay the rent's row"), let g = need("block:\(gymBlock)", "the gym's block") {
                    var held: CGFloat?
                    try await drag(from: NSPoint(x: circle.maxX + 60, y: circle.midY), to: NSPoint(x: g.midX, y: g.minY - 38),
                                   held: { held = frame("liftedCard")?.height },
                                   aim: { frame("block:\(gymBlock)").map { NSPoint(x: $0.midX, y: $0.minY - 38) } })
                    let mine = model.timeline?.blocks.filter { $0.block.itemId == rent } ?? []
                    let off = mine.first.map { Int($0.block.start.timeIntervalSince(at(15)) / 60) }
                    report("the row of a block that asks, dragged to 15:00, moves that block at its 45 minutes, as the card showed (\(held.map { "\(Int($0))" } ?? "none") points, \(off.map { "\($0)" } ?? "no") minutes off)",
                           mine.map(\.id) == [rentBlock] && mine.first?.block.start == at(15) && mine.first?.block.minutes == 45
                           && mine.first?.state == .pending && !listed(rent) && held.map { abs($0 - 44) < 2 } == true)
                }
                // A step's row, the same.
                model.setUnfolded(talk, true)
                try await Task.sleep(for: .milliseconds(400))
                if let s = need("step:\(notes)", "the notes' row"), let g = need("block:\(gymBlock)", "the gym's block") {
                    var held: CGFloat?
                    try await drag(from: NSPoint(x: s.midX, y: s.midY), to: NSPoint(x: g.midX, y: g.maxY + 20)) {
                        held = frame("liftedCard")?.height
                    }
                    let mine = model.timeline?.blocks.filter { $0.block.stepId == notes } ?? []
                    report("a step's row, the same: its block moves, at its 45 minutes, as the card showed (\(held.map { "\(Int($0))" } ?? "none") points)",
                           mine.map(\.id) == [notesBlock] && mine.first?.block.minutes == 45 && mine.first?.state == .pending
                           && held.map { abs($0 - 44) < 2 } == true)
                }
                if let entry = model.stepEntry(notes) { model.tapStep(entry) }
                try await Task.sleep(for: .milliseconds(300))
                report("a step done before its block's time shows ✓ there",
                       block(notesBlock)?.state == .pending && ticked(notesBlock))
                // The edge under the words still resizes: the words take no click.
                if let g = need("block:\(gymBlock)", "the gym's block") {
                    try await drag(from: NSPoint(x: g.minX + 14, y: g.maxY - 4), to: NSPoint(x: g.minX + 14, y: g.maxY + 11))
                    report("dragged by the top edge, over its title, a block starts a quarter hour earlier and keeps its end",
                           block(gymBlock)?.block.start == at(13, 45) && block(gymBlock)?.block.minutes == 45)
                }
                // Its notification's Done, then an old one's: the second does nothing.
                model.handle(.answer(trainBlock))
                let once = model.row(train)?.isDone == true && block(trainBlock)?.state == .done
                model.handle(.answer(trainBlock))
                report("answered from its notification, a task is done; again, it stays done, and nothing complains",
                       once && model.row(train)?.isDone == true && model.row(train)?.todayAmount == 1 && model.notice == nil)
                // A done task's block dropped on Goals & Later: off the timeline, still done, and why.
                model.putBackBelow(trainBlock, itemId: train, at: 0)
                report("a done task's block put below leaves the timeline, keeps its tick and says why it stays",
                       block(trainBlock) == nil && model.row(train)?.isDone == true && listed(train)
                       && model.notice == AppModel.message(for: StaysOnToday.doneToday))
                // Two hours on: a goal's two blocks over at 12:30 and 13:00, the second in a narrow
                // column beside a task's only step.
                clock.shift = 2 * 3600
                let stretch = try task("Stretch", .goal(target: 5)), bag = try task("Pack the bag")
                try clew.moveToToday(itemId: stretch)
                let passport = try clew.addStep(taskId: bag, title: "Passport").id
                let wide = try clew.placeOnTimeline(itemId: stretch, start: at(12), minutes: 30).id
                let narrow = try clew.addBlock(after: wide).id
                let bagBlock = try clew.placeStepOnTimeline(stepId: passport, start: at(12, 30), minutes: 30).id
                model.refresh()
                try await Task.sleep(for: .milliseconds(400))
                /// Its "Done?" is at the block's right end.
                @MainActor func atTheEnd(_ id: UUID) -> Bool {
                    guard let b = frame("block:\(id)"), let a = frame("ask:\(id)") else { return false }
                    return (0...5).contains(b.maxX - a.maxX)
                }
                report("on one line \"Done?\" ends it, after a goal's count, which a narrow column leaves out",
                       atTheEnd(wide) && atTheEnd(narrow) && frame("blockCount:\(narrow)") == nil
                       && before("blockCount:\(wide)", "ask:\(wide)"))
                if let b = need("block:\(narrow)", "the second Stretch block") {
                    let picked = try await pick("+1", at: NSPoint(x: b.minX + 20, y: b.midY))
                    report("right-click › +1 on a goal's later block answers that one, not the earlier",
                           picked && model.row(stretch)?.progressAmount == 1 && block(narrow)?.state == .done
                           && block(wide)?.state == .asking)
                }
                // The second click of a slow double-click comes when the question is gone.
                if let a = need("ask:\(wide)", "the first Stretch block's Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY), clicks: 2, apart: .milliseconds(250))
                    report("a slow double-click on \"Done?\" adds one too, and opens no details",
                           model.row(stretch)?.progressAmount == 2 && block(wide)?.state == .done && opened.ids.isEmpty)
                }
                if let a = need("ask:\(bagBlock)", "the passport's Done?") {
                    try await click(NSPoint(x: a.midX, y: a.midY))
                    report("a task's last step answered finishes the task and offers its rating dots",
                           model.row(bag)?.isDone == true && block(bagBlock)?.state == .done && model.ratingPrompt?.itemId == bag)
                }
                // A block's end that comes after the refresh has decided the blocks, and before it
                // sets the timer for the next one: that one was missed until something else changed.
                let garden = try clew.placeOnTimeline(itemId: try task("Water the garden"), start: at(14), minutes: 15).id
                model.refresh()
                try await Task.sleep(for: .milliseconds(500))
                clock.shift += at(14, 15).timeIntervalSince(clock.now()) - 5
                clock.perLook = 1
                model.refresh()
                clock.perLook = 0
                let passed = block(garden)?.state == .pending && clock.now() > at(14, 15), refreshes = model.refreshes
                try await Task.sleep(for: .milliseconds(2200))
                report("a block whose end passes while the list refreshes asks a moment later, after a refresh or two (\(model.refreshes - refreshes))",
                       passed && block(garden)?.state == .asking && model.refreshes - refreshes <= 3)
                let settled = model.refreshes
                try await Task.sleep(for: .milliseconds(2500))
                report("… and the list then refreshes no more by itself", model.refreshes == settled)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("ask test failed:", error)
                exit(1)
            }
        }
    }

    /// Clew counts as the active app, whatever is in front: SwiftUI drops a drag otherwise.
    private static func countAsActive() {
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        guard let getter = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive)) else { return }
        method_setImplementation(getter, imp_implementationWithBlock(yes))
    }

    /// Counts as key whatever app is in front: clicks and drags land as in the open menu.
    private final class AlwaysKeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }

    /// The pages the list opened.
    @MainActor private final class AskProbe { var ids: [UUID] = [] }

    /// The list, noting each page it opens and staying on the list.
    private struct AskListHarness: View {
        let model: AppModel
        let probe: AskProbe
        @State private var screen: Screen = .list
        var body: some View {
            TodayListView(model: model, screen: $screen)
                .onChange(of: screen) { _, now in
                    if case .detail(let id) = now { probe.ids.append(id) }
                    if now != .list { screen = .list }
                }
        }
    }
}
#endif
