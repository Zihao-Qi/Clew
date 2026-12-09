import ClewDomain
import Foundation

/// A goal that reached its total at least once, for Settings › History › Goals reached
/// (SPEC 2026-12-09, *user*).
public struct GoalReached: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    /// Its total now.
    public let target: Int
    /// How many rounds reached their total.
    public let times: Int
    /// The day the latest one did.
    public let lastDay: LocalDay
    /// Its current round is reached, so Next round can start another (it is then back in
    /// Goals & Later); false once a new round is under way.
    public let canStartNextRound: Bool
}

extension Clew {
    /// Goals not deleted that reached their total at least once, the latest reached
    /// first (by day, then title). A deleted goal is in Trash instead.
    public func goalsReached() throws -> [GoalReached] {
        let beginning = LocalDay(year: 1, month: 1, day: 1)!
        return try storeForQueries.read { r in
            let goals = try r.goals().filter { $0.deletedAt == nil }
            let ids = goals.map(\.id)
            // Every live tick, as the bar and Next round count them (a tick dated after
            // today, after the clock went back, too; Gemini review).
            let ticks = Dictionary(grouping: try r.checkIns(itemIds: ids, from: beginning), by: \.itemId)
            let progress = try r.progressAmounts(itemIds: ids)
            return try goals.compactMap { goal -> GoalReached? in
                guard let target = goal.progress.target else { return nil }
                let days = DoneSoFar.reachedDays(target: target, rounds: try r.goalRounds(itemId: goal.id),
                                                 checkIns: ticks[goal.id] ?? [])
                guard let last = days.last else { return nil }
                return GoalReached(id: goal.id, title: goal.title, target: target, times: days.count, lastDay: last,
                                   canStartNextRound: goal.state == .active && (progress[goal.id] ?? 0) >= target)
            }
            .sorted { ($0.lastDay, $1.title, $1.id.uuidString) > ($1.lastDay, $0.title, $0.id.uuidString) }
        }
    }
}
