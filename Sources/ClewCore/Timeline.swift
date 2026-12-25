import ClewDomain
import Foundation

/// Where a block stands (ARCHITECTURE §6 "Day timeline"), derived from the stored block
/// and its ticks.
public enum BlockState: String, Sendable, Hashable {
    /// Its end has not passed (or has, and `settleBlocks` has not run yet).
    case pending
    /// Its time is up and its task is still open: it asks "Done?".
    case asking
    /// Its tick stands: the one that answered it, one recorded on an earlier day, or one it
    /// made by itself at its end, as blocks did until 2026-12-25. On an earlier day, also
    /// when its task was ticked that day in another way.
    case done
    /// Its tick was undone.
    case undone
    /// The task needed nothing when it ended, or its question ended unanswered.
    case skipped
}

/// A block as the timeline shows it.
public struct TimelineBlock: Hashable, Sendable, Identifiable {
    public let block: TimeBlock
    public let title: String
    public let state: BlockState
    /// False for a recorded block whose goal round has closed since: it is read only.
    public let canChange: Bool
    /// Overlapping blocks sit side by side: this one's column, and how many columns
    /// its group of overlapping blocks needs.
    public let lane: Int
    public let lanes: Int
    /// Recorded on an earlier day (SPEC "Other days", step 3): its tick was added later.
    /// It moves, resizes and is removed on its day; a day's other blocks there are read only.
    public var recorded = false

    public var id: UUID { block.id }
}

/// Today's timeline: Clew's day (rollover to rollover) and its blocks.
public struct TimelineDay: Hashable, Sendable {
    public let day: LocalDay
    public let start: Date
    public let end: Date
    public let blocks: [TimelineBlock]

    /// Tasks that live on the timeline today, not in the list (SPEC 2026-11-10, changed
    /// after first use): those with a block still to come or running, or whose blocks all
    /// ended quietly. Once one has asked "Done?", or its tick was undone, and none is to come,
    /// the task is in the list: open with its time over, it must not be hidden up in the past
    /// hours; answered, it
    /// stays there, so nothing moves under the pointer (SPEC 2026-12-25). A released block (a
    /// goal that reached its total) holds nothing. A step's leaves its task in the list
    /// (SPEC 2026-11-21).
    public var placedItems: Set<UUID> {
        let own = blocks.filter { $0.block.stepId == nil }
        let holding = own.filter { $0.block.releasedAt == nil }
        let toCome = Set(holding.filter { $0.state == .pending }.map(\.block.itemId))
        let back = Set(own.filter { $0.block.askedAt != nil || $0.state == .undone }.map(\.block.itemId))
        return toCome.union(Set(holding.map(\.block.itemId)).subtracting(back))
    }
    /// Steps with a block today. They stay listed under their task (*changed* 2026-11-22).
    public var placedSteps: Set<UUID> { Set(blocks.compactMap(\.block.stepId)) }

    /// Tasks whose every open step is on the timeline: their row leaves the list with its
    /// steps, as a placed task's does (SPEC 2026-11-22). A task with no open step stays.
    /// Only blocks still to come count: a step whose block asks, or was undone, is open with
    /// nothing planned, so its task stays (review).
    public func tasksWithAllStepsPlaced(_ steps: [UUID: TaskSteps]) -> Set<UUID> {
        let placed = Set(blocks.filter { $0.state == .pending }.compactMap(\.block.stepId))
        return Set(steps.compactMap { id, s in
            !s.open.isEmpty && s.open.allSatisfy { placed.contains($0.id) } ? id : nil
        })
    }

    /// The block a drop on an hour moves: the task's (or, given one, its step's) earliest
    /// that has not ended, else its earliest that asks "Done?". Nil: the drop adds one.
    public func blockToMove(of itemId: UUID, step: UUID? = nil, now: Date) -> TimeBlock? {
        Self.toMove(blocks.map(\.block).filter { $0.itemId == itemId && $0.stepId == step }, now: now)
    }

    static func toMove(_ blocks: [TimeBlock], now: Date) -> TimeBlock? {
        func first(_ some: [TimeBlock]) -> TimeBlock? {
            some.min { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        }
        return first(blocks.filter { $0.end > now }) ?? first(blocks.filter { $0.decidedAt == nil })
    }

    /// The start of a step's block that has not ended, shown beside the step ("10:30").
    public func nextStart(ofStep stepId: UUID, now: Date) -> Date? {
        blocks.filter { $0.block.stepId == stepId && $0.block.end > now }.map(\.block.start).min()
    }

    /// The start of the task's next block that has not ended, for its row ("10:00").
    public func nextStart(of itemId: UUID, now: Date) -> Date? {
        blocks.filter { $0.block.itemId == itemId && $0.block.stepId == nil && $0.block.end > now }.map(\.block.start).min()
    }
}

extension Clew {
    /// Blocks snap to quarter hours and are at least this long.
    public static let blockStepMinutes = 15
    /// A dropped task's length (SPEC 2026-11-10).
    public static let blockDefaultMinutes = 30
    /// Lengths offered without dragging.
    public static let blockLengths = TimeSlot.lengths

    static let timelineShownKey = "timelineShown"
    static let blockAlertsKey = "blockAlerts"

