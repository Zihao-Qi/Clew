import Foundation

/// A day's answer to "How did today feel?" (SPEC, 2026-12-13): its level, 1 (Heavy) to
/// 5 (Delighted), or none, and the one thing done that day the person liked best. Not a
/// fact: one row per day, the latest answer (last writer wins by `updatedAt`,
/// ARCHITECTURE §8), written only while its day is today.
public struct DayReflection: Hashable, Sendable, Codable {
    public let day: LocalDay
    /// 1…5, or nil when not answered or cleared (a cleared level keeps its best).
    public var level: Int?
    public var bestItemId: UUID?
    public var updatedAt: Date

    /// Heavy, Mixed, Okay, Happy, Delighted.
    public static let levels = 1...5

    public init(day: LocalDay, level: Int?, bestItemId: UUID?, updatedAt: Date) {
        self.day = day
        self.level = level
        self.bestItemId = bestItemId
        self.updatedAt = updatedAt
    }
}
