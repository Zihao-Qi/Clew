import ClewDomain
import Foundation

/// "Not finished" on the Board's past days (SPEC "Board", *user* 2027-01-01): what was done
/// on an earlier day taken back, the task itself kept, and Undo for a few seconds.

/// What one take back took, for its Undo.
public struct TakenBack: Hashable, Sendable {
    public let itemId: UUID
    /// As they were, live.
    public let ticks: [CheckIn]
    /// Blocks recorded with them ("Other days", step 3), removed too.
    public let removedBlocks: [UUID]
    /// What the item had counted before: a goal's Undo may go back to it even above a
    /// total lowered since (Opus review).
    public let progress: Int
    /// The day's ticks left live: blocks that ended while the Mac slept tick at one
    /// instant, so one of these can look just like a tick put back (Opus review).
    public let left: Set<UUID>
}

extension Clew {
    /// Takes back what was done on an earlier day: every live tick of a habit, once task
    /// or link that day, or a goal's latest one of its current round. Voided, never
    /// deleted. A block recorded with an added-later tick goes, as Remove; any other block
    /// stays on that day's timeline, not finished, and doesn't tick again.
    @discardableResult
    public func takeBack(itemId: UUID, day: LocalDay) throws -> TakenBack {
        let now = clockForQueries.now()
        let today = currentDay()
        guard day < today else { throw ClewError.notAllowed }          // today: undoToday
        return try storeForQueries.write { w in
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard !Self.isCollectionItem(item) else { throw ClewError.notAllowed }
            let live = try w.checkIns(itemIds: [itemId], from: day).filter { $0.localDay == day && !$0.isVoided }
            var ticks = live
            guard !ticks.isEmpty else { throw ClewError.checkInNotFound }
            if item.kind == .goal {
                // A round that Next round closed stays as it was.
                let start = try w.roundStarts(itemIds: [itemId])[itemId]
                ticks = [ticks.max { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }!]
                guard !Self.roundClosed(over: ticks[0], roundStart: start) else { throw ClewError.notAllowed }
            }
            let progress = try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0
            let left = Set(live.map(\.id)).subtracting(ticks.map(\.id))
            var removed: [UUID] = []
            for tick in ticks {
                try w.voidCheckIn(id: tick.id, at: now, reason: "taken back")
                guard tick.source == .addedLater else { continue }
                removed += try w.timeBlocks(from: day).filter { $0.tickId == tick.id && $0.removedAt == nil }.map(\.id)
                try removeBlocks(holding: tick, now: now, w)
                // Added today, it took the task off Today: its blocks still to come are back.
                try restoreReleased(at: tick.at, itemId: itemId, today: today, now: now, ended: false, w)
            }
            return TakenBack(itemId: itemId, ticks: ticks, removedBlocks: removed, progress: progress, left: left)
        }
    }

    /// Undo of a take back. A void is for ever, so the ticks are written again as they
    /// were (day, time, amount, rating, source), under new ids, and what named the old ones
    /// (a block, the step that finished the task, a closed "Ticked for yesterday" line)
    /// names the new. Refused when the task has changed since: deleted, done again, a next
    /// round begun, no room in the goal, or put back already.
    public func putBack(_ taken: TakenBack) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            guard let item = try w.item(id: taken.itemId), item.deletedAt == nil else { throw ClewError.taskChanged }
            let done = try w.progressAmounts(itemIds: [item.id])[item.id] ?? 0
            let start = try w.roundStarts(itemIds: [item.id])[item.id]
            let after = try w.checkIns(itemIds: [item.id], from: taken.ticks.map(\.localDay).min() ?? currentDay()).filter { !$0.isVoided }
            for tick in taken.ticks {
                let free = switch item.kind {
                case .once, .link: done == 0
                case .habit: !after.contains { $0.localDay == tick.localDay }
                case .goal: done + tick.amount <= max(item.progress.target ?? .max, taken.progress) && !Self.roundClosed(over: tick, roundStart: start)
                    && !after.contains { $0.localDay == tick.localDay && $0.at == tick.at && $0.source == tick.source && !taken.left.contains($0.id) }
                }
                guard free, try w.checkIn(id: tick.id)?.isVoided == true else { throw ClewError.taskChanged }
            }
            for old in taken.ticks {
                let tick = CheckIn(id: newID(), itemId: old.itemId, localDay: old.localDay, at: old.at, timeZoneId: old.timeZoneId,
                                   amount: old.amount, rating: old.rating, ratedAt: old.ratedAt, source: old.source)
                try w.insert(tick)
                // The step whose tick finished the task is done again with it.
                var steps: [UUID: UUID] = [:]
                for s in try w.stepTicks(taskIds: [item.id]) where s.finishedCheckInId == old.id && s.voidedAt == nil {
                    let again = StepTick(id: newID(), stepId: s.stepId, taskId: s.taskId, localDay: s.localDay, at: s.at,
                                         source: s.source, finishedCheckInId: tick.id)
                    try w.voidStepTick(id: s.id, at: now)
                    try w.insert(again)
                    steps[s.id] = again.id
                }
                for var b in try w.timeBlocks(from: old.localDay) where b.itemId == item.id {
                    let step = b.stepTickId.flatMap { steps[$0] }
                    guard b.tickId == old.id || b.coverId == old.id || step != nil else { continue }
                    if b.tickId == old.id { b.tickId = tick.id }
                    if b.coverId == old.id { b.coverId = tick.id }
                    if let step { b.stepTickId = step }
                    if taken.removedBlocks.contains(b.id) { b.removedAt = nil }
                    b.updatedAt = now
                    try w.save(b)
                }
                let seen = try Self.lateTicksSeen(w)
                if seen.contains(old.id) { try Self.saveLateTicksSeen(seen + [tick.id], at: now, w) }
                // Off Today again, its blocks as when the tick was added (taken back again,
                // they come back again).
                if old.source == .addedLater { try releaseBlocksLeftToday(of: item.id, at: old.at, today: currentDay(), now: now, w) }
            }
        }
    }
}