    /// Clew's day `day`: from its rollover to the next one (23 or 25 hours on DST days).
    public func dayBounds(_ day: LocalDay) -> (start: Date, end: Date) {
        let zone = zonesForQueries.current()
        let rollover = TimeOfDay(hour: rolloverHour, minute: 0)!
        return (day.instant(at: rollover, in: zone, rolloverHour: rolloverHour),
                day.adding(days: 1).instant(at: rollover, in: zone, rolloverHour: rolloverHour))
    }

    // MARK: - Queries

    /// Clew's day `day` (today when nil): its live blocks. Today's are of tasks on
    /// today's list; another day's (SPEC "Other days", 2026-12-09) of any task not
    /// deleted, with a step not deleted.
    public func timeline(on day: LocalDay? = nil) throws -> TimelineDay {
        let today = day ?? currentDay()
        let isToday = today == currentDay(), isEarlier = today < currentDay()
        let (start, end) = dayBounds(today)
        return try storeForQueries.read { r in
            let ofDay = try r.timeBlocks(from: today).filter { $0.localDay == today && $0.removedAt == nil }
            var items: [UUID: Item] = [:]
            if isToday {
                for row in try todayList(r, on: today).rows { items[row.id] = row.item }
            } else if !isEarlier {
                // A later day: blocks of tasks that wait for it (a tick hides them).
                let waiting = try waitingDays(r, today: currentDay())
                for id in Set(ofDay.map(\.itemId)) where waiting[id] == today { items[id] = try r.item(id: id) }
            } else {
                for id in Set(ofDay.map(\.itemId)) {
                    if let item = try r.item(id: id), item.deletedAt == nil { items[id] = item }
                }
            }
            let steps = Dictionary(uniqueKeysWithValues: try r.steps(taskIds: Array(items.keys)).map { ($0.id, $0) })
            let live = ofDay
                .filter { items[$0.itemId] != nil && ($0.stepId.map { steps[$0] != nil } ?? true) }
                .sorted { ($0.start, $0.placedAt, $0.id.uuidString) < ($1.start, $1.placedAt, $1.id.uuidString) }
            let lanes = Self.lanes(live.map { ($0.start, $0.end) })
            let rounds = try r.roundStarts(itemIds: Array(Set(live.map(\.itemId))))
            var blocks: [TimelineBlock] = []
            for (b, lane) in zip(live, lanes) {
                var state = try Self.state(of: b, r)
                // Today's rows tell what is done; an earlier day has none (SPEC 2026-12-25).
                if isEarlier, state == .skipped || state == .undone, items[b.itemId]?.kind != .goal,
                   try Self.doneOnItsDay(b, r) {
                    state = .done
                }
                let recorded = try liveTick(ofRecorded: b, r)
                let taskTitle = items[b.itemId]?.title ?? ""
                // A step's block reads "Prepare the talk - Speech notes" (user, 2026-11-21).
                let title = b.stepId.flatMap { steps[$0] }.map { "\(taskTitle) - \($0.title)" } ?? taskTitle
                blocks.append(TimelineBlock(
                    block: b, title: title, state: state,
                    canChange: !Self.roundClosed(over: recorded, roundStart: rounds[b.itemId]),
                    lane: lane.lane, lanes: lane.lanes, recorded: b.stepId == nil && recorded != nil))
            }
            return TimelineDay(day: today, start: start, end: end, blocks: blocks)
        }
    }

    private static func state(of b: TimeBlock, _ r: any StoreReader) throws -> BlockState {
        guard b.decidedAt != nil else { return b.askedAt == nil ? .pending : .asking }
        if b.stepTickId != nil { return try stands(b.stepTickId, taskId: b.itemId, r) ? .done : .undone }
        guard let id = b.tickId ?? b.coverId else { return .skipped }
        return try r.checkIn(id: id)?.isVoided == false ? .done : .undone
    }

    /// Whether the block's task (its step, for a step's block) was ticked for the block's own
    /// day, by any path.
    private static func doneOnItsDay(_ b: TimeBlock, _ r: any StoreReader) throws -> Bool {
        if try r.checkIns(itemIds: [b.itemId], from: b.localDay).contains(where: { $0.localDay == b.localDay }) {
            return true
        }
        return try r.stepTicks(taskIds: [b.itemId]).contains {
            try $0.stepId == b.stepId && $0.localDay == b.localDay && stands($0.id, taskId: b.itemId, r)
        }
    }

    // MARK: - Settling (a block's end asks "Done?")

    /// In this order: blocks of earlier days are over (their questions end, nothing is
    /// ticked); today's blocks whose task left Today are removed, and those of a goal now
    /// reached, or of a task open again, are released; every block whose end has passed asks
    /// "Done?" once, or stays quiet; slot blocks are placed. Never ticks anything (SPEC
    /// 2026-12-25). Writes only when something changes, so the app can call it on every
    /// refresh. Returns whether anything changed.
    @discardableResult
    public func settleBlocks() throws -> Bool {
        let now = clockForQueries.now()
        let today = LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour)
        return try storeForQueries.write { try settleBlocks(now: now, today: today, $0) }
    }

