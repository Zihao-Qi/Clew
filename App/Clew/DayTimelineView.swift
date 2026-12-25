import AppKit
import ClewCore
import ClewDomain
import SwiftUI

/// Where the timeline is, in the list's coordinate space, so a dragged row can tell
/// which hour it is over.
struct TimelineGeometry: Equatable {
    /// The visible part (about 6 hours).
    var viewport: CGRect = .zero
    /// The top of the whole day's content (moves as it scrolls).
    var contentTop: CGFloat = 0
    /// The content's left edge (the hours' x = 0).
    var contentLeft: CGFloat = 0
    /// The card's bottom line (its outer padding left out).
    var cardBottom: CGFloat = 0
}

enum TimelineMetrics {
    /// 60 points an hour.
    static let pointsPerMinute: CGFloat = 1
    /// About 6 hours show (user, 2026-11-10; was 4).
    static let height: CGFloat = 360
    /// Room before the widest hour label (matching `trailing` on the card's right edge)
    /// and between the labels and hour lines.
    static let labelLeading: CGFloat = trailing
    static let labelGap: CGFloat = 4
    /// Room between the blocks and hour lines and the card's right edge, so the timeline
    /// reads as its own area, apart from the list (user, 2026-11-11).
    static let trailing: CGFloat = 8
    /// The current time sits this far down when the menu opens: 2 of the 6 hours behind
    /// it, 4 ahead (user, 2026-11-11).
    static let quartersBeforeNow = 8

    /// A bottom-edge grip for a block or event of this drawn height: 12 points (user,
    /// 2026-11-11: 6 was hard to hit). Only the part over the block takes clicks, so on a
    /// block under 30 minutes it is a strip of a quarter of the block at its bottom edge,
    /// and the rest moves it (user, 2026-11-22: a 15-minute block only resized).
    static func grip(height: CGFloat) -> (inside: CGFloat, below: CGFloat) {
        height < 29 ? (max(3, height / 4), 0) : (8, 4)
    }
    static let quarter = Clew.blockStepMinutes

    static func y(_ date: Date, in day: TimelineDay) -> CGFloat {
        CGFloat(date.timeIntervalSince(day.start) / 60) * pointsPerMinute
    }

    static func quarters(_ day: TimelineDay) -> Int {
        Int(day.end.timeIntervalSince(day.start) / 60) / quarter
    }

    /// The quarter hour under `y` (content coordinates), kept inside the day.
    static func start(atContentY y: CGFloat, in day: TimelineDay) -> Date {
        Clew.quarterStart(minutesIn: Double(y / pointsPerMinute), day: day)
    }

    /// The minutes left in the day after `start`.
    static func room(after start: Date, in day: TimelineDay) -> Int {
        Int(day.end.timeIntervalSince(start) / 60)
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func hourLabel(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        date.formatted(Date.FormatStyle.dateTime.hour().locale(locale))
    }

    /// Gutter width for `day`'s hour labels in `locale`, so 24-hour ("04"–"23") and
    /// localized labels don't sit behind a blank 12-hour AM/PM margin.
    static func labelWidth(for day: TimelineDay, locale: Locale = .autoupdatingCurrent) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(
            ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize,
            weight: .regular
        )
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let maxText = stride(from: 0, to: quarters(day), by: 4).reduce(CGFloat(0)) { widest, q in
            let date = day.start.addingTimeInterval(TimeInterval(q * quarter * 60))
            let w = ceil((hourLabel(date, locale: locale) as NSString).size(withAttributes: attrs).width)
            return max(widest, w)
        }
        return maxText + labelLeading + labelGap
    }

    /// "9:00 – 10:00 AM": the shared AM/PM only once (user, 2026-11-13), in the user's
    /// locale (24-hour clocks have none). A range past midnight keeps both in full, since
    /// the interval format would add the dates.
    static func range(_ start: Date, _ end: Date) -> String {
        guard Calendar.current.isDate(start, inSameDayAs: end) else { return "\(time(start)) – \(time(end))" }
        return (start..<end).formatted(Date.IntervalFormatStyle(date: .omitted, time: .shortened))
    }

    /// Timeline text (user, 2026-11-13): titles the size of the list's (body), times and
    /// hour labels a little smaller.
    static let titleFont = Font.body
    static let detailFont = Font.subheadline

    /// Only blocks and events longer than 30 minutes have room for a second line (the
    /// time); shorter ones show just the title (user, 2026-11-13).
    static func hasSecondLine(_ minutes: Double) -> Bool { minutes > 30 }

    /// Where a block's text sits: one line centred in a 15-minute block (14 points, less
    /// than a body line), else at the top.
    static func textAlignment(_ minutes: Int) -> Alignment { minutes <= 15 ? .leading : .topLeading }
    static func textTop(_ minutes: Int) -> CGFloat { minutes <= 15 ? 0 : 2 }
}

/// Today's hours above the list: scrolls, opens at now, holds the task blocks.
struct DayTimelineView: View {
    let model: AppModel
    let day: TimelineDay
    let space: String
    @Binding var geometry: TimelineGeometry
    @Binding var topQuarter: Int?
    /// The block being dragged: the lifted card draws it (TodayListView).
    let liftedBlock: UUID?
    /// The task under the pointer (the Delete key's target).
    @Binding var hovered: UUID?
    /// The double-click's name box, while it is open (SPEC 2026-11-13).
    @Binding var newTask: NewTaskDraft?
    /// A block's drag, reported to the list (nil: cancelled), and its drop.
    let onDrag: (TimelineBlock, DragGesture.Value?) -> Void
    let onDrop: (TimelineBlock) -> Void
    let onMove: (TimelineBlock) -> Void
    let onOpen: (UUID) -> Void
    let onEdit: (Item) -> Void
    /// A double-click on an event the user may change: its page (SPEC 2026-11-19; a click
    /// until 2026-12-01).
    let onOpenEvent: (CalendarEvent) -> Void
    /// The list scrolls the hours at an edge (a row, step or block dragged there).
    var edgeScrolling = false
    /// Whether the scroll marker shows (the timeline check watches it).
    var onMarker: ((Bool) -> Void)? = nil
    @Environment(\.locale) private var locale
    /// Clew's own scroll marker (user, 2026-12-06): shown while the user scrolls the
    /// hours, gone soon after; never for the jump to now as the menu opens. Its hiding
    /// lives outside the view's state, so each scroll event redraws nothing (Gemini).
    @State private var markerShown = false
    @State private var markerHide = MarkerHide()
    /// A drag on empty space (SPEC 2026-11-19): the minute pressed, and the pointer's y in
    /// the list's space (so the block follows the hours as they scroll under it).
    @State private var sweepPress: Double?
    @State private var sweepPointerY: CGFloat?
    @State private var sweepScroll: Timer?
    @State private var sweepStep = 0
    /// This press was decided not to make a task (on a block or the box, or stopped by
    /// the rollover): the rest of the drag does nothing (review).
    @State private var sweepIgnored = false
    @GestureState private var sweeping = false
    /// An event's drag or one of its edges' (SPEC 2026-11-19; the top edge 2026-12-01): the
    /// y pressed, in the day's content, and the pointer's y in the list's space (so it
    /// follows the scroll).
    private struct EventDrag: Equatable {
        let id: String
        /// The edge dragged; nil: the event moves.
        let edge: VerticalEdge?
        let pressY: CGFloat
        var pointerY: CGFloat
    }
    @State private var eventDrag: EventDrag?

    /// Where an event shows: as dragged, as waiting for the repeat question, or as it is.
    private func shown(_ event: CalendarEvent) -> (start: Date, end: Date) {
        if let d = eventDrag, d.id == event.id {
            let minutes = Double((d.pointerY - geometry.contentTop - d.pressY) / TimelineMetrics.pointsPerMinute)
            switch d.edge {
            case .bottom: return (event.start, Clew.resizedEnd(event, by: minutes, day: day))
            case .top: return (Clew.resizedStart(event, by: minutes, day: day), event.end)
            case nil: return Clew.movedEvent(event, by: minutes, day: day)
            }
        }
        if let p = model.pendingEventChange, p.event.id == event.id { return (p.start, p.end) }
        return (event.start, event.end)
    }

    /// An event's drag (nil: cancelled). A new drag answers a waiting one with Cancel.
    private func eventDragged(_ event: CalendarEvent, edge: VerticalEdge?, _ value: DragGesture.Value?) {
        guard let value else {
            if eventDrag?.id == event.id { eventDrag = nil; stopEdgeScroll() }
            return
        }
        if eventDrag?.id != event.id || eventDrag?.edge != edge {
            model.answerPendingEventChange(nil)
            eventDrag = EventDrag(id: event.id, edge: edge, pressY: value.startLocation.y - geometry.contentTop,
                                  pointerY: value.location.y)
        }
        eventDrag?.pointerY = value.location.y
        scrollAtEdge(value.location.y)
    }

