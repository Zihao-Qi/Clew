import ClewDomain
import Foundation

public enum ClewError: Error, Equatable, Sendable {
    case emptyTitle
    /// The other global shortcut already uses it (SPEC "Notes").
    case shortcutTaken
    case titleTooLong(max: Int)
    case invalidURL
    case invalidTarget
    case invalidSchedule
    /// A counted goal has reached its target: start a next round or raise it first.
    case goalReached
    /// A habit made up for a day it was already done (SPEC "Making up a missed day").
    case alreadyDone
    /// A goal made up past its round's target: only `left` remain (SPEC, same section).
    case onlyLeft(Int)
    case itemNotFound
    case checkInNotFound
    /// The command does not apply to this item in its current kind or state.
    case notAllowed
    /// A reminder for today at a time already past today (SPEC 2026-11-15).
    case reminderTimePassed
    /// An import batch is larger than any list the site offers.
    case tooManyEntries(max: Int)
    /// The user turned this imported list off in Settings.
    case listTurnedOff
    /// A focus timer is already running: stop it before starting another.
    case focusRunning
    /// Focus time added by hand must be 1 to `max` minutes.
    case invalidMinutes(max: Int)
    /// Already `max` unfinished priorities on Today (SPEC 2026-11-19).
    case tooManyPriorities(max: Int)
    /// A past tick recorded by a block on that day's timeline: past timelines stay read
    /// only (SPEC "Board", step 4).
    case tickedOnTimeline
    /// A task the Board saw in one place is no longer there (ticked, deleted, moved
    /// elsewhere), or the day rolled over first (SPEC "Board", step 5).
    case taskChanged
}

/// What the user chose in `+ add`. Each case is a valid shape, so invalid
/// kind/schedule combinations cannot be expressed.
public enum NewItemShape: Hashable, Sendable {
    /// A once-item for today.
    case today
    /// Into the Later pile: a `link` if it has a URL, otherwise a `once`.
    case later
    case habit(Schedule)
    /// A counted goal: it lives in Goals & Later and has no schedule (SPEC 2026-11-15).
    case goal(target: Int)
}

public struct NewItem: Hashable, Sendable {
    public var title: String
    public var titleOrigin: TitleOrigin
    /// At least this (the box knows its title began as a page's); the item's own title and
    /// link can raise it.
    public var fromWeb: FromWeb
    public var url: URL?
    public var shape: NewItemShape
    /// A habit's time slot on the day timeline (SPEC 2026-11-10; goals have none since
    /// 2026-11-15).
    public var slot: TimeSlot?
    /// A Later task's day (SPEC 2026-11-17, "A day for Later"); after today.
    public var laterDay: LocalDay?
    /// A priority (SPEC 2026-11-19): Today and Habit only.
    public var priority: Bool

    public init(title: String, titleOrigin: TitleOrigin = .typed, fromWeb: FromWeb = .no, url: URL? = nil, shape: NewItemShape,
                slot: TimeSlot? = nil, laterDay: LocalDay? = nil, priority: Bool = false) {
        self.title = title
        self.titleOrigin = titleOrigin
        self.fromWeb = fromWeb
        self.url = url
        self.shape = shape
        self.slot = slot
        self.laterDay = laterDay
        self.priority = priority
    }
}

/// What Edit does to a task's time slot: leave it, or set it (nil turns it off).
public enum SlotEdit: Hashable, Sendable {
    case keep
    case set(TimeSlot?)
}

/// The editable fields of an item, as a full replacement. `schedule` applies to
/// habits, `target` to goals (which have no schedule since 2026-11-15); both must be
/// nil otherwise.
public struct ItemEdit: Hashable, Sendable {
    public var title: String
    public var url: URL?
    public var schedule: Schedule?
    public var target: Int?
    /// Habits only (goals have none since 2026-11-15); `.keep` leaves the slot as it is.
    public var slot: SlotEdit
    /// Priority (SPEC 2026-11-19); nil leaves it as it is.
    public var priority: Bool?

