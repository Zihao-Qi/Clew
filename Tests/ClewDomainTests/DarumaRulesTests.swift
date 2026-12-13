import ClewDomain
import Foundation
import Testing

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func d(_ n: Int) -> LocalDay { LocalDay(year: 2026, month: 11, day: 1)!.adding(days: n - 1) }
private func item(_ kind: ItemKind, _ title: String, target: Int? = nil, created: Double = 0, deleted: Bool = false) -> Item {
    Item(id: UUID(), kind: kind, title: title, schedule: .daily, progress: target.map { .counter(target: $0) } ?? .none,
         state: .active, sortKey: 1, source: .user, createdAt: t0.addingTimeInterval(created), updatedAt: t0,
         deletedAt: deleted ? t0 : nil)
}
private func tick(_ i: Item, _ day: Int, _ amount: Int = 1, hour: Double = 9, voided: Bool = false) -> CheckIn {
    CheckIn(id: UUID(), itemId: i.id, localDay: d(day), at: t0.addingTimeInterval(Double(day) * 86_400 + hour * 3600),
            timeZoneId: "UTC", amount: amount, source: .user, voidedAt: voided ? t0 : nil)
}
private func round(_ i: Item, _ day: Int, target: Int) -> GoalRound {
    GoalRound(id: UUID(), itemId: i.id, startedAt: t0.addingTimeInterval(Double(day) * 86_400 + 12 * 3600),
              localDay: d(day), target: target, source: .user)
}

/// SPEC "Daruma" (2026-12-10): what earns each Daruma and the day it is dated.
@Suite struct DarumaRulesTests {
    @Test func doneMilestonesAreDatedByTheDayOfTheNth() {
        let shelf = DarumaRules.shelf(doneByDay: [d(1): 4, d(2): 5, d(3): 1, d(4): 200], goals: [], habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [.done(100), .done(10), .done(1)])
        #expect(shelf.map(\.day) == [d(4), d(3), d(1)])
    }

