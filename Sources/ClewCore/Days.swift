import ClewDomain
import Foundation

/// One day of Settings › History (SPEC "Days: a month of rings", 2026-12-07):
/// what its ring counts. `total` 0 means no ring.
public struct DayCounts: Hashable, Sendable {
    public let done: Int
    public let total: Int
    /// Priorities done: the ring's gold parts.
    public let gold: Int

    public init(done: Int, total: Int, gold: Int) {
        self.done = done
        self.total = total
        self.gold = gold
    }

    /// The ring, as the menu bar draws it; nil when nothing was counted that day.
    public var ring: MenuBarRing? { MenuBarRing(done: done, total: total, gold: gold) }
    public var allDone: Bool { total > 0 && done >= total }

    /// A past day's counts: its record, and which items have a live tick dated that day.
    /// Done is live (a tick made up later fills its part; a removed one empties it).
    /// `gone`: items that left their days (deleted), no part of the ring.
    public static func of(_ record: DayRecord, ticked: Set<UUID>, without gone: Set<UUID> = []) -> DayCounts {
        let listed = Set(record.itemIds).subtracting(gone)
        let done = listed.intersection(ticked)
        return DayCounts(done: done.count, total: listed.count,
                         gold: Set(record.priorityIds).intersection(done).count)
    }
}

/// A month of rings: each day that has one, and the line over the grid.
public struct DaysMonth: Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let today: LocalDay
    /// Days of this month on or before today that have a ring.
    public let days: [LocalDay: DayCounts]
    /// The first month that has a ring or a level (today's month when none does): ‹
    /// stops there.
    public let firstMonth: LocalDay
    /// "How did today feel?" (SPEC 2026-12-13): each day of this month on or before today
    /// given a level, ring or not.
    public let feelings: [LocalDay: Int]
    /// Those days' best, by title, while it has a live tick that day (VoiceOver reads it).
    public let bests: [LocalDay: String]

    public init(year: Int, month: Int, today: LocalDay, days: [LocalDay: DayCounts], firstMonth: LocalDay,
                feelings: [LocalDay: Int] = [:], bests: [LocalDay: String] = [:]) {
        self.year = year
        self.month = month
        self.today = today
        self.days = days
        self.firstMonth = firstMonth
        self.feelings = feelings
        self.bests = bests
    }

    /// Days all done: every part done, however the ring is drawn (the filled ✓, or the
    /// closed ring with a face).
    public var daysAllDone: Int { days.values.filter(\.allDone).count }
    /// Priorities done on any day of the month, all done days included.
    public var prioritiesDone: Int { days.values.reduce(0) { $0 + $1.gold } }
}

/// The selected day, under the grid.
public struct DayDetail: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public let item: Item
        public let priority: Bool
        public let done: Bool
        /// A past day's: done, and it can be taken back (`takeBack`).
        public var canTakeBack = false
        /// A past day's: not done, and it can be marked done for that day (`markDone`).
        public var canMarkDone = false
        public var id: UUID { item.id }

        public init(item: Item, priority: Bool, done: Bool, canTakeBack: Bool = false, canMarkDone: Bool = false) {
            self.item = item
            self.priority = priority
            self.done = done
            self.canTakeBack = canTakeBack
            self.canMarkDone = canMarkDone
        }
    }

    public let day: LocalDay
    public let counts: DayCounts
    /// Priorities first, then the others, each in that day's order.
    public let rows: [Row]
    /// Live focus sessions dated that day, any item.
    public let focusMinutes: Int
    /// That day's level (SPEC "How did today feel?"), and its best's title while the best
    /// has a live tick dated that day (a deleted one isn't named).
    public var level: Int? = nil
    public var best: String? = nil
    /// That day's diary, when it has any words (blank: nil).
    public var diary: String? = nil
}

extension Clew {
    /// How far ahead a later day's record freezes a day (SPEC "Days": the clock or time
    /// zone went back across the rollover).
    static let dayRecordFreeze = 7

    /// Keeps `list.day`'s record up to date with the list it shows (ARCHITECTURE "Days").
    /// Writes only when the ids change; never once a later day within a week has a record.
    public func recordDay(_ list: TodayList) throws {
        let now = clockForQueries.now()
        // Read first: almost every refresh changes nothing, and needs no write.
        guard try storeForQueries.read({ try Self.dayRecordChange(list, $0, now: now) }) != nil else { return }
        try storeForQueries.write { w in
            if let record = try Self.dayRecordChange(list, w, now: now) { try w.save(record) }
        }
    }

