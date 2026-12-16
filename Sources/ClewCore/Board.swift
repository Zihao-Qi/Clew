import ClewDomain
import Foundation

/// One day on the Board (SPEC "Board", 2026-12-15): what it held, or for a later day
/// what waits for it. The board has no rules of its own: a past day and today are
/// History's selected day plus that day's notes; a later day is the tasks waiting for it
/// ("A day for Later").
public struct BoardDay: Hashable, Sendable, Identifiable {
    public enum When: Hashable, Sendable { case past, today, later }

    public let day: LocalDay
    public let when: When
    /// Past and today: the day's rows as History lists them (priorities first, then the
    /// others in that day's order). Later: the tasks waiting for that day, in Goals &
    /// Later's order, none done.
    public let rows: [DayDetail.Row]
    public let level: Int?
    /// The best's title, while it has a live tick that day (only with a level).
    public let best: String?
    /// The few words, when they are more than blanks.
    public let diary: String?
    /// The notes written that day (by Clew's day), oldest first; deleted ones left out.
    public let notes: [QuickNote]
    public let focusMinutes: Int

    public init(day: LocalDay, when: When, rows: [DayDetail.Row] = [], level: Int? = nil, best: String? = nil,
                diary: String? = nil, notes: [QuickNote] = [], focusMinutes: Int = 0) {
        self.day = day
        self.when = when
        self.rows = rows
        self.level = level
        self.best = best
        self.diary = diary
        self.notes = notes
        self.focusMinutes = focusMinutes
    }

    public var id: LocalDay { day }

    /// The ring's counts, as History counts the day (a later day: none).
    public var counts: DayCounts {
        guard when != .later else { return DayCounts(done: 0, total: 0, gold: 0) }
        return DayCounts(done: rows.filter(\.done).count, total: rows.count,
                         gold: rows.filter { $0.priority && $0.done }.count)
    }

    /// The cards in a column: done first, then the rest, priorities first in each (the
    /// rows' own order otherwise).
    public var cards: [DayDetail.Row] { rows.filter(\.done) + rows.filter { !$0.done } }

    /// Nothing to show: no rows, level, words, notes or focus.
    public var isEmpty: Bool {
        rows.isEmpty && level == nil && diary == nil && notes.isEmpty && focusMinutes == 0
    }
}

extension Clew {
    /// The most days one read covers: a month grid's six weeks.
    public static let boardMaxDays = 42

    /// The board's days `from` through `through`, one per day, in one read.
    public func board(from: LocalDay, through: LocalDay) throws -> [BoardDay] {
        guard from <= through, through.ordinal - from.ordinal < Self.boardMaxDays else { throw ClewError.notAllowed }
        let today = currentDay()
        let zone = zonesForQueries.current()
        return try storeForQueries.read { r in
            let live = try todayList(r, on: today)
            let notes = Dictionary(grouping: try r.quickNotes(), by: {
                LocalDay(of: $0.createdAt, in: zone, rolloverHour: rolloverHour)
            })
            // Later days: what waits for each, in Goals & Later's order.
            var waiting: [LocalDay: [DayDetail.Row]] = [:]
            if through > today {
                for row in live.goalsAndLater {
                    guard let day = live.waiting[row.id], day >= from, day <= through else { continue }
                    waiting[day, default: []].append(DayDetail.Row(item: row.item, priority: false, done: false))
                }
            }
            return try (from.ordinal...through.ordinal).map { ordinal in
                let day = LocalDay(ordinal: ordinal)
                guard day <= today else { return BoardDay(day: day, when: .later, rows: waiting[day] ?? []) }
                let (level, best) = try levelAndBest(r, day)
                return BoardDay(day: day, when: day == today ? .today : .past,
                                rows: try dayRows(r, day, today: today, live: live),
                                level: level, best: best, diary: try diaryWords(r, day),
                                notes: (notes[day] ?? []).sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) },
                                focusMinutes: try focusMinutes(r, day))
            }
        }
    }

    /// ‹ stops at the first month with anything to show: a day record, a level, a few
    /// words or a note (today's month when there is none).
    public func boardFirstMonth() throws -> LocalDay {
        let today = currentDay()
        let zone = zonesForQueries.current()
        return try storeForQueries.read { r in
            let yesterday = today.adding(days: -1)
            let diaries = try r.dayDiaries(from: LocalDay(ordinal: 0), through: today)
                .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let firstNote = try r.quickNotes().map { LocalDay(of: $0.createdAt, in: zone, rolloverHour: rolloverHour) }.min()
            let first = [try r.firstRecordedDay(through: yesterday), try r.firstReflectedDay(through: today),
                         diaries.map(\.day).min(), firstNote.map { min($0, today) }, today].compactMap { $0 }.min()!
            return MonthGrid.month(of: first)
        }
    }
}