    /// Let go: saved, or for a repeating event held for the question.
    private func eventDropped(_ event: CalendarEvent, edge: VerticalEdge?) {
        guard let d = eventDrag, d.id == event.id else { return }
        let at = shown(event)
        eventDrag = nil
        stopEdgeScroll()
        model.proposeEventChange(.init(event: event, title: event.title, start: at.start, end: at.end,
                                       kind: edge == nil ? .moved : .changed))
    }

    /// The block a drag on empty space would make, while it is dragged.
    private var sweepDraft: NewTaskDraft? {
        guard let press = sweepPress, let y = sweepPointerY else { return nil }
        let pointer = Double((y - geometry.contentTop) / TimelineMetrics.pointsPerMinute)
        let s = Clew.sweep(pressMinutes: press, pointerMinutes: pointer, day: day)
        return NewTaskDraft(start: s.start, minutes: s.minutes)
    }

    /// While the name box is open, one layout for blocks, events and the box, so the box
    /// sits in the column its block will get (SPEC 2026-11-13).
    private var draftLayout: (blocks: [UUID: TimelinePlace], events: [String: TimelinePlace], draft: TimelinePlace?)? {
        (sweepDraft ?? newTask).map { Clew.timelineLayout(blocks: day.blocks, timed: model.calendarEvents?.timed ?? [],
                                                         draft: ($0.start, $0.end)) }
    }

    /// Blocks and events together: a block's column comes from the shared layout when
    /// calendar events show.
    private func place(_ block: TimelineBlock, _ layout: (blocks: [UUID: TimelinePlace], events: [String: TimelinePlace], draft: TimelinePlace?)?) -> TimelinePlace {
        layout?.blocks[block.id] ?? model.calendarEvents?.blockPlaces[block.id]
            ?? TimelinePlace(lane: block.lane, lanes: block.lanes)
    }

    /// Where a column starts and how wide it is, in the hours' coordinates.
    private func columns(_ place: TimelinePlace, width: CGFloat, labelWidth: CGFloat) -> (x: CGFloat, width: CGFloat) {
        (labelWidth + CGFloat(place.lane) * width / CGFloat(place.lanes),
         max(20, width / CGFloat(place.lanes) - 2))
    }

    /// Opens the name box at the quarter hour `y` points into the day, unless the double-
    /// click was on a block (its own double-click opens details) or inside the open box.
    private func openNewTask(at point: CGPoint, width: CGFloat, labelWidth: CGFloat) {
        guard !isOnBlockOrBox(point, width: width, labelWidth: labelWidth) else { return }
        newTask = NewTaskDraft(minutesIn: Double(point.y / TimelineMetrics.pointsPerMinute), day: day)
    }

    /// `point` (the hours' coordinates) is on a task block, an event the user may change,
    /// or inside the open name box.
    private func isOnBlockOrBox(_ point: CGPoint, width: CGFloat, labelWidth: CGFloat) -> Bool {
        let layout = draftLayout
        func hits(_ start: Date, _ height: CGFloat, _ place: TimelinePlace) -> Bool {
            let col = columns(place, width: width, labelWidth: labelWidth)
            let top = TimelineMetrics.y(start, in: day)
            return point.y >= top && point.y < top + height && point.x >= col.x && point.x < col.x + col.width
        }
        if day.blocks.contains(where: { hits($0.block.start, TimelineMetrics.y($0.block.end, in: day) - TimelineMetrics.y($0.block.start, in: day), place($0, layout)) }) { return true }
        // An event the user may change takes its own clicks and drags (SPEC 2026-11-19).
        for event in model.calendarEvents?.timed ?? [] where event.canEdit {
            let at = shown(event)
            let place = layout?.events[event.id] ?? model.calendarEvents?.eventPlaces[event.id] ?? TimelinePlace(lane: 0, lanes: 1)
            if hits(at.start, TimelineEventView.height(at.start, at.end), place) { return true }
        }
        // The box as drawn: a 15-minute one is taller than its quarter hour (review).
        if let box = newTask, let at = layout?.draft, hits(box.start, NewTaskDraft.boxHeight(box.minutes), at) { return true }
        return false
    }

