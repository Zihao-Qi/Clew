import Foundation

/// SPEC's "Once / Repeating / Counted goal" map to `once | habit | goal`; `link` is a
/// saved link (ARCHITECTURE §4.2).
public enum ItemKind: String, Codable, Sendable, CaseIterable {
    case once, habit, goal, link
}

public enum ItemState: String, Codable, Sendable, CaseIterable {
    /// Eligible for Today.
    case active
    /// In the hidden Later pile.
    case later
    case paused
    case archived
}

/// Who made a write. Every write is attributed. `agent` is deliberately absent: the
/// agent never writes user data (ADR-4).
public enum Source: String, Codable, Sendable, CaseIterable {
    case user
    case notification
    case extensionYouTube = "extension.youtube"
    case extensionX = "extension.x"
    /// A page saved from Chrome to Articles (SPEC 2026-12-02).
    case extensionArticles = "extension.articles"
    case dayflow
    case `import`
    /// A time block's own tick, when its end passed (SPEC 2026-11-10, day timeline).
    case timeline
    /// A habit or goal's tick for an earlier day, added later (SPEC 2026-12-02, "Making
    /// up a missed day"): dated that day, `at` when it was added.
    case addedLater
}

/// Whether a title is still as fetched, so a rescan may replace it; editing it makes it
/// `typed`. What AI may do with it is `FromWeb`'s question.
public enum TitleOrigin: String, Codable, Sendable, CaseIterable {
    case typed
    case fetched
}

/// How an item's progress is measured. Stored as versioned JSON.
public enum ProgressSpec: Hashable, Sendable {
    case none
    /// A counted goal: lifetime total of check-in amounts out of `target`.
    case counter(target: Int)

    public var target: Int? {
        if case .counter(let target) = self { return target }
        return nil
    }
}

/// When a habit or goal is due. Stored as versioned JSON, so adding a case needs no
/// schema migration (ARCHITECTURE §4.4). The day a once-item is meant for lives only
/// in `Item.plannedDay`; there is deliberately no `.once(day)` case.
public enum Schedule: Hashable, Sendable {
    case daily
    case weekdays(Set<Weekday>)
    case timesPerWeek(Int)
    case unscheduled
}

/// A definition: what you intend. Mutable, soft-deleted (ADR-2).
public struct Item: Hashable, Sendable, Identifiable, Codable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String
    public var titleOrigin: TitleOrigin
    /// Whether its words came from the web; never lowered (AGENT.md §4).
    public var fromWeb: FromWeb
    public var url: URL?
    public var note: String?
    public var parentId: UUID?
    public var schedule: Schedule
    public var progress: ProgressSpec
    public var state: ItemState
    public var plannedDay: LocalDay?
    public var sortKey: Double
    public var source: Source
    public var externalRef: String?
    /// A repeating task's place on the day timeline (SPEC 2026-11-10); nil for none.
    public var slot: TimeSlot?
    /// A priority task (SPEC 2026-11-19): first on Today, marked gold, until done or
    /// unmarked. Shown only while the task is on Today.
    public var priority: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(
        id: UUID, kind: ItemKind, title: String, titleOrigin: TitleOrigin = .typed, fromWeb: FromWeb? = nil,
        url: URL? = nil, note: String? = nil,
        parentId: UUID? = nil, schedule: Schedule, progress: ProgressSpec, state: ItemState,
        plannedDay: LocalDay? = nil, sortKey: Double, source: Source, externalRef: String? = nil,
        slot: TimeSlot? = nil, priority: Bool = false, createdAt: Date, updatedAt: Date, deletedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.titleOrigin = titleOrigin
        self.fromWeb = fromWeb ?? .least(title: title, titleOrigin: titleOrigin, url: url)
        self.url = url
        self.note = note
        self.parentId = parentId
        self.schedule = schedule
        self.progress = progress
        self.state = state
        self.plannedDay = plannedDay
        self.sortKey = sortKey
        self.source = source
        self.externalRef = externalRef
        self.slot = slot
        self.priority = priority
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

extension Item {
    /// Deleted for good (SPEC "Trash"): its words are gone, its row and facts stay. A
    /// title is never empty otherwise, so a restored older backup needs no new column.
    public var isErased: Bool { deletedAt != nil && title.isEmpty }
}

extension Item {
    /// After a change of its title or link: words from the web now make it so for good.
    /// `oldLink`: the one it had, whose address may have been moved into the title.
    public mutating func noticeWeb(oldLink: URL? = nil) {
        fromWeb = max(fromWeb, .least(title: title, titleOrigin: titleOrigin, url: url),
                      FromWeb.holdsAddress(title, of: oldLink) ? .address : .no)
    }
}

extension Item {
    private enum CodingKeys: String, CodingKey {
        case id, kind, title, titleOrigin, fromWeb, url, note, parentId, schedule, progress, state, plannedDay, sortKey, source,
             externalRef, slot, priority, createdAt, updatedAt, deletedAt
    }

    /// Exports from before 2026-11-19 have no `priority`: false. Those from before
    /// 2027-01-01 have no `fromWeb`: as migration v20 takes them.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let old = FromWeb.ofOldItem(
            title: try c.decode(String.self, forKey: .title), titleOrigin: try c.decode(TitleOrigin.self, forKey: .titleOrigin),
            source: try c.decode(Source.self, forKey: .source), url: try c.decodeIfPresent(URL.self, forKey: .url))
        self.init(
            id: try c.decode(UUID.self, forKey: .id), kind: try c.decode(ItemKind.self, forKey: .kind),
            title: try c.decode(String.self, forKey: .title),
            titleOrigin: try c.decode(TitleOrigin.self, forKey: .titleOrigin),
            fromWeb: try c.decodeIfPresent(FromWeb.self, forKey: .fromWeb) ?? old,
            url: try c.decodeIfPresent(URL.self, forKey: .url), note: try c.decodeIfPresent(String.self, forKey: .note),
            parentId: try c.decodeIfPresent(UUID.self, forKey: .parentId),
            schedule: try c.decode(Schedule.self, forKey: .schedule),
            progress: try c.decode(ProgressSpec.self, forKey: .progress),
            state: try c.decode(ItemState.self, forKey: .state),
            plannedDay: try c.decodeIfPresent(LocalDay.self, forKey: .plannedDay),
            sortKey: try c.decode(Double.self, forKey: .sortKey), source: try c.decode(Source.self, forKey: .source),
            externalRef: try c.decodeIfPresent(String.self, forKey: .externalRef),
            slot: try c.decodeIfPresent(TimeSlot.self, forKey: .slot),
            priority: try c.decodeIfPresent(Bool.self, forKey: .priority) ?? false,
            createdAt: try c.decode(Date.self, forKey: .createdAt), updatedAt: try c.decode(Date.self, forKey: .updatedAt),
            deletedAt: try c.decodeIfPresent(Date.self, forKey: .deletedAt))
    }
}

