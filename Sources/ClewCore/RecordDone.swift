import ClewDomain
import Foundation

/// "Other days", step 3 (SPEC, user 2026-12-09): what was done on an earlier day is
/// recorded on its timeline. A row dropped on its hours (or a task made there) gets a
/// tick for that day, Making up's kind (source `addedLater`, `at` when it was recorded),
/// and a block holding that tick. The block never decides: it is born decided.

/// Why an item cannot be recorded on an earlier day.
public enum RecordRefusal: Equatable, Sendable {
    /// A step, a goal with no total, a collection's item, a paused or archived one.
    case kind
    /// A once task or link ticked today.
    case doneToday
    /// A habit or goal before its creation day: the first day it can be recorded.
    case notYet(LocalDay)
    /// A habit already done that day.
    case alreadyDone
    /// A goal whose round is reached.
    case roundReached

    var error: ClewError {
        switch self {
        case .alreadyDone: .alreadyDone
        case .roundReached: .goalReached
        case .kind, .doneToday, .notYet: .notAllowed
        }
    }
}

extension Clew {

    /// Why `itemId` cannot be recorded on `day`, or nil if it can.
    public func recordRefusal(itemId: UUID, day: LocalDay) throws -> RecordRefusal? {
        let zone = zonesForQueries.current()
        return try storeForQueries.read { try recordRefusal(itemId, day: day, zone: zone, $0) }
    }

    /// A row dropped on an earlier day's hours: a tick for that day and its block at
    /// `start` (30 minutes, cut at the day's end).
    @discardableResult
    public func recordOnDay(itemId: UUID, day: LocalDay, start: Date, minutes: Int? = nil) throws -> TimeBlock {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        guard day < today else { throw ClewError.notAllowed }
        let length = try Self.recordLength(start: start, minutes: minutes, bounds: dayBounds(day))
        return try storeForQueries.write { w in
            if let refusal = try recordRefusal(itemId, day: day, zone: zone, w) { throw refusal.error }
            let block = try record(itemId, day: day, start: start, minutes: length, now: now, zone: zone, w)
            // A task of Today leaves it now: its today's blocks go, as when it leaves Today
            // any other way (Undo brings them back).
            try releaseBlocksLeftToday(today: today, now: now, w)
            return block
        }
    }

    /// An empty circle on the Board's past days (SPEC "Board", *user* 2027-01-02): the same
    /// tick for that day, with no block. Clicked again, `takeBack` takes it.
    @discardableResult
    public func markDone(itemId: UUID, on day: LocalDay) throws -> CheckIn {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        guard day < today else { throw ClewError.notAllowed }          // today: checkIn
        return try storeForQueries.write { w in
            if let refusal = try recordRefusal(itemId, day: day, zone: zone, w) { throw refusal.error }
            let tick = try insertTick(itemId, day: day, now: now, zone: zone, w)
            try releaseBlocksLeftToday(today: today, now: now, w)      // as recordOnDay
            return tick
        }
    }

    /// A double-click or a drag on an earlier day's empty hours: a new task (on Today, as
    /// one made on today's hours), done that day, with its block, in one write.
    @discardableResult
    public func addRecordedOnDay(title: String, titleOrigin: TitleOrigin = .typed, fromWeb: FromWeb = .no, url: URL? = nil, day: LocalDay,
                                 start: Date, minutes: Int? = nil) throws -> (item: Item, block: TimeBlock) {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        guard day < today else { throw ClewError.notAllowed }
        let length = try Self.recordLength(start: start, minutes: minutes, bounds: dayBounds(day))
        return try storeForQueries.write { w in
            let item = try insertNewItem(NewItem(title: title, titleOrigin: titleOrigin, fromWeb: fromWeb, url: url, shape: .today),
                                         source: .user, now: now, day: today, w)
            return (item, try record(item.id, day: day, start: start, minutes: length, now: now, zone: zone, w))
        }
    }