    /// Press on empty space (or an event) and drag down or up: a light block shows the
    /// time it covers; letting go opens the name box on it (SPEC 2026-11-19). A block's
    /// own drag comes first.
    private func sweep(width: CGFloat, labelWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(space))
            .updating($sweeping) { _, live, _ in live = true }
            .onChanged { value in
                guard !sweepIgnored else { return }
                if sweepPress == nil {
                    // Pressed on a block or in the open box: not a new task, for the whole drag.
                    let content = CGPoint(x: value.startLocation.x - geometry.contentLeft,
                                          y: value.startLocation.y - geometry.contentTop)
                    guard !isOnBlockOrBox(content, width: width, labelWidth: labelWidth) else {
                        sweepIgnored = true
                        return
                    }
                    sweepPress = Double(content.y / TimelineMetrics.pointsPerMinute)
                }
                sweepPointerY = value.location.y
                scrollAtEdge(value.location.y)
            }
            .onEnded { _ in
                if !sweepIgnored, let draft = sweepDraft { newTask = draft }
                endSweep()
                sweepIgnored = false
            }
    }

    /// Stops the drag's block and its scrolling. `rest`: the drag still held does nothing
    /// more (the rollover); a new drag starts afresh either way.
    private func endSweep(rest ignored: Bool = false) {
        stopEdgeScroll()
        sweepPress = nil
        sweepPointerY = nil
        if ignored { sweepIgnored = true }
    }

    private func stopEdgeScroll() {
        sweepScroll?.invalidate()
        sweepScroll = nil
        sweepStep = 0
    }

    /// Near the timeline's top or bottom edge while sweeping or dragging an event, the
    /// hours scroll by themselves (as when a block is dragged there).
    private func scrollAtEdge(_ y: CGFloat) {
        let view = geometry.viewport
        let step = y < view.minY + 18 ? -1 : y > view.maxY - 18 ? 1 : 0
        // Already scrolling this way; a new direction (or none) stops the old timer.
        guard step != sweepStep || sweepScroll == nil else { return }
        sweepScroll?.invalidate()
        sweepScroll = nil
        sweepStep = step
        guard step != 0 else { return }
        let timer = Timer(timeInterval: 0.12, repeats: true) { _ in
            Task { @MainActor in
                guard sweepScroll != nil, sweepStep == step else { return }
                let visible = Int(TimelineMetrics.height) / TimelineMetrics.quarter
                let top = (topQuarter ?? 0) + step
                topQuarter = min(max(top, 0), TimelineMetrics.quarters(day) - visible)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sweepScroll = timer
    }

    /// Another day than today (SPEC "Other days", step 1): Clew's blocks are read only and
    /// nothing is made on its hours; events still take edits.
    private var isOtherDay: Bool { day.day != model.timeline?.day }
    /// An earlier day: what was done is recorded there (step 3); a later day plans ahead
    /// (step 2).
    private var isEarlierDay: Bool { model.timeline.map { day.day < $0.day } ?? false }

    /// "Today", "Yesterday", "Tomorrow", else "Thu, Dec 10" (with the year in another one).
    private var dayName: String {
        guard let today = model.timeline?.day else { return "" }
        if day.day == today { return String(localized: "Today") }
        if day.day == today.adding(days: -1) { return String(localized: "Yesterday") }
        if day.day == today.adding(days: 1) { return String(localized: "Tomorrow") }
        return Self.format(day, template: day.day.year == today.year ? "EEEMMMd" : "EEEMMMdy")
    }

    private static func format(_ day: TimelineDay, template: String) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(template)
        // The day's middle: its start is the 4 a.m. rollover, in the Mac's zone.
        return f.string(from: day.start.addingTimeInterval(day.end.timeIntervalSince(day.start) / 2))
    }

    /// The day's name with ‹ ›, and Today when away from it (SPEC "Other days").
    private var dayLine: some View {
        HStack(spacing: 10) {
            Text(verbatim: dayName)
                .fontWeight(.semibold)
                .foregroundStyle(isOtherDay ? .primary : .secondary)
                .debugFrame("timelineDay")
            Spacer(minLength: 0)
            if isOtherDay {
                Button("Today") { model.showToday() }
                    .accessibilityLabel(Text("Back to today"))
                    .debugFrame("dayToday")
            }
            Button { model.showDay(by: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel(Text("Previous day"))
                .debugFrame("dayPrevious")
            Button { model.showDay(by: 1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel(Text("Next day"))
                .debugFrame("dayNext")
        }
        .font(TimelineMetrics.detailFont)
        .foregroundStyle(.secondary)
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    /// VoiceOver's "New task on the timeline": the box at the next quarter hour (the
    /// day's last one if none is left), with now in view.
    private func openNewTaskAtNextQuarter() {
        if isOtherDay {
            // A later day (VoiceOver's "New task on this day"): at 9:00.
            newTask = NewTaskDraft(minutesIn: Double((9 - model.rolloverHour) * 60), day: day)
            return
        }
        centreOnNow()
        let minutes = model.now().timeIntervalSince(day.start) / 60
        let next = (minutes / Double(TimelineMetrics.quarter)).rounded(.down) + 1
        newTask = NewTaskDraft(minutesIn: next * Double(TimelineMetrics.quarter), day: day)
    }

    var body: some View {
        VStack(spacing: 0) {
            dayLine
            header
            hours
            // Below the hours, so nothing in them moves when it shows.
            repeatQuestion
        }
        // Its own card, floating just above the menu (SPEC 2026-11-19, user): the
        // foreground of what to do now and next.
        .modifier(FloatingCard())
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(space)).maxY } action: { geometry.cardBottom = $0 }
        .debugFrame("timelineCard")
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        // Every time the menu opens, now is a third of the way down. Back from another
        // page (details, an event, Edit…) it shows the hours it showed (user, 2026-12-01).
        // While the name box is open, the timeline stays where it is.
        .onAppear {
            if newTask == nil {
                // Only on the day it was saved for: after the 4 a.m. rollover, now again; and
                // inside this day's hours (Gemini review).
                if let saved = model.timelineTopOnReturn, saved.day == day.day {
                    let visible = Int(TimelineMetrics.height) / TimelineMetrics.quarter
                    topQuarter = min(max(saved.quarter, 0), max(TimelineMetrics.quarters(day) - visible, 0))
                } else {
                    centreOnNow()
                }
            }
            model.timelineTopOnReturn = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if newTask == nil { centreOnNow() }
        }
        // The rollover closes the box; nothing is made. A waiting event goes back.
        // Another day shown (‹ ›, the swipe, Today) does the same (SPEC "Other days"); the
        // hours shown stay, inside the new day.
        .onChange(of: day.day) {
            newTask = nil
            // Only a sweep still held does nothing more; otherwise the next one would be lost
            // (Gemini review: visiting another day ate the next sweep on today).
            endSweep(rest: sweeping)
            eventDrag = nil
            model.answerPendingEventChange(nil)
            let visible = Int(TimelineMetrics.height) / TimelineMetrics.quarter
            if let top = topQuarter { topQuarter = min(top, max(TimelineMetrics.quarters(day) - visible, 0)) }
        }
        // The menu closing puts a waiting event back.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            model.answerPendingEventChange(nil)
            // Not left showing in a closed menu, so the jump to now on opening it again
            // has none (Gemini reviews 2 and 3).
            hideMarker()
        }
        // A drag the system cancelled (the menu closed): nothing is made.
        .onChange(of: sweeping) {
            if !sweeping {
                endSweep()
                sweepIgnored = false
            }
        }
        // Leaving the list (Add, Settings) mid-drag: no timer is left running, and a
        // waiting event goes back.
        .onDisappear {
            endSweep()
            eventDrag = nil
            model.answerPendingEventChange(nil)
            // Only while the menu stays open: one that closed starts at now again.
            model.timelineTopOnReturn = model.isMenuOpen ? topQuarter.map { (day.day, $0) } : nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isOtherDay ? Text("Timeline for \(Self.format(day, template: "EEEEMMMMd"))") : Text("Today's timeline"))
        .accessibilityActions {
            if !isOtherDay { Button("New task on the timeline", action: openNewTaskAtNextQuarter) }
            if isOtherDay { Button("New task on this day", action: openNewTaskAtNextQuarter) }
        }
    }

    /// Above the hours: "Show your calendar" until it is on (or closed), a note when macOS
    /// does not allow it, and today's all-day events as one thin line.
    /// A repeating event dragged: Calendar's question, before anything is saved.
    @ViewBuilder
    private var repeatQuestion: some View {
        if let pending = model.pendingEventChange {
            VStack(alignment: .leading, spacing: 4) {
                Text("“\(pending.event.title)” is a repeating event.").lineLimit(1).truncationMode(.middle)
                HStack(spacing: 12) {
                    // The answers in the accent colour, so they read as buttons.
                    Group {
                        Button("This event only") { model.answerPendingEventChange(.thisEvent) }
                            .keyboardShortcut(.defaultAction)
                            .accessibilityLabel(Text("Change this event only"))
                        Button("All future events") { model.answerPendingEventChange(.futureEvents) }
                            .accessibilityLabel(Text("Change this and all future events"))
                    }
                    .foregroundStyle(Color.accentColor)
                    Spacer()
                    Button("Cancel") { model.answerPendingEventChange(nil) }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel(Text("Cancel the change"))
                }
            }
            .font(TimelineMetrics.detailFont)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var header: some View {
        if !model.calendarShown, !model.calendarPromptClosed {
            HStack(spacing: 6) {
                Button { model.showCalendar() } label: { Label("Show your calendar", systemImage: "calendar") }
                    .accessibilityLabel(Text("Show your calendar events on the timeline"))
                Spacer()
                Button { model.closeCalendarPrompt() } label: { Image(systemName: "xmark").imageScale(.small) }
                    .accessibilityLabel(Text("Not now"))
            }
            .font(TimelineMetrics.detailFont)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        } else if model.calendarShown, model.calendarAccess == .denied {
            HStack(spacing: 6) {
                Text("Clew can't read your calendar.")
                Spacer()
                Button("Allow…") { EventKitCalendar.openPrivacySettings() }
                    .accessibilityLabel(Text("Open calendar privacy settings"))
            }
            .font(TimelineMetrics.detailFont)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        } else if let allDay = model.calendarEvents?.allDay, !allDay.isEmpty {
            HStack(spacing: 8) {
                ForEach(allDay) { event in
                    HStack(spacing: 4) {
                        Circle().fill(EventColor.of(event)).frame(width: 6, height: 6)
                        Text(event.title).lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("All day: \(event.title)"))
                }
                Spacer(minLength: 0)
            }
            .font(TimelineMetrics.detailFont)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
    }

    private var hours: some View {
        let labelWidth = TimelineMetrics.labelWidth(for: day, locale: locale)
        return ScrollView(.vertical) {
            ZStack(alignment: .topLeading) {
                grid(labelWidth: labelWidth)
                GeometryReader { g in
                    let width = g.size.width - labelWidth - TimelineMetrics.trailing
                    let layout = draftLayout
                    ZStack(alignment: .topLeading) {
                    // Calendar events first, so task blocks draw over them.
                    ForEach(model.calendarEvents?.timed ?? []) { event in
                        let col = columns(layout?.events[event.id] ?? model.calendarEvents?.eventPlaces[event.id]
                                          ?? TimelinePlace(lane: 0, lanes: 1), width: width, labelWidth: labelWidth)
                        let at = shown(event)
                        TimelineEventView(event: event, start: at.start, end: at.end, space: space,
                                          // One waiting for the question takes nothing more.
                                          editable: event.canEdit && model.pendingEventChange?.event.id != event.id,
                                          isLifted: eventDrag?.id == event.id,
                                          onOpen: { onOpenEvent(event) },
                                          onDrag: { eventDragged(event, edge: $0, $1) },
                                          onDrop: { eventDropped(event, edge: $0) })
                            .frame(width: col.width, height: TimelineEventView.height(at.start, at.end))
                            .offset(x: col.x, y: TimelineMetrics.y(at.start, in: day))
                            // Lifted, it passes over the task blocks too.
                            .zIndex(eventDrag?.id == event.id ? 1 : 0)
                    }
                    ForEach(day.blocks) { block in
                        let col = columns(place(block, layout), width: width, labelWidth: labelWidth)
                        // An earlier day's own blocks stay read only; one recorded there
                        // changes as a later day's does (step 3); a round closed over it
                        // leaves only Details, Edit… and Delete (`canChange`).
                        let fixed = isEarlierDay && !block.recorded
                        TimelineBlockView(model: model, block: block, day: day, space: space,
                                          readOnly: fixed, planned: isOtherDay && !fixed,
                                          isLifted: liftedBlock == block.id, hovered: $hovered,
                                          onDrag: { onDrag(block, $0) }, onDrop: { onDrop(block) },
                                          onMove: { onMove(block) }, onOpen: { onOpen(block.block.itemId) },
                                          onEdit: onEdit)
                            .frame(width: col.width)
                            .offset(x: col.x, y: TimelineMetrics.y(block.block.start, in: day))
                    }
                    if let draft = sweepDraft, let at = layout?.draft {
                        let col = columns(at, width: width, labelWidth: labelWidth)
                        SweepBlock(draft: draft)
                            .frame(width: col.width)
                            .offset(x: col.x, y: TimelineMetrics.y(draft.start, in: day))
                    } else if let draft = newTask, let at = layout?.draft {
                        let col = columns(at, width: width, labelWidth: labelWidth)
                        NewTaskBox(model: model, draft: draft) {
                            // Only this box: a late close never takes a newer one.
                            if newTask?.id == draft.id { newTask = nil }
                        }
                        .id(draft.id)
                        .frame(width: col.width)
                        .offset(x: col.x, y: TimelineMetrics.y(draft.start, in: day))
                    }
                    // The current time, redrawn each minute (popover content: a TimelineView
                    // is fine here, unlike in the menu bar label).
                    TimelineView(.everyMinute) { _ in
                        // Clew's time, which the checks set (Gemini review 2026-12-03).
                        let now = model.now()
                        if now >= day.start, now < day.end {
                            Rectangle()
                                .fill(Color.accentColor.opacity(0.7))
                                .frame(width: g.size.width - labelWidth + TimelineMetrics.labelGap - TimelineMetrics.trailing, height: 1)
                                .offset(x: labelWidth - TimelineMetrics.labelGap, y: TimelineMetrics.y(now, in: day))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    }
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    // Double-click an empty spot, or an event: a new task there (SPEC
                    // 2026-11-13). A block's own double-click comes first, and a click inside
                    // the open box is the box's.
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture(count: 2).onEnded { value in
                        openNewTask(at: value.location, width: width, labelWidth: labelWidth)
                    })
                    // After a block's own drag: a press on a block moves the block.
                    .gesture(sweep(width: width, labelWidth: labelWidth))
                }
            }
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(space)).origin } action: {
                geometry.contentTop = $0.y
                geometry.contentLeft = $0.x
            }
        }
        .scrollPosition(id: $topQuarter, anchor: .top)
        // With a mouse connected, macOS draws a heavy grey scroll bar here: Clew's thin
        // marker instead (user, 2026-12-06).
        .scrollIndicators(.never)
        .frame(height: TimelineMetrics.height)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { geometry.viewport = $0 }
        .overlay(alignment: .topTrailing) {
            // Its own view: only it reads the scroll position, so scrolling redraws only
            // it (Gemini review).
            TimelineScrollMarker(geometry: $geometry, shown: markerShown,
                                 content: CGFloat(TimelineMetrics.quarters(day) * TimelineMetrics.quarter)
                                     * TimelineMetrics.pointsPerMinute)
        }
        // The user scrolling: the wheel or trackpad over the hours, or a drag held at an
        // edge (a block, a sweep, an event). The hours moving by themselves (to now, back
        // from another page) is neither, so it never shows the marker (Gemini review: a
        // time window after opening both flashed it and hid real scrolls).
        .background(ScrollWatch { showMarker() })
        // A two-finger sideways swipe: one day per swipe (SPEC "Other days").
        .background(SwipeWatch { model.showDay(by: $0) })
        .onChange(of: topQuarter) {
            if edgeScrolling || liftedBlock != nil || sweepScroll != nil || eventDrag != nil { showMarker() }
        }
        .onChange(of: markerShown, initial: true) { onMarker?(markerShown) }
        .onDisappear { hideMarker() }
    }

    /// No marker now, without a fade, nor a hide still to come.
    private func hideMarker() {
        markerHide.task?.cancel()
        if markerShown { markerShown = false }
    }

    /// Shows the marker, and hides it 0.8 s after the last call.
    private func showMarker() {
        if !markerShown { withAnimation(.easeOut(duration: 0.1)) { markerShown = true } }
        markerHide.task?.cancel()
        markerHide.task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { markerShown = false } }
        }
    }

    private func centreOnNow() {
        let minutes = Int(model.now().timeIntervalSince(day.start) / 60)
        let visible = Int(TimelineMetrics.height) / TimelineMetrics.quarter
        topQuarter = max(0, min(minutes / TimelineMetrics.quarter - TimelineMetrics.quartersBeforeNow,
                                TimelineMetrics.quarters(day) - visible))
    }

    /// One 15-point row per quarter hour (the scroll anchors), with the hour labels.
    private func grid(labelWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<TimelineMetrics.quarters(day), id: \.self) { q in
                HStack(alignment: .top, spacing: TimelineMetrics.labelGap) {
                    Group {
                        if q % 4 == 0 {
                            Text(verbatim: hourLabel(q))
                                .font(TimelineMetrics.detailFont.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .offset(y: -7)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: labelWidth - TimelineMetrics.labelGap, alignment: .trailing)
                    Rectangle()
                        .fill(Color.primary.opacity(q % 4 == 0 ? 0.12 : 0))
                        .frame(height: 1)
                        .padding(.trailing, TimelineMetrics.trailing)
                }
                .frame(height: CGFloat(TimelineMetrics.quarter) * TimelineMetrics.pointsPerMinute, alignment: .top)
                .id(q)
                .accessibilityHidden(true)
            }
        }
        .scrollTargetLayout()
        .padding(.top, 6)
        .padding(.top, -6)
    }

    private func hourLabel(_ q: Int) -> String {
        let date = day.start.addingTimeInterval(TimeInterval(q * TimelineMetrics.quarter * 60))
        return TimelineMetrics.hourLabel(date, locale: locale)
    }
}

/// One task's block: drag to move, drag the bottom edge to resize, drag it onto the list
/// to remove; right-click for the same without dragging.
struct TimelineBlockView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let block: TimelineBlock
    let day: TimelineDay
    let space: String
    /// Another day's block (SPEC "Other days", step 1): it shows, and a double-click opens
    /// its task's details; nothing else (no drag, edges, menu, actions or Delete key).
    var readOnly = false
    /// A later day's block (SPEC "Other days", step 2), or one recorded on an earlier day
    /// (step 3): it moves, resizes, and its menu is Details, Edit…, Length, Remove block and
    /// Delete; nothing ticks or decides there.
    var planned = false
    /// Being dragged: the lifted card stands in for it.
    let isLifted: Bool
    @Binding var hovered: UUID?
    let onDrag: (DragGesture.Value?) -> Void
    let onDrop: () -> Void
    let onMove: () -> Void
    let onOpen: () -> Void
    let onEdit: (Item) -> Void

    /// True while a drag of the block is live; it resets by itself when the drag ends
    /// or is cancelled, which clears what the drag showed (Gemini review).
    @GestureState private var dragging = false
    /// While an edge is dragged: minutes added at the bottom (the end moves) and at the top
    /// (the start moves, the end stays; user, 2026-12-01).
    @State private var resizeBy = 0
    @State private var startBy = 0
    /// True while the grip is dragged; it resets by itself when the drag ends or is
    /// cancelled, so a cancelled resize never leaves its cursor or size behind.
    @GestureState private var resizing = false
    /// The edge the pointer is on: a grab bar shows that it resizes.
    @State private var onEdge: VerticalEdge?

    private var b: TimeBlock { block.block }
    /// Today's row of its task: none for another day's block (today's row is not that day's).
    private var row: TodayRow? { readOnly || planned ? nil : model.today?.rows.first { $0.id == b.itemId } }
    /// A later day's block: its task, waiting in Goals & Later. Not a recorded block's:
    /// a goal's row counts its current round, not that day's (Gemini review).
    private var waiting: TodayRow? { planned && !block.recorded ? model.waitingRow(b.itemId) : nil }
    /// What Edit… opens on another day: the waiting task, or a recorded block's item (a
    /// task done before today is in neither list).
    private var editable: Item? { waiting?.item ?? (planned && block.recorded ? model.item(b.itemId) : nil) }
    /// A step's block (SPEC 2026-11-21): its step, while it exists.
    private var step: TaskSteps.Entry? { readOnly || planned ? nil : b.stepId.flatMap { model.stepEntry($0) } }
    /// Its task (a step's block: its step) is done, whichever tick did it. So a block still
    /// to come for something already done (put on the timeline to show when, user
    /// 2026-11-22) looks done too, not running. A goal's block goes by the +1 that answered
    /// it; ended with the total reached and none of its own, by the goal's tick today. Another
    /// day's block has no row here: its state tells.
    private var looksDone: Bool {
        if b.stepId != nil, let step { return step.isDone }
        if b.stepId == nil, let row, row.item.kind != .goal { return row.isDone }
        return block.state == .done || (block.state == .skipped && row?.isDone == true)
    }
    /// What the Delete key deletes under the pointer: the step of a step's block.
    private var hoverId: UUID { b.stepId ?? b.itemId }
    private var minutes: Int { b.minutes + resizeBy - startBy }
    /// Where it starts while its top edge is dragged.
    private var start: Date { b.start.addingTimeInterval(TimeInterval(startBy * 60)) }
    /// Running now: it stands out a little (user, 2026-11-11). Redrawn at each block's start
    /// and end, when the app refreshes.
    private var isNow: Bool {
        let now = model.now()
        return block.state == .pending && !looksDone && b.start <= now && now < b.end
    }
    private var height: CGFloat { CGFloat(minutes) * TimelineMetrics.pointsPerMinute }

    /// The pointer over it makes it the Delete key's target; another day's block never is
    /// (it would delete the task, SPEC "Other days").
    private func hover(_ inside: Bool) {
        if inside, !readOnly { hovered = hoverId } else if hovered == hoverId { hovered = nil }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(isNow ? Color.accentColor.opacity(0.32)
                  : looksDone || block.state == .pending || block.state == .asking ? Color.accentColor.opacity(0.22)
                  : Color.secondary.opacity(0.08))
            .overlay(alignment: .leading) {
                if isNow {
                    Rectangle().fill(Color.accentColor).frame(width: 3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            // What next?'s pick, shown for about a second (SPEC "What next?"): this block only.
            .modifier(BlockHighlight(on: model.highlightedBlock == block.id, reduceMotion: reduceMotion))
            // The grip is placed by layout (not a visual offset), so the hover, the cursor
            // and the drag all use the same strip (TimelineMetrics.grip).
            .overlay(alignment: .bottom) {
                if block.canChange, !readOnly { resizeHandle(.bottom).alignmentGuide(.bottom) { $0[.bottom] - gripBelow } }
            }
            // The top edge too, mirrored: it changes the start and keeps the end (user,
            // 2026-12-01). Only a grip's part over the block takes clicks (the content shape
            // below), so neither reaches into the block above or below (checked by a drag,
            // Gemini review of #134).
            .overlay(alignment: .top) {
                if block.canChange, !readOnly { resizeHandle(.top).alignmentGuide(.top) { $0[.top] + gripBelow } }
            }
            // Over the grips, so all of "Done?" takes the click; the words take none.
            .overlay(alignment: .topLeading) { label }
            .frame(height: max(height - 1, 6))
            // The parent places it at its saved start; a top-edge drag moves it from there.
            .offset(y: CGFloat(startBy) * TimelineMetrics.pointsPerMinute)
            // While dragged, the lifted card draws it, over the hours or over the list.
            .opacity(isLifted ? 0 : 1)
            .contentShape(Rectangle())
            // The same as a row: a double-click opens the details, right-click the menu; a
            // single click does nothing (user, 2026-12-01, as in Calendar).
            .onTapGesture(count: 2, perform: onOpen)
            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)
            .onHover(perform: hover)
            #if DEBUG
            .onAppear { DebugFrames.hoverBlock[b.id] = { hover($0) } }
            #endif
            .contextMenu {
                if readOnly { EmptyView() } else if planned { plannedMenu } else if b.stepId != nil { stepMenu } else { menu }
            }
            .debugFrame("block:\(b.id)")
            .onChange(of: resizing) { _, live in
                // An edge's drag ended or was cancelled (on the block, so it is seen even if
                // its grip went away): nothing of it stays, and the arrow comes back unless
                // the pointer is still on a grip.
                guard !live else { return }
                resizeBy = 0
                startBy = 0
                if onEdge == nil { NSCursor.arrow.set() }
            }
            // The menu closing never sends "hover ended".
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                resetCursor()
            }
            .onChange(of: dragging) { _, live in
                // Ended or cancelled: nothing of the drag stays on screen.
                if !live, isLifted { onDrag(nil) }
            }
            .onDisappear {
                if isLifted { onDrag(nil) }
                if hovered == hoverId { hovered = nil }
            }
            .help(Text(verbatim: "\(block.title) · \(range)"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(count.map { Text("\(block.title), \($0.done) of \($0.target), \(range)") }
                                ?? Text("\(block.title), \(range)"))
            .accessibilityValue(stateText)
            .accessibilityAction(named: Text("Details"), onOpen)
            .accessibilityActions {
                if planned {
                    if let editable { Button("Edit…") { onEdit(editable) } }
                    if block.canChange { Button("Remove block") { model.removeBlock(b.id) } }
                    Button("Delete") { model.delete(b.itemId) }
                } else if !readOnly {
                    Button("Move to…", action: onMove)
                    Button("Remove block") { model.removeBlock(b.id) }
                }
                if readOnly || planned {
                } else if let step {
                    Button(step.isDone ? "Undo" : "Done") { tick(step) }
                    Button("Delete") { model.deleteStep(step.step) }
                } else {
                    if let row, !row.isGoalReached, row.item.kind == .goal || !row.isDone {
                        Button(row.item.kind == .goal ? "+1" : "Done") { tick(row) }
                    }
                    if let row, row.todayAmount > 0 {
                        Button(row.item.kind == .goal ? "Undo +1" : "Undo") { model.undo(row) }
                    }
                    if timer != nil {
                        Button("Stop the timer") { model.stopFocus() }
                    }
                }
            }
            // After the element is made, so VoiceOver can be moved to it (review).
            .modifier(RevealFocus(model: model, blockId: block.id))
    }

    private var range: String {
        TimelineMetrics.range(start, start.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    private var stateText: Text {
        switch block.state {
        case .pending: looksDone ? Text("Done") : Text("Not ended yet")
        case .asking: Text("Ended. Done?")
        case .done, .undone, .skipped: looksDone ? Text("Done") : Text("Ended")
        }
    }

    /// Done (or +1) on the block's menu: on one that asks, it answers this very block.
    private func tick(_ row: TodayRow) {
        if asks { model.answer(b.id) } else { model.tap(row) }
    }
    private func tick(_ step: TaskSteps.Entry) {
        if asks { model.answer(b.id) } else { model.tapStep(step) }
    }

    private var label: some View {
        let twoLines = TimelineMetrics.hasSecondLine(Double(minutes))
        return HStack(alignment: .firstTextBaseline, spacing: 3) {
            if looksDone {
                Image(systemName: "checkmark").font(TimelineMetrics.detailFont.weight(.semibold)).foregroundStyle(.secondary)
                    .allowsHitTesting(false)
                    .debugFrame("blockTick:\(b.id)")
            }
            if twoLines {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        title
                        if count != nil {
                            Spacer(minLength: 4)
                            countText
                        }
                    }
                    .allowsHitTesting(false)
                    let second = (timerText ?? Text(verbatim: range).font(TimelineMetrics.detailFont.monospacedDigit())
                        .foregroundStyle(.secondary)).allowsHitTesting(false).debugFrame("blockTime:\(b.id)")
                    if asks {
                        // In a narrow column "Done?" takes the line: a time cut short says nothing.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 0) { second; Spacer(minLength: 4); askButton }
                            HStack(spacing: 0) { Spacer(minLength: 0); askButton }
                        }
                    } else {
                        second
                    }
                }
            } else {
                // 30 minutes or less: one line. "Done?" and a running timer keep their width;
                // the title truncates instead.
                title.frame(maxWidth: asks ? .infinity : nil, alignment: .leading).allowsHitTesting(false)
                if let timerText { timerText.fixedSize().allowsHitTesting(false) }
                if asks {
                    // After the count. A narrow column drops that, so the title keeps some
                    // letters: its row, back in the list, has it.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) { countText.allowsHitTesting(false); askButton }
                        askButton
                    }
                } else if count != nil {
                    Spacer(minLength: 4)
                    countText.allowsHitTesting(false)
                }
            }
        }
        .lineLimit(1)
        // Answered, its ✓ slides in where the title was.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: looksDone)
        .padding(.horizontal, 4)
        .padding(.top, TimelineMetrics.textTop(minutes))
        // minHeight 0: in a 15-minute block the frame is the block, not the taller line,
        // so the line really centres (Gemini review). Clipped, so a very narrow column
        // never spills "Done?" or a timer onto its neighbour.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity,
               alignment: TimelineMetrics.textAlignment(minutes))
        .clipped()
        .background(timerProbe)
    }

    /// For the checks: where a running timer shows (nothing in a release build).
    @ViewBuilder
    private var timerProbe: some View {
        if timer != nil { Color.clear.debugFrame("blockTimer:\(b.id)") }
    }

    /// A counted goal's "10/30" at the right end of the title line, where the list shows
    /// it (user, 2026-11-13); kept whole, the title truncates instead.
    @ViewBuilder
    private var countText: some View {
        if let count {
            Text(verbatim: "\(count.done)/\(count.target)")
                .font(TimelineMetrics.detailFont.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
                .debugFrame("blockCount:\(b.id)")
        }
    }

    /// The goal's progress in its current round, as its row counts it; a task's own block
    /// shows its steps done, as its row does (SPEC 2026-11-21).
    private var count: (done: Int, target: Int)? {
        guard let row = row ?? waiting else { return nil }
        if let target = row.item.progress.target { return (row.progressAmount, target) }
        if b.stepId == nil, !row.isDone, let steps = model.steps(of: row.id) { return (steps.done, steps.total) }
        return nil
    }

    /// A step's block keeps the step's name: the task's part truncates first (review).
    @ViewBuilder
    private var title: some View {
        if let step, let task = row?.item.title {
            HStack(spacing: 0) {
                Text(task)
                Text(verbatim: " - ").fixedSize()
                Text(step.step.title).layoutPriority(1)
            }
            .font(TimelineMetrics.titleFont)
            .foregroundStyle(.primary)
        } else {
            Text(block.title)
                .font(TimelineMetrics.titleFont)
                .foregroundStyle(.primary)
        }
    }

    /// Its time is up: it asks "Done?" and never ticks by itself (SPEC 2026-12-25).
    private var asks: Bool { block.state == .asking }

    private var askButton: some View {
        AskButton(low: minutes <= 15,
                  label: row?.item.kind == .goal ? Text("Add one to \(block.title)") : Text("Mark \(block.title) done")) {
            model.answer(b.id)
        }
        .debugFrame("ask:\(b.id)")
    }

    /// Its focus timer counts down here while the task is not in the list.
    private var timerText: Text? {
        guard let timer, !asks else { return nil }
        return Text(verbatim: (timer.phase == .rest ? "☕ " : "⏱ ") + RowView.clock(timer.remaining(at: model.clockTick)))
            .font(TimelineMetrics.detailFont.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    var gripInside: CGFloat { TimelineMetrics.grip(height: max(height - 1, 6)).inside }
    var gripBelow: CGFloat { TimelineMetrics.grip(height: max(height - 1, 6)).below }

    /// An edge's grip: 12 points tall on a block of 30 minutes or more (8 inside, 4
    /// outside, which draws the grab bar but takes no clicks). The bottom one changes the
    /// end; the top one the start, keeping the end
    /// (user, 2026-12-01). Both by quarter hours, 15 minutes at least, inside the day.
    private func resizeHandle(_ edge: VerticalEdge) -> some View {
        Color.clear
            .frame(height: gripInside + gripBelow)
            .overlay {
                if onEdge == edge || (edge == .top ? startBy : resizeBy) != 0 {
                    Capsule().fill(Color.accentColor.opacity(0.8)).frame(width: 24, height: 3)
                }
            }
            .contentShape(Rectangle())
            // The cursor is set on every move over the grip and through the resize, so a
            // tooltip or a redraw cannot put the arrow back (user, 2026-11-13: SwiftUI's
            // pointer style showed the resize cursor only in a narrow part of the grip).
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    onEdge = edge
                    Self.resizeCursor(edge).set()
                case .ended:
                    if onEdge == edge { onEdge = nil }
                    if !resizing && onEdge == nil { NSCursor.arrow.set() }
                }
            }
            // The grip going away under the pointer (the block deleted or no longer
            // changeable) never sends "hover ended".
            .onDisappear { resetCursor() }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
                    .updating($resizing) { _, live, _ in live = true }
                    .onChanged { value in
                        Self.resizeCursor(edge).set()
                        if edge == .top {
                            startBy = startChange(value.translation.height)
                        } else {
                            resizeBy = endChange(value.translation.height)
                        }
                    }
                    .onEnded { value in
                        let top = edge == .top ? startChange(value.translation.height) : 0
                        let bottom = edge == .bottom ? endChange(value.translation.height) : 0
                        resizeBy = 0
                        startBy = 0
                        if top != 0 {
                            _ = model.moveBlock(b.id, to: b.start.addingTimeInterval(TimeInterval(top * 60)),
                                                minutes: b.minutes - top)
                        } else if bottom != 0 {
                            model.resizeBlock(b.id, minutes: b.minutes + bottom)
                        }
                    }
            )
    }

    /// A bottom-edge drag as minutes added to the length: 15 minutes at least, ending
    /// by the day's end.
    private func endChange(_ points: CGFloat) -> Int {
        let room = TimelineMetrics.room(after: b.start, in: day)
        return min(max(b.minutes + Self.snap(points), Clew.blockStepMinutes), room) - b.minutes
    }

    /// A top-edge drag as minutes the start moves (the end stays): from the day's start
    /// to 15 minutes before the end, or no later than it is when shorter.
    private func startChange(_ points: CGFloat) -> Int {
        let earliest = -Int(b.start.timeIntervalSince(day.start) / 60)
        let latest = max(0, b.minutes - Clew.blockStepMinutes)
        return min(max(Self.snap(points), earliest), latest)
    }

    /// The edge's resize cursor, as a window's edge shows it (the one SwiftUI's pointer
    /// style gave before; `resizeUpDown` has a bar between the arrows).
    static func resizeCursor(_ edge: VerticalEdge) -> NSCursor {
        if #available(macOS 15.0, *) {
            NSCursor.frameResize(position: edge == .top ? .top : .bottom, directions: .all)
        } else {
            .resizeUpDown
        }
    }

    /// Back to the arrow if a grip set the resize cursor.
    private func resetCursor() {
        guard onEdge != nil || resizing || resizeBy != 0 || startBy != 0 else { return }
        onEdge = nil
        resizeBy = 0
        startBy = 0
        NSCursor.arrow.set()
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(space))
            .updating($dragging) { _, live, _ in live = true }
            // The list draws and drops it: over the hours it moves, over the list it goes
            // back there (SPEC 2026-11-10).
            .onChanged { onDrag($0) }
            .onEnded { value in
                onDrag(value)          // from the final position, whatever state a cancel reset
                onDrop()
            }
    }

    /// A drag in points as whole quarter hours of minutes.
    static func snap(_ points: CGFloat) -> Int {
        Clew.snapMinutes(Double(points / TimelineMetrics.pointsPerMinute))
    }

    /// The running focus timer, if it is this task's (never on a step's block: Focus is the
    /// task's).
    /// Today's focus timer of its task: never on another day's block.
    private var timer: FocusTimer? { !readOnly && !planned && model.focus?.itemId == b.itemId && b.stepId == nil ? model.focus : nil }

    /// A step's block (SPEC 2026-11-21): Done / Undo for the step, then the block's own; no
    /// Focus (it is the task's); Delete deletes the step.
    @ViewBuilder
    private var stepMenu: some View {
        if let step {
            Button(step.isDone ? "Undo" : "Done") { tick(step) }
            Divider()
        }
        Button("Move to…", action: onMove)
        Menu("Length") {
            ForEach(Clew.blockLengths.filter { $0 <= TimelineMetrics.room(after: b.start, in: day) }, id: \.self) { m in
                Button("\(m) min") { model.resizeBlock(b.id, minutes: m) }
                    .disabled(m == b.minutes)
            }
        }
        if model.canAddBlock(after: b), row != nil {
            Button("Add another block") { model.addBlock(after: b.id) }
        }
        Divider()
        Button("Remove block") { model.removeBlock(b.id) }
        if let step {
            Button("Delete", role: .destructive) { model.deleteStep(step.step) }
        }
    }

    /// A later day's block (SPEC "Other days", step 2): no Done, Focus, Move to… or Add
    /// another block (nothing ticks before its day).
    @ViewBuilder
    private var plannedMenu: some View {
        Button("Details", action: onOpen)
        if let editable { Button("Edit…") { onEdit(editable) } }
        if block.canChange {
            Menu("Length") {
                ForEach(Clew.blockLengths.filter { $0 <= TimelineMetrics.room(after: b.start, in: day) }, id: \.self) { m in
                    Button("\(m) min") { model.resizeBlock(b.id, minutes: m) }
                        .disabled(m == b.minutes)
                }
            }
        }
        Divider()
        if block.canChange { Button("Remove block") { model.removeBlock(b.id) } }
        Button("Delete", role: .destructive) { model.delete(b.itemId) }
    }

    /// The row's menu first (user, 2026-11-10: the same operations in the list and on the
    /// timeline), then the block's own.
    @ViewBuilder
    private var menu: some View {
        if let row {
            if row.item.kind == .goal, !row.isGoalReached {
                Button("+1") { tick(row) }
            } else if !row.isDone {
                Button("Done") { tick(row) }
            }
            if row.todayAmount > 0 {
                Button(row.item.kind == .goal ? "Undo +1" : "Undo") { model.undo(row) }
            }
            Button("Details", action: onOpen)
            Button("Edit…") { onEdit(row.item) }
            if let timer {
                if timer.phase == .focus, timer.isOver(at: model.now()) {
                    if !row.isGoalReached {
                        Button(row.item.kind == .goal ? "+1 and stop" : "Done and stop") { model.finishFocus(row) }
                    }
                    Button("5 more min") { model.extendFocus() }
                    if model.focusOffersBreak {
                        Button("Break") { model.startBreak() }
                    }
                } else if timer.phase == .focus {
                    Button(timer.isPaused ? "Resume the timer" : "Pause the timer") {
                        timer.isPaused ? model.resumeFocus() : model.pauseFocus()
                    }
                }
                Button("Stop the timer") { model.stopFocus() }
            } else if model.focus?.phase != .focus, !row.isGoalReached {
                Menu("Focus") {
                    ForEach(Clew.focusMinutes, id: \.self) { m in
                        Button("\(m) min") { model.startFocus(row, minutes: m) }
                    }
                }
            }
            if (row.item.kind == .once || row.item.kind == .link), row.progressAmount == 0 {
                Button("Move to Later") { model.moveToLater(row) }
            }
            Divider()
        }
        if block.canChange {
            Button("Move to…", action: onMove)
            Menu("Length") {
                ForEach(Clew.blockLengths.filter { $0 <= TimelineMetrics.room(after: b.start, in: day) }, id: \.self) { m in
                    Button("\(m) min") { model.resizeBlock(b.id, minutes: m) }
                        .disabled(m == b.minutes)
                }
            }
        }
        if model.canAddBlock(after: b), row != nil {
            Button("Add another block") { model.addBlock(after: b.id) }
        }
        Divider()
        Button("Remove block") { model.removeBlock(b.id) }
        if row != nil {
            Button("Delete", role: .destructive) { model.delete(b.itemId) }
        }
    }
}

