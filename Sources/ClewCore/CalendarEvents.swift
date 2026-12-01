import ClewDomain
import Foundation

/// An event from macOS Calendar, read live for the day timeline (SPEC 2026-11-10,
/// "Calendar events"). Never stored, exported or sent anywhere; the app's EventKit
/// adapter builds these and skips declined events.
public struct CalendarEvent: Hashable, Sendable, Identifiable {
    public let id: String
    public let calendarId: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    /// The calendar's colour as 0–1 red, green, blue.
    public let color: [Double]
    /// The user may change it from Clew (SPEC 2026-11-19, "Editing an event"): its calendar
    /// allows changes and it is not someone else's invitation. On the timeline, also only
    /// when it lies inside the day.
    public let canEdit: Bool
    /// Part of a repeating series: a change asks "This event only / All future events".
    public let repeats: Bool

    public init(id: String, calendarId: String, title: String, start: Date, end: Date, isAllDay: Bool,
                color: [Double], canEdit: Bool = false, repeats: Bool = false) {
        self.id = id
        self.calendarId = calendarId
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.color = color
        self.canEdit = canEdit
        self.repeats = repeats
    }
}

/// A calendar the user can show or hide in Settings › Calendar.
public struct CalendarInfo: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let source: String
    public let color: [Double]

    public init(id: String, title: String, source: String, color: [Double]) {
        self.id = id
        self.title = title
        self.source = source
        self.color = color
    }
}

/// Where a block or an event sits: its column among those it overlaps.
public struct TimelinePlace: Hashable, Sendable {
    public let lane: Int
    public let lanes: Int

    public init(lane: Int, lanes: Int) {
        self.lane = lane
        self.lanes = lanes
    }
}

/// Today's events, laid out with the blocks.
public struct TimelineEvents: Hashable, Sendable {
    /// Timed events, cut to the day, by start.
    public let timed: [CalendarEvent]
    /// All-day events: a thin line at the top of the timeline.
    public let allDay: [CalendarEvent]
    /// Columns for every block (by block id) and timed event (by event id), together, so a
    /// block and an event at the same time sit side by side.
    public let blockPlaces: [UUID: TimelinePlace]
    public let eventPlaces: [String: TimelinePlace]
}

extension Clew {
    static let calendarShownKey = "calendarShown"
    static let calendarPromptKey = "calendarPromptClosed"
    static let calendarsHiddenKey = "calendarsHidden"

    /// Events of the hidden calendars left out, all-day ones apart, timed ones cut to
    /// Clew's day (4 a.m. to 4 a.m.), and one layout for blocks and events together.
    public static func timelineEvents(_ events: [CalendarEvent], day: TimelineDay,
                                      hidden: Set<String>) -> TimelineEvents {
        let shown = events.filter { !hidden.contains($0.calendarId) && $0.end > day.start && $0.start < day.end }
        let allDay = shown.filter(\.isAllDay).sorted { ($0.title, $0.id) < ($1.title, $1.id) }
        let timed = shown.filter { !$0.isAllDay && $0.end > $0.start }
            .map { e in
                // One reaching past the day's edges shows cut, so it is not changed here.
                CalendarEvent(id: e.id, calendarId: e.calendarId, title: e.title, start: max(e.start, day.start),
                              end: min(e.end, day.end), isAllDay: false, color: e.color,
                              canEdit: e.canEdit && e.start >= day.start && e.end <= day.end, repeats: e.repeats)
            }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        let layout = timelineLayout(blocks: day.blocks, timed: timed)
        return TimelineEvents(timed: timed, allDay: allDay, blockPlaces: layout.blocks, eventPlaces: layout.events)
    }

    /// One layout for blocks, timed events and, while the double-click's name box is open,
    /// the block it will make (`draft`), so the box sits in the column that block will get
    /// and nothing moves on Return (SPEC 2026-11-13). Blocks and events in one start order;
    /// for a tie, blocks first, in the timeline's order, then the draft (it is placed
    /// last), then events.
    public static func timelineLayout(blocks: [TimelineBlock], timed: [CalendarEvent],
                                      draft: (start: Date, end: Date)? = nil)
        -> (blocks: [UUID: TimelinePlace], events: [String: TimelinePlace], draft: TimelinePlace?) {
        enum Key: Hashable { case block(UUID), draft, event(String) }
        var spans: [(key: Key, start: Date, end: Date, order: Int, index: Int)] =
            blocks.enumerated().map { (.block($1.id), $1.block.start, $1.block.end, 0, $0) }
        if let draft { spans.append((.draft, draft.start, draft.end, 0, blocks.count)) }
        spans += timed.enumerated().map { (.event($1.id), $1.start, $1.end, 1, $0) }
        let sorted = spans.sorted { ($0.start, $0.order, $0.index) < ($1.start, $1.order, $1.index) }
        var result: (blocks: [UUID: TimelinePlace], events: [String: TimelinePlace], draft: TimelinePlace?) =
            ([:], [:], nil)
        for (span, lane) in zip(sorted, lanes(sorted.map { ($0.start, $0.end) })) {
            let place = TimelinePlace(lane: lane.lane, lanes: lane.lanes)
            switch span.key {
            case .block(let id): result.blocks[id] = place
            case .draft: result.draft = place
            case .event(let id): result.events[id] = place
            }
        }
        return result
    }

