import ClewDomain
import Foundation

extension Clew {
    /// Every Daruma earned, for Settings › History › Daruma (SPEC "Daruma", 2026-12-10):
    /// worked out from one read of the data, as History's numbers are. Ticks and rings
    /// dated after today (the clock set back) wait for their day, as in Done so far.
    public func darumaShelf() throws -> [Daruma] {
        let today = currentDay()
        let beginning = LocalDay(year: 1, month: 1, day: 1)!
        return try storeForQueries.read { r in
            let goals = try r.goals()
            // Every live tick, as Done so far's dots count them; a round dated after today
            // waits for its day in the rules.
            let goalTicks = Dictionary(grouping: try r.checkIns(itemIds: goals.map(\.id), from: beginning), by: \.itemId)
            let goalFacts = try goals.map {
                DarumaRules.Goal(item: $0, rounds: try r.goalRounds(itemId: $0.id), checkIns: goalTicks[$0.id] ?? [])
            }
            let habits = try r.items(inStates: Set(ItemState.allCases)).filter { $0.kind == .habit }
            let habitDays = Dictionary(grouping: try r.checkIns(itemIds: habits.map(\.id), from: beginning)
                .filter { $0.localDay <= today }, by: \.itemId)
            let habitFacts = habits.map {
                DarumaRules.Habit(item: $0, days: Set((habitDays[$0.id] ?? []).map(\.localDay)))
            }
            // Days all done: each past day from its record (done is live), today's from the
            // live list. A task deleted since still counts on a past day, unlike in History's
            // rings: tidying up old days neither earns nor loses a Daruma.
            var allDone = Set<LocalDay>()
            let yesterday = today.adding(days: -1)
            if let first = try r.firstRecordedDay(through: yesterday) {
                let ticked = Dictionary(grouping: try r.checkIns(from: first, through: yesterday), by: \.localDay)
                    .mapValues { Set($0.map(\.itemId)) }
                for record in try r.dayRecords(from: first, through: yesterday)
                where DayCounts.of(record, ticked: ticked[record.day] ?? []).allDone {
                    allDone.insert(record.day)
                }
            }
            let live = try todayList(r, on: today)
            if live.total > 0, live.done >= live.total { allDone.insert(today) }
            return DarumaRules.shelf(doneByDay: try r.doneByDay(through: today), goals: goalFacts,
                                     habits: habitFacts, allDoneDays: allDone,
                                     activeDays: try r.activeDays(from: beginning),
                                     lookedBackDays: Set(try r.dayReflections(from: beginning, through: today)
                                         .filter { $0.level != nil }.map(\.day)),
                                     today: today)
        }
    }
}