/// "Done?" on a block whose time is up (SPEC "Day timeline", 2026-12-25): one click answers
/// it. A pill a little lighter than its block, so a morning of them stays quiet; it fills
/// under the pointer. Opaque: an hour line never runs through its words.
struct AskButton: View {
    /// A 15-minute block (14 points) leaves a point above and below a lower pill.
    let low: Bool
    let label: Text
    let action: () -> Void
    @State private var hovering = false
    @GestureState private var pressed = false
    @State private var size = CGSize.zero
    @Environment(\.colorScheme) private var scheme

    /// Where a click counts: a little more than the pill shows, without taking more room.
    private static let around: CGFloat = 4
    private func isOn(_ point: CGPoint) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: -Self.around, dy: -Self.around).contains(point)
    }

    var body: some View {
        let dark = scheme == .dark
        Button(action: action) {
            Text("Done?")
                .font(TimelineMetrics.detailFont.weight(.semibold))
                .foregroundStyle(hovering || dark ? Color.white : Color.accentColor)
                .padding(.horizontal, 7)
                .frame(height: low ? 12 : 17)
                .background {
                    Capsule().fill(Color(nsColor: .textBackgroundColor))
                    if dark {
                        // The block's own tint (its hours are dark too), then lighter.
                        Capsule().fill(Color.accentColor.opacity(0.22))
                        Capsule().fill(Color.white.opacity(0.18))
                    }
                    if hovering { Capsule().fill(Color.accentColor) }
                }
                .padding(Self.around)
                .contentShape(Rectangle())
                .padding(-Self.around)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // Its own press, ahead of the block's and the hours' double-clicks and drags. A button's
        // plain click waits for those: it counted 0.4 s late, and a double-click opened the
        // details and ticked nothing (measured 2026-12-25). Let go elsewhere, it does nothing.
        .highPriorityGesture(DragGesture(minimumDistance: 0)
            .updating($pressed) { value, live, _ in live = isOn(value.location) }
            .onEnded { if isOn($0.location) { action() } })
        .opacity(pressed ? 0.7 : 1)
        // Its round end reaches a little past the count above it, so they look lined up.
        .padding(.trailing, -1)
        .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + (low ? 0.75 : 0) }
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
    }
}