    public init(title: String, url: URL?, schedule: Schedule? = nil, target: Int? = nil, slot: SlotEdit = .keep,
                priority: Bool? = nil) {
        self.title = title
        self.url = url
        self.schedule = schedule
        self.target = target
        self.slot = slot
        self.priority = priority
    }
}

/// The command and query layer (ARCHITECTURE §5). Every mutation is a named command
/// with validation, one transaction and an attributed `source`. Every client (UI,
/// notifications, later the Gateway) goes through here.
public final class Clew: Sendable {
    public static let maxTitleLength = 200
    public static let maxTarget = 100_000

    private let store: any ClewStore
    private let clock: any Clock
    var storeForQueries: any ClewStore { store }
    var clockForQueries: any Clock { clock }
    var zonesForQueries: any TimeZoneSource { zones }
    func newID() -> UUID { makeID() }
    private let zones: any TimeZoneSource
    private let makeID: @Sendable () -> UUID
    /// Day rollover hour (default 04:00, ARCHITECTURE §4.3).
    public let rolloverHour: Int

    public init(
        store: any ClewStore, clock: any Clock, zones: any TimeZoneSource,
        rolloverHour: Int = 4, makeID: @escaping @Sendable () -> UUID = { UUID() }
    ) {
        precondition((0...23).contains(rolloverHour))
        self.store = store
        self.clock = clock
        self.zones = zones
        self.rolloverHour = rolloverHour
        self.makeID = makeID
    }

    // MARK: - Time

    /// The time, from the clock Clew was given: the app reads it rather than the wall
    /// clock, so its checks can run at a time of their choosing.
    public func now() -> Date { clock.now() }

    public func currentDay() -> LocalDay {
        LocalDay(of: clock.now(), in: zones.current(), rolloverHour: rolloverHour)
    }

    public func nextRolloverInstant() -> Date {
        nextRollover(after: clock.now(), in: zones.current(), rolloverHour: rolloverHour)
    }

    // MARK: - Queries

    public func today() throws -> TodayList {
        let day = currentDay()
        return try store.read { try todayList($0, on: day) }
    }

    /// Today's list as `r` sees it, inside a read or a write. Goals reached by a time
    /// block's late tick stay on it (SPEC 2026-11-10).
    func todayList(_ r: any StoreReader, on day: LocalDay) throws -> TodayList {
        // Today and Goals & Later (SPEC 2026-11-15): Later items are listed too.
        let items = try r.items(inStates: [.active, .later]).filter { !Self.isCollectionItem($0) }
        let ids = items.map(\.id)
        let recent = Dictionary(grouping: try r.checkIns(itemIds: ids, from: day.weekStart), by: \.itemId)
        let progress = try r.progressAmounts(itemIds: ids)
        let rounds = try r.roundStarts(itemIds: ids)
        var facts: [UUID: ItemFacts] = [:]
        for id in ids {
            facts[id] = ItemFacts(recent: recent[id] ?? [], progressAmount: progress[id] ?? 0, roundStart: rounds[id])
        }
        let late = Set(try lateBlockTicks(r, today: day).map(\.block.itemId))
            .union(try reachedByMakingUp(r, items: items, progress: progress, rounds: rounds, today: day))
            .union(try reachedByEdit(r, items: items, progress: progress, rounds: rounds, today: day))
        var list = ClewDomain.todayList(items: items, facts: facts, on: day, keepReached: late,
                                        planned: try Self.moved(r, on: day))
        list.waiting = try Self.waitingDays(r, after: day, among: list.goalsAndLater)
        return list
    }

    /// Items moved to Today for `day`: the earliest live plan of each wins (SPEC
    /// 2026-11-15), with its Today sort key.
    static func moved(_ r: any StoreReader, on day: LocalDay) throws -> [UUID: Double?] {
        var keys: [UUID: Double?] = [:]
        for plan in try r.plans(on: day) where keys[plan.itemId] == nil { keys[plan.itemId] = .some(plan.todaySortKey) }
        return keys
    }

    /// One item by id, if it exists and is not deleted.
    public func item(id: UUID) throws -> Item? {
        try store.read { try $0.item(id: id) }.flatMap { $0.deletedAt == nil ? $0 : nil }
    }

