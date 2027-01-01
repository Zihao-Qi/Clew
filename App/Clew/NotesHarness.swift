#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_NOTES_TEST=1` (SPEC "Notes"): the task a note is written during, real keys in
    /// the note box (Return, ⇧Return, Esc), the draft, the banner, and the page's commands.
    static func startNotesTest() {
        Task { @MainActor in
            var failures = 0
            func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name); fflush(stdout)
            }
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let intro = try clew.addItem(NewItem(title: "Write the intro", shape: .today)).id
                let milk = try clew.addItem(NewItem(title: "Buy milk", shape: .today)).id
                let model = AppModel(clew: clew, notify: false)
                let defaults = UserDefaults(suiteName: "clew-notes-test")!
                defaults.removePersistentDomain(forName: "clew-notes-test")
                NoteBox.defaults = defaults
                NoteBannerView.sweepAlways = true
                print("  Reduce Motion on this Mac:", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                NoteBox.shared.model = model
                try clew.settleWriteNoteShortcut()
                model.refresh()
                report("the note shortcut starts as ⌥⌘.", model.writeNoteShortcut == .writeNoteDefault)

                // The task chosen when the box opens.
                let now = model.now()
                let blockStart = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 900).rounded(.down) * 900)
                try clew.setTimelineShown(true)
                try clew.placeOnTimeline(itemId: milk, start: blockStart, minutes: 60)
                model.refresh()
                report("a block running now that still needs something is the task",
                       model.noteContext()?.itemId == milk && model.noteContext()?.title == "Buy milk")
                try clew.startFocus(itemId: intro, minutes: 30)
                model.refresh()
                let context = model.noteContext()
                report("a running focus comes first, with its minutes left",
                       context?.itemId == intro && context?.detail.contains("30 min") == true)
                if let row = model.row(milk) { model.tap(row) }
                try clew.stopFocus()
                model.refresh()
                report("a done task's block is not chosen; nothing running: no task", model.noteContext() == nil)
                // A paused focus says so; a goal's running block counts until it is reached;
                // of a task's own block and a step's starting together, the task's.
                try clew.startFocus(itemId: intro, minutes: 30)
                try clew.pauseFocus()
                model.refresh()
                report("a paused focus says paused", model.noteContext()?.detail.contains("paused") == true)
                try clew.stopFocus()
                let pages = try clew.addItem(NewItem(title: "Read pages", shape: .goal(target: 2))).id
                let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
                let notes = try clew.addStep(taskId: talk, title: "Speech notes").id
                let earlier = blockStart.addingTimeInterval(-900)
                try clew.placeOnTimeline(itemId: pages, start: blockStart, minutes: 60)
                // Task blocks and a step's block started earlier; the goal's started last.
                let anna = try clew.addItem(NewItem(title: "Email Anna", shape: .today)).id   // after the talk in the list
                try clew.placeStepOnTimeline(stepId: notes, start: earlier, minutes: 90)
                try clew.placeOnTimeline(itemId: anna, start: earlier, minutes: 90)
                try clew.checkIn(itemId: pages)                                // 1 of 2: still needs something
                model.refresh()
                report("the block that started last is the task, a goal half done too", model.noteContext()?.itemId == pages)
                try clew.checkIn(itemId: pages)                                // reached
                model.refresh()
                report("a reached goal is not; of a task's own block and a step's starting together, the task's",
                       model.noteContext()?.itemId == anna && model.noteContext()?.title == "Email Anna")
                for b in model.timeline?.blocks ?? [] where b.block.itemId == anna { _ = model.removeBlock(b.id) }
                report("a step's block names task and step",
                       model.noteContext()?.itemId == talk && model.noteContext()?.title == "Prepare the talk - Speech notes")
                let typing = model.noteContext()
                for b in model.timeline?.blocks ?? [] { _ = model.removeBlock(b.id) }
                // Empty Trash clears the step while the note is being typed.
                try clew.deleteStep(id: notes)
                let refused = model.deleteForGood(model.wholeTrash()?.steps ?? [])
                let added = model.addNote("Slower here", during: typing)
                let slower = try clew.notes().open.first { $0.text == "Slower here" }
                report("a note saved after its step was cleared names only the task",
                       refused == nil && added && slower?.duringItemId == talk && slower?.duringTitle == "Prepare the talk")
                if let slower { try clew.deleteNote(id: slower.id) }
                model.refresh()

                // Times on the page: this Mac's clock; a weekday within 6 days; a date before.
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = .current
                let ref = cal.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 15))!
                let sameDay = NoteTime.time(ref.addingTimeInterval(-3600), now: ref, calendar: cal)
                let sixDays = ref.addingTimeInterval(-6 * 86400)
                let twoDays = NoteTime.time(sixDays, now: ref, calendar: cal)
                let sevenDays = NoteTime.time(ref.addingTimeInterval(-7 * 86400), now: ref, calendar: cal)
                let month = NoteTime.time(ref.addingTimeInterval(-30 * 86400), now: ref, calendar: cal)
                let lastYear = NoteTime.time(ref.addingTimeInterval(-400 * 86400), now: ref, calendar: cal)
                report("note times: clock today, weekday this week, date before, year if not this year",
                       sameDay == ref.addingTimeInterval(-3600).formatted(date: .omitted, time: .shortened)
                       && twoDays == "\(sixDays.formatted(.dateTime.weekday(.abbreviated))) \(sixDays.formatted(date: .omitted, time: .shortened))"
                       && !sevenDays.contains(":") && !month.contains(":") && !month.contains("2026") && lastYear.contains("2025"))

                try clew.startFocus(itemId: intro, minutes: 30)
                model.refresh()

                // Real keys in the box.
                let box = NoteBox.shared
                box.open()
                try await Task.sleep(for: .milliseconds(400))
                guard let panel = box.panelForChecks else { report("the box opens", false); exit(1) }
                report("the box opens and takes the keyboard", box.isOpen && panel.isKeyWindow)
                report("writing a note stops the running focus (user, 2026-11-24)", model.focus?.isPaused == true)
                if let visible = panel.screen?.visibleFrame {
                    report("it opens a quarter of the way down the screen, centred",
                           abs(panel.frame.maxY - (visible.maxY - visible.height / 4)) < 2
                           && abs(panel.frame.midX - visible.midX) < 2)
                }
                func key(_ chars: String, code: UInt16, shift: Bool = false) {
                    let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                             context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                             isARepeat: false, keyCode: code)!
                    panel.sendEvent(e)
                }
                func type(_ text: String) { for c in text { key(String(c), code: 0) } }
                /// The banner's copy of the text, as the banner showing now drew it.
                @MainActor func sweptNow() -> CGRect? { DebugFrames.frames["sweptText\(box.state.bannerShown)"] }
                /// Return, then wait until the banner's copy of the text is drawn (a slow Mac
                /// takes longer), at most until the sweep settles.
                var savedAt: TimeInterval = 0
                @MainActor func returnUntilSwept() async throws {
                    key("\r", code: 36)
                    savedAt = ProcessInfo.processInfo.systemUptime
                    // Drawn, and inside the banner (a slow Mac lays it out a frame later).
                    for _ in 0..<20 where (sweptNow()?.minY ?? -1) < 0 {
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    try await Task.sleep(for: .milliseconds(30))   // one more frame for the scroll
                }
                // A line wrapping moves nothing that is drawn, growing or shrinking (user,
                // 2026-11-30: the box jumped when the text went to the next line). Sampled
                // after each Core Animation commit (what reaches the screen), through
                // typing past a wrap, ⇧Return, a paste and deleting a selection.
                do {
                    let start = panel.frame.height
                    var tops = Set<CGFloat>(), boxTops = Set<CGFloat>(), tallest: CGFloat = 0, commits = 0
                    // After CA's own commit observer (order 2,000,000), on both of its
                    // activities: a turn that handled an event exits without waiting (review).
                    let observer = CFRunLoopObserverCreateWithHandler(
                        nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
                        true, 2_000_001) { _, _ in
                        MainActor.assumeIsolated {
                            commits += 1
                            boxTops.insert((panel.frame.maxY * 2).rounded() / 2)   // even with no text
                            tallest = max(tallest, panel.frame.height)
                            if let t = box.firstLineTop { tops.insert((t.line * 2).rounded() / 2) }
                        }
                    }
                    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                    @MainActor func settle() async throws {
                        try await Task.sleep(for: .milliseconds(60))   // waited: several commits
                    }
                    for c in "Remember to call the bank about the lost card and ask them for a new one soon, please" {
                        key(String(c), code: 0)
                        try await Task.sleep(for: .milliseconds(8))   // waited: a commit per key
                    }
                    try await settle()
                    let wrapped = tallest > start + 10
                    key("\r", code: 36, shift: true)                  // 3 lines
                    type("a new one")
                    try await settle()
                    let text = box.textViewForChecks
                    text?.insertText("x\ny", replacementRange: text?.selectedRange() ?? NSRange())   // pasted: 4 lines
                    try await settle()
                    let four = panel.frame.height
                    // Deleted back line by line with text left: 4 → 3 → 2 → 1, never empty.
                    for _ in 0..<48 {
                        key("\u{7f}", code: 51)
                        try await Task.sleep(for: .milliseconds(8))   // waited: a commit per key
                    }
                    try await settle()
                    let shrankWithText = abs(panel.frame.height - start) < 1 && text?.string.isEmpty == false
                    text?.insertText("\nx\ny\nz", replacementRange: text?.selectedRange() ?? NSRange())   // pasted: 4 lines again
                    try await settle()
                    text?.selectAll(nil)                              // as ⌘A (no main menu here)
                    key("\u{7f}", code: 51)                          // 4 → 1
                    try await settle()
                    let emptied = abs(panel.frame.height - start) < 1 && text?.string.isEmpty == true
                    // Undo is not driven: no undo group opens for keys sent straight to the
                    // panel. It changes the text as a paste does (3 → 4 above).
                    type("Call")                                      // typed again into the emptied field
                    try await settle()
                    let againAtTop = box.textAndField.map { $0.text.minY - $0.field.minY } ?? 99
                    text?.selectAll(nil)
                    key("\u{7f}", code: 51)
                    try await settle()
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
                    let scrolled = box.scrolledBy.field ?? -1
                    print("  wrap", wrapped, "four", four, "shrank with text", shrankWithText, "emptied", emptied, "again at top", againAtTop, "commits", commits,
                          "tops", tops.sorted(), "box", boxTops.sorted(), "scroll", scrolled)
                    report("a line wrapping moves nothing: the first line and the box's top stay, growing and shrinking",
                           wrapped && four > start + 40 && shrankWithText && emptied && commits > 20
                           && tops.count == 1 && boxTops.count == 1 && scrolled == 0)
                    report("…and text typed into the emptied field sits at its top", abs(againAtTop) < 0.5)
                }
                let oneLine = panel.frame.height
                type("Call the bank")
                try await Task.sleep(for: .milliseconds(150))
                report("the text shows in full at the top of its field (user, 2026-11-23: it sat at the bottom)",
                       box.textAndField.map { $0.field.contains($0.text.insetBy(dx: 0.5, dy: 0.5)) && $0.text.minY - $0.field.minY < 1 } == true)
                key("\r", code: 36, shift: true)
                type("about the card")
                try await Task.sleep(for: .milliseconds(200))
                report("⇧Return starts a new line", box.state.text == "Call the bank\nabout the card" && box.isOpen)
                report("the box grows with its lines", panel.frame.height > oneLine + 10)
                let typed = DebugFrames.frames["noteText"]
                let during = DebugFrames.frames["noteDuring"]
                let lineHeight = box.textAndField.map { $0.text.height / 2 } ?? 0
                try await returnUntilSwept()
                let swept = sweptNow()
                let sweptDuring = DebugFrames.frames["sweptDuring\(box.state.bannerShown)"]
                report("saved, the focus runs again", model.focus?.isPaused == false)
                report("while the band sweeps, During stays where it was", during != nil && during == sweptDuring)
                /// The band's width through the sweep and after: it never goes back.
                var bandWidths: [CGFloat] = []
                /// Never past 1.6 s after Return: the banner goes at 2 s, and on a slow Mac the
                /// sleeps overran it (CI, 2026-12-11).
                @MainActor func sampleBand(_ ms: Int) async throws {
                    for _ in 0..<(ms / 40) where ProcessInfo.processInfo.systemUptime - savedAt < 1.6 {
                        if let w = DebugFrames.frames["band\(box.state.bannerShown)"]?.width { bandWidths.append(w) }
                        try await Task.sleep(for: .milliseconds(40))
                    }
                }
                print("  typed", typed as Any, "swept", swept as Any)
                report("while the band sweeps, the text stays the same size and place (user, 2026-11-24)",
                       typed != nil && swept != nil && abs(typed!.minY - swept!.minY) < 1 && abs(typed!.minX - swept!.minX) < 1
                       && abs(typed!.height - swept!.height) < 1)
                try await sampleBand(300)
                let saved = model.openNotes.first
                report("Return saves it with the task it was written during",
                       saved?.text == "Call the bank\nabout the card" && saved?.duringItemId == intro
                       && saved?.duringTitle == "Write the intro" && !box.isOpen)
                report("then the banner: Saved. Back to: the task, with its minutes left",
                       box.isBannerShown && box.bannerText?.hasPrefix("Saved. Back to: Write the intro · ") == true)
                // Until it settles (about 0.7 s after Return) and the band has enough samples,
                // never past 1.6 s: the banner goes at 2 s, and on a slow Mac fixed sleeps ran
                // past it (CI, 2026-12-11).
                // Sampled on to 1.4 s, as long as before, so a band going back after it
                // settles is still seen (GPT Astra review).
                while ProcessInfo.processInfo.systemUptime - savedAt < 1.6,
                      !(box.state.settled && bandWidths.count > 5 && ProcessInfo.processInfo.systemUptime - savedAt >= 1.4) {
                    try await sampleBand(40)
                }
                report("the banner stays after the sweep, settled", box.isBannerShown && box.state.settled)
                print("  band widths", bandWidths.map { Int($0) })
                report("the band sweeps across and never goes back (user, 2026-11-24)",
                       bandWidths.count > 5 && zip(bandWidths, bandWidths.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }
                       && (bandWidths.last ?? 0) > 400)
                let title = DebugFrames.frames["savedTitle"], back = DebugFrames.frames["backTo"]
                let regular = (String(localized: "Saved") as NSString)
                    .size(withAttributes: [.font: NoteBox.textFont]).width
                print("  Saved width", title?.width as Any, "regular", regular)
                report("Saved is not bold", title.map { abs($0.width - regular.rounded(.up)) < 1 || abs($0.width - regular) < 1 } == true)
                report("Saved and Back to are the typed text's size, one line each",
                       title.map { abs($0.height - lineHeight) < 1.5 } == true && back.map { abs($0.height - lineHeight) < 1.5 } == true)
                let whole = DebugFrames.frames["noteBanner"]
                report("… and fit inside the banner", whole != nil && [title, back].allSatisfy { $0.map { whole!.contains($0) } == true })
                // Gone by itself: 2 s and a 0.3 s fade after Return, waited for from Return,
                // not from here (CI, 2026-12-11).
                while ProcessInfo.processInfo.systemUptime - savedAt < 3.5, box.isBannerShown {
                    try await Task.sleep(for: .milliseconds(50))
                }
                let goneAfter = ProcessInfo.processInfo.systemUptime - savedAt
                report("the banner goes by itself after about 2 seconds (sweep and 1.5 s; \(String(format: "%.1f", goneAfter)) s)",
                       !box.isBannerShown && goneAfter > 1.9)

                box.open()
                try await Task.sleep(for: .milliseconds(300))
                type("   ")
                key("\r", code: 36)
                try await Task.sleep(for: .milliseconds(200))
                report("Return with nothing but spaces does nothing", box.isOpen && model.openNotes.count == 1)
                type("half a thought")
                key("\u{1b}", code: 53)
                try await Task.sleep(for: .milliseconds(200))
                report("Esc closes it and keeps the draft",
                       !box.isOpen && defaults.string(forKey: NoteBox.draftKey) == "   half a thought" && model.openNotes.count == 1)
                report("closed without saving, the focus runs again", model.focus?.isPaused == false)
                // A focus already paused stays paused.
                try clew.pauseFocus()
                model.refresh()
                box.open()
                try await Task.sleep(for: .milliseconds(200))
                box.close()
                report("a focus paused before the note stays paused", model.focus?.isPaused == true)
                try clew.resumeFocus()
                model.refresh()
                // Opened twice, then closed: one pause, one restart.
                box.open()
                box.open()
                try await Task.sleep(for: .milliseconds(200))
                box.close()
                report("opened again while open, then closed: the focus runs", model.focus?.isPaused == false)
                // A different focus by the time it closes is left as it is.
                box.open()
                try await Task.sleep(for: .milliseconds(200))
                try clew.stopFocus()
                try clew.startFocus(itemId: talk, minutes: 30)
                try clew.pauseFocus()
                model.refresh()
                box.close()
                report("a focus changed meanwhile is left paused", model.focus?.itemId == talk && model.focus?.isPaused == true)
                try clew.stopFocus()
                try clew.startFocus(itemId: intro, minutes: 30)
                model.refresh()
                // A click elsewhere: another window takes the keyboard.
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                let elsewhere = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 80), styleMask: [.titled],
                                         backing: .buffered, defer: false)
                elsewhere.isReleasedWhenClosed = false
                elsewhere.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .milliseconds(300))
                report("a click elsewhere closes the box and the focus runs again", !box.isOpen && model.focus?.isPaused == false)
                elsewhere.orderOut(nil)
                box.close()
                // A focus whose time is up, and a break, are not paused (a clock of their own).
                // From Clew's midday time, so rewinding it never crosses the 4 a.m. rollover
                // (Gemini review: between 04:00 and 04:30 it did).
                final class MovableClock: Clock, @unchecked Sendable {
                    var date = Date()
                    func now() -> Date { date }
                }
                let clock = MovableClock()
                let midday = model.now()
                clock.date = midday
                let late = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try late.closeCalendarPrompt()
                let long = try late.addItem(NewItem(title: "Long task", shape: .today)).id
                let lateModel = AppModel(clew: late, notify: false)
                clock.date = midday.addingTimeInterval(-30 * 60)
                try late.startFocus(itemId: long, minutes: 15)
                clock.date = midday
                lateModel.refresh()
                box.model = lateModel
                box.open()
                try await Task.sleep(for: .milliseconds(200))
                let overPaused = lateModel.focus?.isPaused
                box.close()
                try late.startBreak()
                lateModel.refresh()
                box.open()
                try await Task.sleep(for: .milliseconds(200))
                let breakPaused = lateModel.focus?.isPaused
                box.close()
                box.model = model
                report("a focus whose time is up is not paused", overPaused == false)
                report("a break is not paused", lateModel.focus?.phase == .rest && breakPaused == false)
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                report("the draft is back when it opens again", box.state.text == "   half a thought")
                report("it opens again one line tall, not as tall as before", abs(panel.frame.height - oneLine) < 2)
                box.close()

                // The page's commands.
                if let note = model.openNotes.first {
                    model.makeTask(fromNote: note.id, in: .later)
                    report("Make a task: a Later task from the first line; the note is done, → Later",
                           model.goalsAndLater.contains { $0.item.title == "Call the bank" }
                           && model.doneNotes.first?.madeTo == .later && model.openNotes.isEmpty)
                    model.deleteNote(note.id)
                    report("Delete, then Undo brings it back as it was", model.doneNotes.isEmpty && model.lastDeletedNote == note.id)
                    model.undoDeleteNote()
                    report("… done, under Done", model.doneNotes.first?.id == note.id)
                }
                // Five lines: the box is exactly as tall as what it draws (no gap, no line
                // above it), stops growing at four lines; saved, the banner is the same frame.
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                var heights: [CGFloat] = []
                var fourShown = false
                for line in ["one", "two", "three", "four", "five"] {
                    if !heights.isEmpty { key("\r", code: 36, shift: true) }
                    type(line)
                    try await Task.sleep(for: .milliseconds(150))
                    heights.append(panel.frame.height)
                    if line == "four" { fourShown = box.textAndField.map { $0.field.contains($0.text.insetBy(dx: 0.5, dy: 0.5)) } == true }
                }
                let content = panel.contentView?.fittingSize.height ?? 0
                report("the box is as tall as its content, with no gap", abs(panel.frame.height - content) < 1)
                report("four lines show in full", fourShown)
                report("its title bar is fully hidden: no line, no buttons, content from the top", box.titleBarHidden)
                report("it grows line by line to four lines, then scrolls",
                       heights[1] > heights[0] && heights[2] > heights[1] && heights[3] > heights[2] && heights[4] == heights[3])
                let beforeEsc = box.firstLineTop.map { (($0.line - $0.box) * 2).rounded() / 2 }
                key("\u{1b}", code: 53)                         // kept as a draft
                try await Task.sleep(for: .milliseconds(200))
                // Every frame drawn while it reopens: the first line where it settles.
                var openTops = Set<CGFloat>(), openLines = Set<CGFloat>(), openBoxTops = Set<CGFloat>()
                let opening = CFRunLoopObserverCreateWithHandler(
                    nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, true, 2_000_001) { _, _ in
                    MainActor.assumeIsolated {
                        guard box.isOpen else { return }
                        openBoxTops.insert((panel.frame.maxY * 2).rounded() / 2)   // every frame, text laid out or not
                        if let t = box.firstLineTop {
                            openTops.insert(((t.line - t.box) * 2).rounded() / 2)
                            openLines.insert((t.line * 2).rounded() / 2)
                        }
                    }
                }
                CFRunLoopAddObserver(CFRunLoopGetMain(), opening, .commonModes)
                box.open()
                let atOpen = panel.frame.height                 // the first frame, before any delayed fit
                try await Task.sleep(for: .milliseconds(300))
                CFRunLoopRemoveObserver(CFRunLoopGetMain(), opening, .commonModes)
                print("  reopened draft, first line against the box's top:", openTops.sorted(), "before Esc", beforeEsc as Any,
                      "lines", openLines.sorted(), "box tops", openBoxTops.sorted())
                report("a reopened multi-line draft draws its text in place from its first frame, as before Esc",
                       openTops.count == 1 && openTops.first == beforeEsc && openLines.count == 1 && openBoxTops.count == 1)
                report("a four-line draft reopens at its full height at once",
                       abs(atOpen - heights[3]) < 1 && abs(panel.frame.height - heights[3]) < 1)
                // Saved past four lines: the band sweeps over the same last four lines.
                let field = box.scrolledBy.field ?? 0
                try await returnUntilSwept()
                let banner = box.scrolledBy.banner
                print("  field scrolled", field, "banner", banner as Any)
                report("five lines saved: the band sweeps over the same last four lines",
                       field > 10 && banner.map { abs($0 - field) < 1 } == true)
                box.closeBanner()
                // Scrolled back up before saving: the band sweeps over the first four.
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                for (i, line) in ["one", "two", "three", "four", "five"].enumerated() {
                    if i > 0 { key("\r", code: 36, shift: true) }
                    type(line)
                }
                try await Task.sleep(for: .milliseconds(150))
                if let scroll = NoteBox.scrollView(in: panel.contentView) {
                    scroll.contentView.scroll(to: .zero)
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
                try await returnUntilSwept()
                print("  scrolled up: banner", box.scrolledBy.banner as Any)
                report("scrolled up and saved: the band sweeps over the same first four lines",
                       box.scrolledBy.banner.map { abs($0) < 1 } == true)
                box.closeBanner()
                // No task: one line, no During; saved at once, the banner is the box's frame.
                try clew.stopFocus()
                model.refresh()
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                type("short")
                let boxFrame = panel.frame
                report("one line with no task: a slim box", boxFrame.height < 56 && model.noteContext() == nil)
                let short = DebugFrames.frames["noteText"]
                try await returnUntilSwept()
                let shortSwept = sweptNow()
                print("  one line typed", short as Any, "swept", shortSwept as Any)
                report("one line: the text stays the same size and place too",
                       short != nil && short == shortSwept)
                try await Task.sleep(for: .milliseconds(800))
                let slim = DebugFrames.frames["noteBanner"], slimTitle = DebugFrames.frames["savedTitle"]   // waited: 800 ms past the sweep's settle (470 + 250 ms)
                report("… and Saved fits the slim banner", slim != nil && slimTitle.map { slim!.contains($0) } == true)
                report("the banner takes exactly the box's frame", box.bannerFrame == boxFrame)
                box.closeBanner()

                // Settled, "✓ Saved / Back to" sits in the middle of the banner WINDOW, top to
                // bottom, and the bar runs its full height, whatever the box's height (user,
                // 2026-11-30: in a taller banner after a shorter one, Saved sat high and the bar
                // stopped short; only with several lines): one line, then 2, 3 and 4 lines, with
                // and without a task, a Back to that wraps to two lines, then four lines with no
                // task after that shorter banner went by itself.
                let longTitle = try clew.addItem(NewItem(title: "Prepare the quarterly planning review with the design team and partners",
                                                         shape: .today)).id
                let four = ["one", "two", "three", "four"]
                var centring: [(String, UUID?, [String])] = [
                    ("one line with a task", intro, ["Call the bank"]), ("one line, no task", nil, ["Call the bank"]),
                ]
                for count in 2...4 {
                    centring.append(("\(count) lines with a task", intro, Array(four.prefix(count))))
                    centring.append(("\(count) lines, no task", nil, Array(four.prefix(count))))
                }
                centring += [
                    ("Back to on two lines", longTitle, ["Call the bank"]),
                    ("four lines, no task, after a shorter banner", nil, four),
                ]
                for (name, task, lines) in centring {
                    if let task { try clew.startFocus(itemId: task, minutes: 30) }
                    model.refresh()
                    box.open()
                    try await Task.sleep(for: .milliseconds(300))
                    for (i, line) in lines.enumerated() {
                        if i > 0 { key("\r", code: 36, shift: true) }
                        type(line)
                    }
                    try await Task.sleep(for: .milliseconds(150))
                    let typedFrame = box.panelForChecks?.frame   // the banner must take this frame (review)
                    try await returnUntilSwept()
                    for _ in 0..<60 where !(box.state.settled && DebugFrames.frames["savedTitle"] != nil) {
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    try await Task.sleep(for: .milliseconds(350))
                    let title = DebugFrames.frames["savedTitle"], bar = DebugFrames.frames["bannerBar"]   // waited: settled, and its fade (250 ms) over
                    let back = DebugFrames.frames["backTo"]
                    // The window's height, not what SwiftUI thinks the banner is (it can lag).
                    let window = box.bannerFrame?.height ?? 0
                    // … and the content fills that window, so SwiftUI's frames are the window's.
                    let fills = box.bannerFrame.map { NSRect(origin: .zero, size: $0.size) } == box.bannerContentFrame
                    let content = task == nil ? title : title.flatMap { t in back.map { t.union($0) } }
                    let gaps = content.map { ($0.minY, window - $0.maxY) }
                    print("  \(name): window", window, "content view", box.bannerContentFrame as Any, "bar", bar as Any,
                          "content", content as Any, "above, below", gaps as Any)
                    report("\(name): Saved / Back to sits in the middle of the banner, top to bottom; the bar runs its height",
                           typedFrame != nil && box.bannerFrame == typedFrame
                           && fills && gaps.map { $0.0 > 2 && abs($0.0 - $0.1) < 1 } == true && (task == nil) == (back == nil)
                           && bar.map { abs($0.minY) < 0.5 && abs($0.maxY - window) < 0.5 } == true
                           && (task != longTitle || (back?.height ?? 0) > lineHeight * 1.5))
                    if task == longTitle {                  // goes by itself, as it does in use
                        for _ in 0..<80 where box.isBannerShown { try await Task.sleep(for: .milliseconds(50)) }
                        report("\(name): the banner went by itself", !box.isBannerShown)   // so the next case follows it (review)
                    }
                    box.closeBanner()
                    if task != nil { try clew.stopFocus() }
                }

                // The band fades where it is and the bar shows on the left edge, settled.
                @MainActor func renderBanner(settled: Bool, sweep: CGFloat) -> NSBitmapImageRep? {
                    let shown = NoteBoxState()
                    shown.banner = "Saved."
                    shown.settled = settled
                    shown.sweep = sweep
                    let host = NSHostingView(rootView: NoteBannerView(state: shown) {}.frame(height: 60))
                    host.frame = NSRect(x: 0, y: 0, width: 440, height: 60)
                    host.layoutSubtreeIfNeeded()
                    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
                    host.cacheDisplay(in: host.bounds, to: rep)
                    return rep
                }
                func color(_ rep: NSBitmapImageRep?, x: CGFloat, y: CGFloat) -> [CGFloat] {
                    guard let rep, let c = rep.colorAt(x: Int(x * CGFloat(rep.pixelsWide) / 440),
                                                       y: Int(y * CGFloat(rep.pixelsHigh) / 60))?.usingColorSpace(.sRGB)
                    else { return [] }
                    return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
                }
                func near(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count == 4 && b.count == 4 && zip(a, b).allSatisfy { abs($0 - $1) < 0.03 } }
                NoteBannerView.startSettled = true
                let done = renderBanner(settled: true, sweep: 1), plain = renderBanner(settled: true, sweep: 0)
                NoteBannerView.startSettled = false
                let unsettled = renderBanner(settled: false, sweep: 0)
                print("  settled right", color(done, x: 430, y: 56), "no band", color(plain, x: 430, y: 56),
                      "left bar", color(done, x: 1, y: 30), "no bar", color(unsettled, x: 1, y: 30))
                report("settled, the band is gone and the bar is on the left edge",
                       near(color(done, x: 430, y: 56), color(plain, x: 430, y: 56))
                       && !near(color(done, x: 1, y: 30), color(unsettled, x: 1, y: 30)))

                // Quitting with the box open: the draft is kept and the focus runs again.
                try clew.startFocus(itemId: intro, minutes: 30)
                model.refresh()
                box.open()
                try await Task.sleep(for: .milliseconds(300))
                type("as Clew quits")
                NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
                report("quitting with the box open keeps the draft and starts the focus again",
                       model.focus?.isPaused == false && defaults.string(forKey: NoteBox.draftKey)?.hasSuffix("as Clew quits") == true)
                box.state.text = ""
                box.close()

                // Hovering a note shows ✨ and → Today without moving anything (user, 2026-11-26):
                // its text keeps its frame, and so does the note under it.
                let first = try clew.addNote("Look up train times for the trip on Saturday")
                let second = try clew.addNote("Call the bank about the card and ask about the new one before Friday")
                model.refresh()
                let page = NSHostingView(rootView: RootView(model: model, screen: .notes))
                let pageWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 340, height: 600),
                                          styleMask: [.borderless], backing: .buffered, defer: false)
                pageWindow.contentView = page
                pageWindow.orderFrontRegardless()
                @MainActor func within(_ ms: Int, _ done: () -> Bool) async throws {
                    for _ in 0..<(ms / 20) where !done() { try await Task.sleep(for: .milliseconds(20)) }
                }
                try await within(2000) { [first, second].allSatisfy { DebugFrames.frames["note:\($0.id)"] != nil } }
                // Added in the same instant, their order can go either way: hover the upper one.
                let (top, below) = (DebugFrames.frames["note:\(first.id)"]?.minY ?? 0) < (DebugFrames.frames["note:\(second.id)"]?.minY ?? 0)
                    ? (first, second) : (second, first)
                @MainActor func texts() -> [CGRect?] { [DebugFrames.frames["note:\(top.id)"], DebugFrames.frames["note:\(below.id)"]] }
                let still = texts()
                DebugFrames.hoverNote?(top.id)
                try await within(2000) { DebugFrames.frames["noteToday:\(top.id)"] != nil }
                try await within(500) { texts() != still }   // waited: any move would show within 500 ms
                let hovering = texts(), today = DebugFrames.frames["noteToday:\(top.id)"]
                print("  hovered the upper note:", (still[0]?.minY ?? 0) < (still[1]?.minY ?? 0), "before", still, "hovering", hovering, "→ Today", today as Any)
                report("hovering a note shows → Today and moves no text",
                       today != nil && still.allSatisfy { $0 != nil } && still == hovering
                       && (still[0]?.minY ?? 0) < (still[1]?.minY ?? 0))
                DebugFrames.hoverNote?(nil)
                try await within(2000) { DebugFrames.frames["noteToday:\(top.id)"] == nil }
                report("… and it goes when the pointer leaves", DebugFrames.frames["noteToday:\(top.id)"] == nil)
                pageWindow.orderOut(nil)

                report("the two shortcuts never clash",
                       model.setWriteNoteShortcut(.default) == "Already used to open the list."
                       && model.setOpenListShortcut(.writeNoteDefault) == "Already used to write a note.")
            } catch {
                report("setup: \(error)", false)
            }
            print(failures == 0 ? "ALL PASS" : "\(failures) FAILED"); fflush(stdout)
            exit(failures == 0 ? 0 : 1)
        }
    }

    /// `CLEW_NOTES_RENDER=1`: the note box, the banner, the Notes page and the list's count
    /// line, light and dark.
    static func renderNotesAndExit() -> Never {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ClewSnapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
            try clew.closeCalendarPrompt()
            try clew.setTimelineShown(false)
            let intro = try clew.addItem(NewItem(title: "Write the intro", shape: .today)).id
            _ = try clew.addItem(NewItem(title: "Buy milk", shape: .today))
            try clew.addNote("Ask Sam about the venue", during: (intro, "Write the intro"))
            try clew.addNote("Call the bank about the card\nbefore Friday")
            let done = try clew.addNote("Look up train times", during: (intro, "Write the intro"))
            try clew.makeTask(fromNote: done.id, in: .later)
            let model = AppModel(clew: clew, notify: false)
            let state = NoteBoxState()
            state.context = NoteContext(itemId: intro, title: "Write the intro", detail: String(localized: " · 12 min left"))
            for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                render(RootView(model: model), appearance: look, to: dir.appendingPathComponent("notes-list-\(name).png"))
                render(RootView(model: model, screen: .notes), appearance: look,
                       to: dir.appendingPathComponent("notes-page-\(name).png"))
                render(NoteBoxView(box: NoteBox.shared, state: state).padding(10), appearance: look,
                       to: dir.appendingPathComponent("notes-box-\(name).png"))
                state.savedText = "Ask Sam about the venue"
                NoteBannerView.startSettled = true
                render(NoteBannerView(state: state, dismiss: {}).frame(height: 76).padding(10), appearance: look,
                       to: dir.appendingPathComponent("notes-banner-\(name).png"))
            }
            exit(0)
        } catch {
            print("render failed:", error)
            exit(1)
        }
    }
}
#endif