/// The block a drag on the timeline is making (SPEC 2026-11-19): light, with its time.
struct SweepBlock: View {
    let draft: NewTaskDraft

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        shape.fill(Color.accentColor.opacity(0.16))
            .overlay(shape.strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
            .overlay(alignment: .topLeading) {
                Text(verbatim: TimelineMetrics.range(draft.start, draft.end))
                    .font(TimelineMetrics.detailFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 7)
                    .padding(.top, TimelineMetrics.textTop(draft.minutes))
            }
            // The box's own height, so nothing jumps when it opens (review).
            .frame(height: NewTaskDraft.boxHeight(draft.minutes))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A calendar event: a stripe in its calendar's colour, a light fill, the title in
/// secondary text (SPEC "Calendar events"). Never ticked. One the user may change
/// (SPEC 2026-11-19): double-click for its page (2026-12-01), drag to move, drag an edge
/// for its start or end.
struct TimelineEventView: View {
    let event: CalendarEvent
    /// Where it shows now (moved while dragged, or waiting for the repeat question).
    let start: Date
    let end: Date
    let space: String
    let editable: Bool
    /// Being dragged: it lifts, as a dragged block does (*user*, 2026-12-01).
    let isLifted: Bool
    let onOpen: () -> Void
    /// A drag (with the edge dragged; nil: a move), nil when cancelled; and its letting go.
    let onDrag: (VerticalEdge?, DragGesture.Value?) -> Void
    let onDrop: (VerticalEdge?) -> Void

    @GestureState private var moving = false
    /// The edge being dragged, while it is.
    @GestureState private var resizing: VerticalEdge?
    /// The edge the pointer is on.
    @State private var onEdge: VerticalEdge?

    static func height(_ start: Date, _ end: Date) -> CGFloat {
        max(CGFloat(end.timeIntervalSince(start) / 60) * TimelineMetrics.pointsPerMinute - 1, 6)
    }

    private var range: String { TimelineMetrics.range(start, end) }
    private var minutes: Double { end.timeIntervalSince(start) / 60 }

    var body: some View {
        if editable {
            let below = TimelineMetrics.grip(height: Self.height(start, end)).below
            card
                .overlay(alignment: .bottom) {
                    grip(.bottom).alignmentGuide(.bottom) { $0[.bottom] - below }
                }
                // The top edge too, mirrored, as a block's (*user*, 2026-12-01): it changes
                // the start and keeps the end. Only a grip's part over the event takes clicks.
                .overlay(alignment: .top) {
                    grip(.top).alignmentGuide(.top) { $0[.top] + below }
                }
                .contentShape(Rectangle())
                // A double-click opens its page, as a block's details (user, 2026-12-01).
                .onTapGesture(count: 2, perform: onOpen)
                .gesture(moveGesture)
                .onChange(of: moving) { _, live in if !live { onDrag(nil, nil) } }
                // Gone mid-drag (changed elsewhere): nothing of the drag stays (review).
                .onDisappear { if moving || resizing != nil { onDrag(resizing, nil) } }
                .accessibilityAction(named: Text("Edit event"), onOpen)
        } else {
            card
        }
    }

    /// An edge's grip, as a block's (TimelineMetrics.grip).
    private func grip(_ edge: VerticalEdge) -> some View {
        Color.clear
            .frame(height: { let g = TimelineMetrics.grip(height: Self.height(start, end)); return g.inside + g.below }())
            .overlay {
                if onEdge == edge || resizing == edge {
                    Capsule().fill(EventColor.of(event).opacity(0.8)).frame(width: 24, height: 3)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    onEdge = edge
                    TimelineBlockView.resizeCursor(edge).set()
                case .ended:
                    // Only the grip left: going straight to the other grip keeps its cursor
                    // (Gemini review).
                    guard onEdge == edge else { return }
                    onEdge = nil
                    if resizing == nil { NSCursor.arrow.set() }
                }
            }
            .onChange(of: resizing) { old, live in
                guard old == edge, live == nil else { return }
                onDrag(edge, nil)
                if onEdge == nil { NSCursor.arrow.set() }
            }
            .onDisappear { if onEdge == edge || resizing == edge { onEdge = nil; NSCursor.arrow.set() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                if onEdge == edge || resizing == edge { onEdge = nil; NSCursor.arrow.set() }
            }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
                .updating($resizing) { _, live, _ in live = edge }
                .onChanged { value in
                    TimelineBlockView.resizeCursor(edge).set()
                    onDrag(edge, value)
                }
                .onEnded { value in
                    onDrag(edge, value)
                    onDrop(edge)
                    // Let go off the grip: the arrow now. A repeating event waiting for the
                    // question takes no drags, so its grips are gone before `resizing` resets
                    // (Gemini review).
                    if onEdge == nil { NSCursor.arrow.set() }
                })
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(space))
            .updating($moving) { _, live, _ in live = true }
            .onChanged { onDrag(nil, $0) }
            .onEnded { value in
                onDrag(nil, value)
                onDrop(nil)
            }
    }

    private var card: some View {
        let color = EventColor.of(event)
        return RoundedRectangle(cornerRadius: 4)
            .fill(color.opacity(0.12))
            .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
            .overlay {
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).font(TimelineMetrics.titleFont).lineLimit(1)
                    if TimelineMetrics.hasSecondLine(minutes) {
                        Text(verbatim: range).font(TimelineMetrics.detailFont.monospacedDigit()).lineLimit(1)
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.leading, 7)
                .padding(.top, TimelineMetrics.textTop(Int(minutes)))
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity,
                       alignment: TimelineMetrics.textAlignment(Int(minutes)))
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            // Lifted: a solid card with a dragged block's shadow, over the hours and blocks.
            .background {
                if isLifted { RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .windowBackgroundColor)) }
            }
            .shadow(color: .black.opacity(isLifted ? 0.18 : 0), radius: 6, y: 2)
            .debugFrame("event:\(event.id)")
            .help(Text(verbatim: "\(event.title) · \(range)"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Calendar: \(event.title), \(range)"))
    }
}

