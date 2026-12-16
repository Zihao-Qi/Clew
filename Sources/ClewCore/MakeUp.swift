import ClewDomain
import Foundation

/// Making up a missed day (SPEC 2026-12-02): a habit or goal done on an earlier day but
/// not ticked then is added later, for that day: a tick dated that day, `at` the time it
/// was added, source `addedLater`. Remove voids it (facts are never deleted).

/// One earlier day of an item, as Edit and the heatmap's panel show it.
public struct MissedDay: Hashable, Sendable {
    public let day: LocalDay
    /// Live ticks added later for this day, oldest first; each can be removed.
    public let added: [CheckIn]
    /// Live ticks made on the day itself (a habit then has nothing to add).
    public let tickedOnTheDay: Int
}

extension Clew {

    /// Whether an item can be made up at all: a habit or counted goal, on Today or in
    /// Goals & Later (not paused, archived, deleted or a collection's).
    public static func canMakeUp(_ item: Item) -> Bool {
        (item.kind == .habit || (item.kind == .goal && item.progress.target != nil))
            && item.deletedAt == nil && (item.state == .active || item.state == .later)
            && !isCollectionItem(item)
    }

    /// The days an item can be made up for: from its creation day (where the Mac is now)
    /// to yesterday, by the rollover; nil when there are none (created today).
    public func makeUpDays(for item: Item) -> ClosedRange<LocalDay>? {
        Self.makeUpDays(created: item.createdAt, today: currentDay(), zone: zonesForQueries.current(), rolloverHour: rolloverHour)
    }

    static func makeUpDays(created: Date, today: LocalDay, zone: TimeZone, rolloverHour: Int) -> ClosedRange<LocalDay>? {
        let first = LocalDay(of: created, in: zone, rolloverHour: rolloverHour)
        let last = today.adding(days: -1)
        return first <= last ? first...last : nil
    }

    /// Adds a tick for an earlier day: a habit's done (amount 1), or a goal's amount.
    /// Refused: a habit already done that day, a reached round, more than is left.
    @discardableResult
    public func makeUp(itemId: UUID, day: LocalDay, amount: Int = 1) throws -> CheckIn {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        return try storeForQueries.write { w in
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard Self.canMakeUp(item),
                  let days = Self.makeUpDays(created: item.createdAt, today: today, zone: zone, rolloverHour: rolloverHour),
                  days.contains(day)
            else { throw ClewError.notAllowed }
            if let target = item.progress.target {
                guard amount >= 1 else { throw ClewError.notAllowed }   // up to what is left (below)
                let done = try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0
                if done >= target { throw ClewError.goalReached }
                if amount > target - done { throw ClewError.onlyLeft(target - done) }
            } else {
                guard amount == 1 else { throw ClewError.notAllowed }
                if try w.checkIns(itemIds: [itemId], from: day).contains(where: { $0.localDay == day }) {
                    throw ClewError.alreadyDone
                }
            }
            let checkIn = CheckIn(id: newID(), itemId: itemId, localDay: day, at: now, timeZoneId: zone.identifier,
                                  amount: amount, source: .addedLater)
            try w.insert(checkIn)
            return checkIn
        }
    }

    /// Removes a tick added later: voided, never deleted. Only such ticks, and a goal's
    /// only while their round is under way (Next round ends it).
    public func removeMadeUp(checkInId: UUID) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            guard let checkIn = try w.checkIn(id: checkInId), !checkIn.isVoided else { throw ClewError.checkInNotFound }
            guard checkIn.source == .addedLater else { throw ClewError.notAllowed }
            if let start = try w.roundStarts(itemIds: [checkIn.itemId])[checkIn.itemId], checkIn.at < start {
                throw ClewError.notAllowed
            }
            try w.voidCheckIn(id: checkInId, at: now, reason: "removed")
            // A block recorded with it on that day's timeline goes too (SPEC "Other days",
            // step 3).
            try removeBlocks(holding: checkIn, now: now, w)
        }
    }

    /// The Board's take back (SPEC "Board", step 4, *user* 2026-12-16): every live tick of
    /// a habit on an earlier day, those added later and those made on the day itself,
    /// voided, never deleted; blocks held by the added-later ones go, as Remove. Only a
    /// habit that can be made up, on its make-up days. Refused, with nothing changed,
    /// when one was recorded by a block on that day's timeline. Returns the voided ticks.
    @discardableResult
    public func takeBack(itemId: UUID, day: LocalDay) throws -> [CheckIn] {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        return try storeForQueries.write { w in
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard item.kind == .habit, Self.canMakeUp(item),
                  let days = Self.makeUpDays(created: item.createdAt, today: today, zone: zone, rolloverHour: rolloverHour),
                  days.contains(day)
            else { throw ClewError.notAllowed }
            let ticks = try w.checkIns(itemIds: [itemId], from: day).filter { $0.localDay == day && !$0.isVoided }
            guard !ticks.isEmpty else { throw ClewError.checkInNotFound }
            if ticks.contains(where: { $0.source == .timeline }) { throw ClewError.tickedOnTimeline }
            for tick in ticks {
                try w.voidCheckIn(id: tick.id, at: now, reason: "taken back")
                if tick.source == .addedLater { try removeBlocks(holding: tick, now: now, w) }
            }
            return ticks
        }
    }

    /// What an earlier day holds for an item: the ticks added later that can be removed,
    /// and the ticks made on the day itself.
    public func missedDay(itemId: UUID, day: LocalDay) throws -> MissedDay {
        try storeForQueries.read { r in
            let onDay = try r.checkIns(itemIds: [itemId], from: day).filter { $0.localDay == day }
            let start = try r.roundStarts(itemIds: [itemId])[itemId]
            let added = onDay.filter { c in c.source == .addedLater && (start.map { c.at >= $0 } ?? true) }
            return MissedDay(day: day, added: added,
                             tickedOnTheDay: onDay.filter { $0.source != .addedLater }.count)
        }
    }

    /// Goals reached by a tick made up today: they keep their row today, as one reached
    /// by a time block's late tick does.
    func reachedByMakingUp(_ r: any StoreReader, items: [Item], progress: [UUID: Int], rounds: [UUID: Date],
                           today: LocalDay) throws -> Set<UUID> {
        let zone = zonesForQueries.current()
        var kept: Set<UUID> = []
        for item in items where item.kind == .goal {
            guard let target = item.progress.target, (progress[item.id] ?? 0) >= target else { continue }
            let from = LocalDay(of: item.createdAt, in: zone, rolloverHour: rolloverHour).adding(days: -2)
            let round = try r.checkIns(itemIds: [item.id], from: from).filter { c in rounds[item.id].map { c.at >= $0 } ?? true }
            // The tick that reached the round is its latest.
            guard let last = round.max(by: { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }),
                  last.source == .addedLater, LocalDay(of: last.at, in: zone, rolloverHour: rolloverHour) == today
            else { continue }
            kept.insert(item.id)
        }
        return kept
    }
}
