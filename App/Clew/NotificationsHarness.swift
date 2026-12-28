#if DEBUG
import ClewCore
import ClewDomain
import ClewStore
import Foundation
import UserNotifications

/// Stands in for the system's notification center: no permission, nothing shown.
@MainActor
private final class FakeCenter: NotificationCenterPort {
    var waiting: [String: UNNotificationRequest] = [:]
    var listed: [String] = []
    /// What the listed ones were made of, for those that need it.
    var shown: [String: UNNotificationRequest] = [:]
    var refuses = false
    var allowed = true

    func start(delegate: any UNUserNotificationCenterDelegate, categories: Set<UNNotificationCategory>) {}
    func status() async -> UNAuthorizationStatus { allowed ? .authorized : .denied }
    func requestAuthorization() async -> Bool { true }
    func pending() async -> [String: String] { waiting.mapValues { $0.content.userInfo["fp"] as? String ?? "" } }
    func deliveredIds() async -> [String] { listed }
    func deliveredItems() async -> [String: String] {
        shown.filter { listed.contains($0.key) }.compactMapValues { $0.content.userInfo["itemId"] as? String }
    }
    func add(_ request: UNNotificationRequest) async throws {
        if refuses { throw CancellationError() }
        waiting[request.identifier] = request
    }
    func removePending(_ ids: [String]) { ids.forEach { waiting[$0] = nil } }
    func removeDelivered(_ ids: [String]) { listed.removeAll(where: ids.contains) }
}