    // MARK: Editing an event (SPEC 2026-11-19)

    /// An event dragged by `minutes`: moved by whole quarter hours, its length kept, inside
    /// the day.
    public static func movedEvent(_ event: CalendarEvent, by minutes: Double, day: TimelineDay)
        -> (start: Date, end: Date) {
        let length = event.end.timeIntervalSince(event.start)
        let wanted = event.start.addingTimeInterval(TimeInterval(snapMinutes(minutes) * 60))
        let start = min(max(wanted, day.start), day.end.addingTimeInterval(-length))
        return (start, start.addingTimeInterval(length))
    }

    /// An event's bottom edge dragged by `minutes`: its end moved by quarter hours, at
    /// least 15 minutes after its start (or its own length, if shorter), at most the day's end.
    public static func resizedEnd(_ event: CalendarEvent, by minutes: Double, day: TimelineDay) -> Date {
        let shortest = min(event.end, event.start.addingTimeInterval(TimeInterval(blockStepMinutes * 60)))
        let wanted = event.end.addingTimeInterval(TimeInterval(snapMinutes(minutes) * 60))
        return min(max(wanted, shortest), day.end)
    }

    /// An event's top edge dragged by `minutes` (*user*, 2026-12-01): its start moved by
    /// quarter hours and its end kept, at least 15 minutes before its end (or its own
    /// length, if shorter), at the earliest the day's start.
    public static func resizedStart(_ event: CalendarEvent, by minutes: Double, day: TimelineDay) -> Date {
        let latest = max(event.start, event.end.addingTimeInterval(-TimeInterval(blockStepMinutes * 60)))
        let wanted = event.start.addingTimeInterval(TimeInterval(snapMinutes(minutes) * 60))
        return max(min(wanted, latest), day.start)
    }

    /// What the event page refuses: an empty title, or an end not after the start.
    public enum EventEditProblem: Equatable, Sendable { case noTitle, endsBeforeStart }

    public static func eventEditProblem(title: String, start: Date, end: Date) -> EventEditProblem? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .noTitle }
        if end <= start { return .endsBeforeStart }
        return nil
    }

    // MARK: Settings › Calendar

    /// Calendar events show on the timeline (off until the user turns them on; access is
    /// asked then, never at launch).
    public func calendarShown() throws -> Bool {
        try storeForQueries.read { try $0.setting(Self.calendarShownKey) == "true" }
    }

    public func setCalendarShown(_ on: Bool) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { try $0.saveSetting(Self.calendarShownKey, json: on ? "true" : "false", updatedAt: now) }
    }

    /// "Show your calendar" on the timeline was closed with ×.
    public func calendarPromptClosed() throws -> Bool {
        try storeForQueries.read { try $0.setting(Self.calendarPromptKey) == "true" }
    }

    public func closeCalendarPrompt() throws {
        let now = clockForQueries.now()
        try storeForQueries.write { try $0.saveSetting(Self.calendarPromptKey, json: "true", updatedAt: now) }
    }

    /// The calendars unticked in Settings. Only these are remembered, so a new calendar
    /// shows by default.
    public func hiddenCalendars() throws -> Set<String> {
        try storeForQueries.read { r in
            guard let json = try r.setting(Self.calendarsHiddenKey),
                  let ids = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) else { return [] }
            return Set(ids)
        }
    }

    public func setCalendar(_ id: String, hidden: Bool) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            var ids: Set<String> = []
            if let json = try w.setting(Self.calendarsHiddenKey),
               let stored = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) { ids = Set(stored) }
            if hidden { ids.insert(id) } else { ids.remove(id) }
            let json = String(decoding: try JSONEncoder().encode(ids.sorted()), as: UTF8.self)
            try w.saveSetting(Self.calendarsHiddenKey, json: json, updatedAt: now)
        }
    }
}