    private func settleBlocks(now: Date, today: LocalDay, _ w: any StoreWriter) throws -> Bool {
        let shown = try w.setting(Self.timelineShownKey) != "false"
        var changed = try decideEnded(now: now, today: today, asks: shown, w) { $0 < today }
        changed = try releaseBlocksLeftToday(today: today, now: now, w) || changed
        changed = try removeBlocksOutsideTheirDay(today: today, now: now, w) || changed
        changed = try decideEnded(now: now, today: today, asks: shown, w) { $0 == today } || changed
        if shown { changed = try placeSlotBlocks(rows: try todayList(w, on: today).rows, today: today, now: now, w) || changed }
        return changed
    }

    /// Decides the blocks of these days whose end has passed, in the order they ended: one tick
    /// by hand answers one block. Returns whether anything changed.
    private func decideEnded(now: Date, today: LocalDay, asks: Bool, _ w: any StoreWriter,
                             of days: (LocalDay) -> Bool) throws -> Bool {
        var changed = false
        for b in try w.pendingTimeBlocks().filter({ $0.end <= now && days($0.localDay) }).sorted(by: Self.endsFirst) {
            changed = try decide(b, now: now, today: today, asks: asks, w) || changed
        }
        return changed
    }

    private static func endsFirst(_ a: TimeBlock, _ b: TimeBlock) -> Bool {
        (a.end, a.start, a.id.uuidString) < (b.end, b.start, b.id.uuidString)
    }

    /// "Leaving Today" (SPEC 2026-11-10): today's blocks of a task no longer on Today are
    /// removed (its ticks stay). A reached goal goes back to the list, and so does a task whose
    /// block ended quietly, done, and whose tick was undone since: it is open again.
    @discardableResult
    func releaseBlocksLeftToday(today: LocalDay, now: Date, _ w: any StoreWriter) throws -> Bool {
        var changed = false
        let rows = Dictionary(uniqueKeysWithValues: try todayList(w, on: today).rows.map { ($0.id, $0) })
        for var b in try w.timeBlocks(from: today) where b.localDay == today && b.removedAt == nil {
            if rows[b.itemId] == nil {
                b.removedAt = now
            } else if let stepId = b.stepId, try w.step(id: stepId)?.deletedAt != nil {
                b.removedAt = now           // its step was deleted
            } else if b.releasedAt == nil, rows[b.itemId]?.isGoalReached == true {
                b.releasedAt = now          // a reached goal goes back to the list
            } else if b.releasedAt == nil, b.decidedAt != nil, rows[b.itemId]?.isDone == false {
                b.releasedAt = now          // open again after its block's time
            } else {
                continue
            }
            b.updatedAt = now
            try w.save(b)
            changed = true
        }
        return changed
    }

    /// Undo of a delete (*user*, 2026-12-01): today's blocks the delete took (removed at
    /// or after it, by leaving Today or with their step) come back where they were. A
    /// block removed before the delete stays removed, and so does one whose step is
    /// deleted (Gemini review). Blocks exist only from today (`timeBlocks(from:)`).
    func restoreBlocks(removedSince deletedAt: Date, today: LocalDay, now: Date, _ w: any StoreWriter,
                       of taken: (TimeBlock) -> Bool) throws {
        for var b in try w.timeBlocks(from: today) where taken(b) {
            guard let removed = b.removedAt, removed >= deletedAt else { continue }
            // Its time passed while deleted (Trash restores hours later): it stays removed
            // (Gemini review, 2026-12-08). One that asked before the delete comes back.
            if b.decidedAt == nil, b.askedAt == nil, b.end <= now { continue }
            if let stepId = b.stepId, try w.step(id: stepId)?.deletedAt != nil { continue }
            b.removedAt = nil
            b.updatedAt = now
            try w.save(b)
        }
    }

    /// What a block's end finds: nothing left to do, a tick by hand that answers it, or a task
    /// (its step, for a step's block) still open.
    private enum Outcome { case skip, cover(CheckIn), open }

    /// `taken`: ticks that other blocks will have used by then (the notifications' plan).
    private func outcome(_ b: TimeBlock, item: Item, taken: Set<UUID> = [], _ r: any StoreReader) throws -> Outcome {
        if let stepId = b.stepId {
            // While its task is done, so are all its steps (SPEC 2026-11-21).
            let open = try Self.taskSteps(r, taskIds: [b.itemId])[b.itemId]?.open ?? []
            return open.contains { $0.id == stepId } ? .open : .skip
        }
        let onDay = try r.checkIns(itemIds: [b.itemId], from: b.localDay).filter { $0.localDay == b.localDay }
        // Not one a block made by itself (until 2026-12-25), nor one added later.
        let byHand = onDay.filter { $0.source != .timeline && $0.source != .addedLater }
        if let target = item.progress.target {
            // Each hand tick answers one block: the earliest one made since this block was
            // placed that no other block (removed ones too) used. The one this block used
            // before a move is still its own, so it answers it again. So does the one that
            // reached the total: an earlier day then shows its block done.
            let others = try r.timeBlocks(from: b.localDay).filter { $0.itemId == b.itemId && $0.id != b.id }
            let used = taken.union(others.compactMap(\.coverId))
            if let hand = byHand.filter({ $0.at >= b.placedAt && !used.contains($0.id) })
                .min(by: { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }) {
                return .cover(hand)
            }
            return try r.progressAmounts(itemIds: [b.itemId])[b.itemId] ?? 0 >= target ? .skip : .open
        }
        // A tick while it asks is its answer; one before its end left it nothing to ask.
        if b.askedAt != nil, let hand = byHand.first { return .cover(hand) }
        return onDay.isEmpty ? .open : .skip
    }

