import ClewDomain
import Foundation

/// "Other days", step 2 (SPEC, user 2026-12-09): a once task or link planned on a later
/// day. The plan is its day for Later (`setLaterDay`) and one block on that day; the
/// block shows, moves and alerts only while its task waits for that day.
extension Clew {

    /// A row dropped on a later day's hours: the task gets that day and one block at
    /// `start` (30 minutes, or its later-day block's length, cut at the day's end).
    /// Placing again moves the plan: the old block is removed, never moved across days.
    @discardableResult
    public func planOnDay(itemId: UUID, day: LocalDay, start: Date, minutes: Int? = nil) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        guard day > today else { throw ClewError.notAllowed }
        let bounds = dayBounds(day)
        try Self.checkStart(start, bounds)
        return try storeForQueries.write { w in
            let old = try Self.blocksAhead(of: itemId, after: today, w).first
            let room = Int(bounds.end.timeIntervalSince(start) / 60)
            let length = minutes ?? min(old?.minutes ?? Self.blockDefaultMinutes, room)
            try Self.checkLength(length, start: start, bounds)
            // Again on the day it waits for: its block moves (review: it was made anew).
            if let old, old.localDay == day, try waitingDays(w, today: today)[itemId] == day {
                return try change(old, start: start, minutes: length, today: today, now: now, w)
            }
            // Its day (and Today's blocks off, the old later-day block removed).
            try setLaterDay(itemId: itemId, day: day, today: today, now: now, w)
            let block = TimeBlock(id: newID(), itemId: itemId, localDay: day, start: start, minutes: length,
                                  placedAt: now, updatedAt: now)
            try w.save(block)
            return block
        }
    }

    /// A double-click or a drag on a later day's empty hours: a new task waiting in Goals
    /// & Later for that day, with its block, in one write.
    @discardableResult
    public func addOnDay(title: String, titleOrigin: TitleOrigin = .typed, fromWeb: FromWeb = .no, url: URL? = nil, day: LocalDay,
                         start: Date, minutes: Int? = nil) throws -> (item: Item, block: TimeBlock) {
        let now = clockForQueries.now()
        let today = LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour)
        guard day > today else { throw ClewError.notAllowed }
        let bounds = dayBounds(day)
        try Self.checkStart(start, bounds)
        let length = minutes ?? min(Self.blockDefaultMinutes, Int(bounds.end.timeIntervalSince(start) / 60))
        try Self.checkLength(length, start: start, bounds)
        return try storeForQueries.write { w in
            let item = try insertNewItem(NewItem(title: title, titleOrigin: titleOrigin, fromWeb: fromWeb, url: url, shape: .later),
                                         source: .user, now: now, day: today, w)
            try setLaterDay(itemId: item.id, day: day, today: today, now: now, w)
            let block = TimeBlock(id: newID(), itemId: item.id, localDay: day, start: start, minutes: length,
                                  placedAt: now, updatedAt: now)
            try w.save(block)
            return (item, block)
        }
    }

    /// A later-day block dragged onto the list: off the timeline, its day dropped, the
    /// task where it is let go (Today: on Today now; Goals & Later: there, no day).
    public func putPlannedBack(blockId: UUID, in list: ListPlace, after above: UUID?, before below: UUID?) throws {
        let now = clockForQueries.now()
        let today = currentDay()
        try storeForQueries.write { w in
            let b = try plannedBlock(blockId, today: today, w)
            try voidDaysAhead(of: b.itemId, after: today, now: now, w)       // removes the block too
            try place(itemId: b.itemId, in: list, after: above, before: below, day: today, now: now, w)
        }
    }

    /// The task's block planned on a later day, if any (a dragged row's preview length).
    public func blockAhead(itemId: UUID) throws -> TimeBlock? {
        let today = currentDay()
        return try storeForQueries.read { try Self.blocksAhead(of: itemId, after: today, $0).first }
    }

    // MARK: - Inside one read or write

    /// The day each task waits for, among Goals & Later's rows (none once ticked).
    func waitingDays(_ r: any StoreReader, today: LocalDay) throws -> [UUID: LocalDay] {
        try Self.waitingDays(r, after: today, among: try todayList(r, on: today).goalsAndLater)
    }

    /// A live block of a later day whose task waits for that day (not a step's).
    func plannedBlock(_ id: UUID, today: LocalDay, _ r: any StoreReader) throws -> TimeBlock {
        guard let b = try r.timeBlock(id: id), b.removedAt == nil, b.localDay > today, b.stepId == nil,
              try waitingDays(r, today: today)[b.itemId] == b.localDay
        else { throw ClewError.notAllowed }
        return b
    }

    /// The task's live blocks after `day`, earliest first.
    static func blocksAhead(of itemId: UUID, after day: LocalDay, _ r: any StoreReader) throws -> [TimeBlock] {
        try r.timeBlocks(from: day.adding(days: 1))
            .filter { $0.itemId == itemId && $0.localDay > day && $0.removedAt == nil }
            .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    }

    /// Removes the task's blocks after `day` (its day for Later dropped or changed).
    func removeBlocksAhead(of itemId: UUID, after day: LocalDay, now: Date, _ w: any StoreWriter) throws {
        for var b in try Self.blocksAhead(of: itemId, after: day, w) {
            b.removedAt = now
            b.updatedAt = now
            try w.save(b)
        }
    }

    /// A zone change can put a later day's block outside its day's hours: it is removed
    /// and the task keeps its day, with no time (SPEC "Other days", step 2). Once its day
    /// has come it is a today's block, which a zone change leaves as it is (review: telling
    /// a block planned ahead from one placed that day needs the zone it was placed in).
    @discardableResult
    func removeBlocksOutsideTheirDay(today: LocalDay, now: Date, _ w: any StoreWriter) throws -> Bool {
        var changed = false
        for var b in try w.timeBlocks(from: today.adding(days: 1)) where b.localDay > today && b.removedAt == nil {
            let bounds = dayBounds(b.localDay)
            guard b.start < bounds.start || b.end > bounds.end else { continue }
            b.removedAt = now
            b.updatedAt = now
            try w.save(b)
            changed = true
        }
        return changed
    }
}
