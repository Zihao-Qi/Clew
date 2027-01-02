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

    /// The days with the same cards as in `old` in another order, each with the tasks that
    /// moved: finished, taken back or made a priority (or not). None when `new` shows other
    /// days.
    public static func changedPlace(from old: [BoardDay], to new: [BoardDay]) -> [LocalDay: Set<UUID>] {
        guard old.map(\.day) == new.map(\.day) else { return [:] }
        var changed: [LocalDay: Set<UUID>] = [:]
        for (was, now) in zip(old, new) {
            let before = was.cards, after = now.cards
            guard before.map(\.id) != after.map(\.id), Set(before.map(\.id)) == Set(after.map(\.id)) else { continue }
            let rows = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for row in after where rows[row.id]?.done != row.done || rows[row.id]?.priority != row.priority {
                changed[now.day, default: []].insert(row.id)
            }
        }
        return changed
    }

    /// Nothing to show: no rows, level, words, notes or focus.
    public var isEmpty: Bool {
        rows.isEmpty && level == nil && diary == nil && notes.isEmpty && focusMinutes == 0
    }
}

extension Clew {
    /// The most days one read covers: a month grid's six weeks.
    public static let boardMaxDays = 42

    /// The board's days `from` through `through`, one per day, in one read: one query
    /// per kind for the whole run (Gemini review).
    public func board(from: LocalDay, through: LocalDay) throws -> [BoardDay] {
        guard from <= through, through.ordinal - from.ordinal < Self.boardMaxDays else { throw ClewError.notAllowed }
        let today = currentDay()
        let zone = zonesForQueries.current()
        let rollover = TimeOfDay(hour: rolloverHour, minute: 0)!
        return try storeForQueries.read { r in
            // The live list: today's rows, and what waits for a later day.
            let live = through >= today ? try todayList(r, on: today) : nil
            let lastSeen = min(through, today)
            var facts = from <= lastSeen ? try DaysFacts(r, from: from, through: lastSeen, created: createdDay()) : nil
            var notes: [LocalDay: [QuickNote]] = [:]
            if from <= lastSeen {
                let written = try r.quickNotes(createdFrom: from.instant(at: rollover, in: zone, rolloverHour: rolloverHour),
                                               before: lastSeen.adding(days: 1).instant(at: rollover, in: zone, rolloverHour: rolloverHour))
                notes = Dictionary(grouping: written, by: { LocalDay(of: $0.createdAt, in: zone, rolloverHour: rolloverHour) })
            }
            // Later days: what waits for each, in Goals & Later's order.
            var waiting: [LocalDay: [DayDetail.Row]] = [:]
            for row in live?.goalsAndLater ?? [] {
                guard let day = live?.waiting[row.id], day >= from, day <= through else { continue }
                waiting[day, default: []].append(DayDetail.Row(item: row.item, priority: false, done: false))
            }
            return try (from.ordinal...through.ordinal).map { ordinal in
                let day = LocalDay(ordinal: ordinal)
                guard day <= today, var seen = facts else { return BoardDay(day: day, when: .later, rows: waiting[day] ?? []) }
                defer { facts = seen }
                let (level, best) = try seen.levelAndBest(day)
                return BoardDay(day: day, when: day == today ? .today : .past,
                                rows: try seen.rows(day, today: today, live: live),
                                level: level, best: best, diary: seen.diaryWords(day),
                                notes: (notes[day] ?? []).sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) },
                                focusMinutes: seen.focusMinutes(day))
            }
        }
    }

    /// ‹ stops at the first month with anything to show: a day record, a level, a few
    /// words or a note (today's month when there is none).
    public func boardFirstMonth() throws -> LocalDay {
        let today = currentDay()
        let zone = zonesForQueries.current()
        return try storeForQueries.read { r in
            let diary = try r.dayDiaries(from: LocalDay(year: 1, month: 1, day: 1)!, through: today)
                .first { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }?.day
            let note = try r.firstQuickNoteAt().map { min(LocalDay(of: $0, in: zone, rolloverHour: rolloverHour), today) }
            let first = [try Self.firstDayWithARing(r, through: today.adding(days: -1)), try r.firstReflectedDay(through: today),
                         diary, note, today].compactMap { $0 }.min()!
            return MonthGrid.month(of: first)
        }
    }
}