    public func observeChanges(_ onChange: @escaping @Sendable () -> Void) -> any StoreObservation {
        store.observeChanges(onChange)
    }

    // MARK: - Commands

    @discardableResult
    public func addItem(_ new: NewItem, source: Source = .user) throws -> Item {
        let now = clock.now()
        let day = LocalDay(of: now, in: zones.current(), rolloverHour: rolloverHour)
        return try store.write { w in try insertNewItem(new, source: source, now: now, day: day, w) }
    }

    /// The item `addItem` makes, inside a write that may do more (the timeline's
    /// double-click places it in the same write).
    func insertNewItem(_ new: NewItem, source: Source, now: Date, day: LocalDay, _ w: any StoreWriter) throws -> Item {
        let title = try Self.validTitle(new.title)
        let url = try new.url.map(Self.validURL)

        let kind: ItemKind, schedule: Schedule, progress: ProgressSpec, state: ItemState, planned: LocalDay?
        switch new.shape {
        case .today:
            (kind, schedule, progress, state, planned) = (.once, .unscheduled, .none, .active, day)
        case .later:
            (kind, schedule, progress, state, planned) = (url == nil ? .once : .link, .unscheduled, .none, .later, nil)
        case .habit(let s):
            (kind, schedule, progress, state, planned) = (.habit, try Self.validSchedule(s), .none, .active, nil)
        case .goal(let target):
            (kind, schedule, progress, state, planned) =
                (.goal, .unscheduled, .counter(target: try Self.validTarget(target)), .active, nil)
        }

        // Only habits have a slot (goals lost theirs, SPEC 2026-11-15).
        guard new.slot == nil || kind == .habit else { throw ClewError.notAllowed }
        // A priority is for Today: a task added to Today, or a habit (SPEC 2026-11-19).
        if new.priority {
            guard state == .active, kind == .once || kind == .habit else { throw ClewError.notAllowed }
            try Self.checkPriorityRoom(try todayList(w, on: day))
        }
        // Only a Later task has a day, and it is after today (SPEC 2026-11-17).
        if let laterDay = new.laterDay {
            guard state == .later, laterDay > day else { throw ClewError.notAllowed }
        }
        var item = Item(
            id: makeID(), kind: kind, title: title, titleOrigin: new.titleOrigin, fromWeb: new.fromWeb, url: url,
            schedule: schedule, progress: progress,
            state: state, plannedDay: planned, sortKey: (try w.maxSortKey() ?? 0) + 1, source: source,
            slot: new.slot, priority: new.priority, createdAt: now, updatedAt: now
        )
        item.noticeWeb()
        try w.insert(item)
        if let laterDay = new.laterDay {
            try w.insert(Plan(id: makeID(), itemId: item.id, localDay: laterDay, at: now, source: source, todaySortKey: nil))
        }
        return item
    }