/// "On the timeline: at 8:00 for 60 min": a wall-clock start on a quarter hour and a
/// length (SPEC 2026-11-10, a repeating task's time slot).
public struct TimeSlot: Hashable, Sendable, Codable {
    public static let lengths = [15, 30, 45, 60, 90, 120]

    public let hour: Int
    public let minute: Int
    public let minutes: Int

    public init?(hour: Int, minute: Int, minutes: Int) {
        guard (0...23).contains(hour), [0, 15, 30, 45].contains(minute), Self.lengths.contains(minutes) else { return nil }
        self.hour = hour
        self.minute = minute
        self.minutes = minutes
    }

    public var time: TimeOfDay { TimeOfDay(hour: hour, minute: minute)! }
}

// MARK: - Versioned JSON for value-typed columns

extension Schedule: Codable {
    private enum CodingKeys: String, CodingKey { case v, type, days, times }
    private static let version = 1

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = try c.decode(Int.self, forKey: .v)
        guard v == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .v, in: c, debugDescription: "Unknown schedule version \(v)")
        }
        switch try c.decode(String.self, forKey: .type) {
        case "daily": self = .daily
        case "weekdays": self = .weekdays(Set(try c.decode([Weekday].self, forKey: .days)))
        case "timesPerWeek": self = .timesPerWeek(try c.decode(Int.self, forKey: .times))
        case "unscheduled": self = .unscheduled
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown schedule \(other)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .v)
        switch self {
        case .daily:
            try c.encode("daily", forKey: .type)
        case .weekdays(let days):
            try c.encode("weekdays", forKey: .type)
            try c.encode(days.sorted(), forKey: .days)
        case .timesPerWeek(let n):
            try c.encode("timesPerWeek", forKey: .type)
            try c.encode(n, forKey: .times)
        case .unscheduled:
            try c.encode("unscheduled", forKey: .type)
        }
    }
}

extension ProgressSpec: Codable {
    private enum CodingKeys: String, CodingKey { case v, type, target }
    private static let version = 1

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = try c.decode(Int.self, forKey: .v)
        guard v == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .v, in: c, debugDescription: "Unknown progress version \(v)")
        }
        switch try c.decode(String.self, forKey: .type) {
        case "none": self = .none
        case "counter": self = .counter(target: try c.decode(Int.self, forKey: .target))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown progress \(other)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .v)
        switch self {
        case .none:
            try c.encode("none", forKey: .type)
        case .counter(let target):
            try c.encode("counter", forKey: .type)
            try c.encode(target, forKey: .target)
        }
    }
}
