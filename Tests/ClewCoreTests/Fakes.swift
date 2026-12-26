import ClewCore
import ClewDomain
import Foundation

final class TestClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ date: Date) { current = date }
    func now() -> Date { lock.withLock { current } }
    func set(_ date: Date) { lock.withLock { current = date } }
}

struct FixedZone: TimeZoneSource {
    let zone: TimeZone
    init(_ identifier: String) { zone = TimeZone(identifier: identifier)! }
    func current() -> TimeZone { zone }
}

/// An in-memory `ClewStore` with real transaction semantics: a write works on a
/// copy, which is committed only if the body returns. It enforces the same fact
/// rules as the SQLite triggers.
final class FakeStore: ClewStore, @unchecked Sendable {
    struct State {
        var items: [UUID: Item] = [:]
        var checkIns: [UUID: CheckIn] = [:]
        var plans: [UUID: Plan] = [:]
        var rounds: [UUID: GoalRound] = [:]
        var reminders: [UUID: Reminder] = [:]
        var settings: [String: SettingRecord] = [:]
        var laterReviews: [UUID: LaterReview] = [:]
        var watchProgress: [UUID: WatchProgress] = [:]
        var focusSessions: [UUID: FocusSession] = [:]
        var timeBlocks: [UUID: TimeBlock] = [:]
        var steps: [UUID: Step] = [:]
        var stepTicks: [UUID: StepTick] = [:]
        var quickNotes: [UUID: QuickNote] = [:]
        var dayRecords: [LocalDay: DayRecord] = [:]
        var dayReflections: [LocalDay: DayReflection] = [:]
        var dayDiaries: [LocalDay: DayDiary] = [:]
    }

    enum FactViolation: Error { case revoid, duplicate, missingItem, outOfRange }

    private let lock = NSRecursiveLock()
    private(set) var state = State()
    private var observers: [UUID: @Sendable () -> Void] = [:]

    func read<T>(_ body: (any StoreReader) throws -> T) throws -> T {
        try lock.withLock { try body(Access(state: state)) }
    }

    func write<T>(_ body: (any StoreWriter) throws -> T) throws -> T {
        let (result, callbacks) = try lock.withLock {
            let access = Access(state: state)
            let result = try body(access)
            state = access.state
            return (result, Array(observers.values))
        }
        callbacks.forEach { $0() }
        return result
    }

    func observeChanges(_ onChange: @escaping @Sendable () -> Void) -> any StoreObservation {
        let id = UUID()
        lock.withLock { observers[id] = onChange }
        return Token { [weak self] in self?.lock.withLock { _ = self?.observers.removeValue(forKey: id) } }
    }

    final class Token: StoreObservation, @unchecked Sendable {
        let onCancel: () -> Void
        init(_ onCancel: @escaping () -> Void) { self.onCancel = onCancel }
        func cancel() { onCancel() }
    }

    final class Access: StoreWriter {
        var state: State
        init(state: State) { self.state = state }