    @discardableResult
    public func editItem(id: UUID, _ edit: ItemEdit) throws -> Item {
        let title = try Self.validTitle(edit.title)
        let url = try edit.url.map(Self.validURL)
        let now = clock.now()
        return try store.write { w in
            guard var item = try w.item(id: id), item.deletedAt == nil else { throw ClewError.itemNotFound }
            var reach: Bool?   // a goal's total changed: whether that reaches it
            switch item.kind {
            case .once, .link:
                guard edit.schedule == nil, edit.target == nil else { throw ClewError.notAllowed }
                if case .set(let slot) = edit.slot, slot != nil { throw ClewError.notAllowed }
            case .habit:
                guard edit.target == nil, let s = edit.schedule else { throw ClewError.invalidSchedule }
                item.schedule = try Self.validSchedule(s)
            case .goal:
                // No schedule and no slot (SPEC 2026-11-15).
                guard edit.schedule == nil else { throw ClewError.notAllowed }
                if case .set(let slot) = edit.slot, slot != nil { throw ClewError.notAllowed }
                guard let t = edit.target else { throw ClewError.invalidTarget }
                let target = try Self.validTarget(t)
                // A total lowered to what is done reaches the goal: celebrated that day in
                // Goals & Later, like a tick reaching it (user, 2026-12-07). Only a
                // lowering: raising a total still reached is no new reach (GPT review).
                if let old = item.progress.target, target != old {
                    let done = try w.progressAmounts(itemIds: [id])[id] ?? 0
                    reach = target < old && target <= done
                }
                item.progress = .counter(target: target)
            }
            if title != item.title { item.titleOrigin = .typed }
            let oldLink = item.url
            item.title = title
            item.url = url
            item.noticeWeb(oldLink: oldLink)
            item.updatedAt = now
            if case .set(let slot) = edit.slot, slot != item.slot {
                item.slot = slot
                try slotChanged(item, now: now, w)
            }
            if let priority = edit.priority, priority != item.priority {
                if priority { try canMarkPriority(item, w) }
                item.priority = priority
            }
            // After the priority check, which looks for the goal on Today (GPT review).
            if let reach {
                let today = LocalDay(of: now, in: zones.current(), rolloverHour: rolloverHour)
                let round = try w.roundStarts(itemIds: [id])[id]
                try w.saveSetting(Self.reachedByEditKey(id),
                                  json: reach ? Self.reachedByEditJSON(today, round: round) : "null", updatedAt: now)
                if reach { try voidPlans(of: id, on: today, now: now, w) }
            }
            try w.update(item)
            return item
        }
    }

    /// Right-click › Priority (SPEC 2026-11-19): marks or unmarks a task. Marking is for
    /// a task on Today (or a habit, which keeps it every day it is there) while fewer
    /// than 3 priorities on Today are unfinished; unmarking always works.
    public func setPriority(itemId: UUID, _ on: Bool) throws {
        let now = clock.now()
        try store.write { w in
            guard var item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard item.priority != on else { return }
            if on { try canMarkPriority(item, w) }
            item.priority = on
            item.updatedAt = now
            try w.update(item)
        }
    }

    private func canMarkPriority(_ item: Item, _ w: any StoreWriter) throws {
        let current = try todayList(w, on: currentDay())
        let row = current.rows.first { $0.id == item.id }
        guard row != nil || (item.kind == .habit && item.state == .active) else { throw ClewError.notAllowed }
        // A task already done today adds nothing unfinished.
        if row?.isDone == true { return }
        try Self.checkPriorityRoom(current)
    }

    static func checkPriorityRoom(_ list: TodayList) throws {
        guard list.prioritiesOpen < TodayList.maxOpenPriorities else {
            throw ClewError.tooManyPriorities(max: TodayList.maxOpenPriorities)
        }
    }

    /// Today's rows are two groups, priorities first (SPEC 2026-11-19). A row placed
    /// into the other group lands at its own group's edge. `order`: Today's rows without
    /// the placed one; `priority`: the placed row's group. Neighbours not on Today are
    /// left as they are (placing refuses them).
    public static func groupNeighbours(after above: UUID?, before below: UUID?, in order: [UUID],
                                       priorities: Set<UUID>, priority: Bool) -> (after: UUID?, before: UUID?) {
        // A neighbour not on Today is passed on as it is, so placing refuses it.
        let a = above.map { order.firstIndex(of: $0) }, b = below.map { order.firstIndex(of: $0) }
        if a == .some(nil) || b == .some(nil) { return (above, below) }
        let gap: Int
        if let i = b ?? nil {
            gap = i
        } else if let i = a ?? nil {
            gap = i + 1
        } else {
            gap = order.count
        }
        let split = order.prefix { priorities.contains($0) }.count
        if priority {
            let g = min(gap, split)
            return (g > 0 ? order[g - 1] : nil, g < split ? order[g] : nil)
        }
        let g = max(gap, split)
        return (g > split ? order[g - 1] : nil, g < order.count ? order[g] : nil)
    }

    /// A reminder notification's Done (SPEC 2026-12-08): ticks only on the day the
    /// reminder was for. One left from an earlier day does nothing; it is withdrawn at
    /// the rollover, but may be tapped before Clew has run since.
    @discardableResult
    public func reminderDone(itemId: UUID, notificationId: String) throws -> CheckIn? {
        // One reading of the clock for the check and the tick: a rollover between two
        // would tick the next day.
        let now = clock.now()
        guard NotificationPlanner.reminderDay(notificationId)
                == LocalDay(of: now, in: zones.current(), rolloverHour: rolloverHour) else { return nil }
        return try checkIn(itemId: itemId, source: .notification, at: now)
    }