    /// The record `list` makes for its day, or nil when nothing is to be written.
    static func dayRecordChange(_ list: TodayList, _ r: any StoreReader, now: Date) throws -> DayRecord? {
        let day = list.day
        let later = try r.dayRecords(from: day.adding(days: 1), through: day.adding(days: dayRecordFreeze))
        guard later.isEmpty else { return nil }
        let existing = try r.dayRecords(from: day, through: day).first
        var ids = list.rows.map(\.id) + list.goalsAndLater.filter(\.isDone).map(\.id)
        // A goal ticked, then given a next round the same day, leaves the list's counts but
        // stays in the day, done.
        if let existing {
            let listed = Set(ids)
            let missing = existing.itemIds.filter { !listed.contains($0) }
            if !missing.isEmpty {
                let ticked = Set(try r.checkIns(itemIds: missing, from: day).filter { $0.localDay == day }.map(\.itemId))
                for id in missing where ticked.contains(id) {
                    guard let item = try r.item(id: id), item.kind == .goal, item.deletedAt == nil,
                          item.state == .active || item.state == .later else { continue }
                    ids.append(id)
                }
            }
        }
        let priorities = list.rows.filter(\.item.priority).map(\.id)
        // An empty list is recorded too: no ring that day, but the day counts as seen (a
        // passed day before it is frozen).
        if let existing, existing.itemIds == ids, existing.priorityIds == priorities { return nil }
        return DayRecord(day: day, itemIds: ids, priorityIds: priorities, updatedAt: now)
    }

    /// A month of rings. Today's ring is the live list's, as in the menu bar.
    public func daysMonth(year: Int, month: Int) throws -> DaysMonth {
        let today = currentDay()
        guard let first = LocalDay(year: year, month: month, day: 1) else { throw ClewError.notAllowed }
        let last = LocalDay(year: year, month: month, day: LocalDay.daysIn(month: month, year: year))!
        return try storeForQueries.read { r in
            var days: [LocalDay: DayCounts] = [:]
            let through = min(last, today.adding(days: -1))
            if first <= through {
                let ticked = Dictionary(grouping: try r.checkIns(from: first, through: through), by: \.localDay)
                    .mapValues { Set($0.map(\.itemId)) }
                let records = try r.dayRecords(from: first, through: through)
                let gone = try Set(records.flatMap(\.itemIds)).filter { try r.item(id: $0)?.leftItsDays == true }
                for record in records {
                    let counts = DayCounts.of(record, ticked: ticked[record.day] ?? [], without: gone)
                    if counts.total > 0 { days[record.day] = counts }
                }
            }
            let live = try todayList(r, on: today)
            let todayCounts = DayCounts(done: live.done, total: live.total, gold: live.prioritiesDone)
            if today >= first, today <= last, todayCounts.total > 0 { days[today] = todayCounts }
            let recorded = try Self.firstDayWithARing(r, through: today.adding(days: -1))
            let reflected = try r.firstReflectedDay(through: today)
            let firstDay = [recorded, reflected, today].compactMap { $0 }.min()!
            var feelings: [LocalDay: Int] = [:]
            var bests: [LocalDay: String] = [:]
            if first <= today {
                let reflections = try r.dayReflections(from: first, through: min(last, today))
                let ticks = reflections.contains { $0.bestItemId != nil }
                    ? Set(try r.checkIns(from: first, through: min(last, today)).map { "\($0.localDay) \($0.itemId)" }) : []
                for reflection in reflections {
                    guard let level = reflection.level else { continue }
                    feelings[reflection.day] = level
                    if let best = reflection.bestItemId, ticks.contains("\(reflection.day) \(best)") {
                        bests[reflection.day] = try r.item(id: best)?.bestTitle
                    }
                }
            }
            return DaysMonth(year: year, month: month, today: today, days: days,
                             firstMonth: LocalDay(year: firstDay.year, month: firstDay.month, day: 1)!,
                             feelings: feelings, bests: bests)
        }
    }