    /// One block's end (SPEC 2026-12-25): it never ticks. It is over when the task needs
    /// nothing or a tick by hand answers it; else it asks "Done?" (only while the timeline
    /// shows) until such a tick, or until the rollover ends the question. An earlier day's
    /// block stays there whatever became of its task since. Returns whether anything was
    /// written.
    private func decide(_ block: TimeBlock, now: Date, today: LocalDay, asks: Bool, _ w: any StoreWriter) throws -> Bool {
        guard let item = try w.item(id: block.itemId) else { return false }
        var b = block
        switch try outcome(b, item: item, w) {
        case .skip:
            b.decidedAt = now
        case .cover(let tick):
            if b.askedAt != nil { try countSitting(by: tick, now: now, w) }
            b.coverId = tick.id
            b.decidedAt = now
        case .open where b.localDay < today:
            b.decidedAt = now               // the question ends at the rollover
        case .open:
            guard asks, b.askedAt == nil else { return false }
            b.askedAt = now
        }
        b.updatedAt = now
        try w.save(b)
        return true
    }

    // MARK: - Time slots (SPEC 2026-11-10)

    /// Where `slot` falls on `day`: its wall-clock start (a time a DST change skipped
    /// moves to the first time after the gap), cut at the day's end. Nil when nothing of
    /// it fits.
    public func slotPlacement(_ slot: TimeSlot, on day: LocalDay) -> (start: Date, minutes: Int)? {
        let zone = zonesForQueries.current()
        var start = day.instant(at: slot.time, in: zone, rolloverHour: rolloverHour)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let wall = calendar.dateComponents([.hour, .minute], from: start)
        if wall.hour != slot.hour || wall.minute != slot.minute,
           let gapEnd = zone.nextDaylightSavingTimeTransition(after: start.addingTimeInterval(-4 * 3600)),
           gapEnd <= start {
            start = gapEnd
        }
        let bounds = dayBounds(day)
        let room = Int(bounds.end.timeIntervalSince(start) / 60)
        let minutes = min(slot.minutes, room / Self.blockStepMinutes * Self.blockStepMinutes)
        guard (try? Self.checkStart(start, bounds)) != nil, minutes >= Self.blockStepMinutes else { return nil }
        return (start, minutes)
    }

    /// Places today's slot blocks: a task with a slot, on Today and still needing
    /// something, whose slot has not started, and that has had no block today.
    private func placeSlotBlocks(rows: [TodayRow], today: LocalDay, now: Date, _ w: any StoreWriter) throws -> Bool {
        let had = Set(try w.timeBlocks(from: today).filter { $0.localDay == today }.map(\.itemId))
        var changed = false
        // Only habits have slots (goals lost theirs, SPEC 2026-11-15: Add, Edit and the
        // v11 migration see to it).
        for row in rows where row.item.slot != nil && !had.contains(row.id) {
            guard !row.isDone, let slot = row.item.slot, let place = slotPlacement(slot, on: today), place.start > now
            else { continue }
            try w.save(TimeBlock(id: newID(), itemId: row.id, localDay: today, start: place.start,
                                 minutes: place.minutes, placedAt: now, updatedAt: now, origin: .slot))
            changed = true
        }
        return changed
    }