    /// Clicking a notification itself, not a button (SPEC 2026-12-08): today's reminder
    /// opens its item's details; any other notification, or a reminder whose day is over
    /// or whose item is gone, opens the list.
    public func clicked(notificationId: String) throws -> NotificationClick {
        guard let itemId = NotificationPlanner.reminderItem(notificationId),
              NotificationPlanner.reminderDay(notificationId) == currentDay(),
              try item(id: itemId) != nil
        else { return .list }
        return .item(itemId)
    }

    /// One click on `○`. Once-items and habits record at most one check-in per day,
    /// so a double click is harmless. A counted goal records `+1` every time until
    /// its target is reached; then the user chooses a next round or a higher target.
    @discardableResult
    public func checkIn(itemId: UUID, source: Source = .user) throws -> CheckIn {
        try checkIn(itemId: itemId, source: source, at: clock.now())
    }

    private func checkIn(itemId: UUID, source: Source, at now: Date) throws -> CheckIn {
        let zone = zones.current()
        let day = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        return try store.write { w in
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            // Today's items, Goals & Later's (SPEC 2026-11-15), and a collection's videos
            // and posts, ticked from its page.
            guard item.state == .active || item.state == .later || Self.isCollectionItem(item) else {
                throw ClewError.notAllowed
            }
            if let target = item.progress.target {
                if (try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0) >= target {
                    throw ClewError.goalReached
                }
            } else {
                if let existing = try w.checkIns(itemIds: [itemId], from: day).first(where: { $0.localDay == day }) {
                    return existing
                }
                if item.kind == .once || item.kind == .link,
                   (try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0) > 0 {
                    throw ClewError.notAllowed // already done on an earlier day
                }
            }
            let checkIn = CheckIn(
                id: makeID(), itemId: itemId, localDay: day, at: now, timeZoneId: zone.identifier,
                amount: 1, source: source
            )
            try w.insert(checkIn)
            return checkIn
        }
    }

    /// Undo: voids the most recent of today's check-ins for the item. For a goal that
    /// is one `+1` of the current round. Returns nil if there was nothing to undo today.
    @discardableResult
    public func undoToday(itemId: UUID) throws -> CheckIn? {
        let now = clock.now()
        let day = currentDay()
        return try store.write { w in
            // Only a live item's tick: one that left a collection (or was deleted) is
            // undone with "Not finished", never here (Gemini review 2026-11-10).
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { return nil }
            let roundStart = try w.roundStarts(itemIds: [itemId])[itemId]
            let todays = try w.checkIns(itemIds: [itemId], from: day)
                .filter { c in c.localDay == day && (roundStart.map { c.at >= $0 } ?? true) }
            guard let last = todays.max(by: { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }) else {
                return nil
            }
            try w.voidCheckIn(id: last.id, at: now, reason: "undo")
            return try w.checkIn(id: last.id)
        }
    }

    /// Voids one check-in. Voids are monotonic, so voiding an already voided
    /// check-in changes nothing.
    public func voidCheckIn(id: UUID, reason: String) throws {
        let now = clock.now()
        try store.write { w in
            guard let checkIn = try w.checkIn(id: id) else { throw ClewError.checkInNotFound }
            guard !checkIn.isVoided else { return }
            try w.voidCheckIn(id: id, at: now, reason: reason)
        }
    }