enum EventColor {
    static func of(_ event: CalendarEvent) -> Color {
        let c = event.color + [0.5, 0.5, 0.5]
        return Color(.sRGB, red: c[0], green: c[1], blue: c[2])
    }
}

/// "Put on timeline…" and a block's "Move to…": a start time and a length, without
/// dragging (SPEC 2026-11-10; also the VoiceOver way).
extension TimelineDay {
    /// A wall-clock time on this timeline, by the Clew day's own rule (so a daylight-saving
    /// day is right too): before the rollover hour it is the night at the end. Kept
    /// inside the timeline, a quarter hour before its end at the latest.
    func start(at time: TimeOfDay, rolloverHour: Int) -> Date {
        let at = day.instant(at: time, in: .current, rolloverHour: rolloverHour)
        return min(max(at, start), end.addingTimeInterval(-TimeInterval(Clew.blockStepMinutes * 60)))
    }

    /// The next quarter hour from `now` on this timeline, as a time (its last if none is left).
    func nextQuarter(after now: Date) -> TimeOfDay {
        let q = min(max(0, Int(ceil(now.timeIntervalSince(start) / 60 / 15))), TimelineMetrics.quarters(self) - 1)
        return QuarterTime.nearest(TimeOfDay(pickerDate: start.addingTimeInterval(TimeInterval(q * 15 * 60))))
    }
}

