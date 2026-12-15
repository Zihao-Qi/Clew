import ClewDomain
import Foundation

/// "How did today feel?" for today (SPEC 2026-12-13): today's answer and what can be
/// today's best.
public struct FeelingToday: Hashable, Sendable {
    /// An item done today that can be today's best.
    public struct Candidate: Hashable, Sendable, Identifiable {
        public let id: UUID
        public let title: String
        public let priority: Bool
    }

    public let day: LocalDay
    /// 1…5, or nil (not answered, or cleared).
    public let level: Int?
    /// Today's best, while today has a level and it is among the candidates.
    public let best: UUID?
    /// Items with a live tick dated today: Today's priorities first, then the rest, each
    /// by its latest tick today, newest first (same time: by title, then identity).
    public let candidates: [Candidate]
    /// False once a later day was seen (the clock set back): nothing can be written.
    public let canAnswer: Bool
    /// Today's diary as last saved ("" when none).
    public var diary: String = ""

    /// How many show before More….
    public static let shownBeforeMore = 6

    /// The best-item buttons: at most 6, the best always among them (in the 6th place if
    /// it would fall below), or all with More… pressed.
    public func shownCandidates(all: Bool) -> [Candidate] {
        guard !all, candidates.count > Self.shownBeforeMore else { return candidates }
        var shown = Array(candidates.prefix(Self.shownBeforeMore))
        if let best, !shown.contains(where: { $0.id == best }), let pick = candidates.first(where: { $0.id == best }) {
            shown[Self.shownBeforeMore - 1] = pick
        }
        return shown
    }

    public var hasMore: Bool { candidates.count > Self.shownBeforeMore }
}

extension Clew {
    static let lookBackInviteKey = "lookBackInviteHour"
    /// 9 PM (SPEC: the evening dot's default, *user*).
    public static let defaultLookBackInviteHour = 21
    /// The hours the setting offers: 6 PM to 11 PM.
    public static let lookBackInviteHours = 18...23

    /// Today's answer and its candidates. `list` is today's list (its priorities).
    public func feelingToday(list: TodayList) throws -> FeelingToday {
        let today = currentDay()
        return try storeForQueries.read { r in
            let reflection = try r.dayReflections(from: today, through: today).first
            let candidates = try Self.bestCandidates(r, day: today,
                                                     priorities: list.day == today ? Set(list.rows.filter(\.item.priority).map(\.id)) : [])
            let level = reflection?.level
            let best = level == nil ? nil : reflection?.bestItemId.flatMap { id in candidates.contains { $0.id == id } ? id : nil }
            return FeelingToday(day: today, level: level, best: best, candidates: candidates,
                                canAnswer: try Self.reflectionWritable(r, day: today),
                                diary: try r.dayDiaries(from: today, through: today).first?.text ?? "")
        }
    }

    /// Items with a live tick dated `day`, whatever their kind; not YouTube, X or Articles
    /// items, not deleted ones (steps have no check-ins).
    static func bestCandidates(_ r: any StoreReader, day: LocalDay, priorities: Set<UUID>) throws -> [FeelingToday.Candidate] {
        let ticks = try r.checkIns(from: day, through: day)
        var latest: [UUID: Date] = [:]
        for tick in ticks { latest[tick.itemId] = max(latest[tick.itemId] ?? .distantPast, tick.at) }
        var found: [(FeelingToday.Candidate, Date)] = []
        for (id, at) in latest {
            // On Today or Goals & Later: not deleted, paused or archived.
            guard let item = try r.item(id: id), item.deletedAt == nil, item.state == .active || item.state == .later,
                  !isCollectionItem(item) else { continue }
            found.append((FeelingToday.Candidate(id: id, title: item.title, priority: priorities.contains(id)), at))
        }
        return found.sorted { a, b in
            if a.0.priority != b.0.priority { return a.0.priority }
            if a.1 != b.1 { return a.1 > b.1 }
            if a.0.title != b.0.title { return a.0.title < b.0.title }
            return a.0.id.uuidString < b.0.id.uuidString
        }.map(\.0)
    }

    /// A day's answer may be written while it is today, and not once a later day within
    /// a week has a day record (SPEC: as History's day records).
    static func reflectionWritable(_ r: any StoreReader, day: LocalDay) throws -> Bool {
        try r.dayRecords(from: day.adding(days: 1), through: day.adding(days: dayRecordFreeze)).isEmpty
    }