    /// The first recorded day that still has a task: days whose tasks were all deleted have
    /// no ring. All the records are read only when the very first is such a day.
    static func firstDayWithARing(_ r: any StoreReader, through: LocalDay) throws -> LocalDay? {
        guard let first = try r.firstRecordedDay(through: through) else { return nil }
        var gone: [UUID: Bool] = [:]
        func hasTask(_ record: DayRecord) throws -> Bool {
            try record.itemIds.contains { id in
                if gone[id] == nil { gone[id] = try r.item(id: id)?.leftItsDays == true }
                return gone[id] == false
            }
        }
        if try r.dayRecords(from: first, through: first).contains(where: hasTask) { return first }
        return try r.dayRecords(from: first, through: through).first(where: hasTask)?.day
    }

    func createdDay() -> (Item) -> LocalDay {
        let zone = zonesForQueries.current()
        return { [rolloverHour] in LocalDay(of: $0.createdAt, in: zone, rolloverHour: rolloverHour) }
    }

    /// The selected day: its rows and focus time; nil when it has no ring.
    public func dayDetail(_ day: LocalDay) throws -> DayDetail? {
        let today = currentDay()
        guard day <= today else { return nil }
        return try storeForQueries.read { r in
            var facts = try DaysFacts(r, from: day, through: day, created: createdDay())
            let rows = try facts.rows(day, today: today, live: day == today ? try todayList(r, on: today) : nil)
            guard !rows.isEmpty else { return nil }
            let counts = DayCounts(done: rows.filter(\.done).count, total: rows.count,
                                   gold: rows.filter { $0.priority && $0.done }.count)
            var detail = DayDetail(day: day, counts: counts, rows: rows, focusMinutes: facts.focusMinutes(day))
            (detail.level, detail.best) = try facts.levelAndBest(day)
            detail.diary = facts.diaryWords(day)
            return detail
        }
    }
}

/// What History's selected day and the Board read for a run of days: one query per kind
/// for the whole run, and each item read once (Gemini review: not one query per day).
struct DaysFacts {
    let r: any StoreReader
    let records: [LocalDay: DayRecord]
    /// The items with a live tick dated each day.
    let ticked: [LocalDay: Set<UUID>]
    /// The latest live tick of each, by its instant.
    private let lastTick: [LocalDay: [UUID: CheckIn]]
    private var roundStarts: [UUID: Date?] = [:]
    /// The day an item was made, where the Mac is now.
    private let created: (Item) -> LocalDay
    /// What every recorded item has counted, read once, when a row is not done.
    private var progress: [UUID: Int]?
    let reflections: [LocalDay: DayReflection]
    let diaries: [LocalDay: DayDiary]
    /// Live focus sessions' minutes dated each day, any item.
    let focus: [LocalDay: Int]
    private var items: [UUID: Item?] = [:]

