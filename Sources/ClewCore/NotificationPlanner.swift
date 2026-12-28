import ClewDomain
import Foundation

/// What a planned notification says. Core decides *what*; the app turns it into
/// localized text, so this stays Foundation-only and testable on Linux.
public enum PlannedContent: Hashable, Sendable {
    /// Morning summary: "6 today".
    case morning(total: Int)
    /// Evening summary on a day with ticks: "5/6 done".
    case evening(done: Int, total: Int)
    /// Evening summary on a day with no ticks: one of the curated, kind lines
    /// (AGENT §6), never "0/6". Pre-scheduled for every future evening, so a static
    /// "0/6 done" can never fire (ARCHITECTURE §6).
    case eveningKindLine(index: Int)
    case reminder(itemId: UUID, title: String, canOpen: Bool)
    /// Focus time on a task is up (SPEC 2026-11-10).
    case focusEnded(itemId: UUID, title: String)
    /// The 5-minute break is over.
    case breakEnded(itemId: UUID, title: String)
    /// A task's time block on the day timeline starts (SPEC 2026-11-10).
    case blockStarts(itemId: UUID, title: String, until: Date)
    /// A slot block ended: "Done with Write intro?" with Done or +1 (SPEC 2026-11-10).
    case slotAsks(blockId: UUID, itemId: UUID, title: String, isGoal: Bool)
}

/// Where clicking a notification lands (SPEC 2026-12-08).
public enum NotificationClick: Equatable, Sendable {
    case list
    case item(UUID)
}

public struct PlannedNotification: Hashable, Sendable {
    /// Stable, so re-planning replaces instead of duplicating.
    public let id: String
    public let fireAt: Date
    public let content: PlannedContent
    public let timing: NotificationTiming

    public init(id: String, fireAt: Date, content: PlannedContent, timing: NotificationTiming) {
        self.id = id
        self.fireAt = fireAt
        self.content = content
        self.timing = timing
    }
}

/// The reconciler's pure half (ARCHITECTURE §6): the notifications that *should* be
/// pending for a rolling window of days, computed from reminders, due state and
/// summary settings. The app diffs this against what is actually pending.
public enum NotificationPlanner {
    public static let idPrefix = "clew."
    public static let windowDays = 7
    /// macOS keeps at most 64 pending notifications per app; the earliest win.
    public static let maxPending = 64
    /// Applied last, by the app: one already shown must not take the place of one to come.
    public static func capped(_ plan: [PlannedNotification]) -> [PlannedNotification] { Array(plan.prefix(maxPending)) }
    public static let kindLineCount = 6