    @Test func eachReachedGoalRoundIsOneDarumaKeyedByItsStartRecord() {
        let read = item(.goal, "Read", target: 2)
        let next = round(read, 2, target: 2)
        let goal = DarumaRules.Goal(item: read, rounds: [next],
                                    checkIns: [tick(read, 1), tick(read, 2), tick(read, 3), tick(read, 3, hour: 10),
                                               tick(read, 4, voided: true)])
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [goal], habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [.goalRound(goal: read.id, round: next.id), .goalRound(goal: read.id, round: nil)])
        #expect(shelf.map(\.day) == [d(3), d(2)])
        #expect(shelf.map(\.round) == [2, 1])
        #expect(shelf.map(\.title) == ["Read", "Read"])
    }

    @Test func aGoalWithOneReachedRoundShowsNoRoundNumber() {
        let read = item(.goal, "Read", target: 1)
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [.init(item: read, rounds: [], checkIns: [tick(read, 1)])],
                                      habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.round) == [nil])
    }

    /// Undoing a Next round gives no round another's key: the round after it keeps its own.
    @Test func aVoidedNextRoundGivesNoOtherRoundItsKey() {
        let read = item(.goal, "Read", target: 1)
        var undone = round(read, 2, target: 1)
        undone.voidedAt = t0
        let third = round(read, 3, target: 1)
        let goal = DarumaRules.Goal(item: read, rounds: [undone, third],
                                    checkIns: [tick(read, 1), tick(read, 2, hour: 13), tick(read, 4)])
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [goal], habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [.goalRound(goal: read.id, round: third.id), .goalRound(goal: read.id, round: nil)])
    }

    /// A deleted goal's own Daruma are not shown; its rounds still count in all.
    @Test func aDeletedGoalHidesItsOwnDarumaButItsRoundsCountInAll() {
        let gone = item(.goal, "Gone", target: 1, deleted: true)
        var rounds: [GoalRound] = []
        var ticks = [tick(gone, 1)]
        for n in 2...10 { rounds.append(round(gone, n, target: 1)); ticks.append(tick(gone, n, hour: 13)) }
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [.init(item: gone, rounds: rounds, checkIns: ticks)],
                                      habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [.goalRounds(10)])
        #expect(shelf.map(\.day) == [d(10)])
    }

    @Test func tenGoalRoundsInAllAreDatedByTheTenth() {
        let a = item(.goal, "A", target: 1), b = item(.goal, "B", target: 1)
        var aRounds: [GoalRound] = [], bRounds: [GoalRound] = []
        var aTicks = [tick(a, 1)], bTicks = [tick(b, 1, hour: 8)]
        for n in 2...4 {
            aRounds.append(round(a, n, target: 1)); aTicks.append(tick(a, n, hour: 13))
            bRounds.append(round(b, n, target: 1)); bTicks.append(tick(b, n, hour: 14))
        }
        // Eight so far; then A on day 5 and day 6 (the tenth), B on day 7.
        for n in [5, 6] { aRounds.append(round(a, n, target: 1)); aTicks.append(tick(a, n, hour: 13)) }
        bRounds.append(round(b, 7, target: 1)); bTicks.append(tick(b, 7, hour: 14))
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [.init(item: a, rounds: aRounds, checkIns: aTicks),
                                                            .init(item: b, rounds: bRounds, checkIns: bTicks)],
                                      habits: [], allDoneDays: [], today: d(400))
        #expect(shelf.first { $0.kind == .goalRounds(10) }?.day == d(6))
    }

    @Test func aHabitsDaysAreDistinctDaysDatedByTheNth() {
        let walk = item(.habit, "Walk")
        let days = Set((1...40).map(d))
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [], habits: [.init(item: walk, days: days)], allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [30, 7].map { .habitDays(habit: walk.id, days: $0) })
        #expect(shelf.map(\.day) == [d(30), d(7)])
        let deleted = item(.habit, "Gone", deleted: true)
        #expect(DarumaRules.shelf(doneByDay: [:], goals: [], habits: [.init(item: deleted, days: days)],
                                  allDoneDays: [], today: d(400)).isEmpty)
    }

    @Test func tenDaysAllDoneIsDatedByTheTenth() {
        let days = Set([1, 3, 4, 5, 8, 9, 11, 12, 15, 20, 21].map(d))
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: days, today: d(400))
        #expect(shelf.map(\.kind) == [.daysAllDone(10)])
        #expect(shelf.map(\.day) == [d(20)])
        #expect(DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: Set((1...9).map(d)), today: d(400)).isEmpty)
    }

    @Test func theShelfIsNewestFirstThenTheTablesOrderThenTitleAndWhenMade() {
        let zed = item(.habit, "Zed"), walkOld = item(.habit, "Walk", created: 0), walkNew = item(.habit, "Walk", created: 60)
        let read = item(.goal, "Read", target: 1)
        let days = Set((1...30).map(d))
        let shelf = DarumaRules.shelf(
            doneByDay: [d(30): 1, d(31): 9], goals: [.init(item: read, rounds: [], checkIns: [tick(read, 30)])],
            habits: [.init(item: zed, days: days), .init(item: walkNew, days: days), .init(item: walkOld, days: days)],
            allDoneDays: [], today: d(400))
        #expect(shelf.map(\.kind) == [.done(10), .done(1), .goalRound(goal: read.id, round: nil),
                                      .habitDays(habit: walkOld.id, days: 30), .habitDays(habit: walkNew.id, days: 30),
                                      .habitDays(habit: zed.id, days: 30),
                                      .habitDays(habit: walkOld.id, days: 7), .habitDays(habit: walkNew.id, days: 7),
                                      .habitDays(habit: zed.id, days: 7)])
    }

    @Test func lifetimeTotalsKeepTheDayAndOrderOfEachCrossing() {
        let shelf = DarumaRules.shelf(doneByDay: [d(1): 499, d(2): 500, d(3): 4_000, d(4): 5_001],
                                      goals: [], habits: [], allDoneDays: [], today: d(5))
        #expect(shelf.map(\.kind) == [.done(5000), .done(10000), .done(1000), .done(500), .done(1), .done(10), .done(100)])
        #expect(shelf.map(\.day) == [d(4), d(4), d(3), d(2), d(1), d(1), d(1)])
    }

    @Test func habitMilestonesCountEachHabitsOwnDaysAcrossGaps() {
        let walk = item(.habit, "Walk"), swim = item(.habit, "Swim")
        let days = Set((1...100).map { d(2 * $0) })
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [],
                                      habits: [.init(item: walk, days: days), .init(item: swim, days: Set((1...6).map(d)))],
                                      allDoneDays: [], today: d(200))
        #expect(shelf.map(\.kind) == [100, 30, 7].map { .habitDays(habit: walk.id, days: $0) })
        #expect(shelf.map(\.day) == [d(200), d(60), d(14)])
    }

    @Test func fullRingsCountAcrossGapsAndStopBelowTheThreshold() {
        let days = Set((1...365).map { d(2 * $0) })
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: days, today: d(730))
        #expect(shelf.map(\.kind) == [.daysAllDone(365), .daysAllDone(100), .daysAllDone(10)])
        #expect(shelf.map(\.day) == [d(730), d(200), d(20)])
        let fewer = DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: days.subtracting([d(2)]), today: d(730))
        #expect(fewer.map(\.kind) == [.daysAllDone(100), .daysAllDone(10)])
        #expect(fewer.map(\.day) == [d(202), d(22)])
    }

    @Test func lifetimeRoundsCombineGoalsWithoutReplacingTheirOwnDolls() {
        let goals = (1...100).map { n in
            let goal = item(.goal, "Goal \(n)", target: 1, deleted: n.isMultiple(of: 2))
            return DarumaRules.Goal(item: goal, rounds: [], checkIns: [tick(goal, n)])
        }
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: goals.reversed(), habits: [], allDoneDays: [], today: d(100))
        let totals = shelf.filter { if case .goalRounds = $0.kind { true } else { false } }
        #expect(totals.map(\.kind) == [.goalRounds(100), .goalRounds(50), .goalRounds(10)])
        #expect(totals.map(\.day) == [d(100), d(50), d(10)])
        #expect(shelf.count == 53) // 50 individual rounds still visible, plus three lifetime totals.
    }

    @Test func lifetimeActivityIsDatedByTheThousandthDistinctDay() {
        let days = Set((1...1001).map { d(2 * $0) })
        func shelf(_ today: Int, _ active: Set<LocalDay>) -> [Daruma] {
            DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: [], activeDays: active, today: d(today))
        }
        #expect(shelf(1999, days).isEmpty) // Neither of the two future dates counts.
        #expect(shelf(2000, days) == [Daruma(kind: .activeDays(1000), day: d(2000))])
        #expect(shelf(2002, days) == [Daruma(kind: .activeDays(1000), day: d(2000))])
        #expect(shelf(2002, days.subtracting([d(2)])) == [Daruma(kind: .activeDays(1000), day: d(2002))])

        // A simultaneous purple milestone comes after the other colours.
        let goals = (1...10).map { n in
            let goal = item(.goal, "Goal \(n)", target: 1, deleted: true)
            return DarumaRules.Goal(item: goal, rounds: [], checkIns: [tick(goal, 2000)])
        }
        let tied = DarumaRules.shelf(doneByDay: [:], goals: goals, habits: [], allDoneDays: [], activeDays: days, today: d(2000))
        #expect(tied.map(\.kind) == [.goalRounds(10), .activeDays(1000)])
    }

    /// SPEC "How did today feel?" › A Daruma: days looked back, the distinct days with a
    /// level, in all: 30 and 100, each dated by its nth day; days after today wait.
    @Test func daysLookedBackAreDatedByTheNthDistinctDay() {
        let days = Set((1...101).map { d(3 * $0) })
        func shelf(_ today: Int, _ looked: Set<LocalDay>) -> [Daruma] {
            DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: [], lookedBackDays: looked, today: d(today))
        }
        #expect(shelf(89, days).isEmpty)                               // 29 days so far
        #expect(shelf(90, days) == [Daruma(kind: .lookedBack(30), day: d(90))])
        #expect(shelf(299, days) == [Daruma(kind: .lookedBack(30), day: d(90))])
        #expect(shelf(300, days).map(\.kind) == [.lookedBack(100), .lookedBack(30)])
        #expect(shelf(303, days).first == Daruma(kind: .lookedBack(100), day: d(300)))
        // A gap moves the day: the nth day counts, not a streak.
        #expect(shelf(303, days.subtracting([d(3)])).map(\.day) == [d(303), d(93)])

        // Earned the same day as the thousandth active day, it comes after it.
        let tied = DarumaRules.shelf(doneByDay: [:], goals: [], habits: [], allDoneDays: [],
                                     activeDays: Set((1...1000).map { d($0) }), lookedBackDays: Set((971...1000).map { d($0) }),
                                     today: d(1000))
        #expect(tied.map(\.kind) == [.activeDays(1000), .lookedBack(30)])
    }

    @Test func keysAreStable() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        #expect(Daruma.Kind.done(10).key == "done.10")
        #expect(Daruma.Kind.goalRound(goal: id, round: nil).key == "goal.round.00000000-0000-0000-0000-000000000001.first")
        #expect(Daruma.Kind.goalRound(goal: id, round: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!).key
                == "goal.round.00000000-0000-0000-0000-000000000001.00000000-0000-0000-0000-000000000002")
        #expect(Daruma.Kind.habitDays(habit: id, days: 30).key == "habit.days.00000000-0000-0000-0000-000000000001.30")
        #expect(Daruma.Kind.daysAllDone(10).key == "days.allDone.10")
        #expect(Daruma.Kind.goalRounds(10).key == "goal.rounds.10")
        #expect(Daruma.Kind.activeDays(1000).key == "active.days.1000")
        #expect(Daruma.Kind.lookedBack(30).key == "looked.back.30")
        #expect(Daruma.Kind.lookedBack(100).key == "looked.back.100")
    }

    @Test func theBigMilestonesAndAYearOfAHabit() {
        let walk = item(.habit, "Walk")
        let shelf = DarumaRules.shelf(doneByDay: [d(1): 999, d(2): 1, d(3): 9_000], goals: [],
                                      habits: [.init(item: walk, days: Set((1...400).map(d)))], allDoneDays: [],
                                      today: d(400))
        #expect(shelf.first { $0.kind == .done(1000) }?.day == d(2))
        #expect(shelf.first { $0.kind == .done(10000) }?.day == d(3))
        #expect(shelf.first { $0.kind == .habitDays(habit: walk.id, days: 365) }?.day == d(365))
    }

    /// Same title: when they were made decides, to the instant; made at the same moment,
    /// their identity, the same way every time.
    @Test func whenMadeThenIdentityBreakTheLastTies() {
        func walk(_ id: String, _ made: Double) -> Item {
            Item(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000\(id)")!, kind: .habit, title: "Walk",
                 schedule: .daily, progress: .none, state: .active, sortKey: 1, source: .user,
                 createdAt: t0.addingTimeInterval(made), updatedAt: t0)
        }
        let a = walk("0A", 0), b = walk("0B", 0), c = walk("09", 0.000_000_2)
        let days = Set((1...30).map(d))
        let shelf = DarumaRules.shelf(doneByDay: [:], goals: [],
                                      habits: [c, b, a].map { .init(item: $0, days: days) }, allDoneDays: [], today: d(400))
        let expected: [Daruma.Kind] = [30, 7].flatMap { n in
            [a, b, c].map { .habitDays(habit: $0.id, days: n) }
        }
        #expect(shelf.map(\.kind) == expected)
    }

    /// A round reached by a tick made up for a day before it began is dated on its first
    /// day; with the clock set back before that day, it waits.
    @Test func noDarumaIsDatedAfterToday() {
        let read = item(.goal, "Read", target: 1)
        let next = round(read, 5, target: 1)
        var madeUp = tick(read, 3)
        madeUp = CheckIn(id: madeUp.id, itemId: read.id, localDay: d(3), at: t0.addingTimeInterval(6 * 86_400),
                         timeZoneId: "UTC", amount: 1, source: .addedLater)
        let goal = DarumaRules.Goal(item: read, rounds: [next], checkIns: [tick(read, 1), madeUp])
        #expect(DarumaRules.shelf(doneByDay: [:], goals: [goal], habits: [], allDoneDays: [], today: d(4)).map(\.kind)
                == [.goalRound(goal: read.id, round: nil)])
        #expect(DarumaRules.shelf(doneByDay: [:], goals: [goal], habits: [], allDoneDays: [], today: d(5)).first?.day == d(5))
    }
}