    /// The notice's Undo: the tick voided, the block removed, today's blocks the recording
    /// took back; `deleting` a task made there (to the Trash, as Delete does).
    public func undoRecording(blockId: UUID, deleting: Bool) throws {
        let now = clockForQueries.now()
        let today = currentDay()
        try storeForQueries.write { w in
            var b = try recordedBlock(blockId, today: today, w)
            guard let tick = try liveTick(ofRecorded: b, w),
                  // Next round closed over it meanwhile: read only, as for Remove block.
                  !Self.roundClosed(over: tick, roundStart: try w.roundStarts(itemIds: [b.itemId])[b.itemId])
            else { throw ClewError.notAllowed }
            try w.voidCheckIn(id: tick.id, at: now, reason: "undone")
            b.removedAt = now
            b.updatedAt = now
            try w.save(b)
            if deleting, var item = try w.item(id: b.itemId), item.deletedAt == nil {
                item.deletedAt = now
                item.updatedAt = now
                try w.update(item)
            } else {
                try restoreReleased(at: tick.at, itemId: b.itemId, today: today, now: now, w)
            }
        }
    }

    /// A recorded block dragged onto the list: its tick taken back; a once task or link
    /// lands where it is let go, a habit or goal keeps its own row.
    public func putRecordedBack(blockId: UUID, in list: ListPlace, after above: UUID?, before below: UUID?) throws {
        let now = clockForQueries.now()
        let today = currentDay()
        try storeForQueries.write { w in
            let b = try recordedBlock(blockId, today: today, w)
            try takeBack(b, now: now, w)
            if let item = try w.item(id: b.itemId), item.kind == .once || item.kind == .link {
                try place(itemId: b.itemId, in: list, after: above, before: below, day: today, now: now, w)
            }
        }
    }

    // MARK: - Inside one read or write

    /// The refusal rules (SPEC step 3), Making up's for habits and goals.
    func recordRefusal(_ itemId: UUID, day: LocalDay, zone: TimeZone, _ r: any StoreReader) throws -> RecordRefusal? {
        guard let item = try r.item(id: itemId) else { return .kind }
        return try Self.recordRefusal(item, day: day, created: LocalDay(of: item.createdAt, in: zone, rolloverHour: rolloverHour),
                                      progress: { try r.progressAmounts(itemIds: [itemId])[itemId] ?? 0 },
                                      tickedThatDay: { try r.checkIns(itemIds: [itemId], from: day).contains { $0.localDay == day } })
    }

    /// The same rules for facts read already (the Board reads many days at once).
    static func recordRefusal(_ item: Item, day: LocalDay, created first: LocalDay, progress: () throws -> Int,
                              tickedThatDay: () throws -> Bool) rethrows -> RecordRefusal? {
        guard item.deletedAt == nil, item.state == .active || item.state == .later, !isCollectionItem(item)
        else { return .kind }
        switch item.kind {
        case .once, .link:
            // Not done at all (one done on an earlier day is in neither list).
            return try progress() > 0 ? .doneToday : nil
        case .habit, .goal:
            if item.kind == .goal, item.progress.target == nil { return .kind }
            if day < first { return .notYet(first) }
            if let target = item.progress.target { return try progress() >= target ? .roundReached : nil }
            return try tickedThatDay() ? .alreadyDone : nil
        }
    }

    private func insertTick(_ itemId: UUID, day: LocalDay, now: Date, zone: TimeZone, _ w: any StoreWriter) throws -> CheckIn {
        let tick = CheckIn(id: newID(), itemId: itemId, localDay: day, at: now, timeZoneId: zone.identifier,
                           amount: 1, source: .addedLater)
        try w.insert(tick)
        return tick
    }