    /// Edit changed a task's slot: today's slot block follows only if it is untouched
    /// and has not started (moved to the new slot, or removed if that has started or
    /// the slot is off). Called inside Edit's write.
    func slotChanged(_ item: Item, now: Date, _ w: any StoreWriter) throws {
        let today = LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour)
        guard var b = try w.timeBlocks(from: today).first(where: {
            $0.itemId == item.id && $0.localDay == today && $0.origin == .slot && $0.removedAt == nil
        }), b.touchedAt == nil, b.start > now else { return }
        if let slot = item.slot, let place = slotPlacement(slot, on: today), place.start > now {
            b.start = place.start
            b.minutes = place.minutes
        } else {
            b.removedAt = now
        }
        b.updatedAt = now
        try w.save(b)
    }

    /// "Done?" answered on a block of today (its button, its menu, its notification): a tick
    /// by hand that answers this very block, so a goal with two blocks asking gets its +1 on
    /// the one clicked. Returns the task's tick (for a step's block, the one its task got if
    /// that was the last open step). A block that asks nothing is left alone: answered
    /// already, moved to a later hour, removed, another day's (a second click, an old
    /// notification).
    @discardableResult
    public func answerBlock(id: UUID, source: Source = .user) throws -> CheckIn? {
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        return try storeForQueries.write { w in
            // Its notification can be quicker than the refresh, or come after its day: what
            // counts is whether it asks once everything is settled.
            _ = try settleBlocks(now: now, today: today, w)
            guard var b = try w.timeBlock(id: id), b.removedAt == nil, b.localDay == today,
                  b.decidedAt == nil, b.askedAt != nil else { return nil }
            var tick: CheckIn?
            if let stepId = b.stepId {
                guard let step = try w.step(id: stepId), step.deletedAt == nil else { throw ClewError.itemNotFound }
                let made = try tickStep(step, day: today, at: now, zone: zone, source: source, w)
                b.stepTickId = made?.tick.id
                tick = made?.finished
            } else {
                tick = try checkIn(itemId: b.itemId, source: source, at: now, w)
                b.coverId = tick?.id
            }
            if let tick { try countSitting(by: tick, now: now, w) }
            b.decidedAt = now
            b.updatedAt = now
            try w.save(b)
            return tick
        }
    }

    /// Today's blocks asking "Done?": their delivered notifications stay; others go. None
    /// while the timeline is off (SPEC 2026-12-25).
    public func askingBlockIds() throws -> Set<UUID> {
        let today = currentDay()
        return try storeForQueries.read { r in
            guard try r.setting(Self.timelineShownKey) != "false" else { return [] }
            return Set(try r.timeBlocks(from: today).filter {
                $0.localDay == today && $0.removedAt == nil && $0.decidedAt == nil && $0.askedAt != nil
            }.map(\.id))
        }
    }

    // MARK: - Commands

    /// Drag a row onto an hour, or "Put on timeline…": moves the task's earliest block that
    /// has not ended, else the one asking "Done?", else adds one (30 minutes, cut at the
    /// day's end).
    @discardableResult
    public func placeOnTimeline(itemId: UUID, start: Date, minutes: Int? = nil) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        let bounds = dayBounds(today)
        try Self.checkStart(start, bounds)
        return try storeForQueries.write { w in
            // A Goals & Later row dropped on an hour is moved to Today first, in this
            // write (SPEC 2026-11-15).
            let list = try todayList(w, on: today)
            if !list.rows.contains(where: { $0.id == itemId }), list.goalsAndLater.contains(where: { $0.id == itemId }) {
                try place(itemId: itemId, in: .today, after: list.rows.last?.id, before: nil, day: today, now: now, w)
            }
            // A reached goal stays in the list until a next round or a higher target.
            guard let row = try todayList(w, on: today).rows.first(where: { $0.id == itemId }), !row.isGoalReached else {
                throw ClewError.notAllowed
            }
            let mine = try w.timeBlocks(from: today)
                .filter { $0.itemId == itemId && $0.stepId == nil && $0.localDay == today && $0.removedAt == nil }
            let room = Int(bounds.end.timeIntervalSince(start) / 60)
            if let open = TimelineDay.toMove(mine, now: now) {
                // Its length goes with it, cut at the day's end like a new block's.
                return try change(open, start: start, minutes: minutes ?? min(open.minutes, room), today: today,
                                  now: now, w)
            }
            let length = minutes ?? min(Self.blockDefaultMinutes, room)
            try Self.checkLength(length, start: start, bounds)
            let block = TimeBlock(id: newID(), itemId: itemId, localDay: today, start: start, minutes: length,
                                  placedAt: now, updatedAt: now)
            try w.save(block)
            return try decideIfEnded(block, now: now, w)
        }
    }

    /// A step dragged onto an hour, or its "Put on timeline" (SPEC 2026-11-21): moves the
    /// step's block as a task's drop does, else adds one (30 minutes, cut at the day's end).
    /// A step of a Goals & Later task moves its task to Today first.
    @discardableResult
    public func placeStepOnTimeline(stepId: UUID, start: Date, minutes: Int? = nil) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        let bounds = dayBounds(today)
        try Self.checkStart(start, bounds)
        return try storeForQueries.write { w in
            guard let step = try w.step(id: stepId), step.deletedAt == nil else { throw ClewError.itemNotFound }
            let list = try todayList(w, on: today)
            if !list.rows.contains(where: { $0.id == step.taskId }),
               list.goalsAndLater.contains(where: { $0.id == step.taskId }) {
                try place(itemId: step.taskId, in: .today, after: list.rows.last?.id, before: nil, day: today, now: now, w)
            }
            guard try todayList(w, on: today).rows.contains(where: { $0.id == step.taskId }) else {
                throw ClewError.notAllowed
            }
            let mine = try w.timeBlocks(from: today)
                .filter { $0.stepId == stepId && $0.localDay == today && $0.removedAt == nil }
            let room = Int(bounds.end.timeIntervalSince(start) / 60)
            if let open = TimelineDay.toMove(mine, now: now) {
                return try change(open, start: start, minutes: minutes ?? min(open.minutes, room), today: today,
                                  now: now, w)
            }
            let length = minutes ?? min(Self.blockDefaultMinutes, room)
            try Self.checkLength(length, start: start, bounds)
            let block = TimeBlock(id: newID(), itemId: step.taskId, localDay: today, start: start, minutes: length,
                                  placedAt: now, updatedAt: now, stepId: stepId)
            try w.save(block)
            return try decideIfEnded(block, now: now, w)
        }
    }

    /// A double-click on the timeline (SPEC 2026-11-13): a today task and its 30-minute
    /// block at `start` (cut at the day's end), in one write, so nothing is half made. A
    /// drag on the timeline (SPEC 2026-11-19) gives its own `minutes`. A block that has
    /// already ended asks "Done?" at once, as a dropped row's does.
    @discardableResult
    public func addOnTimeline(title: String, titleOrigin: TitleOrigin = .typed, url: URL? = nil,
                              start: Date, minutes: Int? = nil) throws -> (item: Item, block: TimeBlock) {
        // One clock read: the task's day and the block's day are the same day.
        let now = clockForQueries.now()
        let today = LocalDay(of: now, in: zonesForQueries.current(), rolloverHour: rolloverHour)
        let bounds = dayBounds(today)
        try Self.checkStart(start, bounds)
        // 15 or 30: a start on a quarter hour inside the day always leaves room for that.
        let length = minutes ?? min(Self.blockDefaultMinutes, Int(bounds.end.timeIntervalSince(start) / 60))
        try Self.checkLength(length, start: start, bounds)
        return try storeForQueries.write { w in
            let item = try insertNewItem(NewItem(title: title, titleOrigin: titleOrigin, url: url, shape: .today),
                                         source: .user, now: now, day: today, w)
            let block = TimeBlock(id: newID(), itemId: item.id, localDay: today, start: start, minutes: length,
                                  placedAt: now, updatedAt: now)
            try w.save(block)
            return (item, try decideIfEnded(block, now: now, w))
        }
    }

    /// Move to… or a drag of the block: a new start, and optionally a new length.
    @discardableResult
    public func moveBlock(id: UUID, start: Date, minutes: Int? = nil) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        return try storeForQueries.write { w in
            let b = try changeableBlock(id, today: today, w)
            return try change(b, start: start, minutes: minutes ?? b.minutes, today: today, now: now, w)
        }
    }

    /// Length, or a drag of the block's bottom edge.
    @discardableResult
    public func resizeBlock(id: UUID, minutes: Int) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        return try storeForQueries.write { w in
            let b = try changeableBlock(id, today: today, w)
            return try change(b, start: b.start, minutes: minutes, today: today, now: now, w)
        }
    }

    /// "Add another block": the same length, right after this one.
    @discardableResult
    public func addBlock(after id: UUID) throws -> TimeBlock {
        let now = clockForQueries.now()
        let today = currentDay()
        let bounds = dayBounds(today)
        return try storeForQueries.write { w in
            let b = try liveBlock(id, today: today, w)
            guard try todayList(w, on: today).rows.contains(where: { $0.id == b.itemId }) else {
                throw ClewError.notAllowed
            }
            try Self.checkLength(b.minutes, start: b.end, bounds)
            let next = TimeBlock(id: newID(), itemId: b.itemId, localDay: today, start: b.end, minutes: b.minutes,
                                 placedAt: now, updatedAt: now, stepId: b.stepId)
            try w.save(next)
            return try decideIfEnded(next, now: now, w)
        }
    }

    /// Whether "Add another block" fits before the day ends.
    public func canAddBlock(after block: TimeBlock) -> Bool {
        block.end.addingTimeInterval(TimeInterval(block.minutes * 60)) <= dayBounds(block.localDay).end
    }

    /// Takes a block off the timeline. Ticks stay (SPEC 2026-12-25), but for a recorded
    /// block's: it is that tick (SPEC "Other days", step 3).
    public func removeBlock(id: UUID) throws {
        let now = clockForQueries.now()
        let today = currentDay()
        try storeForQueries.write { w in
            var b = try changeableBlock(id, today: today, w)
            if b.localDay < today { return try takeBack(b, now: now, w) }
            b.removedAt = now
            b.touchedAt = now
            b.updatedAt = now
            try w.save(b)
        }
    }

    // MARK: - Settings

    /// Settings › General › "Show the day timeline" (default on).
    public func timelineShown() throws -> Bool { try flag(Self.timelineShownKey) }
    public func setTimelineShown(_ on: Bool) throws { try setFlag(Self.timelineShownKey, on) }
    /// Settings › Notifications › Day timeline › "Block alerts": a block's start, and its
    /// "Done?" (default on).
    public func blockAlerts() throws -> Bool { try flag(Self.blockAlertsKey) }
    public func setBlockAlerts(_ on: Bool) throws { try setFlag(Self.blockAlertsKey, on) }

    private func flag(_ key: String) throws -> Bool {
        try storeForQueries.read { try $0.setting(key) != "false" }
    }

    private func setFlag(_ key: String, _ on: Bool) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { try $0.saveSetting(key, json: on ? "true" : "false", updatedAt: now) }
    }

    /// For each of today's blocks whose task (its step, for a step's block) still needs
    /// something: "Write intro · now until 10:30" at its start, and "Done with Write intro?"
    /// at its end (SPEC 2026-12-25). Only while the timeline shows is there a question (and an
    /// alert at the start of a set time's block), and none at the very end of the day, where
    /// it is over at once, nor for a goal's block that a +1 made ahead of its end will answer.
    func blockNotifications(_ r: any StoreReader, now: Date, today: LocalDay) throws -> [PlannedNotification] {
        guard try r.setting(Self.blockAlertsKey) != "false" else { return [] }
        let rows = Dictionary(uniqueKeysWithValues: try todayList(r, on: today).rows.map { ($0.id, $0) })
        let steps = try Self.taskSteps(r, taskIds: Array(rows.keys))
        let shown = try r.setting(Self.timelineShownKey) != "false", dayEnd = dayBounds(today).end
        var planned: [PlannedNotification] = [], taken: Set<UUID> = []
        // In the order they end, as they will be decided: one +1 answers one block.
        for b in try r.timeBlocks(from: today).sorted(by: Self.endsFirst)
        where b.localDay == today && b.removedAt == nil && b.decidedAt == nil {
            guard let row = rows[b.itemId] else { continue }
            let found = try outcome(b, item: row.item, taken: taken, r)
            if case .cover(let tick) = found { taken.insert(tick.id) }
            guard b.end > now, row.item.progress.target != nil ? !row.isGoalReached : !row.isDone else { continue }
            var title = row.item.title
            if let stepId = b.stepId {
                // A step's block: only while the step is open; titled as on the timeline.
                guard let step = steps[b.itemId]?.open.first(where: { $0.id == stepId }) else { continue }
                title = "\(row.item.title) - \(step.step.title)"
            }
            if b.start > now, shown || b.origin == .hand {
                planned.append(PlannedNotification(
                    id: NotificationPlanner.idPrefix + "block." + b.id.uuidString, fireAt: b.start,
                    content: .blockStarts(itemId: b.itemId, title: title, until: b.end)))
            }
            if shown, case .open = found, b.end < dayEnd {
                planned.append(PlannedNotification(
                    id: NotificationPlanner.idPrefix + "ask." + b.id.uuidString, fireAt: b.end,
                    content: .blockAsks(blockId: b.id, itemId: b.itemId, title: title,
                                        isGoal: row.item.progress.target != nil)))
            }
        }
        return try planned + plannedAlerts(r, now: now, today: today)
    }

    /// Blocks planned on a later day (SPEC "Other days", step 2) alert ahead, within the
    /// reminders' days, while their task waits for that day.
    private func plannedAlerts(_ r: any StoreReader, now: Date, today: LocalDay) throws -> [PlannedNotification] {
        let waiting = try waitingDays(r, today: today)
        guard !waiting.isEmpty else { return [] }
        let last = today.adding(days: NotificationPlanner.windowDays - 1)
        return try r.timeBlocks(from: today.adding(days: 1)).compactMap { b in
            guard b.localDay > today, b.localDay <= last, b.removedAt == nil, b.stepId == nil, b.start > now,
                  waiting[b.itemId] == b.localDay, let item = try r.item(id: b.itemId) else { return nil }
            return PlannedNotification(id: NotificationPlanner.idPrefix + "block." + b.id.uuidString, fireAt: b.start,
                                       content: .blockStarts(itemId: b.itemId, title: item.title, until: b.end))
        }
    }

    // MARK: - Helpers

    /// Today's live block, a later day's whose task waits for it, or an earlier day's
    /// recorded one (move, resize, remove).
    private func changeableBlock(_ id: UUID, today: LocalDay, _ r: any StoreReader) throws -> TimeBlock {
        if let b = try r.timeBlock(id: id), b.localDay > today { return try plannedBlock(id, today: today, r) }
        if let b = try r.timeBlock(id: id), b.localDay < today { return try recordedBlock(id, today: today, r) }
        return try liveBlock(id, today: today, r)
    }

    private func liveBlock(_ id: UUID, today: LocalDay, _ r: any StoreReader) throws -> TimeBlock {
        guard let b = try r.timeBlock(id: id), b.removedAt == nil, b.localDay == today else {
            throw ClewError.notAllowed
        }
        return b
    }

    /// A new start or length (a move, or either edge dragged): it asks again at its new end
    /// (at once, if that has passed). No tick changes with it (SPEC 2026-12-25).
    func change(_ block: TimeBlock, start: Date, minutes: Int, today: LocalDay, now: Date,
                        _ w: any StoreWriter) throws -> TimeBlock {
        let bounds = dayBounds(block.localDay)
        try Self.checkStart(start, bounds)
        try Self.checkLength(minutes, start: start, bounds)
        guard start != block.start || minutes != block.minutes else { return block }
        var b = block
        b.start = start
        b.minutes = minutes
        b.updatedAt = now
        // A recorded block is what was done that day (SPEC step 3): it keeps its tick, and
        // is read only once a goal's next round has closed over it.
        if let tick = try liveTick(ofRecorded: b, w) {
            guard !Self.roundClosed(over: tick, roundStart: try w.roundStarts(itemIds: [b.itemId])[b.itemId]) else {
                throw ClewError.notAllowed
            }
            try w.save(b)
            return b
        }
        b.decidedAt = nil
        b.tickId = nil
        b.stepTickId = nil
        b.askedAt = nil             // its task lives on the timeline again, until it asks
        b.touchedAt = now           // today's own now: Edit no longer moves a slot's block
        b.releasedAt = nil          // placed again: the same for a reached goal's
        try w.save(b)
        return try decideIfEnded(b, now: now, w)
    }

    private func decideIfEnded(_ b: TimeBlock, now: Date, _ w: any StoreWriter) throws -> TimeBlock {
        guard b.end <= now else { return b }
        _ = try decide(b, now: now, today: b.localDay, asks: try w.setting(Self.timelineShownKey) != "false", w)
        return try w.timeBlock(id: b.id) ?? b
    }

    /// A tick made before the goal's current round started belongs to a closed round.
    static func roundClosed(over tick: CheckIn?, roundStart: Date?) -> Bool {
        guard let tick, !tick.isVoided, let roundStart else { return false }
        return tick.at < roundStart
    }

    static func checkStart(_ start: Date, _ bounds: (start: Date, end: Date)) throws {
        let offset = start.timeIntervalSince(bounds.start)
        guard start >= bounds.start, start < bounds.end,
              offset.truncatingRemainder(dividingBy: TimeInterval(blockStepMinutes * 60)) == 0
        else { throw ClewError.notAllowed }
    }

    static func checkLength(_ minutes: Int, start: Date, _ bounds: (start: Date, end: Date)) throws {
        let room = Int(bounds.end.timeIntervalSince(start) / 60)
        guard minutes >= blockStepMinutes, minutes % blockStepMinutes == 0, minutes <= room else {
            throw ClewError.invalidMinutes(max: max(0, room))
        }
    }

    /// The quarter hour `minutes` after the day's start (where a dragged row is over the
    /// hours), kept inside the day.
    public static func quarterStart(minutesIn minutes: Double, day: TimelineDay) -> Date {
        let quarters = Int(day.end.timeIntervalSince(day.start) / 60) / blockStepMinutes
        let q = min(max(Int((minutes / Double(blockStepMinutes)).rounded(.down)), 0), quarters - 1)
        return day.start.addingTimeInterval(TimeInterval(q * blockStepMinutes * 60))
    }

    /// A drag on the timeline's empty space (SPEC 2026-11-19, as in Calendar): the
    /// quarter hour pressed is always in it; the other end follows the pointer to the
    /// nearest quarter hour, down or up. At least one quarter hour, inside the day.
    /// Minutes are counted from the day's start.
    public static func sweep(pressMinutes press: Double, pointerMinutes pointer: Double,
                             day: TimelineDay) -> (start: Date, minutes: Int) {
        let step = Double(blockStepMinutes)
        let quarters = Int(day.end.timeIntervalSince(day.start) / 60) / blockStepMinutes
        let anchor = min(max(Int((press / step).rounded(.down)), 0), quarters - 1)
        let reach = min(max(Int((pointer / step).rounded()), 0), quarters)
        let first: Int, last: Int
        if pointer >= press {
            (first, last) = (anchor, max(reach, anchor + 1))
        } else {
            (first, last) = (min(reach, anchor), anchor + 1)
        }
        return (day.start.addingTimeInterval(TimeInterval(first * blockStepMinutes * 60)),
                (last - first) * blockStepMinutes)
    }

    /// Where a dragged block starts when its top is `minutesIn` after the day's start (the
    /// pointer's place on the hours, less where the block was grabbed): the nearest
    /// quarter hour, kept so that the whole block fits in the day. Measured on the hours,
    /// not from how far the pointer moved, so it stays under the pointer while the
    /// timeline scrolls (user, 2026-11-10).
    public static func blockStart(minutesIn: Double, minutes: Int, day: TimelineDay) -> Date {
        let length = Int(day.end.timeIntervalSince(day.start) / 60)
        let offset = min(max(snapMinutes(minutesIn), 0), max(0, length - minutes))
        return day.start.addingTimeInterval(TimeInterval(offset * 60))
    }

    /// A drag of `minutes` as whole quarter hours, to the nearest one.
    public static func snapMinutes(_ minutes: Double) -> Int {
        Int((minutes / Double(blockStepMinutes)).rounded()) * blockStepMinutes
    }

    /// Columns for overlapping spans (sorted by start): each span takes the first column
    /// free at its start; a group of spans that overlap one another shares a count.
    public static func lanes(_ spans: [(start: Date, end: Date)]) -> [(lane: Int, lanes: Int)] {
        var result: [(lane: Int, lanes: Int)] = []
        var group: [Int] = []          // indexes in the current overlapping group
        var columnEnds: [Date] = []
        var groupEnd = Date.distantPast
        func closeGroup() {
            let count = columnEnds.count
            for i in group { result[i].lanes = count }
            group = []
            columnEnds = []
        }
        for (i, span) in spans.enumerated() {
            if span.start >= groupEnd { closeGroup() }
            let lane = columnEnds.firstIndex { $0 <= span.start } ?? columnEnds.count
            if lane == columnEnds.count { columnEnds.append(span.end) } else { columnEnds[lane] = span.end }
            result.append((lane, 0))
            group.append(i)
            groupEnd = max(groupEnd, span.end)
        }
        closeGroup()
        return result
    }
}

