import Foundation

/// A Daruma earned (SPEC "Daruma", 2026-12-10): worked out from the data each time it is
/// read, never stored, so the same facts always give the same shelf.
public struct Daruma: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// The nth thing done, counted as Done so far counts.
        case done(Int)
        /// A goal's round reached: the goal, and the round's start record (nil for round 1).
        case goalRound(goal: UUID, round: UUID?)
        /// A habit done on n distinct days.
        case habitDays(habit: UUID, days: Int)
        /// The nth day whose ring was all done.
        case daysAllDone(Int)
        /// The nth goal round reached, every goal's.
        case goalRounds(Int)
        /// Distinct active days across all of Clew, not a streak.
        case activeDays(Int)
        /// Distinct days with a face picked ("How did today feel?"), in all, not in a row.
        case lookedBack(Int)

        /// The order on the shelf for the same day: the SPEC table's.
        var rank: Int {
            switch self {
            case .done: 0
            case .goalRound: 1
            case .habitDays: 2
            case .daysAllDone: 3
            case .goalRounds: 4
            case .activeDays: 5
            case .lookedBack: 6
            }
        }

        /// A stable key, kept once celebrated (ARCHITECTURE §9, `celebratedAwards`).
        public var key: String {
            switch self {
            case let .done(n): "done.\(n)"
            case let .goalRound(goal, round): "goal.round.\(goal.uuidString).\(round?.uuidString ?? "first")"
            case let .habitDays(habit, n): "habit.days.\(habit.uuidString).\(n)"
            case let .daysAllDone(n): "days.allDone.\(n)"
            case let .goalRounds(n): "goal.rounds.\(n)"
            case let .activeDays(n): "active.days.\(n)"
            case let .lookedBack(n): "looked.back.\(n)"
            }
        }
    }

    public let kind: Kind
    /// The day its milestone was reached.
    public let day: LocalDay
    /// A goal's or habit's title; nil for the others.
    public let title: String?
    /// A goal round's place among the goal's live rounds, when the goal has more than one
    /// reached round ("· round 2"); nil otherwise.
    public let round: Int?

    public var id: String { kind.key }

    public init(kind: Kind, day: LocalDay, title: String? = nil, round: Int? = nil) {
        self.kind = kind
        self.day = day
        self.title = title
        self.round = round
    }
}

public enum DarumaRules {
    /// Milestones are only ever added, never raised or removed (SPEC "Daruma"), so a new
    /// version never takes a Daruma away.
    public static let done = [1, 10, 100, 500, 1000, 5000, 10000]
    public static let habitDays = [7, 30, 100, 365]
    public static let daysAllDone = [10, 100, 365]
    public static let goalRounds = [10, 50, 100]
    public static let activeDays = [1000]
    public static let lookedBack = [30, 100]

    public struct Goal: Sendable {
        public let item: Item
        public let rounds: [GoalRound]
        /// Its check-ins (voided ones too: undone ticks never count).
        public let checkIns: [CheckIn]
        public init(item: Item, rounds: [GoalRound], checkIns: [CheckIn]) {
            self.item = item
            self.rounds = rounds
            self.checkIns = checkIns
        }
    }

    public struct Habit: Sendable {
        public let item: Item
        /// Days with a live tick, today or before.
        public let days: Set<LocalDay>
        public init(item: Item, days: Set<LocalDay>) {
            self.item = item
            self.days = days
        }
    }

    /// Every Daruma earned, the newest first (same day: the SPEC table's order; habits and
    /// goals by title, then when they were made, then their identity; a goal's rounds in
    /// order; a milestone's n upward).
    /// - doneByDay: items done each day, as Done so far counts, through today.
    /// - goals: every goal, deleted ones too (their rounds count in all; their own
    ///   Daruma are not shown while deleted).
    /// - habits: habits not deleted.
    /// - allDoneDays: the days whose ring in History is the filled ✓, today's as it is now.
    /// - activeDays: Progress's active days over the full history, possibly including future days.
    /// - lookedBackDays: the days with a face picked, possibly including future days.
    /// - today: no Daruma is dated after it (a round's day can be its first day, later than
    ///   the tick that reached it; the clock set back).
    public static func shelf(doneByDay: [LocalDay: Int], goals: [Goal], habits: [Habit],
                             allDoneDays: Set<LocalDay>, activeDays: Set<LocalDay> = [],
                             lookedBackDays: Set<LocalDay> = [], today: LocalDay) -> [Daruma] {
        var earned: [(daruma: Daruma, order: Order)] = []
        var running = 0
        var pending = done[...]
        for day in doneByDay.keys.sorted() {
            running += doneByDay[day] ?? 0
            while let n = pending.first, running >= n {
                earned.append((Daruma(kind: .done(n), day: day), Order(n: n)))
                pending = pending.dropFirst()
            }
        }
        var allRounds: [DoneSoFar.ReachedRound] = []
        for goal in goals {
            guard let target = goal.item.progress.target else { continue }
            let reached = DoneSoFar.reachedRounds(target: target, rounds: goal.rounds, checkIns: goal.checkIns)
                .filter { $0.day <= today }
            allRounds += reached
            guard goal.item.deletedAt == nil else { continue }
            for round in reached {
                earned.append((Daruma(kind: .goalRound(goal: goal.item.id, round: round.roundId), day: round.day,
                                      title: goal.item.title, round: reached.count > 1 ? round.ordinal : nil),
                               Order(goal.item, n: round.ordinal)))
            }
        }
        for habit in habits where habit.item.deletedAt == nil {
            let days = habit.days.sorted()
            for n in habitDays where days.count >= n {
                earned.append((Daruma(kind: .habitDays(habit: habit.item.id, days: n), day: days[n - 1],
                                      title: habit.item.title), Order(habit.item, n: n)))
            }
        }
        let allDone = allDoneDays.sorted()
        for n in daysAllDone where allDone.count >= n {
            earned.append((Daruma(kind: .daysAllDone(n), day: allDone[n - 1]), Order(n: n)))
        }
        let rounds = allRounds.sorted { ($0.day, $0.at) < ($1.day, $1.at) }
        for n in goalRounds where rounds.count >= n {
            earned.append((Daruma(kind: .goalRounds(n), day: rounds[n - 1].day), Order(n: n)))
        }
        let active = activeDays.filter { $0 <= today }.sorted()
        for n in Self.activeDays where active.count >= n {
            earned.append((Daruma(kind: .activeDays(n), day: active[n - 1]), Order(n: n)))
        }
        let lookedBack = lookedBackDays.filter { $0 <= today }.sorted()
        for n in Self.lookedBack where lookedBack.count >= n {
            earned.append((Daruma(kind: .lookedBack(n), day: lookedBack[n - 1]), Order(n: n)))
        }
        return earned.sorted { a, b in
            if a.daruma.day != b.daruma.day { return a.daruma.day > b.daruma.day }
            if a.daruma.kind.rank != b.daruma.kind.rank { return a.daruma.kind.rank < b.daruma.kind.rank }
            return a.order < b.order
        }.map(\.daruma)
    }

    /// Within a day and a kind: habits and goals by title, then when they were made, then
    /// their identity; then the round or the milestone, upward.
    struct Order: Comparable {
        var title = "", made = Date.distantPast, id = "", n: Int
        init(n: Int) { self.n = n }
        init(_ item: Item, n: Int) {
            (title, made, id, self.n) = (item.title, item.createdAt, item.id.uuidString, n)
        }
        static func < (a: Order, b: Order) -> Bool { (a.title, a.made, a.id, a.n) < (b.title, b.made, b.id, b.n) }
    }
}
