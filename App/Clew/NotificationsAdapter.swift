import AppKit
import ClewCore
import ClewDomain
import Foundation
import UserNotifications

/// The part of the system's notification center the adapter uses, so the debug check
/// can stand in for it (no permission, nothing shown).
@MainActor
protocol NotificationCenterPort: AnyObject {
    func start(delegate: any UNUserNotificationCenterDelegate, categories: Set<UNNotificationCategory>)
    func status() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    /// Id → fingerprint of each pending request.
    func pending() async -> [String: String]
    func deliveredIds() async -> [String]
    /// The listed alerts that name a task: their ids, and the task's.
    func deliveredItems() async -> [String: String]
    func add(_ request: UNNotificationRequest) async throws
    func removePending(_ ids: [String])
    func removeDelivered(_ ids: [String])
}

@MainActor
final class SystemNotificationCenter: NotificationCenterPort {
    private let center = UNUserNotificationCenter.current()

    func start(delegate: any UNUserNotificationCenterDelegate, categories: Set<UNNotificationCategory>) {
        center.delegate = delegate
        center.setNotificationCategories(categories)
    }
    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }
    func pending() async -> [String: String] {
        Dictionary(await center.pendingNotificationRequests().map {
            ($0.identifier, $0.content.userInfo["fp"] as? String ?? "")
        }, uniquingKeysWith: { a, _ in a })
    }
    func deliveredIds() async -> [String] { await center.deliveredNotifications().map(\.request.identifier) }
    func deliveredItems() async -> [String: String] {
        Dictionary(await center.deliveredNotifications().compactMap { shown in
            (shown.request.content.userInfo["itemId"] as? String).map { (shown.request.identifier, $0) }
        }, uniquingKeysWith: { a, _ in a })
    }
    func add(_ request: UNNotificationRequest) async throws { try await center.add(request) }
    func removePending(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }
    func removeDelivered(_ ids: [String]) { center.removeDeliveredNotifications(withIdentifiers: ids) }
}

/// The reconciler's AppKit half (ARCHITECTURE §6). Core plans *what* should be pending;
/// this turns the plan into localized requests, diffs it against what is actually
/// pending, and changes only the difference. It schedules nothing on its own.
@MainActor
final class NotificationsAdapter: NSObject, UNUserNotificationCenterDelegate {
    /// `answer`: Done (or +1) on a slot block's "Done?", by block, so it never ticks a
    /// later day (SPEC 2026-11-10).
    /// `done` carries the notification's id: a reminder's Done ticks only on its own day.
    /// `clicked`: the notification itself, not a button (SPEC 2026-12-08).
    enum Action: Sendable { case done(UUID, notificationId: String), open(UUID), answer(UUID), clicked(notificationId: String) }

    private let center: any NotificationCenterPort
    private let now: () -> Date
    private let zone: () -> TimeZone
    private let onAction: @MainActor (Action) -> Void
    private var running: Task<Void, Never>?
    private var queued: [PlannedNotification]?

    init(center: any NotificationCenterPort = SystemNotificationCenter(), now: @escaping () -> Date = { Date() },
         zone: @escaping () -> TimeZone = { TimeZone.current }, onAction: @escaping @MainActor (Action) -> Void) {
        self.center = center
        self.now = now
        self.zone = zone
        self.onAction = onAction
        super.init()
        center.start(delegate: self, categories: Self.categories)
    }

    // MARK: Permission

    /// Asked only when the user first turns on a summary or a reminder.
    func requestPermission() async -> Bool {
        switch await center.status() {
        case .authorized, .provisional: return true
        case .notDetermined: return await center.requestAuthorization()
        default: return false
        }
    }