    /// Distractibility delay: an unfinished once-item or link goes back to Later.
    /// Habits and goals cannot; they are paused or archived instead.
    public func moveToLater(itemId: UUID) throws {
        let now = clock.now()
        let day = currentDay()
        try store.write { w in
            guard var item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            // An item moved to Today for today goes back (SPEC 2026-11-15).
            if item.state == .later, try todayList(w, on: day).moved.contains(itemId) {
                try voidPlans(of: itemId, on: day, now: now, w)
                try releaseBlocksLeftToday(today: day, now: now, w)
                return
            }
            guard item.kind == .once || item.kind == .link, item.state == .active,
                  (try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0) == 0
            else { throw ClewError.notAllowed }
            item.state = .later
            item.plannedDay = nil
            // Goals & Later's end, and off Today for today (an old pick's plan too).
            item.sortKey = (try w.maxSortKey() ?? 0) + 1
            item.updatedAt = now
            try w.update(item)
            try voidPlans(of: itemId, on: day, now: now, w)
            try releaseBlocksLeftToday(today: day, now: now, w)
        }
    }

    /// "Next round" after a counted goal reached its target: the bar starts again
    /// from zero with the same target. Earlier rounds stay in the history.
    @discardableResult
    public func startNextRound(itemId: UUID, source: Source = .user) throws -> GoalRound {
        let now = clock.now()
        let day = currentDay()
        return try store.write { w in
            guard let item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard item.state == .active, let target = item.progress.target,
                  (try w.progressAmounts(itemIds: [itemId])[itemId] ?? 0) >= target
            else { throw ClewError.notAllowed }
            let round = GoalRound(id: makeID(), itemId: itemId, startedAt: now, localDay: day, target: target,
                                  source: source)
            try w.insert(round)
            return round
        }
    }

    /// Manual order: puts the item between two neighbours (either may be nil at the
    /// ends of the list) by giving it a sort key between theirs. Only this item's row
    /// changes; nothing else is renumbered.
    public func moveItem(id: UUID, after above: UUID?, before below: UUID?) throws {
        let now = clock.now()
        try store.write { w in
            guard var item = try w.item(id: id), item.deletedAt == nil else { throw ClewError.itemNotFound }
            func key(_ neighbour: UUID?) throws -> Double? {
                guard let neighbour else { return nil }
                guard neighbour != id, let other = try w.item(id: neighbour), other.deletedAt == nil else {
                    throw ClewError.notAllowed
                }
                return other.sortKey
            }
            let low = try key(above), high = try key(below)
            switch (low, high) {
            case let (low?, high?):
                guard low < high else { throw ClewError.notAllowed }
                let middle = (low + high) / 2
                if low < middle, middle < high {
                    item.sortKey = middle
                } else {
                    // Out of floating-point room (about 50 moves into one gap): renumber
                    // every item 1, 2, 3… in its current order, then place this one.
                    try Self.renumber(w, now: now)
                    let fresh = try w.item(id: above!)!.sortKey
                    item.sortKey = fresh + 0.5
                }
            case let (low?, nil): item.sortKey = low + 1
            case let (nil, high?): item.sortKey = high - 1
            case (nil, nil): return
            }
            item.updatedAt = now
            try w.update(item)
        }
    }

    private static func renumber(_ w: any StoreWriter, now: Date) throws {
        // Only the active list: Later items get a fresh place when picked, and touching
        // their updatedAt would restart their "still want this?" 6 weeks.
        let all = try w.items(inStates: [.active]).filter { !Self.isCollectionItem($0) }
            .sorted { ($0.sortKey, $0.createdAt, $0.id.uuidString) < ($1.sortKey, $1.createdAt, $1.id.uuidString) }
        for (index, var other) in all.enumerated() where other.sortKey != Double(index + 1) {
            other.sortKey = Double(index + 1)
            other.updatedAt = now
            try w.update(other)
        }
    }

    /// Where a dragged row would land: the index of the row (in the list as it was when
    /// the drag began) under the pointer. Above the first row is 0, below the last is
    /// the last index. `spans` are each row's (minY, maxY), top to bottom.
    public static func dragSlot(pointerY: Double, spans: [(minY: Double, maxY: Double)]) -> Int? {
        guard let first = spans.first, let last = spans.last else { return nil }
        if pointerY < first.minY { return 0 }
        if pointerY >= last.maxY { return spans.count - 1 }
        return spans.firstIndex { $0.minY <= pointerY && pointerY < $0.maxY }
    }