    public static func plan(
        now: Date, zone: TimeZone, rolloverHour: Int, items: [Item], facts: [UUID: ItemFacts],
        reminders: [Reminder], summaries: SummarySettings, movedToday: [UUID: Double?] = [:],
        ahead: [Plan] = []
    ) -> [PlannedNotification] {
        let today = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        let remindersByItem = Dictionary(
            reminders.filter { $0.enabled && $0.deletedAt == nil }.map { ($0.itemId, $0) },
            uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b }
        )
        var planned: [PlannedNotification] = []
        for offset in 0..<windowDays {
            let day = today.adding(days: offset)
            // Moves to Today are for today only (SPEC 2026-11-15); a day for Later is a
            // plan booked ahead, so the days after today have theirs (SPEC 2026-11-17).
            let list = todayList(items: items, facts: facts, on: day,
                                 planned: offset == 0 ? movedToday : moved(ahead, on: day))
            func add(_ id: String, _ time: TimeOfDay, _ content: PlannedContent, choice: String = "") {
                let fireAt = day.instant(at: time, in: zone, rolloverHour: rolloverHour)
                guard fireAt > now else { return }
                let clock = WallClock(time, on: day.calendarDate(at: time, rolloverHour: rolloverHour), choice: "\(time.hour):\(time.minute)\(choice)")
                planned.append(PlannedNotification(id: "\(idPrefix)\(id).\(day)", fireAt: fireAt, content: content,
                                                   timing: .wallClock(clock)))
            }
            if list.total > 0 {
                if summaries.morningEnabled {
                    add("morning", summaries.morningTime, .morning(total: list.total))
                }
                if summaries.eveningEnabled {
                    let content: PlannedContent = list.done > 0
                        ? .evening(done: list.done, total: list.total)
                        : .eveningKindLine(index: kindLine(for: day))
                    add("evening", summaries.eveningTime, content)
                }
            }
            // A reminder fires on each day its item is in either list and not done yet
            // (SPEC 2026-11-15: Today or Goals & Later).
            for row in list.rows + list.goalsAndLater where row.state == .due {
                // Every day, or a one-day reminder on its own day only.
                guard let reminder = remindersByItem[row.id], reminder.fires(on: day) else { continue }
                // Waiting for its day: an every-day reminder is quiet until then; a
                // one-day reminder was asked for that day (SPEC 2026-11-17).
                if reminder.day == nil, row.item.state == .later, !list.moved.contains(row.id),
                   ahead.contains(where: { $0.itemId == row.id && $0.localDay > day && $0.voidedAt == nil }) { continue }
                let item = row.item
                add("reminder.\(item.id.uuidString)", reminder.time, .reminder(
                    itemId: item.id, title: item.title, canOpen: item.url != nil
                ), choice: reminder.day == nil ? " every day" : " today")
            }
        }
        return planned.sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
    }

    /// Items moved to Today for `day` among `plans` (live, oldest first): the earliest
    /// plan of each wins, as `Clew.moved` does.
    static func moved(_ plans: [Plan], on day: LocalDay) -> [UUID: Double?] {
        var keys: [UUID: Double?] = [:]
        for plan in plans where plan.localDay == day && plan.voidedAt == nil && keys[plan.itemId] == nil {
            keys[plan.itemId] = .some(plan.todaySortKey)
        }
        return keys
    }

    /// Delivered "Done?" questions to withdraw: those of slot blocks no longer asking
    /// (answered, or their day is over). Other notifications are never touched.
    public static func staleQuestions(delivered: [String], asking: Set<UUID>) -> [String] {
        let keep = Set(asking.map { idPrefix + "ask." + $0.uuidString })
        return delivered.filter { $0.hasPrefix(idPrefix + "ask.") && !keep.contains($0) }.sorted()
    }

    /// The day a reminder notification was for, from its id
    /// (`clew.reminder.<item>.<day>`); nil for any other notification.
    public static func reminderDay(_ id: String) -> LocalDay? {
        guard id.hasPrefix(idPrefix + "reminder."), let last = id.split(separator: ".").last else { return nil }
        return LocalDay(string: String(last))
    }

    /// The item a reminder notification is for, from its id; nil for any other.
    public static func reminderItem(_ id: String) -> UUID? {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, "\(parts[0])." == idPrefix, parts[1] == "reminder",
              LocalDay(string: String(parts[3])) != nil else { return nil }
        return UUID(uuidString: String(parts[2]))
    }

    /// The block an alert is for ("clew.block.<block>"), from its id; nil for any other.
    public static func block(_ id: String) -> UUID? {
        let prefix = idPrefix + "block."
        return id.hasPrefix(prefix) ? UUID(uuidString: String(id.dropFirst(prefix.count))) : nil
    }

    /// Delivered reminders whose day is over (SPEC 2026-12-08): withdrawn at the
    /// rollover, as a slot block's question is, so yesterday's Done can't tick today.
    public static func staleReminders(delivered: [String], today: LocalDay) -> [String] {
        delivered.filter { id in reminderDay(id).map { $0 < today } ?? false }.sorted()
    }

    /// Rotates through the kind lines so two evenings in a row never repeat.
    public static func kindLine(for day: LocalDay) -> Int {
        ((day.ordinal % kindLineCount) + kindLineCount) % kindLineCount
    }

    /// What to remove and add so that `pending` becomes `desired`. Each side maps a
    /// notification id to a fingerprint (`PlannedNotification.fingerprint`); ids outside
    /// Clew's prefix are never touched.
    public static func diff(desired: [String: String], pending: [String: String]) -> (remove: [String], add: [String]) {
        let ours = pending.filter { $0.key.hasPrefix(idPrefix) }
        let remove = ours.filter { desired[$0.key] != $0.value }.map(\.key).sorted()
        let add = desired.filter { ours[$0.key] != $0.value }.map(\.key).sorted()
        return (remove, add)
    }
}