struct PlaceView: View {
    let model: AppModel
    let itemId: UUID
    /// Moving this block; nil places the task (moving its open block, or adding one).
    let blockId: UUID?
    let onDone: () -> Void

    /// The start's wall-clock time, on a quarter hour (user, 2026-11-18: one time field,
    /// the hour or the minutes selected and changed with the arrow keys).
    @State private var time = TimeOfDay(hour: 9, minute: 0)!
    @State private var minutes = Clew.blockDefaultMinutes

    private var day: TimelineDay? { model.timeline }
    /// A step's block is named as on the timeline: "Prepare the talk - Speech notes" (review).
    private var title: String {
        blockId.flatMap { id in day?.blocks.first { $0.id == id }?.title }
            ?? model.today?.rows.first { $0.id == itemId }?.item.title ?? ""
    }
    /// The time on today's timeline: before the rollover hour it is the night after
    /// midnight, at the timeline's end.
    private var start: Date? {
        day?.start(at: time, rolloverHour: model.rolloverHour)
    }
    private var room: Int { day.flatMap { d in start.map { TimelineMetrics.room(after: $0, in: d) } } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).lineLimit(1)
            if day != nil {
                // "at [10:15] for [30 min]", as a habit's slot reads.
                AtForLine(time: $time, minutes: $minutes,
                          lengths: Clew.blockLengths.filter { $0 <= max(room, Clew.blockStepMinutes) })
            }
            HStack {
                Spacer()
                Button("Cancel", action: onDone)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(Text("Cancel"))
                Button(blockId == nil ? "Put on timeline" : "Move") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(minutes > room)
                    .accessibilityLabel(blockId == nil ? Text("Put \(title) on the timeline") : Text("Move the block"))
            }
            if let notice = model.notice {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .onAppear(perform: setUp)
    }