extension Snapshot {
    /// `CLEW_NOTIFY_TEST=1`: the requests the adapter builds, asked when the system would
    /// fire them (`nextTriggerDate`) on both sides of the autumn clock change and after
    /// travel; and what it sets again after a flight. In-memory data and its own
    /// preferences; the real notification center is never touched.
    static func startNotifyTest() {
        Task { @MainActor in
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            final class Setting: Clock, TimeZoneSource, @unchecked Sendable {
                var date: Date
                var zone: TimeZone
                init(_ date: Date, _ zone: TimeZone) { self.date = date; self.zone = zone }
                func now() -> Date { date }
                func current() -> TimeZone { zone }
            }
            let suite = "clew-notify-test"
            AppModel.foldDefaults = UserDefaults(suiteName: suite)!
            AppModel.foldDefaults.removePersistentDomain(forName: suite)
            let ny = TimeZone(identifier: "America/New_York")!
            let chicago = TimeZone(identifier: "America/Chicago")!
            func fires(_ request: UNNotificationRequest?) -> Date? {
                (request?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            }
            do {
                // The next autumn change in New York, over an hour away: the hour before it
                // comes twice, and both must be ahead.
                var change = Date().addingTimeInterval(3_600)
                repeat { change = ny.nextDaylightSavingTimeTransition(after: change)! } while ny.isDaylightSavingTime(for: change)
                let first = change.addingTimeInterval(-1_800), second = change.addingTimeInterval(1_800)
                NSTimeZone.default = ny

                // 1. Every kind of moment at the second 1:30; the focus timer's from the real plan.
                let night = Setting(second.addingTimeInterval(-1_500), ny)
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: night, zones: night)
                try clew.closeCalendarPrompt()
                let task = try clew.addItem(NewItem(title: "Write", shape: .today)).id
                try clew.startFocus(itemId: task, minutes: 25)
                let focus = try clew.plannedNotifications().first { $0.id == "clew.focus" }
                report("a focus timer ending at the second 1:30 fires then",
                       focus?.fireAt == second && fires(focus.map(NotificationsAdapter.request(for:))) == second)
                let id = UUID()
                for (name, content) in [
                    ("a focus end", PlannedContent.focusEnded(itemId: id, title: "x")), ("a break's end", .breakEnded(itemId: id, title: "x")),
                    ("a block's start", .blockStarts(itemId: id, title: "x", until: second)),
                    ("Done with X?", .slotAsks(blockId: id, itemId: id, title: "x", isGoal: false)),
                ] {
                    let dates = [first, second].map {
                        fires(NotificationsAdapter.request(for: PlannedNotification(id: "clew.x", fireAt: $0, content: content, timing: .moment)))
                    }
                    report("\(name) fires at the right 1:30 of the two", dates == [first, second])
                }

                // 2. A reminder and the summaries keep their clock time, east and west; a
                // moment keeps its instant.
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = ny
                let morning = cal.date(bySettingHour: 8, minute: 0, second: 0, of: change.addingTimeInterval(10 * 86_400))!
                let mac = Setting(morning, ny)
                let day = Clew(store: try SQLiteStore.inMemory(), clock: mac, zones: mac)
                try day.closeCalendarPrompt()
                let item = try day.addItem(NewItem(title: "Stretch", shape: .habit(.daily))).id
                let nine = TimeOfDay(hour: 9, minute: 0)!
                try day.setReminder(itemId: item, time: nine)
                try day.setSummaries(SummarySettings(morningEnabled: true, morningTime: nine,
                                                     eveningEnabled: true, eveningTime: TimeOfDay(hour: 21, minute: 0)!))
                let today = day.currentDay()
                let ids = ["reminder.\(item.uuidString)", "morning", "evening"].map { "clew.\($0).\(today)" }
                let center = FakeCenter()
                /// A new adapter each time, as after a relaunch.
                @MainActor func look() async throws {
                    await NotificationsAdapter(center: center, now: { mac.date }, zone: { mac.zone }) { _ in }
                        .applyNow(try day.plannedNotifications())
                }
                try await look()
                let set = ids.compactMap { center.waiting[$0] }
                let hour: TimeInterval = 3_600
                func shifts(_ zone: TimeZone) -> [Date?] { NSTimeZone.default = zone; return set.map(fires) }
                let home = [morning + hour, morning + hour, morning + 13 * hour]
                report("9:00 and 21:00 where they were set", set.count == 3 && shifts(ny) == home)
                report("still 9:00 and 21:00 an hour west", shifts(chicago) == home.map { $0 + hour })
                report("and an hour east", shifts(TimeZone(identifier: "America/Halifax")!) == home.map { $0 - hour })
                let moment = NotificationsAdapter.request(for: PlannedNotification(id: "clew.x", fireAt: morning + hour,
                                                                                   content: .breakEnded(itemId: id, title: "x"), timing: .moment))
                NSTimeZone.default = chicago
                report("a moment doesn't move with the zone", fires(moment) == morning + hour)
                NSTimeZone.default = ny
                // The same two on a Mac set to the Buddhist calendar, and on any other.
                let reminder = try day.plannedNotifications().first { $0.id == ids[0] }
                let later = PlannedNotification(id: "clew.x", fireAt: second, content: .breakEnded(itemId: id, title: "x"), timing: .moment)
                @MainActor func when(_ planned: PlannedNotification?, _ calendar: Calendar.Identifier) -> DateComponents? {
                    planned.flatMap { NotificationsAdapter.request(for: $0, macCalendar: calendar).trigger as? UNCalendarNotificationTrigger }?.dateComponents
                }
                report("with the Mac on another calendar, a moment says it is Gregorian",
                       when(later, .buddhist)?.calendar?.identifier == .gregorian
                       && fires(NotificationsAdapter.request(for: later, macCalendar: .buddhist)) == second)
                report("and so does a clock time, still in the Mac's own zone",
                       when(reminder, .buddhist)?.calendar?.identifier == .gregorian && when(reminder, .buddhist)?.timeZone == nil
                       && when(reminder, .buddhist)?.calendar?.timeZone == .autoupdatingCurrent && when(reminder, .buddhist)?.hour == 9)
                report("with the usual one, neither names a calendar",
                       when(later, .gregorian) != nil && when(later, .gregorian)?.calendar == nil
                       && when(reminder, .gregorian) != nil && when(reminder, .gregorian)?.calendar == nil)

                // 3. A link added later brings Open to a reminder already waiting.
                let plain = center.waiting[ids[0]]?.content.categoryIdentifier
                _ = try day.editItem(id: item, ItemEdit(title: "Stretch", url: URL(string: "https://a.example"), schedule: .daily))
                try await look()
                report("a link added later brings the Open button",
                       plain == "clew.reminder" && center.waiting[ids[0]]?.content.categoryIdentifier == "clew.reminder.open")

                // 4. Flying west with 9:00 still ahead: it waits, untouched.
                mac.date = morning + hour / 2
                mac.zone = chicago
                let before = center.waiting
                try await look()
                report("travel alone replaces nothing", ids.allSatisfy { before[$0] != nil && center.waiting[$0] === before[$0] })
                mac.zone = ny
                try await look()                             // as every zone change does

                // 5. 9:00 comes in New York and both are shown; 8:30 in Chicago after it.
                mac.date = morning + hour + 60
                ids.prefix(2).forEach { center.waiting[$0] = nil }
                mac.zone = chicago
                try await look()
                report("9:00 shown at home isn't set again an hour west", ids.prefix(2).allSatisfy { center.waiting[$0] == nil })
                report("the evening one still waits", center.waiting[ids[2]] != nil)
                try await look()
                report("nor at the next look, after a relaunch", ids.prefix(2).allSatisfy { center.waiting[$0] == nil })
                try day.setReminder(itemId: item, time: TimeOfDay(hour: 9, minute: 30)!)
                try await look()
                report("a changed time sets it again", center.waiting[ids[0]] != nil && center.waiting[ids[1]] == nil)

                /// 8:00 at home with nothing set and nothing remembered, 9:00 chosen.
                @MainActor func startOver() throws {
                    center.waiting = [:]
                    center.listed = []
                    AppModel.foldDefaults.removePersistentDomain(forName: suite)
                    mac.zone = ny
                    mac.date = morning
                    try day.setReminder(itemId: item, time: nine)
                }

                // 6. One the system refused was never set, so its time passing is not a showing.
                try startOver()
                center.refuses = true
                try await look()
                center.refuses = false
                mac.date = morning + hour + 60
                mac.zone = chicago
                try await look()
                report("one that couldn't be set is set when it can be", center.waiting[ids[0]] != nil)

                // 7. Taken back before its time (ticked), then wanted again after it passed
                // at home: not shown yet, so it is set.
                try startOver()
                try await look()
                try day.checkIn(itemId: item)
                try await look()
                let gone = center.waiting[ids[0]] == nil
                try day.undoToday(itemId: item)
                mac.date = morning + hour + 60
                mac.zone = chicago
                try await look()
                report("one taken back by a tick is set again after Undo", gone && center.waiting[ids[0]] != nil)

                // 8. Found off at 8:30, still listed as waiting; 9:00 passes at home unseen; on
                // again an hour west.
                try startOver()
                try await look()
                center.allowed = false
                mac.date = morning + hour / 2
                try await look()
                mac.date = morning + hour + 60
                center.waiting = [:]
                center.allowed = true
                mac.zone = chicago
                try await look()
                report("one that passed while notifications were off is set", center.waiting[ids[0]] != nil)

                // 9. 9:00 shown at home and swiped away, then notifications off (nothing waits
                // any more) before Clew's next look; on again an hour west.
                try startOver()
                try await look()
                mac.date = morning + hour + 60
                center.allowed = false
                center.waiting = [:]
                try await look()
                center.allowed = true
                mac.zone = chicago
                try await look()
                report("9:00 shown before notifications went off isn't set again", ids.prefix(2).allSatisfy { center.waiting[$0] == nil })
                report("the evening one, still ahead then, is", center.waiting[ids[2]] != nil)

                // 10. 9:00 shown and left in Notification Center, then its time changed to
                // 15:00; notifications off (nothing waits any more) and on again, all at home.
                try startOver()
                try await look()
                mac.date = morning + hour + 600
                ids.prefix(2).forEach { center.waiting[$0] = nil }
                center.listed = Array(ids.prefix(2))
                try day.setReminder(itemId: item, time: TimeOfDay(hour: 15, minute: 0)!)
                try await look()
                let moved = center.waiting[ids[0]] != nil
                center.allowed = false
                center.waiting = [:]
                try await look()
                center.allowed = true
                try await look()
                report("a changed time is set again after off and on, though the old alert is still listed",
                       moved && center.waiting[ids[0]] != nil && center.waiting[ids[1]] == nil)

                // 11. Set at home, waiting in Chicago, then lost there before its 9:00.
                try startOver()
                try await look()
                mac.date = morning + hour / 2
                mac.zone = chicago
                try await look()
                mac.date = morning + hour + 60
                center.waiting = [:]
                try await look()
                report("one lost before its time where the Mac is now is set again", center.waiting[ids[0]] != nil)

                // 12. Listed in Notification Center: shown, though by the clock not due yet.
                center.waiting = [:]
                center.listed = [ids[0]]
                try await look()
                report("one Notification Center lists was shown", center.waiting[ids[0]] == nil && center.waiting[ids[1]] != nil)

                // 13. A block made longer: its text says until when.
                try startOver()
                func block(until: Date) -> [PlannedNotification] {
                    [PlannedNotification(id: "clew.block.x", fireAt: morning + hour,
                                         content: .blockStarts(itemId: item, title: "x", until: until), timing: .moment)]
                }
                let adapter = NotificationsAdapter(center: center, now: { mac.date }, zone: { mac.zone }) { _ in }
                await adapter.applyNow(block(until: morning + 2 * hour))
                let short = center.waiting["clew.block.x"]?.content.body
                await adapter.applyNow(block(until: morning + 3 * hour))
                let long = center.waiting["clew.block.x"]?.content.body
                report("a block made longer says so", short != nil && long != nil && long != short)

                // 14. Room for 64: one already shown doesn't take the last one's place.
                try startOver()
                let many = Clew(store: try SQLiteStore.inMemory(), clock: mac, zones: mac)
                try many.closeCalendarPrompt()
                for i in 0..<12 {
                    let habit = try many.addItem(NewItem(title: "Habit \(i)", shape: .habit(.daily))).id
                    try many.setReminder(itemId: habit, time: TimeOfDay(hour: i < 2 ? 9 : 10, minute: i)!)
                }
                await adapter.applyNow(try many.plannedNotifications())
                let all = center.waiting.count
                mac.date = morning + hour + 120
                for (id, request) in center.waiting where fires(request).map({ $0 <= mac.date }) == true { center.waiting[id] = nil }
                let shownAtHome = all - center.waiting.count
                await adapter.applyNow(try many.plannedNotifications())
                let atHome = Set(center.waiting.keys)
                mac.zone = chicago
                await adapter.applyNow(try many.plannedNotifications())
                report("64 at most, and those shown take no place",
                       all == 64 && shownAtHome == 2 && atHome.count == 64 && Set(center.waiting.keys) == atHome)
                try startOver()
                mac.date = morning + hour + 60

                // 15. Delete for good: alerts on screen that name the task go, others stay.
                // The focus one is another task's (GPT review: it went too).
                mac.zone = ny
                @MainActor func alert(_ id: String, _ content: PlannedContent) {
                    center.shown[id] = NotificationsAdapter.request(for: PlannedNotification(id: id, fireAt: second, content: content, timing: .moment))
                    center.listed.append(id)
                }
                center.listed = []
                alert(ids[0], .reminder(itemId: item, title: "Stretch", canOpen: false))
                alert("clew.break", .breakEnded(itemId: item, title: "Stretch"))
                alert("clew.focus", .focusEnded(itemId: UUID(), title: "Another"))
                alert(ids[2], .evening(done: 0, total: 1))
                // Two blocks of steps, and their alerts.
                let house = try day.addItem(NewItem(title: "Move house", shape: .today)).id
                let steps = try ["Call the landlord", "Pack"].map { try day.addStep(taskId: house, title: $0).id }
                let noon = try day.timeline().start.addingTimeInterval(8 * hour)
                let blocks = try steps.map { "clew.block.\(try day.placeStepOnTimeline(stepId: $0, start: noon).id.uuidString)" }
                for (block, step) in zip(blocks, ["Call the landlord", "Pack"]) {
                    alert(block, .blockStarts(itemId: house, title: "Move house - \(step)", until: second))
                }
                let model = AppModel(clew: day, notify: false)
                model.use(NotificationsAdapter(center: center) { _ in })
                model.boardDelete(item)
                guard let entry = model.trash()?.first(where: { $0.id == item }) else { return report("it is in Trash", false) }
                let failed = model.deleteForGood([entry])
                for _ in 0..<100 where center.listed.count > 4 { try await Task.sleep(for: .milliseconds(20)) }
                try await Task.sleep(for: .milliseconds(100))
                report("Delete for good takes down the alerts that name the task", failed == nil && center.listed == ["clew.focus", ids[2]] + blocks)
                try day.deleteStep(id: steps[0])
                let emptied = model.deleteForGood(model.wholeTrash()?.all ?? [])
                for _ in 0..<100 where center.listed.count > 3 { try await Task.sleep(for: .milliseconds(20)) }
                try await Task.sleep(for: .milliseconds(100))
                report("and the alert that names a step, not another step's", emptied == nil && center.listed == ["clew.focus", ids[2], blocks[1]])
                AppModel.foldDefaults.removePersistentDomain(forName: suite)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("FAIL ran without error:", error)
                exit(1)
            }
        }
    }
}
#endif