/// Edit's "On today's timeline" (SPEC 2026-11-18): what Save does with the task's block.
public enum TimelineEdit: Equatable, Sendable {
    case keep
    /// Place the task there, as dropping it on an hour does.
    case place(start: Date, minutes: Int)
    /// Take this block off the timeline, as Remove block does.
    case remove(UUID)

    /// `open` is the task's block of today that has not ended (what the row showed);
    /// `wanted` is the checked start and length, or nil when unchecked.
    public init(open: TimeBlock?, wanted: (start: Date, minutes: Int)?) {
        switch (open, wanted) {
        case (nil, nil): self = .keep
        case (let open?, nil): self = .remove(open.id)
        case (let open?, let w?) where open.start == w.start && open.minutes == w.minutes: self = .keep
        case (_, let w?): self = .place(start: w.start, minutes: w.minutes)
        }
    }
}

extension Clew {
    /// The task's block of today that has not ended: the one Edit shows and changes.
    public func openBlock(itemId: UUID) throws -> TimeBlock? {
        let now = clockForQueries.now()
        let today = currentDay()
        return try storeForQueries.read { r in
            try r.timeBlocks(from: today)
                .filter { $0.itemId == itemId && $0.stepId == nil && $0.localDay == today && $0.removedAt == nil
                          && $0.end > now }
                .min { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        }
    }
}