        func item(id: UUID) throws -> Item? { state.items[id] }
        func items(inStates states: Set<ItemState>) throws -> [Item] {
            state.items.values.filter { $0.deletedAt == nil && states.contains($0.state) }
        }
        func checkIn(id: UUID) throws -> CheckIn? { state.checkIns[id] }
        func checkIns(itemIds: [UUID], from: LocalDay) throws -> [CheckIn] {
            let ids = Set(itemIds)
            return state.checkIns.values
                .filter { ids.contains($0.itemId) && $0.localDay >= from && !$0.isVoided }
                .sorted { $0.at < $1.at }
        }
        func roundStarts(itemIds: [UUID]) throws -> [UUID: Date] {
            let ids = Set(itemIds)
            var result: [UUID: Date] = [:]
            for r in state.rounds.values where ids.contains(r.itemId) && r.voidedAt == nil {
                result[r.itemId] = max(result[r.itemId] ?? r.startedAt, r.startedAt)
            }
            return result
        }
        func progressAmounts(itemIds: [UUID]) throws -> [UUID: Int] {
            let starts = try roundStarts(itemIds: itemIds)
            let ids = Set(itemIds)
            var result: [UUID: Int] = [:]
            for c in state.checkIns.values where ids.contains(c.itemId) && !c.isVoided {
                if let start = starts[c.itemId], c.at < start { continue }
                result[c.itemId, default: 0] += c.amount
            }
            return result
        }
        func goalRounds(itemId: UUID) throws -> [GoalRound] {
            state.rounds.values.filter { $0.itemId == itemId }.sorted { $0.startedAt < $1.startedAt }
        }
        func insert(_ round: GoalRound) throws {
            guard state.rounds[round.id] == nil else { throw FactViolation.duplicate }
            guard state.items[round.itemId] != nil else { throw FactViolation.missingItem }
            state.rounds[round.id] = round
        }
        func plans(itemId: UUID) throws -> [Plan] {
            state.plans.values.filter { $0.itemId == itemId }.sorted { $0.at < $1.at }
        }
        func maxSortKey() throws -> Double? {
            (state.items.values.map(\.sortKey)
                + state.plans.values.filter { $0.voidedAt == nil }.compactMap(\.todaySortKey)).max()
        }
        func plans(on day: LocalDay) throws -> [Plan] {
            state.plans.values.filter { $0.localDay == day && $0.voidedAt == nil }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func plans(from day: LocalDay) throws -> [Plan] {
            state.plans.values.filter { $0.localDay >= day && $0.voidedAt == nil }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func doneByDay(through day: LocalDay) throws -> [LocalDay: Int] {
            let ticks = state.checkIns.values.filter { $0.localDay <= day }
                .compactMap { c in state.items[c.itemId].map { (checkIn: c, item: $0) } }
            return DoneCount.byDay(ticks)
        }
        func goals() throws -> [Item] { state.items.values.filter { $0.kind == .goal } }
        func activeDays(from: LocalDay) throws -> Set<LocalDay> {
            let standing = state.stepTicks.values.filter { t in
                t.voidedAt == nil && t.localDay >= from
                    && (t.finishedCheckInId.map { state.checkIns[$0]?.isVoided == false } ?? true)
            }
            return Set(state.checkIns.values.filter { $0.localDay >= from && $0.source != .addedLater }.map(\.localDay))
                .union(standing.map(\.localDay))
        }
        func allRecords() throws -> ExportRecords {
            ExportRecords(
                items: state.items.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) },
                checkIns: state.checkIns.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) },
                plans: state.plans.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) },
                goalRounds: state.rounds.values.sorted { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) },
                reminders: state.reminders.values.sorted { ($0.updatedAt, $0.id.uuidString) < ($1.updatedAt, $1.id.uuidString) },
                settings: state.settings.values.sorted { $0.key < $1.key },
                laterReviews: state.laterReviews.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) },
                watchProgress: state.watchProgress.values.sorted { $0.itemId.uuidString < $1.itemId.uuidString },
                focusSessions: state.focusSessions.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) },
                timeBlocks: state.timeBlocks.values.sorted { ($0.placedAt, $0.id.uuidString) < ($1.placedAt, $1.id.uuidString) },
                steps: state.steps.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) },
                stepTicks: state.stepTicks.values.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) },
                quickNotes: state.quickNotes.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) },
                dayRecords: state.dayRecords.values.sorted { $0.day < $1.day },
                dayReflections: state.dayReflections.values.sorted { $0.day < $1.day },
                dayDiaries: state.dayDiaries.values.sorted { $0.day < $1.day }
            )
        }
        func reminders() throws -> [Reminder] {
            state.reminders.values.filter { $0.deletedAt == nil }.sorted { $0.itemId.uuidString < $1.itemId.uuidString }
        }
        func setting(_ key: String) throws -> String? { state.settings[key]?.value }
        func laterReviews(itemIds: [UUID]) throws -> [LaterReview] {
            let ids = Set(itemIds)
            return state.laterReviews.values.filter { ids.contains($0.itemId) && $0.voidedAt == nil }.sorted { $0.at < $1.at }
        }
        func items(source: Source) throws -> [Item] {
            state.items.values.filter { $0.source == source }.sorted { $0.sortKey < $1.sortKey }
        }
        func watchProgress(itemIds: [UUID]) throws -> [UUID: WatchProgress] {
            state.watchProgress.filter { itemIds.contains($0.key) }
        }
        func focusSessions(itemIds: [UUID]) throws -> [FocusSession] {
            let ids = Set(itemIds)
            return state.focusSessions.values.filter { ids.contains($0.itemId) && $0.voidedAt == nil }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func checkIns(from: LocalDay, through: LocalDay) throws -> [CheckIn] {
            state.checkIns.values.filter { $0.localDay >= from && $0.localDay <= through && !$0.isVoided }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func focusSessions(from: LocalDay, through: LocalDay) throws -> [FocusSession] {
            state.focusSessions.values.filter { $0.localDay >= from && $0.localDay <= through && $0.voidedAt == nil }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func focusSession(id: UUID) throws -> FocusSession? { state.focusSessions[id] }
        func timeBlocks(from: LocalDay) throws -> [TimeBlock] {
            state.timeBlocks.values.filter { $0.localDay >= from }.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        }
        func pendingTimeBlocks() throws -> [TimeBlock] {
            state.timeBlocks.values.filter { $0.decidedAt == nil && $0.removedAt == nil }
                .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        }
        func timeBlock(id: UUID) throws -> TimeBlock? { state.timeBlocks[id] }
        func steps(taskIds: [UUID]) throws -> [Step] {
            let ids = Set(taskIds)
            return state.steps.values.filter { ids.contains($0.taskId) && $0.deletedAt == nil }
                .sorted { ($0.sortKey, $0.createdAt, $0.id.uuidString) < ($1.sortKey, $1.createdAt, $1.id.uuidString) }
        }
        func step(id: UUID) throws -> Step? { state.steps[id] }
        func stepTicks(taskIds: [UUID]) throws -> [StepTick] {
            let ids = Set(taskIds)
            return state.stepTicks.values.filter { ids.contains($0.taskId) && $0.voidedAt == nil }
                .sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        }
        func save(_ step: Step) throws {
            guard state.items[step.taskId] != nil else { throw FactViolation.missingItem }
            // As the trigger: a step keeps its task.
            if let old = state.steps[step.id], old.taskId != step.taskId || old.createdAt != step.createdAt {
                throw FactViolation.outOfRange
            }
            state.steps[step.id] = step
        }
        func insert(_ tick: StepTick) throws {
            guard state.stepTicks[tick.id] == nil else { throw FactViolation.duplicate }
            guard state.steps[tick.stepId] != nil, state.items[tick.taskId] != nil else { throw FactViolation.missingItem }
            // As the foreign key on finishedCheckInId.
            if let c = tick.finishedCheckInId, state.checkIns[c] == nil { throw FactViolation.missingItem }
            state.stepTicks[tick.id] = tick
        }
        func quickNotes() throws -> [QuickNote] {
            state.quickNotes.values.filter { $0.deletedAt == nil }
                .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        }
        func quickNotes(createdFrom from: Date, before: Date) throws -> [QuickNote] {
            try quickNotes().filter { $0.createdAt >= from && $0.createdAt < before }
        }
        func firstQuickNoteAt() throws -> Date? { try quickNotes().map(\.createdAt).min() }
        func quickNote(id: UUID) throws -> QuickNote? { state.quickNotes[id] }
        func deletedItems(since: Date) throws -> [Item] {
            state.items.values.filter { ($0.deletedAt ?? .distantPast) >= since && $0.deletedAt != nil }
        }
        func deletedSteps() throws -> [Step] {
            state.steps.values.filter { $0.deletedAt != nil && !$0.title.isEmpty && state.items[$0.taskId]?.deletedAt == nil }
        }
        func erase(items: [UUID], notes: [UUID], steps: [UUID], at: Date) throws {
            for id in steps {
                if let step = state.steps[id], !step.title.isEmpty {
                    for n in state.quickNotes.values where n.duringItemId == step.taskId && n.duringTitle?.hasSuffix(" - " + step.title) == true {
                        state.quickNotes[n.id] = QuickNote(
                            id: n.id, text: n.text, createdAt: n.createdAt, duringItemId: n.duringItemId,
                            duringTitle: state.items[step.taskId]?.title, doneAt: n.doneAt, taskId: n.taskId, madeTo: n.madeTo,
                            updatedAt: at, deletedAt: n.deletedAt)
                    }
                }
                state.steps[id]?.title = ""
                state.steps[id]?.updatedAt = at
            }
            for id in items {
                guard var item = state.items[id] else { continue }
                item.title = ""; item.note = nil; item.url = nil; item.externalRef = nil
                item.updatedAt = at
                state.items[id] = item
            }
            for var step in state.steps.values where items.contains(step.taskId) {
                step.title = ""; step.updatedAt = at
                state.steps[step.id] = step
            }
            for n in state.quickNotes.values where notes.contains(n.id) || n.duringItemId.map(items.contains) == true {
                state.quickNotes[n.id] = QuickNote(
                    id: n.id, text: notes.contains(n.id) ? "" : n.text, createdAt: n.createdAt, duringItemId: n.duringItemId,
                    duringTitle: nil, doneAt: n.doneAt, taskId: n.taskId, madeTo: n.madeTo, updatedAt: at, deletedAt: n.deletedAt)
            }
        }
        func deletedQuickNotes(since: Date) throws -> [QuickNote] {
            state.quickNotes.values.filter { ($0.deletedAt ?? .distantPast) >= since && $0.deletedAt != nil }
        }
        func dayRecords(from: LocalDay, through: LocalDay) throws -> [DayRecord] {
            state.dayRecords.values.filter { $0.day >= from && $0.day <= through }.sorted { $0.day < $1.day }
        }
        func firstRecordedDay(through: LocalDay) throws -> LocalDay? {
            state.dayRecords.values.filter { $0.day <= through && !$0.itemIds.isEmpty }.map(\.day).min()
        }
        func save(_ record: DayRecord) throws { state.dayRecords[record.day] = record }
        func dayReflections(from: LocalDay, through: LocalDay) throws -> [DayReflection] {
            state.dayReflections.values.filter { $0.day >= from && $0.day <= through }.sorted { $0.day < $1.day }
        }
        func firstReflectedDay(through: LocalDay) throws -> LocalDay? {
            state.dayReflections.values.filter { $0.day <= through && $0.level != nil }.map(\.day).min()
        }
        func firstAnsweredDay(through: LocalDay) throws -> LocalDay? {
            state.dayReflections.values.filter { $0.day <= through }.map(\.day).min()
        }
        func save(_ reflection: DayReflection) throws {
            if let level = reflection.level, !DayReflection.levels.contains(level) { throw FactViolation.outOfRange }
            state.dayReflections[reflection.day] = reflection
        }
        func dayDiaries(from: LocalDay, through: LocalDay) throws -> [DayDiary] {
            state.dayDiaries.values.filter { $0.day >= from && $0.day <= through }.sorted { $0.day < $1.day }
        }
        func save(_ diary: DayDiary) throws { state.dayDiaries[diary.day] = diary }
        func save(_ note: QuickNote) throws {
            // As the trigger: a note keeps when and during what it was written.
            if let old = state.quickNotes[note.id], old.createdAt != note.createdAt
                || old.duringItemId != note.duringItemId || old.duringTitle != note.duringTitle {
                throw FactViolation.outOfRange
            }
            state.quickNotes[note.id] = note
        }
        func voidStepTick(id: UUID, at: Date) throws {
            guard var t = state.stepTicks[id] else { return }
            guard t.voidedAt == nil else { throw FactViolation.revoid }
            t.voidedAt = at
            state.stepTicks[id] = t
        }
        func save(_ block: TimeBlock) throws {
            guard state.items[block.itemId] != nil else { throw FactViolation.missingItem }
            // As the table's CHECK: whole quarter hours, 15 minutes to a long (DST) day.
            guard (15...1500).contains(block.minutes), block.minutes % 15 == 0 else { throw FactViolation.outOfRange }
            // As the trigger: a block keeps its step.
            if let old = state.timeBlocks[block.id], old.stepId != block.stepId { throw FactViolation.outOfRange }
            state.timeBlocks[block.id] = block
        }
        func insert(_ session: FocusSession) throws {
            guard state.focusSessions[session.id] == nil else { throw FactViolation.duplicate }
            // As the table's CHECK (minutes BETWEEN 1 AND 720).
            guard (1...720).contains(session.minutes) else { throw FactViolation.outOfRange }
            guard state.items[session.itemId] != nil else { throw FactViolation.missingItem }
            state.focusSessions[session.id] = session
        }
        func voidFocusSession(id: UUID, at: Date) throws {
            guard var s = state.focusSessions[id] else { return }
            guard s.voidedAt == nil else { throw FactViolation.revoid }
            s.voidedAt = at
            state.focusSessions[id] = s
        }
        func save(_ progress: WatchProgress) throws {
            guard state.items[progress.itemId] != nil else { throw FactViolation.missingItem }
            if let old = state.watchProgress[progress.itemId], old.observedAt > progress.observedAt { return }
            state.watchProgress[progress.itemId] = progress
        }
        func voidLaterReview(id: UUID, at: Date) throws {
            guard var r = state.laterReviews[id] else { return }
            guard r.voidedAt == nil else { throw FactViolation.revoid }
            r.voidedAt = at
            state.laterReviews[id] = r
        }
        func insert(_ review: LaterReview) throws {
            guard state.laterReviews[review.id] == nil else { throw FactViolation.duplicate }
            guard state.items[review.itemId] != nil else { throw FactViolation.missingItem }
            state.laterReviews[review.id] = review
        }
        func save(_ reminder: Reminder) throws {
            guard state.items[reminder.itemId] != nil else { throw FactViolation.missingItem }
            if reminder.deletedAt == nil,
               state.reminders.values.contains(where: { $0.itemId == reminder.itemId && $0.deletedAt == nil && $0.id != reminder.id }) {
                throw FactViolation.duplicate
            }
            state.reminders[reminder.id] = reminder
        }
        func saveSetting(_ key: String, json: String, updatedAt: Date) throws {
            state.settings[key] = SettingRecord(key: key, value: json, updatedAt: updatedAt)
        }

        func insert(_ item: Item) throws {
            guard state.items[item.id] == nil else { throw FactViolation.duplicate }
            // Mirrors the unique (source, externalRef) index.
            if let ref = item.externalRef,
               state.items.values.contains(where: { $0.source == item.source && $0.externalRef == ref }) {
                throw FactViolation.duplicate
            }
            state.items[item.id] = item
        }
        func update(_ item: Item) throws {
            guard state.items[item.id] != nil else { throw FactViolation.missingItem }
            state.items[item.id] = item
        }
        func insert(_ checkIn: CheckIn) throws {
            guard state.checkIns[checkIn.id] == nil else { throw FactViolation.duplicate }
            guard state.items[checkIn.itemId] != nil else { throw FactViolation.missingItem }
            state.checkIns[checkIn.id] = checkIn
        }
        func rateCheckIn(id: UUID, rating: Int, at: Date) throws {
            guard var c = state.checkIns[id] else { return }
            c.rating = rating
            c.ratedAt = at
            state.checkIns[id] = c
        }
        func voidCheckIn(id: UUID, at: Date, reason: String) throws {
            guard var c = state.checkIns[id] else { return }
            guard c.voidedAt == nil else { throw FactViolation.revoid }
            c.voidedAt = at
            c.voidReason = reason
            state.checkIns[id] = c
        }
        func insert(_ plan: Plan) throws {
            guard state.plans[plan.id] == nil else { throw FactViolation.duplicate }
            state.plans[plan.id] = plan
        }
        func voidPlan(id: UUID, at: Date) throws {
            guard var p = state.plans[id] else { throw FactViolation.missingItem }
            guard p.voidedAt == nil else { throw FactViolation.revoid }
            p.voidedAt = at
            state.plans[id] = p
        }
    }
}


/// "Keep" and "Let go" as versions before 2026-11-15 recorded them (the commands are
/// gone; the facts stay in history and the import rules still read them).
func pastReview(_ store: any ClewStore, _ itemId: UUID, _ decision: LaterReview.Decision, at: Date,
                day: LocalDay = LocalDay(string: "2026-11-11")!) throws {
    try store.write { w in
        try w.insert(LaterReview(id: UUID(), itemId: itemId, decision: decision, at: at, localDay: day, source: .user))
        if decision == .letGo, var item = try w.item(id: itemId) {
            item.deletedAt = at
            item.updatedAt = at
            try w.update(item)
        }
    }
}