    init(_ r: any StoreReader, from: LocalDay, through: LocalDay, created: @escaping (Item) -> LocalDay) throws {
        self.r = r
        self.created = created
        records = Dictionary(try r.dayRecords(from: from, through: through).map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        lastTick = Dictionary(grouping: try r.checkIns(from: from, through: through), by: \.localDay)
            .mapValues { Dictionary($0.map { ($0.itemId, $0) }, uniquingKeysWith: { $0.at >= $1.at ? $0 : $1 }) }
        ticked = lastTick.mapValues { Set($0.keys) }
        reflections = Dictionary(try r.dayReflections(from: from, through: through).map { ($0.day, $0) },
                                 uniquingKeysWith: { a, _ in a })
        diaries = Dictionary(try r.dayDiaries(from: from, through: through).map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        focus = Dictionary(grouping: try r.focusSessions(from: from, through: through), by: \.localDay)
            .mapValues { $0.reduce(0) { $0 + $1.minutes } }
    }

    /// An item by id, deleted or not, read once.
    mutating func item(_ id: UUID) throws -> Item? {
        if let known = items[id] { return known }
        let found = try r.item(id: id)
        items[id] = found
        return found
    }

    /// A day's rows as History lists them, priorities first, then the others in that
    /// day's order: today's from the live list (`live`), a past day's from its record and
    /// live ticks. None for a past day with no record.
    mutating func rows(_ day: LocalDay, today: LocalDay, live: TodayList?) throws -> [DayDetail.Row] {
        var rows: [DayDetail.Row]
        if day == today, let live {
            rows = live.rows.map { DayDetail.Row(item: $0.item, priority: $0.item.priority, done: $0.isDone) }
                + live.goalsAndLater.filter(\.isDone).map { DayDetail.Row(item: $0.item, priority: false, done: true) }
        } else {
            guard let record = records[day] else { return [] }
            let ticked = ticked[day] ?? []
            let priorities = Set(record.priorityIds)
            rows = try record.itemIds.compactMap { id in
                guard let item = try item(id), !item.leftItsDays else { return nil }
                let done = ticked.contains(id)
                return DayDetail.Row(item: item, priority: priorities.contains(id), done: done,
                                     canTakeBack: try canTakeBack(item, on: day),
                                     canMarkDone: try !done && canMarkDone(item, on: day))
            }
        }
        return rows.filter(\.priority) + rows.filter { !$0.priority }
    }

    /// What `takeBack` takes: anything done that day, but for a goal's round that Next
    /// round closed, and a collection's items.
    private mutating func canTakeBack(_ item: Item, on day: LocalDay) throws -> Bool {
        guard let tick = lastTick[day]?[item.id], !Clew.isCollectionItem(item) else { return false }
        guard item.kind == .goal else { return true }
        if roundStarts[item.id] == nil { roundStarts[item.id] = .some(try r.roundStarts(itemIds: [item.id])[item.id]) }
        return !Clew.roundClosed(over: tick, roundStart: roundStarts[item.id] ?? nil)
    }

    /// What `markDone` marks, for a row with no live tick that day.
    private mutating func canMarkDone(_ item: Item, on day: LocalDay) throws -> Bool {
        if progress == nil { progress = try r.progressAmounts(itemIds: Array(Set(records.values.flatMap(\.itemIds)))) }
        return Clew.recordRefusal(item, day: day, created: created(item), progress: { progress?[item.id] ?? 0 },
                                  tickedThatDay: { false }) == nil
    }

    func focusMinutes(_ day: LocalDay) -> Int { focus[day] ?? 0 }

    /// The day's level, and its best's title while the best has a live tick that day.
    mutating func levelAndBest(_ day: LocalDay) throws -> (level: Int?, best: String?) {
        guard let reflection = reflections[day], let level = reflection.level else { return (nil, nil) }
        if let best = reflection.bestItemId, ticked[day]?.contains(best) == true {
            return (level, try item(best)?.bestTitle)
        }
        return (level, nil)
    }

    /// The day's few words, when they are more than blanks.
    func diaryWords(_ day: LocalDay) -> String? {
        guard let text = diaries[day]?.text,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}

extension Item {
    /// Deleted by the person, in Trash or for good: gone from its days in History and on
    /// the Board, until Restore (*user*, 2027-01-01). A collection's item leaves when its
    /// site's list does, which can mean finished: that one stays.
    var leftItsDays: Bool { deletedAt != nil && !Clew.isCollectionItem(self) }
    /// Its title as a day's best; nil when it left its days.
    var bestTitle: String? { leftItsDays ? nil : title }
}

// The section's rules (SPEC "Days"): which month shows, and which day stays selected.
extension DaysMonth {
    /// The first of this month.
    public var first: LocalDay { LocalDay(year: year, month: month, day: 1)! }
    /// ‹ goes no further back than the first month with a ring.
    public var canGoBack: Bool { first > firstMonth }
    /// › goes no further than today's month: nothing ahead.
    public var canGoForward: Bool { first < MonthGrid.month(of: today) }

    /// Opening the pane selects today if it has a ring, otherwise nothing.
    public var openingSelection: LocalDay? { days[today] == nil ? nil : today }

    /// After a read or a change of month, a selection stays only if its day is in this
    /// month and still has a ring.
    public func keeping(_ selected: LocalDay?) -> LocalDay? {
        guard let selected, days[selected] != nil else { return nil }
        return selected
    }

    /// The month to show: `month` moved inside the first month with a ring and today's.
    public static func clamped(_ month: LocalDay, firstMonth: LocalDay, today: LocalDay) -> LocalDay {
        min(max(MonthGrid.month(of: month), firstMonth), MonthGrid.month(of: today))
    }
}
