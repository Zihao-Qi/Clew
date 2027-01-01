#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewGateway
import ClewStore
import SwiftUI
import UserNotifications

/// The clock of the timeline checks: 12:05 on the current Clew day, then running as
/// time does. A block placed "now" always has the afternoon below it: at 02:45 (CI runs
/// in UTC) the checks ran off the day's end at 4 a.m. (2026-12-03).
final class MiddayClock: Clock, @unchecked Sendable {
    private let offset: TimeInterval
    /// Moves it on, e.g. a day for the rollover.
    var shift: TimeInterval = 0

    init() {
        let real = Date()
        let day = (try? Clew(store: SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone()).currentDay())
        // Clew's days are Gregorian, whatever the Mac's calendar (Gemini review).
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var parts = DateComponents()
        parts.year = day?.year
        parts.month = day?.month
        parts.day = day?.day
        parts.hour = 12
        parts.minute = 5
        offset = (calendar.date(from: parts) ?? real).timeIntervalSince(real)
    }

    func now() -> Date { Date().addingTimeInterval(offset + shift) }
}

/// Development only: render each screen to a PNG with sample data, then exit.
/// `CLEW_RENDER_PNG=1 Clew.app/Contents/MacOS/Clew` writes into the container's tmp
/// folder and prints the path. It never opens the real database.
@MainActor
enum Snapshot {
    /// `CLEW_FETCH_TITLE=<url>`: fetch one title through the sandboxed app and print it.
    static func fetchTitleAndExit(_ link: String) -> Never {
        Task { @MainActor in
            let model = AppModel(clew: nil)
            let title = await model.fetchTitle(for: URL(string: link)!)
            print("title:", title ?? "<nil>")
            exit(title == nil ? 1 : 0)
        }
        RunLoop.main.run()
        exit(1)
    }

    /// `CLEW_RECONCILE_TEST=1`: checks the adapter against the real notification
    /// center with far-future requests (year 2030, never shown), then removes them.
    static func reconcileTestAndExit() -> Never {
        Task { @MainActor in
            AppModel.foldDefaults = UserDefaults(suiteName: "clew-reconcile-test")!
            let adapter = NotificationsAdapter { _ in }
            let fire = Date(timeIntervalSince1970: 1_900_000_000)
            func plan(_ titles: [String]) -> [PlannedNotification] {
                titles.enumerated().map { i, t in
                    PlannedNotification(id: "clew.selftest.\(i)", fireAt: fire.addingTimeInterval(Double(i) * 60),
                                        content: .reminder(itemId: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(i)")!,
                                                           title: t, canOpen: false), timing: .moment)
                }
            }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            print("authorization:", settings.authorizationStatus.rawValue, "(2 = authorized)")
            let before = await adapter.pendingIds().filter { !$0.hasPrefix("clew.selftest") }
            await adapter.applyNow(plan(["a", "b", "c"]))
            print("1 add:", adapter.lastChange.added, "remove:", adapter.lastChange.removed)
            await adapter.applyNow(plan(["a", "b", "c"]))
            print("2 same plan → add:", adapter.lastChange.added, "remove:", adapter.lastChange.removed)
            await adapter.applyNow(plan(["a", "B", "c"]))
            print("3 one title changed → add:", adapter.lastChange.added, "remove:", adapter.lastChange.removed)
            print("  pending:", await adapter.pendingIds().filter { $0.hasPrefix("clew.selftest") })
            await adapter.applyNow([])
            print("4 empty plan → remove:", adapter.lastChange.removed)
            let after = await adapter.pendingIds()
            print("  left:", after.filter { $0.hasPrefix("clew.selftest") }, "others untouched:", before.allSatisfy(after.contains) || before.isEmpty)
            exit(0)
        }
        RunLoop.main.run()
        exit(1)
    }