    private func setUp() {
        guard let day else { return }
        let block = day.blocks.first { $0.id == blockId }?.block
        // A new block starts at the next quarter hour; a moved one where it is.
        time = day.nextQuarter(after: block?.start ?? model.now())
        minutes = block?.minutes ?? Clew.blockDefaultMinutes
    }

    private func save() {
        guard let start else { return }
        let ok = if let blockId {
            model.moveBlock(blockId, to: start, minutes: minutes)
        } else {
            model.place(itemId, at: start, minutes: minutes)
        }
        if ok { onDone() }
    }
}

/// The timeline's card, floating just above the menu (SPEC 2026-11-19).
private struct FloatingCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let dark = scheme == .dark
        // Light: a nearly opaque sheet, so the shadow shows only outside it. Dark: a
        // slightly lighter surface than the glass, as macOS shows height in dark mode.
        let fill: Color = dark ? .white.opacity(0.08) : Color(nsColor: .textBackgroundColor).opacity(0.95)
        // A faint edge; in dark a light one, a little brighter along the top.
        let edge = LinearGradient(colors: dark ? [.white.opacity(0.16), .white.opacity(0.05)]
                                               : [.black.opacity(0.05), .black.opacity(0.05)],
                                  startPoint: .top, endPoint: .bottom)
        content
            .background(shape.fill(fill))
            .clipShape(shape)
            .overlay(shape.strokeBorder(edge, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true))
            // A tight shadow, lower than a dragged row's (0.18, radius 6, y 2) so a drag
            // still rises highest. Drawn from a solid shape with its inside cut away, so
            // it shows only outside the card, whatever the card's own opacity.
            .background {
                // Inset a little, so the caster's soft edge stays inside the cut-out (review:
                // the corners showed it); dark below a dragged row's 0.18 too, the lighter
                // surface does the lifting there.
                shape.inset(by: 0.75).fill(Color.black)
                    .shadow(color: .black.opacity(dark ? 0.16 : 0.10), radius: 2.5, y: 1)
                    .mask {
                        Rectangle().padding(-16)
                            .overlay(shape.blendMode(.destinationOut))
                            .compositingGroup()
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// What next?'s pick on the timeline: a tint for about a second, fading unless Reduce
/// Motion is on (SPEC "What next?").
private struct BlockHighlight: ViewModifier {
    let on: Bool
    let reduceMotion: Bool
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.18))
                .opacity(on ? 1 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: on)
                .allowsHitTesting(false)
        }
    }
}

/// Moves VoiceOver to the block What next? goes to.
private struct RevealFocus: ViewModifier {
    let model: AppModel
    let blockId: UUID
    @AccessibilityFocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .accessibilityFocused($focused)
            .onChange(of: model.revealRequests) { if model.revealedBlock == blockId { focused = true } }
    }
}

/// A 3-point bar in the 8 points right of the hour lines, so it covers no block: the
/// share of the day in view, and where it is.
private struct TimelineScrollMarker: View {
    @Binding var geometry: TimelineGeometry
    let shown: Bool
    let content: CGFloat

    var body: some View {
        // How far down the hours are scrolled (0 at the day's start).
        let offset = geometry.viewport.minY - geometry.contentTop
        if let bar = ScrollMarker.bar(offset: Double(offset), visible: Double(TimelineMetrics.height),
                                      content: Double(content), inset: 4, minimum: 24) {
            Capsule()
                .fill(Color.primary.opacity(0.25))
                .frame(width: 3, height: bar.length)
                .padding(.trailing, (TimelineMetrics.trailing - 3) / 2)
                .offset(y: bar.top)
                // Fades as showMarker says; hideMarker takes it away at once.
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The scroll marker's pending hide (not view state: changing it redraws nothing).
@MainActor private final class MarkerHide {
    var task: Task<Void, Never>?
}

/// Calls `onScroll` for each wheel or trackpad scroll over this view (in its window,
/// inside its bounds): the user scrolling, not the hours moving by themselves.
private struct ScrollWatch: NSViewRepresentable {
    let onScroll: () -> Void

    func makeNSView(context: Context) -> WatchView {
        let view = WatchView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: WatchView, context: Context) { view.onScroll = onScroll }

    static func dismantleNSView(_ view: WatchView, coordinator: ()) { view.stop() }

    final class WatchView: NSView {
        var onScroll: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated {
                    // Only what moves the hours: up or down (a resting finger or a sideways
                    // swipe moves nothing).
                    guard let self, let mine = self.window, event.scrollingDeltaY != 0 else { return }
                    // An event made in code has no window and a screen location: it counts
                    // only while this window has the keyboard (the menu is open).
                    let windowless = event.window == nil
                    guard event.window === mine || (windowless && mine.isKeyWindow) else { return }
                    let inWindow = windowless ? mine.convertPoint(fromScreen: event.locationInWindow) : event.locationInWindow
                    if self.bounds.contains(self.convert(inWindow, from: nil)) { self.onScroll?() }
                }
                return event
            }
        }

        /// Only watches: clicks and scrolls go to the hours above it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// A two-finger sideways swipe over the hours (SPEC "Other days"): `onSwipe(+1)` for the
/// next day when the fingers move left (the way pages move), -1 for the previous. One day
/// per swipe; a mostly vertical one scrolls the hours instead; a mouse wheel and the
/// swipe's momentum do nothing.
struct SwipeWatch: NSViewRepresentable {
    let onSwipe: (Int) -> Void

    func makeNSView(context: Context) -> WatchView {
        let view = WatchView()
        view.onSwipe = onSwipe
        return view
    }

    func updateNSView(_ view: WatchView, context: Context) { view.onSwipe = onSwipe }

    static func dismantleNSView(_ view: WatchView, coordinator: ()) { view.stop() }

    /// How far the fingers move sideways, in points, before it counts.
    static let threshold: CGFloat = 40

    final class WatchView: NSView {
        var onSwipe: ((Int) -> Void)?
        private var monitor: Any?
        private var sideways: CGFloat = 0
        private var upDown: CGFloat = 0
        private var done = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
        }

        private func handle(_ event: NSEvent) {
            // A trackpad's own swipe only: it has a phase; its momentum does not count.
            guard let mine = window, event.momentumPhase.isEmpty, !event.phase.isEmpty else { return }
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                sideways = 0
                upDown = 0
                done = false
            }
            // A trackpad's swipe has its window; one made in code has none and a screen
            // location: it counts while this window shows (the menu is open) and the
            // location is on the hours.
            let windowless = event.window == nil
            guard event.window === mine || (windowless && mine.isVisible) else { return }
            let inWindow = windowless ? mine.convertPoint(fromScreen: event.locationInWindow) : event.locationInWindow
            guard bounds.contains(convert(inWindow, from: nil)) else { return }
            // The fingers' own direction, whatever the natural-scrolling setting.
            let fingers = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            sideways += fingers
            upDown += abs(event.scrollingDeltaY)
            guard !done, abs(sideways) >= SwipeWatch.threshold, abs(sideways) > 2 * upDown else { return }
            done = true
            onSwipe?(sideways < 0 ? 1 : -1)
        }

        /// Only watches: clicks and scrolls go to the hours above it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
