import Foundation

/// What a day's `done/total` counted (SPEC "Days: a month of rings", 2026-12-07): the
/// items, in that day's order, and which of them were priorities on Today. A snapshot of
/// the list, not a fact: Core rewrites it while its day is today and leaves it once a
/// later day is seen. Whether each item got done is not kept here: it is read live from
/// the ticks dated that day.
public struct DayRecord: Hashable, Sendable, Codable {
    public let day: LocalDay
    public var itemIds: [UUID]
    public var priorityIds: [UUID]
    public var updatedAt: Date

    public init(day: LocalDay, itemIds: [UUID], priorityIds: [UUID], updatedAt: Date) {
        self.day = day
        self.itemIds = itemIds
        self.priorityIds = priorityIds
        self.updatedAt = updatedAt
    }
}