    /// `CLEW_CLICK_TEST=1`: real mouse clicks on one goal row in an off-screen window;
    /// prints what each click did. In-memory data; opens nothing.
    /// Limitations: one run showed "details +0" for every row tap while buttons still
    /// worked; the cause is unproven (possibly the test window not becoming active).
    /// Hover can't be simulated. Both are checked by hand.
    static func startClickTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1)) // let NSApplication start its event loop
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                let goal = try clew.addItem(NewItem(title: "ML course", url: URL(string: "https://course.example"),
                                                    shape: .goal(target: 30)))
                // Enough +1s for every click on − below to have one to undo.
                for _ in 0..<8 { try clew.checkIn(itemId: goal.id) }
                let model = AppModel(clew: clew, notify: false)
                var opened: [URL] = []
                model.urlOpener = { opened.append($0) }
                var details = 0
                // Goals live in Goals & Later (SPEC 2026-11-15).
                @MainActor func row() -> TodayRow { model.row(goal.id)! }
                // A live row: re-rendered from the model like the app's list (a fixed row
                // value would keep rating the tick that existed when the test began).
                let host = NSHostingView(rootView: LiveRow(model: model, onOpen: { details += 1 }, itemId: goal.id).frame(width: 340))
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                print("window up", size); fflush(stdout)
                try await Task.sleep(for: .milliseconds(400))

                @MainActor func click(_ x: CGFloat, y: CGFloat = size.height / 2) async throws {
                    let p = host.convert(NSPoint(x: x, y: y), to: nil)
                    // Real timestamps and a short press, like a person's click: a tap
                    // recognizer can ignore events stamped 0.
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.06,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: i,
                                                   clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
                        NSApp.postEvent(e, atStart: false) // the queue, so a button's tracking loop sees mouseUp
                    }
                    try await Task.sleep(for: .milliseconds(250))
                }
                let titleWidth = ("ML course" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
                let spots: [(String, CGFloat)] = [
                    ("circle", 22), ("title", 60), ("link mark", 44 + titleWidth + 4 + 7),
                    ("blank space", 175), ("bar", 230), ("count", 290), ("minus", 322),
                    // The right margin beside − undoes since 2026-11-19 (−'s reach).
                    ("left margin", 4), ("right margin", 336),
                ]
                // Near misses around − (user, 2026-11-19: they opened the details instead of
                // undoing): its target reaches the row's end and the row's height.
                let nearMinus: [(String, CGFloat, CGFloat)] = [
                    ("− left reach", 314, 0), ("− right", 330, 0), ("− row end", 337, 0),
                    ("− above", 322, 11), ("− below", 322, -11),
                ]
                for (name, x, dy) in nearMinus {
                    let before = (details, row().todayAmount)
                    try await click(x, y: size.height / 2 + dy)
                    print(String(format: "%-12@ x=%3.0f dy=%+2.0f → details %+d, today's +1s %+d", name as NSString, x, dy,
                                 details - before.0, row().todayAmount - before.1)); fflush(stdout)
                }
                for (name, x) in spots + [("top padding", 150), ("bottom padding", 150)] {
                    let y: CGFloat = name == "top padding" ? size.height - 2 : name == "bottom padding" ? 2 : size.height / 2
                    let before = (details, row().todayAmount, opened.count)
                    try await click(x, y: y)
                    print(String(format: "%-12@ x=%3.0f → details %+d, today's +1s %+d, links opened %+d", name as NSString, x,
                                 details - before.0, row().todayAmount - before.1, opened.count - before.2)); fflush(stdout)
                }
                // With no +1 today, − is hidden and its place opens the details like the rest.
                while row().todayAmount > 0 { model.undo(row()) }
                try await Task.sleep(for: .milliseconds(300))
                let hiddenBefore = (details, row().todayAmount)
                try await click(330)
                print("hidden −: x=330 → details", details - hiddenBefore.0, "| today's +1s", row().todayAmount - hiddenBefore.1)
                // Rating dots on. A goal's +1 shows no dots, so the count stays visible
                // while ticking (goals are rated on hover, which can't be simulated).
                model.setRatingsEnabled(true)
                model.refresh()
                let countBefore = row().progressAmount
                try await click(22)
                try await click(22)
                print("goal: no dots after +1s:", model.ratingPrompt == nil,
                      "| count grew by 2:", row().progressAmount == countBefore + 2)
                // A habit's tick shows the hint; its fifth dot records "great"; unrated, they fade.
                let habit = try clew.addItem(NewItem(title: "Stretch", shape: .habit(.daily)))
                model.refresh()
                let habitHost = NSHostingView(rootView: LiveRow(model: model, onOpen: {}, itemId: habit.id).frame(width: 340))
                let habitWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -9_000, width: 340, height: size.height),
                                           styleMask: [.titled], backing: .buffered, defer: false)
                habitWindow.contentView = habitHost
                habitWindow.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(400))
                @MainActor func clickHabit(_ x: CGFloat) async throws {
                    let p = habitHost.convert(NSPoint(x: x, y: size.height / 2), to: nil)
                    for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                        let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.06,
                                                   windowNumber: habitWindow.windowNumber, context: nil, eventNumber: i,
                                                   clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
                        NSApp.postEvent(e, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(300))
                }
                @MainActor func habitRow() -> TodayRow? { model.today?.rows.first { $0.id == habit.id } }
                try await clickHabit(22)
                print("habit: dots shown after a tick:", model.ratingPrompt?.itemId == habit.id)
                try await clickHabit(321)             // the fifth dot at the right end
                print("habit: rated:", habitRow()?.lastTickToday?.rating.map(String.init) ?? "none")
                try await clickHabit(22)              // undo the tick
                try await clickHabit(22)              // tick again, leave it unrated
                try await Task.sleep(for: .milliseconds(4500))
                print("habit: dots gone 4.5 s after an unrated tick:", model.ratingPrompt == nil)
                exit(0)
            } catch {
                print("click test failed:", error)
                exit(1)
            }
        }
    }

    private struct LiveRow: View {
        let model: AppModel
        let onOpen: () -> Void
        var itemId: UUID? = nil
        var body: some View {
            if let row = itemId.flatMap({ model.row($0) }) ?? model.today?.rows.first {
                RowView(row: row, model: model, onEdit: {}, onOpen: onOpen)
            }
        }
    }

    /// `CLEW_NEWTASK_TEST=1`: the timeline's double-click (SPEC 2026-11-13) with real
    /// mouse and key events in an off-screen window: what a double-click, typing, Return,
    /// Esc, a click away and the window losing the keyboard do. In-memory data. Input
    /// methods, the Delete key over a hovered task and the real menu are checked by hand.
    static func startNewTaskTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let model = AppModel(clew: clew, notify: false)
                model.refresh()
                let probe = NewTaskProbe()
                let host = NSHostingView(rootView: NewTaskHarness(model: model, probe: probe).frame(width: 360))
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(600))
                var number = 0
                /// The window takes the keyboard back before each action: the Mac may be in use
                /// while this runs (as in the Steps check). Another app in front is said so.
                var failures = 0, lostFront = false, gaveUp = false
                @MainActor func focus() async throws {
                    let top = probe.topQuarter
                    // Twice at most: the window can lose the keyboard again while the hours
                    // are put back (GPT Astra review).
                    for _ in 0..<2 {
                        var rekeyed = false
                        // Once another app has kept the front (the Mac in use), one quick try a click:
                        // waiting 2 s before each pushed a check past its limit (2026-12-15).
                        for _ in 0..<(gaveUp ? 1 : 10) where !(window.isKeyWindow && NSApp.isActive) {
                            if !NSApp.isActive { lostFront = true }
                            rekeyed = true
                            NSApp.activate(ignoringOtherApps: true)
                            window.makeKeyAndOrderFront(nil)
                            try await Task.sleep(for: .milliseconds(200))
                        }
                        if !NSApp.isActive { gaveUp = true }
                        // Taking the keyboard back re-centres the hours on now: they go back
                        // where they were, so a spot worked out before still hits (CI flake,
                        // 2026-12-11).
                        guard rekeyed, let top else { return }
                        probe.scroll?(top)
                        try await Task.sleep(for: .milliseconds(300))
                        if gaveUp { return }   // no second pass while another app keeps the front (Gemini)
                    }
                }
                /// Points from the window content's top-left.
                @MainActor func mouse(_ x: CGFloat, _ yFromTop: CGFloat, clicks: Int) async throws {
                    try await focus()
                    let p = NSPoint(x: x, y: size.height - yFromTop)
                    // Every press and release posted at once, stamped from one moment: posted
                    // with pauses, a busy main thread on CI spread a double-click over two single
                    // clicks (2026-12-11).
                    let start = ProcessInfo.processInfo.systemUptime
                    for n in 1...clicks {
                        for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                            number += 1
                            let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                       timestamp: start + Double((n - 1) * 3 + i) * 0.03,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: n, pressure: type == .leftMouseDown ? 1 : 0)!
                            NSApp.postEvent(e, atStart: false)
                        }
                    }
                    try await Task.sleep(for: .milliseconds(90 * clicks))
                    try await Task.sleep(for: .milliseconds(400))
                }
                @MainActor func key(_ chars: String, code: UInt16 = 0) async throws {
                    try await focus()
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, characters: chars,
                                                 charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
                        NSApp.postEvent(e, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(40))
                }
                @MainActor func type(_ text: String) async throws {
                    for c in text { try await key(String(c)) }
                    try await Task.sleep(for: .milliseconds(200))
                }
                /// One wheel scroll at points from the window content's top-left.
                @MainActor func wheel(_ x: CGFloat, _ yFromTop: CGFloat, sideways: Bool = false) async throws {
                    try await focus()
                    let p = window.convertPoint(toScreen: NSPoint(x: x, y: size.height - yFromTop))
                    let screenHeight = NSScreen.screens.first?.frame.height ?? 0
                    guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                           wheel1: sideways ? 0 : -40, wheel2: sideways ? -40 : 0, wheel3: 0) else { return }
                    cg.location = CGPoint(x: p.x, y: screenHeight - p.y)
                    cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
                    cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,
                                            value: Int64(window.windowNumber))
                    if let e = NSEvent(cgEvent: cg) {
                        NSApp.postEvent(e, atStart: false)
                    }
                    try await Task.sleep(for: .milliseconds(150))
                }
                @MainActor func titles() -> [String] { (model.today?.rows ?? []).map(\.item.title) }
                @MainActor func report(_ name: String, _ ok: Bool) {
                    if !ok { failures += 1 }
                    print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : ""); fflush(stdout)
                }
                let x: CGFloat = 200, y1: CGFloat = 100, y2: CGFloat = 250

                print("window up", size, "key:", window.isKeyWindow); fflush(stdout)
                // Where the hours start, measured: below the card's inset and its day line
                // (SPEC "Other days", 2026-12-09; it was a fixed 8 points before the day line).
                let hoursTop = probe.geometry.viewport.minY
                report("the hours start below the day line (\(hoursTop))", hoursTop > 20 && hoursTop < y1)
                // Clew's scroll marker (user, 2026-12-06): never for the hours moving by
                // themselves (set from outside, or the jump back to now on becoming key),
                // shown while the user scrolls, gone soon after.
                try await focus()
                try await Task.sleep(for: .milliseconds(300))
                let start = probe.topQuarter ?? 0
                probe.scroll?(start >= 8 ? start - 8 : start + 8)
                try await Task.sleep(for: .milliseconds(300))
                let away = NSWindow(contentRect: NSRect(x: -10_000, y: -8_000, width: 50, height: 50),
                                    styleMask: [.titled], backing: .buffered, defer: false)
                away.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(200))
                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(300))
                away.orderOut(nil)
                report("the hours moving by themselves show no scroll marker (\(probe.markerShows))",
                       probe.topQuarter == start && probe.markerShows == 0)
                try await wheel(x, 150)
                report("scrolling the hours shows the scroll marker", probe.markerShown)
                try await Task.sleep(for: .milliseconds(1200))
                report("the marker goes once the hours stop", !probe.markerShown)
                // A sideways swipe moves nothing: no marker.
                let shows = probe.markerShows
                try await wheel(x, 150, sideways: true)
                report("a sideways swipe shows no scroll marker", probe.markerShows == shows && !probe.markerShown)
                // Closing the menu within the fade takes it away at once (no fade during
                // the jump to now when it opens again).
                try await wheel(x, 150)
                away.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(100))
                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(200))
                away.orderOut(nil)
                report("closing the menu takes the marker away at once", !probe.markerShown)
                // A scroll made in code while the menu does not have the keyboard: none.
                away.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(200))
                let unkeyed = probe.markerShows
                let p = window.convertPoint(toScreen: NSPoint(x: x, y: size.height - 150))
                if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0) {
                    cg.location = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
                    if let e = NSEvent(cgEvent: cg) { NSApp.postEvent(e, atStart: false) }
                }
                try await Task.sleep(for: .milliseconds(200))
                report("a scroll while the menu is not key shows no marker", probe.markerShows == unkeyed)
                away.orderOut(nil)
                // The list scrolling the hours at an edge (a row or step dragged there).
                try await focus()
                try await Task.sleep(for: .milliseconds(300))
                probe.edgeScrolling?(true)
                try await Task.sleep(for: .milliseconds(100))
                probe.scroll?((probe.topQuarter ?? 0) + 1)
                try await Task.sleep(for: .milliseconds(200))
                report("the list scrolling the hours at an edge shows the marker", probe.markerShown)
                probe.edgeScrolling?(false)
                try await Task.sleep(for: .milliseconds(1000))
                try await focus()
                probe.scroll?(start)
                try await Task.sleep(for: .milliseconds(300))
                try await mouse(x, y1, clicks: 1)
                report("a single click opens nothing", probe.draft == nil)
                try await mouse(x, y1, clicks: 2)
                let first = probe.draft
                report("a double-click opens the box", first != nil)
                try await type("Write intro")
                try await key("\r", code: 36)
                let made = model.today?.rows.first { $0.item.title == "Write intro" }
                let block = model.timeline?.blocks.first { $0.block.itemId == made?.id }
                report("Return makes the task and its block there, and closes the box",
                       made != nil && block?.block.start == first?.start && block?.block.minutes == first?.minutes
                       && probe.draft == nil)

                try await mouse(x, y2, clicks: 2)
                report("a second box opens", probe.draft != nil)
                try await type("dropped")
                try await key("\u{1b}", code: 53)
                report("Esc drops it", probe.draft == nil && !titles().contains("dropped"))

                // A link typed key by key is loaded once typing pauses, not at every key
                // (Opus review, 2026-12-07); one that stops being a bare link in time is not
                // loaded. Counted, never sent: the load is swapped for one with no network.
                model.loadTitle = { _ in nil }
                try await mouse(x, y2, clicks: 2)
                var fetches = model.titleFetches
                try await type("http://127.0.0.1:9/a")
                try await Task.sleep(for: AppModel.typingPause + .milliseconds(400))
                report("a typed link is loaded once, at the link typed (\(model.titleFetches - fetches))",
                       probe.draft != nil && model.titleFetches - fetches == 1
                       && model.lastTitleFetch?.absoluteString == "http://127.0.0.1:9/a")
                try await key("\u{1b}", code: 53)
                try await mouse(x, y2, clicks: 2)
                fetches = model.titleFetches
                try await type("http://127.0.0.1:9/b x")
                try await Task.sleep(for: AppModel.typingPause + .milliseconds(400))
                // Return saves what was typed: proof that the link and the words both went in.
                try await key("\r", code: 36)
                let typedLink = model.today?.rows.first { $0.item.title == "x" }
                report("a link with words typed after it is not loaded (\(model.titleFetches - fetches))",
                       model.titleFetches == fetches && typedLink?.item.url?.absoluteString == "http://127.0.0.1:9/b")
                if let typedLink { model.delete(typedLink.id) }
                try await Task.sleep(for: .milliseconds(200))

                // A page's title that holds another link: the pasted one stays the link, and
                // never lands among the words (2027-01-01). Edited before Return: still the page's.
                for (page, more, title, origin, fromWeb) in [
                    ("Plans https://other.org/p", "", "Plans https://other.org/p", TitleOrigin.fetched, FromWeb.address),
                    ("Sea birds", " today", "Sea birds today", .typed, .page),
                ] {
                    model.loadTitle = { _ in page }
                    try await mouse(x, y2, clicks: 2)
                    try await type("http://127.0.0.1:9/secret")
                    try await Task.sleep(for: AppModel.typingPause + .milliseconds(400))
                    try await type(more)
                    try await key("\r", code: 36)
                    let filled = model.today?.rows.first { $0.item.url?.absoluteString == "http://127.0.0.1:9/secret" }?.item
                    report("the box keeps a page's title and its link apart (\(filled?.title ?? "none"))",
                           filled?.title == title && filled?.titleOrigin == origin && filled?.fromWeb == fromWeb)
                    if let filled { model.delete(filled.id) }
                    try await Task.sleep(for: .milliseconds(200))
                }
                model.loadTitle = { _ in nil }

                try await mouse(x, y2, clicks: 2)
                try await type("clicked away")
                let wasOpen = probe.draft != nil          // not vacuous (Gemini review)
                try await mouse(x, y1 + 120, clicks: 1)
                report("a click elsewhere drops it", wasOpen && probe.draft == nil && !titles().contains("clicked away"))

                try await mouse(x, y2, clicks: 2)
                let before = probe.draft
                try await type("moved")
                try await mouse(x, y2 + 60, clicks: 2)
                report("a double-click elsewhere opens a new box there",
                       probe.draft != nil && probe.draft?.id != before?.id && probe.draft?.start != before?.start)
                try await key("\r", code: 36)
                report("the new box starts empty: Return makes nothing", probe.draft == nil
                       && titles() == ["Write intro"])
                print("  draft:", probe.draft as Any, "titles:", titles(), "first responder:",
                      window.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "none")

                @MainActor func drag(_ x: CGFloat, from y0: CGFloat, to y1: CGFloat) async throws {
                    func post(_ type: NSEvent.EventType, _ y: CGFloat) {
                        number += 1
                        let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: size.height - y), modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: number, clickCount: 1,
                                                   pressure: type == .leftMouseUp ? 0 : 1)!
                        NSApp.postEvent(e, atStart: false)
                    }
                    try await focus()
                    post(.leftMouseDown, y0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...6 {
                        post(.leftMouseDragged, y0 + (y1 - y0) * CGFloat(i) / 6)
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    post(.leftMouseUp, y1)
                    try await Task.sleep(for: .milliseconds(400))
                }
                if let block {
                    let opened = probe.opened
                    // Its middle: since the top edge resizes (2026-12-01), a press near the top
                    // is the top grip's.
                    let blockY = hoursTop + TimelineMetrics.y(block.block.start, in: model.timeline!)
                        - CGFloat(probe.topQuarter ?? 0) * CGFloat(TimelineMetrics.quarter) * TimelineMetrics.pointsPerMinute
                        + CGFloat(block.block.minutes) * TimelineMetrics.pointsPerMinute / 2
                    try await mouse(x, blockY, clicks: 1)
                    report("a single click on a block opens nothing (user, 2026-12-01)", probe.opened == opened)
                    try await mouse(x, blockY, clicks: 2)
                    report("a double-click on a block opens its details and no box",
                           probe.opened == opened + 1 && probe.draft == nil)
                    probe.draft = nil
                    let drags = probe.blockDrags
                    try await drag(x, from: blockY, to: blockY + 60)
                    report("a drag on a block moves the block and makes no box",
                           probe.draft == nil && probe.blockDrags > drags)
                }

                // A drag on empty space (SPEC 2026-11-19): down, then up; the box opens on
                // the block it showed, and Return makes a task that long.
                @MainActor func expected(from y0: CGFloat, to y1: CGFloat) -> (start: Date, minutes: Int) {
                    let top = CGFloat(probe.topQuarter ?? 0) * CGFloat(TimelineMetrics.quarter) * TimelineMetrics.pointsPerMinute
                    let minutes = { (y: CGFloat) in Double((y - hoursTop + top) / TimelineMetrics.pointsPerMinute) }
                    return Clew.sweep(pressMinutes: minutes(y0), pointerMinutes: minutes(y1), day: model.timeline!)
                }
                probe.draft = nil
                let down = expected(from: 60, to: 157)
                try await drag(x, from: 60, to: 157)
                report("a drag down opens the box on its block (\(probe.draft?.minutes ?? 0) min, expected \(down.minutes))",
                       probe.draft?.start == down.start && probe.draft?.minutes == down.minutes && down.minutes > 30)
                try await type("Deep work")
                try await key("\r", code: 36)
                let deep = model.today?.rows.first { $0.item.title == "Deep work" }
                let deepBlock = model.timeline?.blocks.first { $0.block.itemId == deep?.id }
                report("Return makes the task with the drag's length",
                       deepBlock?.block.start == down.start && deepBlock?.block.minutes == down.minutes)
                let up = expected(from: 300, to: 230)
                try await drag(x, from: 300, to: 230)
                report("a drag up covers the pressed quarter and up to the pointer (\(probe.draft?.minutes ?? 0) min)",
                       probe.draft?.start == up.start && probe.draft?.minutes == up.minutes && up.minutes >= 60)
                try await key("\u{1b}", code: 53)
                report("Esc after a drag makes nothing", probe.draft == nil && !titles().contains(""))
                // Held at the bottom edge, the hours scroll and the block keeps growing.
                // From 22:00 the hours open at the day's end, with nothing below to scroll
                // to (checked at 15:48 with them put there: failed without this). So from
                // five hours away from every block made here (earlier, or later before
                // 11:00, where wide time labels put the press on one), then back (Gemini
                // review: later clicks count from there). Focused once, first: becoming
                // key centres the hours on now.
                try await focus()
                let opened = probe.topQuarter ?? 0
                probe.scroll?(opened >= 20 ? opened - 20 : opened + 20)
                try await Task.sleep(for: .milliseconds(300))
                let edgeY = hoursTop + TimelineMetrics.height - 6
                let topBefore = probe.topQuarter ?? 0
                let still = expected(from: 60, to: edgeY)
                func post(_ type: NSEvent.EventType, _ y: CGFloat) {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: size.height - y), modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                }
                post(.leftMouseDown, 60)
                try await Task.sleep(for: .milliseconds(50))
                for i in 1...6 { post(.leftMouseDragged, 60 + (edgeY - 60) * CGFloat(i) / 6); try await Task.sleep(for: .milliseconds(40)) }
                try await Task.sleep(for: .milliseconds(1000))
                report("a drag held at the edge shows the scroll marker", probe.markerShown)
                post(.leftMouseUp, edgeY)
                try await Task.sleep(for: .milliseconds(400))
                report("held at the bottom edge, the hours scroll and the block grows (\(still.minutes) → \(probe.draft?.minutes ?? 0) min)",
                       (probe.topQuarter ?? 0) > topBefore && (probe.draft?.minutes ?? 0) > still.minutes)
                try await key("\u{1b}", code: 53)
                probe.scroll?(opened)
                try await Task.sleep(for: .milliseconds(300))

                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(300))
                try await mouse(x, y2, clicks: 2)
                try await type("lost focus")
                print("  main window key before:", window.isKeyWindow)
                let other = NSWindow(contentRect: NSRect(x: -10_000, y: -8_000, width: 50, height: 50),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                let boxOpen = probe.draft != nil          // not vacuous (Gemini review)
                other.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(400))
                report("the window losing the keyboard drops it",
                       boxOpen && probe.draft == nil && !titles().contains("lost focus"))
                print("  other key:", other.isKeyWindow, "main key:", window.isKeyWindow, "draft:", probe.draft as Any)

                // Add's own box reads a page's title the same way.
                other.orderOut(nil)
                model.loadTitle = { _ in "Sea birds" }
                var added = false
                window.makeKeyAndOrderFront(nil)
                try await focus()
                let add = NSHostingView(rootView: AddView(model: model) { added = true }.frame(width: 360))
                window.contentView = add
                try await Task.sleep(for: .milliseconds(600))
                // The view was put into a window already in front: its field may not have taken
                // the keyboard by itself (CI, 2027-01-01).
                func field(in view: NSView) -> NSTextField? {
                    if let f = view as? NSTextField, f.isEditable { return f }
                    return view.subviews.lazy.compactMap { field(in: $0) }.first
                }
                let nameField = field(in: add)
                if nameField?.currentEditor() == nil { window.makeFirstResponder(nameField) }
                report("Add's field has the keyboard", nameField?.currentEditor() != nil)
                try await type("http://127.0.0.1:9/add")
                try await Task.sleep(for: AppModel.typingPause + .milliseconds(400))
                print("  Add after the title came:", nameField?.stringValue ?? "no field")
                try await type(" again")
                print("  Add before Return:", nameField?.stringValue ?? "no field")
                try await key("\r", code: 36)
                let fromAdd = model.today?.rows.first { $0.item.url?.absoluteString == "http://127.0.0.1:9/add" }?.item
                report("Add keeps a page's title and its link apart (\(fromAdd?.title ?? "none"))",
                       added && fromAdd?.title == "Sea birds again" && fromAdd?.titleOrigin == .typed && fromAdd?.fromWeb == .page)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("new task test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_EVENT_TEST=1`: editing calendar events on the timeline (SPEC 2026-11-19) with
    /// real mouse and key events, against made-up events (never the user's calendar).
    static func startEventTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setCalendarShown(true)
                let model = AppModel(clew: clew, notify: false)
                model.refresh()
                guard let day = model.timeline else { print("no timeline"); exit(1) }
                let now = day.start.addingTimeInterval((model.now().timeIntervalSince(day.start) / 900).rounded(.down) * 900)
                let fake = FakeCalendar(now: now, shared: true)
                model.calendarSource = fake
                model.refresh()
                let probe = NewTaskProbe()
                let host = NSHostingView(rootView: NewTaskHarness(model: model, probe: probe).frame(width: 360))
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height + 60),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await Task.sleep(for: .milliseconds(800))
                var number = 0
                /// The window takes the keyboard back before each action: the Mac may be in use
                /// while this runs (as in the Steps check). Another app in front is said so.
                var failures = 0, lostFront = false, gaveUp = false
                @MainActor func focus() async throws {
                    // Once another app has kept the front (the Mac in use), one quick try a click:
                    // waiting 2 s before each pushed a check past its limit (2026-12-15).
                    for _ in 0..<(gaveUp ? 1 : 10) where !(window.isKeyWindow && NSApp.isActive) {
                        if !NSApp.isActive { lostFront = true }
                        NSApp.activate(ignoringOtherApps: true)
                        window.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    if !NSApp.isActive { gaveUp = true }
                }
                let height = window.contentView!.frame.height
                func post(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1, at time: TimeInterval? = nil) {
                    number += 1
                    NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [],
                                                       timestamp: time ?? ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: number,
                                                       clickCount: clicks,
                                                       pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
                }
                /// `y` is read after taking the keyboard back, which re-centres the hours (CI
                /// flake, 2026-12-11): a spot read before it could miss.
                @MainActor func click(_ x: CGFloat, _ yNow: @autoclosure () -> CGFloat, clicks: Int = 1) async throws {
                    try await focus()
                    let y = yNow()
                    // Every press and release posted at once, stamped from one moment (as in
                    // #189: posted with pauses, a busy main thread on CI split a double-click).
                    let start = ProcessInfo.processInfo.systemUptime
                    for n in 1...clicks {
                        post(.leftMouseDown, x, y, clicks: n, at: start + Double((n - 1) * 3) * 0.03)
                        post(.leftMouseUp, x, y, clicks: n, at: start + Double((n - 1) * 3 + 1) * 0.03)
                    }
                    try await Task.sleep(for: .milliseconds(400 + 90 * clicks))
                }
                @MainActor func drag(_ x: CGFloat, from y0Now: @autoclosure () -> CGFloat, to y1Now: @autoclosure () -> CGFloat) async throws {
                    try await focus()
                    let y0 = y0Now(), y1 = y1Now()
                    post(.leftMouseDown, x, y0)
                    try await Task.sleep(for: .milliseconds(50))
                    for i in 1...6 {
                        post(.leftMouseDragged, x, y0 + (y1 - y0) * CGFloat(i) / 6)
                        try await Task.sleep(for: .milliseconds(40))
                    }
                    post(.leftMouseUp, x, y1)
                    try await Task.sleep(for: .milliseconds(400))
                }
                @MainActor func key(_ chars: String, code: UInt16) async throws {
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
                @MainActor func report(_ name: String, _ ok: Bool) {
                    if !ok { failures += 1 }
                    print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : ""); fflush(stdout)
                }
                /// An event's top in the window, by its id, as it is now.
                @MainActor func top(_ id: String) -> CGFloat {
                    let e = fake.timed.first { $0.id == id }!
                    return probe.geometry.contentTop + TimelineMetrics.y(e.start, in: day)
                }
                @MainActor func event(_ id: String) -> CalendarEvent { fake.timed.first { $0.id == id }! }
                let x: CGFloat = 200
                let call = event("call"), standup = event("standup")
                print("window up", size, "contentTop", probe.geometry.contentTop, "call top", top("call")); fflush(stdout)

                // A double-click: its page; one click does nothing (user, 2026-12-01). First
                // a click on empty hours: an off-screen window may drop its first click.
                try await click(x, top("call") - 100)
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000)))
                try await click(x, top("call") + 10)
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000)))
                report("one click on an event you may change opens nothing", probe.eventsOpened == 0)
                try await click(x, top("call") + 10, clicks: 2)
                report("a double-click on it opens its page and makes no task", probe.eventsOpened == 1 && probe.draft == nil)

                // Drag: moved by whole quarter hours, saved at once.
                try await drag(x, from: top("call") + 10, to: top("call") + 10 + 31)
                let moved = fake.changes.last
                report("a drag moves it by quarter hours, its length kept (\(moved.map { $0.start.timeIntervalSince(call.start) / 60 } ?? -1) min)",
                       moved?.id == "call" && moved?.start == call.start.addingTimeInterval(1800)
                       && moved?.end == call.end.addingTimeInterval(1800) && moved?.span == .thisEvent)
                report("a drag on it makes no task", probe.draft == nil)
                report("Undo is offered: Moved", model.lastEventChange?.change.kind == .moved)
                model.undoEventChange()
                report("Undo puts it back", event("call").start == call.start && event("call").end == call.end)

                // Changed in Calendar after the drag, its title or its end: Undo leaves that
                // change (GPT review).
                for (title, later) in [("Call with Sam and Kim", 0.0), (call.title, 900.0)] {
                    try await drag(x, from: top("call") + 10, to: top("call") + 10 + 31)
                    guard let i = fake.timed.firstIndex(where: { $0.id == "call" }) else { continue }
                    let e = fake.timed[i]
                    fake.timed[i] = CalendarEvent(id: e.id, calendarId: e.calendarId, title: title, start: e.start,
                                                  end: e.end.addingTimeInterval(later), isAllDay: false, color: e.color,
                                                  canEdit: true)
                    let elsewhere = fake.timed[i], saved = fake.changes.count
                    model.undoEventChange()
                    report("Undo leaves a change made since in Calendar (\(later == 0 ? "title" : "end"))",
                           fake.changes.count == saved && event("call") == elsewhere && model.notice != nil)
                    fake.timed[i] = call                                    // as it was, for what follows
                    model.notice = nil
                    model.refresh()
                    try await Task.sleep(for: .milliseconds(300))
                }

                // Its bottom edge: the end only.
                // The edges read after focusing (the drag's autoclosures), not before.
                let callHeight = TimelineEventView.height(call.start, call.end)
                let before = fake.changes.count
                try await drag(x, from: top("call") + callHeight - 1, to: top("call") + callHeight - 1 + 30)
                let resized = fake.changes.count > before ? fake.changes.last : nil
                report("its bottom edge changes the end by quarter hours",
                       resized?.start == call.start && resized?.end == call.end.addingTimeInterval(1800))
                report("Undo is offered: Changed", model.lastEventChange?.change.kind == .changed)
                model.undoEventChange()

                // Its top edge: the start only, the end kept (user, 2026-12-01).
                let beforeTop = fake.changes.count
                try await drag(x, from: top("call") + 1, to: top("call") + 1 - 30)
                let started = fake.changes.count > beforeTop ? fake.changes.last : nil
                report("its top edge changes the start by quarter hours and keeps the end",
                       started?.start == call.start.addingTimeInterval(-1800) && started?.end == call.end)
                model.undoEventChange()
                try await Task.sleep(for: .milliseconds(300))

                // While dragged it lifts: a dragged block's shadow below it (user, 2026-12-01).
                // The same spot, 3 points below where the dragged event's bottom will be, at
                // rest and while the event is held there: held an hour earlier, that spot
                // (18 minutes after now) is outside every card both times (Gemini review).
                @MainActor func brightness(_ y: CGFloat) -> CGFloat {
                    guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                    else { return -1 }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
                    return rep.colorAt(x: Int((x * scale).rounded()), y: Int((y * scale).rounded()))?
                        .usingColorSpace(.sRGB)?.brightnessComponent ?? -1
                }
                try await focus()   // first: taking the keyboard back re-centres the hours
                let below = top("call") - 60 + TimelineEventView.height(call.start, call.end) + 3
                let rest = brightness(below)
                post(.leftMouseDown, x, top("call") + 10)
                try await Task.sleep(for: .milliseconds(50))
                for i in 1...6 {
                    post(.leftMouseDragged, x, top("call") + 10 - 61 * CGFloat(i) / 6)
                    try await Task.sleep(for: .milliseconds(40))
                }
                try await Task.sleep(for: .milliseconds(300))
                let held = brightness(below)
                post(.leftMouseUp, x, top("call") - 51)
                try await Task.sleep(for: .milliseconds(400))
                report("a dragged event lifts: a shadow below it (\(rest) → \(held))", held >= 0 && held < rest * 0.99)
                model.undoEventChange()
                try await Task.sleep(for: .milliseconds(300))

                // A repeating one waits for the question.
                var count = fake.changes.count
                try await drag(x, from: top("standup") + 7, to: top("standup") + 7 + 15)
                report("a repeating event waits: nothing saved yet",
                       fake.changes.count == count && model.pendingEventChange?.start == standup.start.addingTimeInterval(900))
                try await key("\r", code: 36)
                report("Return answers This event only",
                       fake.changes.count == count + 1 && fake.changes.last?.span == .thisEvent
                       && fake.changes.last?.start == standup.start.addingTimeInterval(900) && model.pendingEventChange == nil)
                model.undoEventChange()
                count = fake.changes.count
                try await drag(x, from: top("standup") + 7, to: top("standup") + 7 + 15)
                var waited = model.pendingEventChange != nil
                try await key("\u{1b}", code: 53)
                report("Esc puts it back", waited && fake.changes.count == count && model.pendingEventChange == nil)
                try await drag(x, from: top("standup") + 7, to: top("standup") + 7 + 15)
                waited = model.pendingEventChange != nil
                let other = NSWindow(contentRect: NSRect(x: -10_000, y: -8_000, width: 50, height: 50),
                                     styleMask: [.titled], backing: .buffered, defer: false)
                other.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(400))
                report("the window losing the keyboard puts it back",
                       waited && fake.changes.count == count && model.pendingEventChange == nil)
                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(400))

                // Someone else's event: as before, a double-click there makes a task.
                let opened = probe.eventsOpened
                try await focus()
                try await click(x, top("shared") + 10)
                report("a click on a read-only event opens nothing", probe.eventsOpened == opened)
                // Past the double-click interval, or the single click and the double's first
                // count as a double: the box opens early and the third click drops it (CI flake,
                // 2026-12-09). And the spot read after focusing: taking the keyboard back
                // re-centres the timeline.
                try await Task.sleep(for: .milliseconds(Int(NSEvent.doubleClickInterval * 1000) + 200))
                try await focus()
                try await click(x, top("shared") + 10, clicks: 2)
                report("a double-click on a read-only event opens the name box", probe.draft != nil)

                // The page (review): a title ending in a space, untouched, is no change; on a
                // repeating event, Return with the title focused answers "This event only".
                if let i = fake.timed.firstIndex(where: { $0.id == "standup" }) {
                    let e = fake.timed[i]
                    fake.timed[i] = CalendarEvent(id: e.id, calendarId: e.calendarId, title: "Standup ", start: e.start,
                                                  end: e.end, isAllDay: false, color: e.color, canEdit: true, repeats: true)
                }
                model.refresh()
                let page = model.calendarEvents!.timed.first { $0.id == "standup" }!
                window.contentView = NSHostingView(rootView: RootView(model: model, screen: .event(page)))
                try await Task.sleep(for: .milliseconds(900))
                let n = fake.changes.count
                // Twice: had it counted as a change, the second Return would answer the question.
                try await key("\r", code: 36)
                try await key("\r", code: 36)
                report("Save with nothing changed writes nothing (title ends in a space)", fake.changes.count == n)
                window.contentView = NSHostingView(rootView: RootView(model: model, screen: .event(page)))
                try await Task.sleep(for: .milliseconds(900))
                try await key("x", code: 7)
                try await key("\r", code: 36)
                report("Save on a repeating event asks first", fake.changes.count == n)
                try await key("\r", code: 36)
                report("then Return answers This event only (title \(fake.changes.last?.title ?? "-"))",
                       fake.changes.count == n + 1 && fake.changes.last?.span == .thisEvent
                       && fake.changes.last?.title.hasSuffix("x") == true)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("event test failed:", error)
                exit(1)
            }
        }
    }

    @MainActor final class NewTaskProbe {
        var draft: NewTaskDraft?
        var opened = 0
        var blockDrags = 0
        var eventsOpened = 0
        var topQuarter: Int?
        var geometry = TimelineGeometry()
        var markerShown = false
        /// How many times the scroll marker appeared.
        var markerShows = 0
        /// Says the list is scrolling the hours at an edge.
        var edgeScrolling: ((Bool) -> Void)?
        /// Scrolls the hours to this quarter.
        var scroll: ((Int) -> Void)?
    }

    private struct NewTaskHarness: View {
        let model: AppModel
        let probe: NewTaskProbe
        @State private var newTask: NewTaskDraft?
        @State private var top: Int?
        @State private var geometry = TimelineGeometry()
        @State private var edgeScrolling = false
        var body: some View {
            if let day = model.timeline {
                DayTimelineView(model: model, day: day, space: "harness", geometry: $geometry, topQuarter: $top,
                                liftedBlock: nil, hovered: .constant(nil), newTask: $newTask,
                                onDrag: { _, value in if value != nil { probe.blockDrags += 1 } }, onDrop: { _ in },
                                onMove: { _ in }, onOpen: { _ in probe.opened += 1 }, onEdit: { _ in },
                                onOpenEvent: { _ in probe.eventsOpened += 1 },
                                edgeScrolling: edgeScrolling,
                                onMarker: { probe.markerShown = $0; if $0 { probe.markerShows += 1 } })
                    .coordinateSpace(name: "harness")
                    .onChange(of: newTask) { _, now in probe.draft = now }
                    .onChange(of: top, initial: true) { _, now in probe.topQuarter = now }
                    .onChange(of: geometry, initial: true) { _, now in probe.geometry = now }
                    .onAppear {
                        probe.scroll = { top = $0 }
                        probe.edgeScrolling = { edgeScrolling = $0 }
                    }
            }
        }
    }

    /// `CLEW_SCROLL_TEST=1`: a list longer than the screen (user, 2026-11-18). The drag
    /// itself can't be posted (SwiftUI checks the real mouse button), so this checks the
    /// part that can be: the list's scroll view is found, and scrolling it moves the rows.
    static func startScrollTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                for i in 1...60 { _ = try clew.addItem(NewItem(title: "Task \(i)", shape: i % 2 == 0 ? .today : .later)) }
                let model = AppModel(clew: clew, notify: false)
                let host = NSHostingView(rootView: RootView(model: model))
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .milliseconds(600))
                func finders(_ v: NSView) -> [NSView] {
                    (v is ScrollViewFinder.FinderView ? [v] : []) + v.subviews.flatMap(finders)
                }
                guard let finder = finders(host).first, let scroll = finder.enclosingScrollView else {
                    print("FAIL: no list scroll view found"); exit(1)
                }
                let scroller = ListScroller()
                scroller.scrollView = scroll
                let before = finder.convert(finder.bounds, to: nil).maxY
                print("window", size, "list: visible", scroll.contentView.bounds.height, "content", scroll.documentView?.frame.height ?? -1,
                      "max offset", scroller.maxOffset)
                scroller.offset = 300
                try? await Task.sleep(for: .milliseconds(200))
                let after = finder.convert(finder.bounds, to: nil).maxY
                // Window coordinates grow upward: rows moving up the screen gain y.
                print("offset", scroller.offset, "rows moved up by", after - before)
                scroller.offset = CGFloat(ListAutoScroll.clamp(1_000_000, maxOffset: Double(scroller.maxOffset)))
                print("clamped to the end:", scroller.offset == scroller.maxOffset)
                exit(after - before == 300 ? 0 : 1)
            } catch {
                print("FAIL:", error); exit(1)
            }
        }
    }

    /// `CLEW_TIME_TEST=1`: a real quarter-hour time field (user, 2026-11-18): click the
    /// hour or the minutes, press the arrow keys, type, leave the field; prints the value.
    static func startTimeFieldTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            final class Box { var time = TimeOfDay(hour: 8, minute: 0)! }
            let box = Box()
            let field = TimePicker(time: Binding(get: { box.time }, set: { box.time = $0 }), quarterHours: true)
            let host = NSHostingView(rootView: HStack { field.fixedSize(); TextField(String("other"), text: .constant("")) }.padding(20))
            let size = host.fittingSize
            let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            try? await Task.sleep(for: .milliseconds(400))
            func find(_ v: NSView) -> NSDatePicker? {
                if let p = v as? NSDatePicker { return p }
                for s in v.subviews { if let p = find(s) { return p } }
                return nil
            }
            guard let picker = find(host) else { print("FAIL no picker"); exit(1) }
            let frame = picker.convert(picker.bounds, to: nil)
            @MainActor func post(_ e: NSEvent) { NSApp.postEvent(e, atStart: false) }
            @MainActor func click(_ x: CGFloat) async {
                let p = NSPoint(x: x, y: frame.midY)
                for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                    post(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.05,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: i,
                                            clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            @MainActor func key(_ chars: String, _ code: UInt16) async {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    post(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                          context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                          isARepeat: false, keyCode: code)!)
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            let up = String(UnicodeScalar(UInt16(NSUpArrowFunctionKey))!), down = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey))!)
            func shown() -> String { String(format: "%02d:%02d", Calendar.current.component(.hour, from: picker.dateValue),
                                            Calendar.current.component(.minute, from: picker.dateValue)) }
            func report(_ what: String) { print(what, "→ field", shown(), "value", box.time); fflush(stdout) }
            print("field frame", frame); report("start")
            // The minutes are the text's second half (+24…+48 pt; the stepper is past it).
            await click(frame.minX + 32); report("click minutes")
            await key(up, 126); report("up")
            await key(up, 126); report("up")
            await key(down, 125); report("down")
            await key(down, 125); await key(down, 125); report("down ×2")
            await click(frame.minX + 12); report("click hour")
            await key(up, 126); report("up")
            // Typing: leave the field first, so the click selects the minutes afresh.
            window.makeFirstResponder(nil); try? await Task.sleep(for: .milliseconds(200))
            await click(frame.minX + 32); report("click minutes")
            await key("3", 20); await key("7", 26); report("type 37")
            window.makeFirstResponder(nil); try? await Task.sleep(for: .milliseconds(200)); report("leave the field")
            exit(0)
        }
    }

    /// `CLEW_DROP_TEST=1`: three rows; calls the drop logic the drag gesture uses.
    static func startDropTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                for t in ["A", "B", "C"] { _ = try clew.addItem(NewItem(title: t, shape: .habit(.daily))) }
                let model = AppModel(clew: clew, notify: false)
                @MainActor func order() -> String { model.today!.rows.map(\.item.title).joined() }
                print("start:", order())
                let rows = model.today!.rows
                print("drop() A onto C returned", model.drop(rows[0].id, onto: rows[2]), "→", order())
                print("drop() C onto A returned", model.drop(model.today!.rows[2].id, onto: model.today!.rows[0]), "→", order())

                // Across the "Goals & Later" label (SPEC 2026-11-15): the order is Today's
                // rows, nil for the label, then Goals & Later's.
                for t in ["X", "Y"] { _ = try clew.addItem(NewItem(title: t, shape: .later)) }
                _ = try clew.addItem(NewItem(title: "T", shape: .today))
                model.refresh()
                @MainActor func both() -> String {
                    order() + "|" + model.goalsAndLater.map(\.item.title).joined()
                }
                @MainActor func seq() -> [UUID?] {
                    model.listRows.map(\.id) as [UUID?] + [nil] + model.goalsAndLater.map(\.id)
                }
                print("lists:", both())
                // Y (last below) up onto the label's place: Today's end.
                var s = seq()
                print("Y onto the label:", model.drop(s.last!!, in: s, from: s.count - 1, to: s.firstIndex(of: nil)!), "→", both())
                // T (Today's own once task) down onto the label's place: first below.
                s = seq()
                let t = model.today!.rows.first { $0.item.title == "T" }!.id
                print("T onto the label:", model.drop(t, in: s, from: s.firstIndex(of: t)!, to: s.firstIndex(of: nil)!), "→", both())
                // Y (moved up) down onto X's place: X slides up, Y after it.
                s = seq()
                let y = model.today!.rows.first { $0.item.title == "Y" }!.id
                print("Y onto X:", model.drop(y, in: s, from: s.firstIndex(of: y)!, to: s.count - 1), "→", both())
                // A habit cannot go down: nothing changes.
                s = seq()
                print("A down (habit):", model.drop(s[0]!, in: s, from: 0, to: s.count - 1), "→", both())
                // Why, in the notice line (SPEC 2026-11-17); closing the menu clears it.
                print("  notice:", model.notice ?? "none")
                model.menuClosed()
                print("  after close:", model.notice ?? "none")
                _ = try clew.addItem(NewItem(title: "D", shape: .today))
                model.refresh()
                let d = model.today!.rows.first { $0.item.title == "D" }!.id
                try clew.checkIn(itemId: d)
                model.refresh()
                s = seq()
                print("D down (ticked):", model.drop(d, in: s, from: s.firstIndex(of: d)!, to: s.count - 1), "→", both())
                print("  notice:", model.notice ?? "none")
                // Y moved up and ticked can still go back: no hint, no refusal.
                s = seq()
                print("Y up:", model.drop(s.last!!, in: s, from: s.count - 1, to: 0), "→", both())
                try clew.checkIn(itemId: y)
                model.refresh()
                s = seq()
                print("Y down (moved, ticked):", model.drop(y, in: s, from: s.firstIndex(of: y)!, to: s.count - 1), "→", both())
                print("  notice:", model.notice ?? "none")
                // A habit's block dropped in Goals & Later: off the timeline, the row stays,
                // and the habit hint shows; a ticked task's block says nothing.
                let a = model.today!.rows.first { $0.item.title == "A" }!.id
                // On a quarter hour, within today (the timeline snaps to 15 minutes).
                let hour = Calendar.current.dateInterval(of: .hour, for: Date())!.start
                let ablock = try clew.placeOnTimeline(itemId: a, start: hour.addingTimeInterval(1800))
                model.refresh()
                model.putBackBelow(ablock.id, itemId: a, at: 0)
                print("A's block below →", both(), "| notice:", model.notice ?? "none")
                model.menuClosed()
                let dblock = try clew.placeOnTimeline(itemId: d, start: hour.addingTimeInterval(-3600))
                model.refresh()
                model.putBackBelow(dblock.id, itemId: d, at: 0)
                print("D's block below →", both(), "| notice:", model.notice ?? "none")

                // A real drag can't be simulated: SwiftUI checks the actual mouse-button state,
                // which posted events don't change. Row targeting is unit-tested in Core
                // (Clew.dragSlot, dragShift, clampDrag); the drag itself is checked by hand.
                exit(0)
            } catch {
                print("drop test failed:", error)
                exit(1)
            }
        }
    }

    /// `CLEW_RESTORE_TEST=1`: the app model's real restore path on a temporary
    /// database (never the user's): back up, change, restore, then undo the restore.
    /// `CLEW_GATEWAY_TEST=1`: inside the sandbox, listen on 127.0.0.1, pair and import
    /// one video over real HTTP, with a throwaway Keychain item and an in-memory
    /// database. Prints each step and exits.
    static func gatewayTestAndExit() -> Never {
        Task { @MainActor in
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                let keychain = KeychainCredentials(account: "debug-gateway-test")
                keychain.remove()
                defer { keychain.remove() }
                let gateway = try Gateway(clew: clew, credentials: keychain, allowedOrigins: [BrowserConnection.extensionOrigin])
                let listener = GatewayListener(gateway: gateway)
                let port = try await listener.start()
                print("listening on 127.0.0.1:\(port)")
                let base = "http://127.0.0.1:\(port)/v1"
                let session = URLSession(configuration: .ephemeral)
                func post(_ path: String, _ body: [String: Any], token: String? = nil) async throws -> (Int, [String: Any]) {
                    var r = URLRequest(url: URL(string: base + path)!)
                    r.httpMethod = "POST"
                    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    r.setValue(BrowserConnection.extensionOrigin, forHTTPHeaderField: "Origin")
                    if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                    r.httpBody = try JSONSerialization.data(withJSONObject: body)
                    let (data, response) = try await session.data(for: r)
                    return ((response as! HTTPURLResponse).statusCode,
                            (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
                }
                let code = gateway.startPairing().code
                let (pairStatus, paired) = try await post("/pair", ["code": code, "name": "debug"])
                print("pair:", pairStatus, "keychain clients:", (try? keychain.load().count) ?? -1)
                guard let token = paired["token"] as? String else { print("FAIL: no token"); exit(1) }
                let (importStatus, answer) = try await post("/import", [
                    "source": "extension.youtube", "listTotal": 1,
                    "entries": [["externalRef": "dQw4w9WgXcQ", "title": "Debug video"]],
                    "scan": ["found": 1, "parsed": 1, "selectorVersion": "debug"],
                ], token: token)
                print("import:", importStatus, "watch later:", try clew.collection(.extensionYouTube)?.notStarted.map(\.item.title) ?? [])
                let (bad, _) = try await post("/import", ["source": "extension.youtube", "entries": []], token: "wrong")
                print("wrong token:", bad)
                listener.stop()
                exit(pairStatus == 200 && importStatus == 200 && bad == 401 ? 0 : 1)
            } catch {
                print("FAIL:", error)
                exit(1)
            }
        }
        RunLoop.main.run()
        exit(1)
    }

    static func restoreTestAndExit() -> Never {
        Task { @MainActor in
            // Never this Mac's record of a failed backup (GPT review).
            AppModel.foldDefaults = UserDefaults(suiteName: "clew-restore-test")!
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clew-restore-test-\(UUID().uuidString)")
            let model = AppModel(databaseAt: dir.appendingPathComponent("clew.sqlite"), notify: false)
            @MainActor func titles() -> String { (model.today?.rows ?? []).map(\.item.title).joined(separator: ",") }
            _ = model.add(NewItem(title: "A", shape: .habit(.daily)))
            try? await Task.sleep(for: .milliseconds(500))         // the daily backup runs in the background
            let first = model.backupList()
            print("backups after launch:", first.map(\.url.lastPathComponent))
            _ = model.add(NewItem(title: "B", shape: .habit(.daily)))
            print("before restore:", titles())
            guard let backup = first.first else { print("FAIL: no backup"); exit(1) }
            print("restore →", await model.restore(backup))
            print("after restore:", titles())
            _ = model.add(NewItem(title: "C", shape: .habit(.daily)))   // the reopened database works
            print("after adding C:", titles())
            if let safety = model.backupList().first(where: \.isSafetyCopy) {
                print("undo →", await model.restore(safety))
                print("after undo:", titles())
            }
            print("backups now:", model.backupList().map(\.url.lastPathComponent))
            try? FileManager.default.removeItem(at: dir)
            exit(0)
        }
        RunLoop.main.run()
        exit(1)
    }

    static func renderAndExit() -> Never {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ClewSnapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let clock = MovableClock()
            let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
            try seed(clew, clock: clock)
            let model = AppModel(clew: clew, notify: false)
            guard let editing = try clew.today().rows.first(where: { $0.item.title == "Stretch" })?.item else { exit(1) }
            // Focus time on the task whose details are rendered (SPEC 2026-11-10).
            let today = clew.currentDay()
            try clew.addFocusTime(itemId: editing.id, day: today, minutes: 25)
            try clew.addFocusTime(itemId: editing.id, day: today.adding(days: -1), minutes: 50)
            try clew.addFocusTime(itemId: editing.id, day: today.adding(days: -9), minutes: 90)
            // The day timeline (SPEC 2026-11-10): a block that ticked an hour ago, one
            // running now, one later, overlapping another.
            let day = try clew.timeline()
            let quarterNow = day.start.addingTimeInterval(
                (Date().timeIntervalSince(day.start) / 900).rounded(.down) * 900)
            let rows = try clew.today().rows
            func task(_ title: String) -> UUID? { rows.first { $0.item.title == title }?.id }
            let intro = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
            if let papers = task("Read papers"),
               let long = task("A very long item title that should truncate nicely in the row") {
                clock.date = Date().addingTimeInterval(-2 * 3600)
                if quarterNow.addingTimeInterval(-2700) >= day.start {
                    _ = try? clew.placeOnTimeline(itemId: papers, start: quarterNow.addingTimeInterval(-2700))
                }
                _ = try? clew.placeOnTimeline(itemId: intro, start: quarterNow, minutes: 45)
                _ = try? clew.placeOnTimeline(itemId: long, start: quarterNow.addingTimeInterval(1800), minutes: 60)
                // A habit with a time slot that ended an hour ago: it asks "Done?".
                let calendar = Calendar.current
                let slotStart = quarterNow.addingTimeInterval(-1800)
                let c = calendar.dateComponents([.hour, .minute], from: slotStart)
                if slotStart >= day.start, let slot = TimeSlot(hour: c.hour ?? 8, minute: c.minute ?? 0, minutes: 15) {
                    clock.date = slotStart.addingTimeInterval(-600)
                    _ = try? clew.addItem(NewItem(title: "Morning pages", shape: .habit(.daily), slot: slot))
                    _ = try? clew.settleBlocks()
                }
                clock.date = Date()
                _ = try? clew.settleBlocks()
            }
            // Calendar events (SPEC "Calendar events"), made up: never the user's calendar.
            let fake = FakeCalendar(now: quarterNow)
            model.calendarSource = fake
            try clew.setCalendarShown(true)
            // Rating dots on, and "Stretch" just ticked, so the list shows them.
            model.setRatingsEnabled(true)
            model.refresh()
            if let stretch = model.today?.rows.first(where: { $0.item.title == "Stretch" }) { model.tap(stretch) }
            if let pages = model.today?.rows.first(where: { $0.item.title == "Morning pages" }) {
                render(RootView(model: model, screen: .edit(pages.item, back: .list)), appearance: .aqua,
                       to: dir.appendingPathComponent("edit-slot-light.png"))
            }
            // A reminder's Today / Every day choice (SPEC 2026-11-15), on the goal with one.
            if let course = (model.today?.rows ?? []).first(where: { $0.item.title == "ML course" })
                ?? model.goalsAndLater.first(where: { $0.item.title == "ML course" }) {
                render(RootView(model: model, screen: .edit(course.item, back: .list)), appearance: .aqua,
                       to: dir.appendingPathComponent("edit-reminder-light.png"))
            }
            if let dentist = model.today?.goalsAndLater.first(where: { $0.item.title == "Call the dentist" }) {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let suffix = appearance == .aqua ? "light" : "dark"
                    render(RootView(model: model, screen: .detail(dentist.id)), appearance: appearance,
                           to: dir.appendingPathComponent("detail-waiting-\(suffix).png"))
                    render(RootView(model: model, screen: .edit(dentist.item, back: .list)), appearance: appearance,
                           to: dir.appendingPathComponent("edit-waiting-\(suffix).png"))
                    // Add's type line for each kind, and Later with "On a day" (SPEC 2026-11-17).
                    for (kind, name) in [(AddKind.habit, "habit"), (.goal, "goal"), (.later, "later")] {
                        render(AddView(model: model, kind: kind, onADay: false, text: "Call the dentist") {}.frame(width: 340),
                               appearance: appearance, to: dir.appendingPathComponent("add-\(name)-\(suffix).png"))
                    }
                    render(AddView(model: model, kind: .later, onADay: true, text: "Call the dentist") {}.frame(width: 340),
                           appearance: appearance, to: dir.appendingPathComponent("add-later-day-\(suffix).png"))
                    render(AddView(model: model, kind: .habit, onADay: false, slotOn: true, text: "Stretch") {}.frame(width: 340),
                           appearance: appearance, to: dir.appendingPathComponent("add-habit-slot-\(suffix).png"))
                    render(AddView(model: model, kind: .later, onADay: true, dayOpen: true, text: "Call the dentist") {}
                        .frame(width: 340),
                           appearance: appearance, to: dir.appendingPathComponent("add-later-calendar-\(suffix).png"))
                    // The refusal line for a habit dragged down (SPEC 2026-11-17).
                    model.notice = AppModel.message(for: StaysOnToday.habit)
                    render(RootView(model: model, screen: .list), appearance: appearance,
                           to: dir.appendingPathComponent("list-hint-\(suffix).png"))
                    model.notice = nil
                }
            }
            if let intro = model.today?.rows.first(where: { $0.item.title == "Write intro" }),
               let day = model.timeline {
                // Edit's "On today's timeline" (SPEC 2026-11-18), checked: a block later today.
                _ = model.place(intro.id, at: day.end.addingTimeInterval(-2 * 3600), minutes: 30)
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(RootView(model: model, screen: .edit(intro.item, back: .list)), appearance: appearance,
                           to: dir.appendingPathComponent("edit-timeline-\(appearance == .aqua ? "light" : "dark").png"))
                }
            }
            if let papers = model.today?.rows.first(where: { $0.item.title == "Write intro" }) {
                render(RootView(model: model, screen: .place(papers.id, block: nil)), appearance: .aqua,
                       to: dir.appendingPathComponent("place-light.png"))
            }
            // Editing an event (SPEC 2026-11-19): its page, a repeating one's question, and
            // after a drag the question below the hours with the last change's Undo.
            if let call = model.calendarEvents?.timed.first(where: { $0.id == "call" }),
               let standup = model.calendarEvents?.timed.first(where: { $0.id == "standup" }) {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let suffix = appearance == .aqua ? "light" : "dark"
                    render(RootView(model: model, screen: .event(call)), appearance: appearance,
                           to: dir.appendingPathComponent("event-\(suffix).png"))
                    render(EventEditView(model: model, event: standup, onDone: {}, startAsking: true).frame(width: 340),
                           appearance: appearance, to: dir.appendingPathComponent("event-repeats-\(suffix).png"))
                    model.changeEvent(.init(event: call, title: call.title, start: call.start.addingTimeInterval(900),
                                            end: call.end.addingTimeInterval(900), kind: .moved), span: .thisEvent)
                    model.proposeEventChange(.init(event: standup, title: standup.title,
                                                   start: standup.start.addingTimeInterval(1800),
                                                   end: standup.end.addingTimeInterval(1800), kind: .moved))
                    render(RootView(model: model, screen: .list), appearance: appearance,
                           to: dir.appendingPathComponent("event-waiting-\(suffix).png"))
                    model.answerPendingEventChange(nil)
                    model.undoEventChange()
                }
            }
            for (name, screen) in [("list", Screen.list), ("add", .add),
                                   ("edit", .edit(editing, back: .list)), ("detail", .detail(editing.id)),
                                   ("collection", .collection(.extensionYouTube)),
                                   ("collection-x", .collection(.extensionX))] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let file = dir.appendingPathComponent("\(name)-\(appearance == .aqua ? "light" : "dark").png")
                    render(RootView(model: model, screen: screen), appearance: appearance, to: file)
                }
            }
            // The focus timer (SPEC 2026-11-10): running, then time up.
            if let task = model.today?.rows.first(where: { $0.item.title == "Read papers" }) {
                let real = clock.date
                clock.date = Date().addingTimeInterval(-9 * 60)
                model.startFocus(task, minutes: 30)
                clock.date = real
                model.refresh()   // the timer's tick reads the clock now
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(RootView(model: model, screen: .list), appearance: appearance,
                           to: dir.appendingPathComponent("timer-\(appearance == .aqua ? "light" : "dark").png"))
                }
                render(MenuBarLabel(today: model.today, focus: model.focus, now: Date()).padding(4), appearance: .aqua,
                       to: dir.appendingPathComponent("label-timer.png"))
                model.stopFocus()
                clock.date = Date().addingTimeInterval(-16 * 60)
                model.startFocus(task, minutes: 15)
                clock.date = real
                model.refresh()
                render(RootView(model: model, screen: .list), appearance: .aqua, to: dir.appendingPathComponent("timeup-light.png"))
                model.stopFocus()
            }
            // The lifted card in both shapes (SPEC 2026-11-10: one tint, row or block).
            if let row = model.today?.rows.first(where: { $0.item.title == "Write intro" }) {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(VStack(alignment: .leading, spacing: 12) {
                        RowView(row: row, model: model, onEdit: {}, onOpen: {}, isDragged: true)
                        LiftedBlockCard(title: row.item.title, start: Date(), minutes: 45)
                            .frame(width: 290, height: 45)
                            .padding(.leading, 40)
                    }.frame(width: 340).padding(.vertical, 8), appearance: appearance,
                           to: dir.appendingPathComponent("lifted-\(appearance == .aqua ? "light" : "dark").png"))
                }
            }
            // The double-click's name box (SPEC 2026-11-13), at the same start as a block and
            // an event: it takes the column its block will get.
            if let day = model.timeline {
                let at = quarterNow.addingTimeInterval(1800)
                let draft = NewTaskDraft(minutesIn: at.timeIntervalSince(day.start) / 60, day: day)
                let top = max(0, Int(quarterNow.timeIntervalSince(day.start) / 900) - TimelineMetrics.quartersBeforeNow)
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(DayTimelineView(model: model, day: day, space: "snapshot", geometry: .constant(TimelineGeometry()),
                                           topQuarter: .constant(top), liftedBlock: nil, hovered: .constant(nil),
                                           newTask: .constant(draft), onDrag: { _, _ in }, onDrop: { _ in },
                                           onMove: { _ in }, onOpen: { _ in }, onEdit: { _ in }, onOpenEvent: { _ in })
                               .frame(width: 360), appearance: appearance,
                           to: dir.appendingPathComponent("newtask-\(appearance == .aqua ? "light" : "dark").png"))
                }
            }
            // Last week's card at the top of the menu (SPEC 2026-11-15): ticks dated a week ago.
            do {
                let rows = try clew.today().rows
                clock.date = Date().addingTimeInterval(-7 * 86400)
                for row in rows.prefix(3) { _ = try? clew.checkIn(itemId: row.id); _ = try? clew.checkIn(itemId: row.id) }
                if let first = rows.first { _ = try? clew.addFocusTime(itemId: first.id, day: clew.currentDay(), minutes: 200) }
                clock.date = Date()
                model.refresh()
                model.showWeekCardForSnapshot()
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(RootView(model: model, screen: .list), appearance: appearance,
                           to: dir.appendingPathComponent("list-weekcard-\(appearance == .aqua ? "light" : "dark").png"))
                }
                model.dropWeekCard()
            }
            // The peek beside a collection row (SPEC 2026-11-13).
            for (name, source) in [("peek-youtube", Source.extensionYouTube), ("peek-x", .extensionX)] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(PeekList(model: model, source: source).padding(8), appearance: appearance,
                           to: dir.appendingPathComponent("\(name)-\(appearance == .aqua ? "light" : "dark").png"))
                }
            }
            // The other progress bar style.
            model.setBarStyle(.underTitle)
            model.refresh()
            for (name, screen) in [("list-under", Screen.list), ("collection-under", .collection(.extensionYouTube))] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let file = dir.appendingPathComponent("\(name)-\(appearance == .aqua ? "light" : "dark").png")
                    render(RootView(model: model, screen: screen), appearance: appearance, to: file)
                }
            }
            model.setBarStyle(Clew.defaultBarStyle)
            model.refresh()
            render(MenuBarLabel(today: model.today).padding(4), appearance: .aqua, to: dir.appendingPathComponent("label.png"))
            // The menu bar ring's states (SPEC 2026-11-18): real size, then 4× to inspect.
            let rings: [MenuBarRing] = [.parts(done: 0, of: 3), .parts(done: 1, of: 3), .parts(done: 2, of: 5),
                                        .parts(done: 5, of: 8), .share(7.0 / 12), .finished,
                                        // Done priorities, gold (SPEC 2026-11-19).
                                        .parts(done: 3, of: 6, gold: 1), .parts(done: 4, of: 6, gold: 3),
                                        .share(7.0 / 12, gold: 2.0 / 12)]
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let suffix = appearance == .aqua ? "light" : "dark"
                render(VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        ForEach(rings, id: \.self) { Image(nsImage: MenuBarRingImage.image($0)) }
                        MenuBarLabel(today: model.today, style: .count)
                        MenuBarLabel(today: model.today, style: .ring)
                        MenuBarLabel(today: model.today, style: .daruma)
                    }
                    HStack(spacing: 14) {
                        ForEach(1...5, id: \.self) { Image(nsImage: DarumaImage.image(stage: $0)) }
                        ForEach(1...5, id: \.self) {
                            Image(nsImage: DarumaImage.image(stage: $0)).resizable().frame(width: 64, height: 64)
                        }
                    }
                    HStack(spacing: 14) {
                        ForEach(rings, id: \.self) {
                            Image(nsImage: MenuBarRingImage.image($0)).resizable().frame(width: 64, height: 64)
                        }
                    }
                }
                .padding(8), appearance: appearance, to: dir.appendingPathComponent("menubar-ring-\(suffix).png"))
            }
            // A drag on the timeline (SPEC 2026-11-19): the block it is making.
            if let day = model.timeline {
                let draft = NewTaskDraft(start: day.start.addingTimeInterval(9 * 3600), minutes: 75)
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    render(SweepBlock(draft: draft).frame(width: 300).padding(12), appearance: appearance,
                           to: dir.appendingPathComponent("sweep-\(appearance == .aqua ? "light" : "dark").png"))
                }
            }
            for pane in SettingsView.Pane.allCases {
                render(SettingsView(model: model, pane: pane), appearance: .aqua,
                       to: dir.appendingPathComponent("settings-\(pane.rawValue)-light.png"))
            }
            render(SettingsView(model: model, pane: .data), appearance: .darkAqua, to: dir.appendingPathComponent("settings-data-dark.png"))
            // Done so far and a goal's Bars or Heatmap (SPEC 2026-11-18).
            render(SettingsView(model: model, pane: .progress), appearance: .darkAqua,
                   to: dir.appendingPathComponent("settings-progress-dark.png"))
            if let book = model.goalsAndLater.first(where: { $0.item.title == "Book pages" }) {
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let suffix = appearance == .aqua ? "light" : "dark"
                    model.setGoalChart(.bars)
                    render(RootView(model: model, screen: .detail(book.id)), appearance: appearance,
                           to: dir.appendingPathComponent("detail-goal-bars-\(suffix).png"))
                    model.setGoalChart(.heatmap)
                    render(RootView(model: model, screen: .detail(book.id)), appearance: appearance,
                           to: dir.appendingPathComponent("detail-goal-heatmap-\(suffix).png"))
                }
                model.setGoalChart(.bars)
            }
            print(dir.path)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
            exit(1)
        }
    }

    /// Made-up calendar events around now, for the snapshot only.
    @MainActor final class FakeCalendar: CalendarReading {
        let now: Date
        /// Standup repeats; both it and the call may be changed. A shared one may not.
        var timed: [CalendarEvent]
        /// Every change asked for, for the click tests.
        var changes: [(id: String, title: String, start: Date, end: Date, span: EventSpan)] = []
        init(now: Date, shared: Bool = false) {
            self.now = now
            timed = [CalendarEvent(id: "standup", calendarId: "work", title: "Standup", start: now.addingTimeInterval(-3600),
                                   end: now.addingTimeInterval(-2700), isAllDay: false, color: [0.2, 0.6, 0.3],
                                   canEdit: true, repeats: true),
                     CalendarEvent(id: "call", calendarId: "home", title: "Call with Sam", start: now.addingTimeInterval(1800),
                                   end: now.addingTimeInterval(4500), isAllDay: false, color: [0.9, 0.5, 0.1],
                                   canEdit: true)]
            // Someone else's invitation: read only, as before (the event test only).
            if shared {
                timed.append(CalendarEvent(id: "shared", calendarId: "work", title: "Team lunch",
                                           start: now.addingTimeInterval(5400), end: now.addingTimeInterval(7200),
                                           isAllDay: false, color: [0.2, 0.6, 0.3]))
            }
        }
        var access: CalendarAccess { .granted }
        func requestAccess() async -> Bool { true }
        func calendars() -> [CalendarInfo] {
            [CalendarInfo(id: "work", title: "Work", source: "iCloud", color: [0.2, 0.6, 0.3]),
             CalendarInfo(id: "home", title: "Home", source: "iCloud", color: [0.9, 0.5, 0.1])]
        }
        func events(from start: Date, to end: Date) -> [CalendarEvent] {
            timed + [CalendarEvent(id: "trip", calendarId: "home", title: "Mum's birthday", start: start, end: end,
                                   isAllDay: true, color: [0.9, 0.5, 0.1])]
        }
        func observe(_ onChange: @escaping @MainActor () -> Void) {}
        func change(_ event: CalendarEvent, title: String, start: Date, end: Date, span: EventSpan) -> String? {
            guard let i = timed.firstIndex(where: { $0.id == event.id }), timed[i].canEdit else { return nil }
            let e = timed[i]
            timed[i] = CalendarEvent(id: e.id, calendarId: e.calendarId, title: title, start: start, end: end,
                                     isAllDay: false, color: e.color, canEdit: true, repeats: e.repeats)
            changes.append((e.id, title, start, end, span))
            return e.id
        }
    }

    /// A clock the snapshot can move into the past to seed history.
    final class MovableClock: Clock, @unchecked Sendable {
        var date = Date()
        func now() -> Date { date }
    }

    private static func seed(_ clew: Clew, clock: MovableClock) throws {
        let exercise = try clew.addItem(NewItem(title: "Exercise", shape: .habit(.daily)))
        let job = try clew.addItem(NewItem(title: "Apply to 1 job", shape: .today))
        let course = try clew.addItem(NewItem(title: "ML course", url: URL(string: "https://course.example"),
                                              shape: .goal(target: 30)))
        _ = try clew.addItem(NewItem(title: "Stretch", shape: .habit(.timesPerWeek(3))))
        let long = try clew.addItem(NewItem(title: "A very long item title that should truncate nicely in the row",
                                            shape: .today))
        // Priority tasks (SPEC 2026-11-19): Today's first rows, gold; one done, one not.
        try clew.setPriority(itemId: job.id, true)
        try clew.setPriority(itemId: long.id, true)
        // Some history for the details heatmap: a few days a week over ten weeks.
        let now = clock.date
        for daysAgo in stride(from: 70, through: 1, by: -1) where daysAgo % 3 != 0 && daysAgo % 7 != 5 {
            clock.date = now.addingTimeInterval(-Double(daysAgo) * 86_400)
            for _ in 0..<(daysAgo % 4 == 0 ? 3 : 1) { _ = try? clew.checkIn(itemId: course.id) }
        }
        clock.date = now
        try clew.startNextRound(itemId: course.id)
        for _ in 0..<10 { try clew.checkIn(itemId: course.id) }
        try clew.setReminder(itemId: course.id, time: TimeOfDay(hour: 18, minute: 0))
        var summaries = SummarySettings.defaults
        summaries.morningEnabled = true
        summaries.eveningEnabled = true
        try clew.setSummaries(summaries)
        _ = try clew.addItem(NewItem(title: "Read papers", shape: .goal(target: 30)))
        let pages = try clew.addItem(NewItem(title: "Book pages", shape: .goal(target: 500)))
        // Sixty days of history (SPEC 2026-11-18, Done so far and a goal's Bars): pages
        // most days, the habit on most days, a quiet day now and then.
        for back in stride(from: 60, through: 1, by: -1) {
            clock.date = now.addingTimeInterval(-Double(back) * 86_400)
            guard back % 9 != 4 else { continue }
            for _ in 0..<(back % 5 == 0 ? 0 : 3 + (back * 7) % 11) { try clew.checkIn(itemId: pages.id) }
            if back % 3 != 1 { try clew.checkIn(itemId: exercise.id) }
            if back % 4 == 0 {
                let errand = try clew.addItem(NewItem(title: "Errand \(back)", shape: .today))
                try clew.checkIn(itemId: errand.id)
            }
        }
        clock.date = now
        for _ in 0..<12 { try clew.checkIn(itemId: pages.id) }
        let pushups = try clew.addItem(NewItem(title: "Push-ups", shape: .goal(target: 3)))
        for _ in 0..<3 { try clew.checkIn(itemId: pushups.id) }
        try clew.checkIn(itemId: exercise.id)
        try clew.checkIn(itemId: job.id)
        // A Later item saved 7 weeks ago (a link: its site shows in Goals & Later).
        clock.date = now.addingTimeInterval(-49 * 86_400)
        let rust = try clew.addItem(NewItem(title: "Rust ownership article", url: URL(string: "https://medium.com/x"), shape: .later))
        clock.date = now
        // Days for Later (SPEC 2026-11-17): a link waiting for Thursday-ish, a task tomorrow.
        let today = clew.currentDay()
        try clew.setLaterDay(itemId: rust.id, day: today.adding(days: 3))
        _ = try clew.addItem(NewItem(title: "Call the dentist", shape: .later, laterDay: today.adding(days: 1)))
        for title in ["Talk on attention", "Interview prep video"] {
            _ = try clew.addItem(NewItem(title: title, url: URL(string: "https://youtube.com/watch?v=x"), shape: .later))
        }
        // Watch Later, imported 6 days ago with progress; one picked for today.
        clock.date = now.addingTimeInterval(-6 * 86_400)
        try clew.importExternal(ImportBatch(source: .extensionYouTube, entries: [
            ExternalEntry(externalRef: "aaaaaaaaaaa", title: "Intro to diffusion models", progress: 0.4),
            ExternalEntry(externalRef: "bbbbbbbbbbb", title: "Swift concurrency deep dive", progress: 0.86),
            ExternalEntry(externalRef: "ccccccccccc", title: "Building a compiler in a weekend"),
            ExternalEntry(externalRef: "ddddddddddd", title: "A video since removed from Watch Later"),
        ], listTotal: 4))
        // X bookmarks: three posts; the middle one was unbookmarked on the phone.
        let posts = [("1850000000000000001", "Thread on spaced repetition for engineers"),
                     ("1850000000000000002", "Post by @someone"),
                     ("1850000000000000003", "Notes from a talk on calm technology")]
        try clew.importExternal(ImportBatch(source: .extensionX, entries: posts.map { ExternalEntry(externalRef: $0.0, title: $0.1) },
            listTotal: nil, scan: ScanReport(found: 3, parsed: 3, selectorVersion: "snapshot"), fromTop: 3))
        clock.date = now.addingTimeInterval(-1 * 86_400)
        let kept = [posts[0], posts[2]].map { ExternalEntry(externalRef: $0.0, title: $0.1) }
        try clew.importExternal(ImportBatch(source: .extensionX, entries: kept, listTotal: nil,
            scan: ScanReport(found: 2, parsed: 2, selectorVersion: "snapshot"), fromTop: 2))
        clock.date = now.addingTimeInterval(-2 * 86_400)
        // The fourth video left Watch Later: it counts as finished (SPEC 2026-11-10).
        try clew.importExternal(ImportBatch(source: .extensionYouTube, entries: [
            ExternalEntry(externalRef: "aaaaaaaaaaa", title: "Intro to diffusion models", progress: 0.4),
            ExternalEntry(externalRef: "bbbbbbbbbbb", title: "Swift concurrency deep dive", progress: 0.86),
            ExternalEntry(externalRef: "ccccccccccc", title: "Building a compiler in a weekend"),
        ], listTotal: 3, scan: ScanReport(found: 3, parsed: 3, selectorVersion: "snapshot")))
        if let video = try clew.collection(.extensionYouTube)?.notStarted.first {
            try clew.checkIn(itemId: video.id)
        }
        clock.date = now
    }

    static func render(_ view: some View, appearance: NSAppearance.Name, to file: URL) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // AppKit-backed controls only draw in a window that is on screen.
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        defer { window.orderOut(nil) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: file)
        // The container is protected from other apps (the terminal included), so
        // CLEW_RENDER_PNG=stdout also prints each image for the developer to decode.
        if ProcessInfo.processInfo.environment["CLEW_RENDER_PNG"] == "stdout" {
            print("PNG \(file.lastPathComponent) \(png.base64EncodedString())")
        }
    }
}
#endif
