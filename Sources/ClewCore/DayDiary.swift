import ClewDomain
import Foundation

/// A few words about a day: the diary under Reflect's faces (SPEC "How did today feel?",
/// *user* 2026-12-15). One row per day, its latest text; never deleted (emptied, it stays
/// a row with no text). In Core, not the domain: the AI's targets (ClewAI, ClewAgent)
/// cannot see it, and lint keeps the app's AI files from reading it (*user*: AI never).
public struct DayDiary: Hashable, Sendable, Codable {
    public let day: LocalDay
    public var text: String
    public var updatedAt: Date

    /// At most this many characters (*user*), counted as the note box counts them.
    public static let maxLength = 1000

    public init(day: LocalDay, text: String, updatedAt: Date) {
        self.day = day
        self.text = text
        self.updatedAt = updatedAt
    }

    /// Whether `text` fits: UTF-16 units, as the box stops typing (an emoji counts 2).
    public static func fits(_ text: String) -> Bool { text.utf16.count <= maxLength }
}