    /// Sets (or with nil clears) the level of `day`, the day the panel opened on. False,
    /// and nothing written, when that day is no longer today or may not be written. The
    /// best is kept either way.
    @discardableResult
    public func setFeeling(_ level: Int?, on day: LocalDay) throws -> Bool {
        if let level, !DayReflection.levels.contains(level) { throw ClewError.notAllowed }
        // The day is checked inside the write: one waiting behind another writer past the
        // rollover must not write yesterday's (GPT 6.3 review).
        return try storeForQueries.write { w in
            let now = clockForQueries.now()
            guard LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour) == day,
                  try Self.reflectionWritable(w, day: day) else { return false }
            let existing = try w.dayReflections(from: day, through: day).first
            // Clearing what was never given writes nothing: a row means a level was picked.
            if existing?.level == level { return true }
            try w.save(DayReflection(day: day, level: level, bestItemId: existing?.bestItemId, updatedAt: now))
            return true
        }
    }

    /// Makes `itemId` today's best, or with nil unpicks it. Only with a level, and only an
    /// item done that day. False, and nothing written, as for `setFeeling`.
    @discardableResult
    public func setBest(_ itemId: UUID?, on day: LocalDay) throws -> Bool {
        try storeForQueries.write { w in
            let now = clockForQueries.now()
            guard LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour) == day,
                  try Self.reflectionWritable(w, day: day),
                  let existing = try w.dayReflections(from: day, through: day).first, existing.level != nil else { return false }
            if let itemId {
                guard try Self.bestCandidates(w, day: day, priorities: []).contains(where: { $0.id == itemId }) else {
                    throw ClewError.notAllowed
                }
            }
            if existing.bestItemId == itemId { return true }
            try w.save(DayReflection(day: day, level: existing.level, bestItemId: itemId, updatedAt: now))
            return true
        }
    }

    /// Saves `text` as the diary of `day`, the day the panel opened on (SPEC: a few words,
    /// *user* 2026-12-15). False, and nothing written, as for `setFeeling`: the diary
    /// needs no level and is not an answer (no Daruma, no evening dot).
    @discardableResult
    public func setDiary(_ text: String, on day: LocalDay) throws -> Bool {
        guard DayDiary.fits(text) else { throw ClewError.notAllowed }
        return try storeForQueries.write { w in
            let now = clockForQueries.now()
            guard LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour) == day,
                  try Self.reflectionWritable(w, day: day) else { return false }
            let existing = try w.dayDiaries(from: day, through: day).first
            // Emptying what was never written writes nothing.
            if (existing?.text ?? "") == text { return true }
            try w.save(DayDiary(day: day, text: text, updatedAt: now))
            return true
        }
    }

    // MARK: - The evening dot

    /// The hour the evening dot comes (18…23), or nil when off (Settings › General).
    public func lookBackInviteHour() throws -> Int? {
        try storeForQueries.read { r in
            guard let json = try r.setting(Self.lookBackInviteKey) else { return Self.defaultLookBackInviteHour }
            // "null" is Off. An unknown value (e.g. from a newer version) falls back to the
            // default; `try?` would flatten Off into that failure, so it is caught instead.
            let hour: Int?
            do { hour = try JSONDecoder().decode(Int?.self, from: Data(json.utf8)) } catch {
                return Self.defaultLookBackInviteHour
            }
            return hour.map { Self.lookBackInviteHours.contains($0) ? $0 : Self.defaultLookBackInviteHour }
        }
    }

    public func setLookBackInviteHour(_ hour: Int?) throws {
        if let hour, !Self.lookBackInviteHours.contains(hour) { throw ClewError.notAllowed }
        let now = clockForQueries.now()
        let json = String(decoding: try JSONEncoder().encode(hour), as: UTF8.self)
        try storeForQueries.write { try $0.saveSetting(Self.lookBackInviteKey, json: json, updatedAt: now) }
    }

    /// When the evening dot of `day` may come: that day's date at the hour, on the wall
    /// clock of the current time zone; nil when the setting is off.
    public func lookBackInviteStart(of day: LocalDay) throws -> Date? {
        guard let hour = try lookBackInviteHour() else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zonesForQueries.current()
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour))
    }

    /// The evening dot (SPEC): from the hour until the rollover, on a day something got
    /// done and not answered yet, once the person has picked a level on some day (the
    /// opt-in; a level cleared since still counts), unless the panel was opened this
    /// evening (`opened`). `now` is the caller's, so it and its timer agree on one instant.
    public func lookBackInviteShows(_ feeling: FeelingToday, opened: Bool, at now: Date) throws -> Bool {
        guard !opened, feeling.level == nil, !feeling.candidates.isEmpty, feeling.canAnswer,
              feeling.day == LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour),
              let start = try lookBackInviteStart(of: feeling.day), now >= start else { return false }
        return try storeForQueries.read { try $0.firstAnsweredDay(through: feeling.day) } != nil
    }
}