    /// Keeps a dragged row inside the list: it may move up until its top meets the first
    /// row's top, and down until its bottom meets the last row's bottom (never over the
    /// footer).
    public static func clampDrag(translation: Double, row: (minY: Double, maxY: Double),
                                 list: (minY: Double, maxY: Double)) -> Double {
        min(max(translation, list.minY - row.minY), list.maxY - row.maxY)
    }

    /// How far row `index` slides while the row at `from` is dragged to slot `to`: the
    /// rows in between make room by the dragged row's height, the rest stay put.
    public static func dragShift(index: Int, from: Int, to: Int, draggedHeight: Double) -> Double {
        if from < to, index > from, index <= to { return -draggedHeight }
        if to < from, index >= to, index < from { return draggedHeight }
        return 0
    }

    /// Where a dragged row lands when dropped onto `target` in `order` (today's visible
    /// ids): it takes the target's place, so coming from above it goes after the target
    /// and from below it goes before. Nil when the drop changes nothing. `all` is the
    /// whole list when some rows are hidden (tasks on the day timeline): the neighbours
    /// come from it, so the new place never lands on a hidden row's (Gemini review).
    public static func dropNeighbours(dragged: UUID, onto target: UUID, in order: [UUID],
                                      within all: [UUID]? = nil) -> (after: UUID?, before: UUID?)? {
        guard dragged != target, let from = order.firstIndex(of: dragged),
              let to = order.firstIndex(of: target) else { return nil }
        let others = (all ?? order).filter { $0 != dragged }
        guard let t = others.firstIndex(of: target) else { return nil }
        return from < to
            ? (target, t + 1 < others.count ? others[t + 1] : nil)
            : (t > 0 ? others[t - 1] : nil, target)
    }

    /// Where a block dragged off the timeline lands in the list: the gap before the first
    /// row whose middle is below the pointer (0 = top, `spans.count` = the end).
    public static func insertSlot(pointerY: Double, spans: [(minY: Double, maxY: Double)]) -> Int {
        spans.filter { ($0.minY + $0.maxY) / 2 < pointerY }.count
    }

    /// How far row `index` slides to open the gap at `slot` for an incoming row.
    public static func insertShift(index: Int, slot: Int, height: Double) -> Double {
        index >= slot ? height : 0
    }

    /// The neighbours of the gap `slot` in the visible rows, taken from the whole list
    /// (rows hidden on the timeline included), so the new place is strictly between two
    /// existing ones. `item` itself is left out.
    public static func insertNeighbours(at slot: Int, in visible: [UUID], within all: [UUID],
                                        excluding item: UUID) -> (after: UUID?, before: UUID?) {
        let shown = visible.filter { $0 != item }
        let others = all.filter { $0 != item }
        guard !shown.isEmpty else { return (nil, nil) }
        if slot < shown.count, let t = others.firstIndex(of: shown[max(0, slot)]) {
            return (t > 0 ? others[t - 1] : nil, shown[max(0, slot)])
        }
        guard let t = others.firstIndex(of: shown[shown.count - 1]) else { return (nil, nil) }
        return (shown[shown.count - 1], t + 1 < others.count ? others[t + 1] : nil)
    }

    /// Delete: a tombstone (`deletedAt`), never a hard delete. The item disappears
    /// everywhere; its check-ins and plans stay in the history (ARCHITECTURE §8).
    public func deleteItem(itemId: UUID) throws {
        let now = clock.now()
        try store.write { w in
            guard var item = try w.item(id: itemId) else { throw ClewError.itemNotFound }
            guard item.deletedAt == nil else { return }
            item.deletedAt = now
            item.updatedAt = now
            try w.update(item)
            // Its blocks planned ahead go with it (Undo brings back those not passed). The
            // day of the same clock read (review: a second read could cross 4 a.m.).
            try removeBlocksAhead(of: itemId, after: LocalDay(of: now, in: zones.current(), rolloverHour: rolloverHour),
                                  now: now, w)
            // Its reminder goes with it, in the same transaction.
            if var reminder = try w.reminders().first(where: { $0.itemId == itemId }) {
                reminder.deletedAt = now
                reminder.updatedAt = now
                try w.save(reminder)
            }
        }
    }