    /// The tick and its block, born decided.
    private func record(_ itemId: UUID, day: LocalDay, start: Date, minutes: Int, now: Date, zone: TimeZone,
                        _ w: any StoreWriter) throws -> TimeBlock {
        let tick = try insertTick(itemId, day: day, now: now, zone: zone, w)
        let block = TimeBlock(id: newID(), itemId: itemId, localDay: day, start: start, minutes: minutes,
                              placedAt: now, updatedAt: now, decidedAt: now, tickId: tick.id)
        try w.save(block)
        return block
    }

    /// Voids a recorded block's tick and removes it (Remove block, a drag to the list).
    /// Refused once a goal round has closed over its tick: it is read only then.
    func takeBack(_ block: TimeBlock, now: Date, _ w: any StoreWriter) throws {
        var b = block
        if let tick = try liveTick(ofRecorded: b, w) {
            guard !Self.roundClosed(over: tick, roundStart: try w.roundStarts(itemIds: [b.itemId])[b.itemId]) else {
                throw ClewError.notAllowed
            }
            try w.voidCheckIn(id: tick.id, at: now, reason: "blockRemoved")
        }
        b.removedAt = now
        b.updatedAt = now
        try w.save(b)
    }

    /// Today's blocks of `itemId` the recording at `at` took (removed or released in the
    /// same write, so at that very instant), and only those, back where they were. Not
    /// one that ended since, unless `ended`: back, a task's would tick at once, and a
    /// goal's, skipped by now, would hide its row (Opus review).
    func restoreReleased(at: Date, itemId: UUID, today: LocalDay, now: Date, ended: Bool = true, _ w: any StoreWriter) throws {
        for var b in try w.timeBlocks(from: today) where b.itemId == itemId && b.localDay == today {
            if !ended, b.end <= now, b.decidedAt.map({ $0 > at }) ?? true {
                // A goal's is only released: not decided yet, it would tick now (Gemini review).
                if b.removedAt == nil, b.releasedAt == at, b.decidedAt == nil {
                    (b.decidedAt, b.updatedAt) = (now, now)
                    try w.save(b)
                }
                continue
            }
            if b.removedAt == at {
                if let stepId = b.stepId, try w.step(id: stepId)?.deletedAt != nil { continue }
                b.removedAt = nil
            } else if b.removedAt == nil, b.releasedAt == at {
                b.releasedAt = nil          // a goal the recording reached: placed again
            } else {
                continue
            }
            b.updatedAt = now
            try w.save(b)
        }
    }

    /// A live block of an earlier day holding a tick added later (not a step's), of a
    /// task not deleted.
    func recordedBlock(_ id: UUID, today: LocalDay, _ r: any StoreReader) throws -> TimeBlock {
        guard let b = try r.timeBlock(id: id), b.removedAt == nil, b.localDay < today, b.stepId == nil,
              try r.item(id: b.itemId)?.deletedAt == nil,
              try liveTick(ofRecorded: b, r) != nil
        else { throw ClewError.notAllowed }
        return b
    }

    /// A block's live tick when it is one added later (a recorded block's).
    func liveTick(ofRecorded b: TimeBlock, _ r: any StoreReader) throws -> CheckIn? {
        guard let id = b.tickId, let tick = try r.checkIn(id: id), !tick.isVoided, tick.source == .addedLater
        else { return nil }
        return tick
    }

    /// Removes the blocks holding a tick added later (Making up's Remove took it back).
    func removeBlocks(holding tick: CheckIn, now: Date, _ w: any StoreWriter) throws {
        for var b in try w.timeBlocks(from: tick.localDay) where b.tickId == tick.id && b.removedAt == nil {
            b.removedAt = now
            b.updatedAt = now
            try w.save(b)
        }
    }

    private static func recordLength(start: Date, minutes: Int?, bounds: (start: Date, end: Date)) throws -> Int {
        try checkStart(start, bounds)
        let length = minutes ?? min(blockDefaultMinutes, Int(bounds.end.timeIntervalSince(start) / 60))
        try checkLength(length, start: start, bounds)
        return length
    }
}