    func isDenied() async -> Bool {
        await center.status() == .denied
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Reconcile

    /// Runs one reconcile at a time; a plan that arrives meanwhile replaces any queued one.
    func reconcile(_ plan: [PlannedNotification]) {
        queued = plan
        guard running == nil else { return }
        running = Task { [weak self] in
            while let self, let next = self.queued {
                self.queued = nil
                await self.apply(next)
            }
            self?.running = nil
        }
    }

    /// Debug self-test hook: what `apply` changed last time.
    private(set) var lastChange: (removed: [String], added: [String]) = ([], [])

    func applyNow(_ plan: [PlannedNotification]) async { await apply(plan) }

    func pendingIds() async -> [String] {
        await center.pending().keys.sorted()
    }

    private func apply(_ plan: [PlannedNotification]) async {
        let status = await center.status()
        let isOn = status == .authorized || status == .provisional
        let remembered = Self.loadMemory()
        var memory = remembered
        let pending = await center.pending()
        let inCenter = Set(await center.deliveredIds())
        // A reminder or summary shown today is not set again when its time comes round
        // once more after a flight west (SPEC "Gentle reminders"). Also when notifications
        // are off by now: what was due counts as shown before the rest is forgotten. A
        // listing doesn't count then: what waited may be gone, and the alert listed may be
        // the one from before its time was changed (GPT and Opus review).
        memory.markShown(pending: Set(pending.keys), inCenter: isOn ? inCenter : [], now: now(), zone: zone())
        guard isOn else {
            memory.notificationsAreOff()
            if memory != remembered { Self.save(memory) }
            return
        }

        let wanted = Dictionary(NotificationPlanner.capped(plan.filter(memory.allows)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let desired = wanted.mapValues(Self.request(for:))
        let desiredPrints = desired.mapValues { $0.content.userInfo["fp"] as? String ?? "" }
        let (remove, add) = NotificationPlanner.diff(desired: desiredPrints, pending: pending)
        lastChange = (remove, add)
        if !remove.isEmpty {
            center.removePending(remove)
            remove.forEach { memory.takenBack($0) }
        }
        for id in add {
            guard let request = desired[id], let planned = wanted[id] else { continue }
            // One that couldn't be set is not remembered, so it is never taken for shown.
            if (try? await center.add(request)) != nil { memory.set(planned) }
        }
        for (id, planned) in wanted where !add.contains(id) { memory.set(planned) }
        if memory != remembered { Self.save(memory) }
    }

    private static let memoryKey = "wallClockNotifications"

    private static func loadMemory() -> WallClockMemory {
        AppModel.foldDefaults.data(forKey: memoryKey)
            .flatMap { try? JSONDecoder().decode(WallClockMemory.self, from: $0) } ?? WallClockMemory()
    }

    private static func save(_ memory: WallClockMemory) {
        AppModel.foldDefaults.set(try? JSONEncoder().encode(memory), forKey: memoryKey)
    }

    static func request(for planned: PlannedNotification) -> UNNotificationRequest {
        request(for: planned, macCalendar: Calendar.current.identifier)
    }

    static func request(for planned: PlannedNotification, macCalendar: Calendar.Identifier) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        var category = ""
        switch planned.content {
        case .morning(let total):
            content.title = String(localized: "\(total) today")
        case .evening(let done, let total):
            content.title = String(localized: "\(done)/\(total) done")
        case .eveningKindLine(let index):
            content.title = kindLines[index % kindLines.count]
        case .reminder(let itemId, let title, let canOpen):
            content.title = title
            content.sound = .default
            content.userInfo["itemId"] = itemId.uuidString
            category = Self.category(open: canOpen)
        case .focusEnded(let itemId, let title):
            content.title = String(localized: "Time's up: \(title)")
            content.body = String(localized: "Open Clew to tick it, add 5 minutes or take a break.")
            content.sound = .default
            content.userInfo["itemId"] = itemId.uuidString
        case .breakEnded(let itemId, let title):
            content.title = String(localized: "Break's over")
            content.body = String(localized: "Back to \(title) when you're ready.")
            content.sound = .default
            content.userInfo["itemId"] = itemId.uuidString
        case .slotAsks(let blockId, let itemId, let title, let isGoal):
            content.title = String(localized: "Done with \(title)?")
            content.sound = .default
            content.userInfo["itemId"] = itemId.uuidString
            content.userInfo["blockId"] = blockId.uuidString
            category = isGoal ? Self.askGoalCategory : Self.askCategory
        case .blockStarts(let itemId, let title, let until):
            // "Write intro · now until 10:30" (SPEC 2026-11-10); clicking it opens Clew.
            content.title = title
            content.body = String(localized: "Now until \(until.formatted(date: .omitted, time: .shortened))")
            content.sound = .default
            content.userInfo["itemId"] = itemId.uuidString
        }
        content.categoryIdentifier = category
        // Same trigger, text and buttons: nothing to change (the body too: a resized
        // block's "until" changes only there).
        content.userInfo["fp"] = planned.fingerprint(title: content.title, body: content.body, category: category)
        var when = planned.triggerComponents
        // Without a calendar the system reads them in the one the Mac is set to. In the
        // Buddhist one 2026 is long past, so nothing ever fired (Gemini review): there they
        // say that they are Gregorian. A clock time's zone still follows the Mac.
        if macCalendar != .gregorian {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = when.timeZone ?? .autoupdatingCurrent
            when.calendar = gregorian
        }
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        return UNNotificationRequest(identifier: planned.id, content: content, trigger: trigger)
    }

    /// Curated, rotating lines for an evening with no ticks (AGENT §6): never "0/6",
    /// never guilt, no model involved.
    static let kindLines: [String] = [
        String(localized: "Rest is part of the plan."),
        String(localized: "Tomorrow's list is ready when you are."),
        String(localized: "Quiet days count too."),
        String(localized: "Be gentle with yourself tonight."),
        String(localized: "A fresh start is waiting tomorrow."),
        String(localized: "Some days are for resting."),
    ]

    // MARK: Actions

    private static let doneAction = UNNotificationAction(identifier: "done", title: String(localized: "Done"))
    private static let openAction = UNNotificationAction(identifier: "open", title: String(localized: "Open"),
                                                         options: [.foreground])

    private static let askCategory = "clew.ask"
    private static let askGoalCategory = "clew.ask.goal"
    private static let plusOneAction = UNNotificationAction(identifier: "done", title: String(localized: "+1"))

    /// A slot block's question goes once it is answered or its day is over: delivered
    /// "Done?" notifications for blocks no longer asking are removed. So are reminders
    /// whose day is over (SPEC 2026-12-08); questions are left alone when which blocks
    /// are asking could not be read (`asking` nil).
    func withdrawStale(keeping asking: Set<UUID>?, today: LocalDay) async {
        let delivered = await center.deliveredIds()
        let stale = (asking.map { NotificationPlanner.staleQuestions(delivered: delivered, asking: $0) } ?? [])
            + NotificationPlanner.staleReminders(delivered: delivered, today: today)
        if !stale.isEmpty { center.removeDelivered(stale) }
    }

    /// The alerts still listed that name a task, or a step, deleted for good (SPEC "Trash"):
    /// asked with the task and, for a block's alert, the block.
    func withdraw(naming isErased: (_ item: UUID, _ block: UUID?) -> Bool) async {
        let ids = await center.deliveredItems().filter { id, item in
            UUID(uuidString: item).map { isErased($0, NotificationPlanner.block(id)) } == true
        }.map(\.key)
        if !ids.isEmpty { center.removeDelivered(ids) }
    }

    /// A reminder's buttons: Done, and Open for a link (the Later button is gone,
    /// SPEC 2026-11-15: moving tasks happens in the menu).
    private static func category(open: Bool) -> String {
        "clew.reminder\(open ? ".open" : "")"
    }

    private static var categories: Set<UNNotificationCategory> {
        var result = Set<UNNotificationCategory>()
        for open in [false, true] {
            var actions: [UNNotificationAction] = []
            if open { actions.append(openAction) }
            actions.append(doneAction)
            result.insert(UNNotificationCategory(identifier: category(open: open), actions: actions, intentIdentifiers: []))
        }
        result.insert(UNNotificationCategory(identifier: askCategory, actions: [doneAction], intentIdentifiers: []))
        result.insert(UNNotificationCategory(identifier: askGoalCategory, actions: [plusOneAction], intentIdentifiers: []))
        return result
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let actionId = response.actionIdentifier
        if actionId == UNNotificationDefaultActionIdentifier {
            let id = response.notification.request.identifier
            await MainActor.run { onAction(.clicked(notificationId: id)) }
            return
        }
        if actionId == "done", let raw = response.notification.request.content.userInfo["blockId"] as? String,
           let blockId = UUID(uuidString: raw) {
            await MainActor.run { onAction(.answer(blockId)) }
            return
        }
        guard let raw = response.notification.request.content.userInfo["itemId"] as? String,
              let itemId = UUID(uuidString: raw) else { return }
        let action: Action? = switch actionId {
        case "done": .done(itemId, notificationId: response.notification.request.identifier)
        // An old notification's "later" (before 2026-11-15) does nothing.
        case "open": .open(itemId)
        default: nil
        }
        guard let action else { return }
        await MainActor.run { onAction(action) }
    }

    /// Show the banner even while Clew's list is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