    /// Undo of a delete (the Delete key's "Deleted · Undo", SPEC 2026-11-10): the item
    /// comes back with the reminder it had, and with today's blocks the delete took
    /// (*changed* 2026-12-01, user: it came back without them, in the list).
    public func undeleteItem(itemId: UUID) throws {
        let now = clock.now()
        let today = currentDay()
        try store.write { w in
            guard var item = try w.item(id: itemId) else { throw ClewError.itemNotFound }
            // Deleted for good: nothing is left to bring back.
            guard let deletedAt = item.deletedAt, !item.isErased else { throw ClewError.notAllowed }
            item.deletedAt = nil
            item.updatedAt = now
            try w.update(item)
            // Only the reminder the delete took (same instant), and only if none is live.
            let all = try w.allRecords().reminders.filter { $0.itemId == itemId }
            if !all.contains(where: { $0.deletedAt == nil }),
               var reminder = all.first(where: { $0.deletedAt == deletedAt }) {
                reminder.deletedAt = nil
                reminder.updatedAt = now
                try w.save(reminder)
            }
            try restoreBlocks(removedSince: deletedAt, today: today, now: now, w) { $0.itemId == itemId }
        }
    }

    public func archive(itemId: UUID) throws {
        let now = clock.now()
        try store.write { w in
            guard var item = try w.item(id: itemId), item.deletedAt == nil else { throw ClewError.itemNotFound }
            guard item.state != .archived else { return }
            item.state = .archived
            item.updatedAt = now
            try w.update(item)
            try removeBlocksAhead(of: itemId, after: LocalDay(of: now, in: zones.current(), rolloverHour: rolloverHour),
                                  now: now, w)
        }
    }

    // MARK: - Validation

    static func validTitle(_ raw: String) throws -> String {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ClewError.emptyTitle }
        guard title.count <= maxTitleLength else { throw ClewError.titleTooLong(max: maxTitleLength) }
        return title
    }

    /// Only web links: `↗` opens them in the browser, and nothing else should open.
    static func validURL(_ url: URL) throws -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { throw ClewError.invalidURL }
        return url
    }

    /// Goals whose total was lowered to what is done today, in this round: they keep
    /// their row and choices today, as one reached by a tick (user, 2026-12-07). The mark
    /// names its round (GPT review: another round, the clock moved back, is not it); any
    /// later change of the total clears it.
    func reachedByEdit(_ r: any StoreReader, items: [Item], progress: [UUID: Int], rounds: [UUID: Date],
                       today: LocalDay) throws -> Set<UUID> {
        var kept: Set<UUID> = []
        for item in items where item.kind == .goal {
            guard let target = item.progress.target, (progress[item.id] ?? 0) >= target,
                  let json = try r.setting(Self.reachedByEditKey(item.id)),
                  let mark = try? JSONDecoder().decode(ReachedByEdit.self, from: Data(json.utf8)),
                  mark.day == today.description,
                  mark.round == rounds[item.id]?.timeIntervalSince1970 else { continue }
            kept.insert(item.id)
        }
        return kept
    }
    private struct ReachedByEdit: Codable { let day: String; let round: Double? }
    static func reachedByEditKey(_ id: UUID) -> String { "goalReachedByEdit.\(id.uuidString)" }
    static func reachedByEditJSON(_ day: LocalDay, round: Date?) -> String {
        "{\"day\":\"\(day.description)\",\"round\":\(round.map { String($0.timeIntervalSince1970) } ?? "null")}"
    }

    static func validTarget(_ target: Int) throws -> Int {
        guard (1...maxTarget).contains(target) else { throw ClewError.invalidTarget }
        return target
    }

    static func validSchedule(_ schedule: Schedule) throws -> Schedule {
        switch schedule {
        case .daily: return schedule
        case .weekdays(let days): guard !days.isEmpty else { throw ClewError.invalidSchedule }
        case .timesPerWeek(let n): guard (1...7).contains(n) else { throw ClewError.invalidSchedule }
        case .unscheduled: throw ClewError.invalidSchedule
        }
        return schedule
    }
}
