import ClewCore
import ClewDomain
import Foundation
import Testing

private let ny = TimeZone(identifier: "America/New_York")!
private let chicago = TimeZone(identifier: "America/Chicago")!
private func at(_ h: Int, _ min: Int = 0, _ zone: TimeZone = ny, day: Int = 11, month: Int = 11, year: Int = 2026) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    return cal.date(from: DateComponents(year: year, month: month, day: day, hour: h, minute: min))!
}

/// A moment stays that moment; a wall-clock time stays that time (ARCHITECTURE §6).
@Suite struct NotificationTimingTests {
    let habit = Item(id: UUID(), kind: .habit, title: "Stretch", url: nil, schedule: .daily, progress: .none, state: .active,
                     plannedDay: nil, sortKey: 1, source: .user, createdAt: at(8, day: 1), updatedAt: at(8, day: 1))

    /// Today's reminder and summaries as planned at `now` in `zone`.
    private func plan(_ now: Date, _ zone: TimeZone, reminder hour: Int? = 9, todayOnly: Bool = false,
                      morning: Int? = nil, minute: Int = 0, title: String = "Stretch", others: Int = 0) -> [PlannedNotification] {
        var item = habit
        item.title = title
        let reminders = hour.map {
            [Reminder(id: UUID(), itemId: item.id, time: TimeOfDay(hour: $0, minute: minute)!,
                      day: todayOnly ? LocalDay(string: "2026-11-11") : nil, updatedAt: now)]
        } ?? []
        var summaries = SummarySettings.defaults
        if let morning { summaries.morningEnabled = true; summaries.morningTime = TimeOfDay(hour: morning, minute: minute)! }
        let more = (0..<others).map { _ in
            Item(id: UUID(), kind: .habit, title: "other", url: nil, schedule: .daily, progress: .none, state: .active,
                 plannedDay: nil, sortKey: 2, source: .user, createdAt: habit.createdAt, updatedAt: habit.createdAt)
        }
        return NotificationPlanner.plan(now: now, zone: zone, rolloverHour: 4, items: [item] + more, facts: [:],
                                        reminders: reminders, summaries: summaries)
            .filter { $0.id.hasSuffix("2026-11-11") }
    }

    private func moment(_ date: Date) -> PlannedNotification {
        PlannedNotification(id: "clew.focus", fireAt: date, content: .breakEnded(itemId: UUID(), title: "x"), timing: .moment)
    }

    /// The autumn clock change has two 1:30s an hour apart (New York, Nov 1, 2026).
    @Test func aMomentIsInUTCSoTheRepeatedHourIsTheRightOne() {
        let first = at(1, 30, day: 1), second = first.addingTimeInterval(3600)
        let a = moment(first).triggerComponents, b = moment(second).triggerComponents
        #expect(a.timeZone?.secondsFromGMT() == 0 && b.timeZone?.secondsFromGMT() == 0)
        #expect((a.year, a.month, a.day, a.hour, a.minute, a.second) == (2026, 11, 1, 5, 30, 0))
        #expect((b.year, b.month, b.day, b.hour, b.minute, b.second) == (2026, 11, 1, 6, 30, 0))
    }

    @Test func aReminderAndASummaryKeepTheirClockTimeAndNoZone() throws {
        let planned = plan(at(8), ny, morning: 10, minute: 45)
        #expect(planned.count == 2)
        for (p, hour) in zip(planned, [9, 10]) {
            let c = p.triggerComponents
            #expect(c.timeZone == nil && c.calendar == nil)
            #expect((c.year, c.month, c.day, c.hour, c.minute, c.second) == (2026, 11, 11, hour, 45, 0))
        }
    }

    @Test func theFingerprintChangesWithTheTriggerTheTextAndTheButtonsOnly() throws {
        func print(_ p: PlannedNotification, _ title: String = "t", _ body: String = "b", _ category: String = "c") -> String {
            p.fingerprint(title: title, body: body, category: category)
        }
        let a = try #require(plan(at(8), ny).first)
        #expect(print(a) == print(try #require(plan(at(8, 0, chicago), chicago).first)))   // travelled: the same request
        #expect(print(a) != print(try #require(plan(at(8), ny, reminder: 10).first)))
        #expect(print(a) != print(try #require(plan(at(8), ny, minute: 30).first)))
        #expect(print(a) != print(a, "T") && print(a) != print(a, "t", "B") && print(a) != print(a, "t", "b", "C"))
        // One second apart, and the same numbers under the other policy.
        #expect(print(moment(at(9))) != print(moment(at(9).addingTimeInterval(1))))
        let utcNine = plan(at(8, 0, TimeZone(secondsFromGMT: 0)!), TimeZone(secondsFromGMT: 0)!).first
        let nine = try #require(utcNine)
        #expect(print(nine) != print(moment(nine.fireAt)))
    }

    /// 2:30 doesn't exist in Denver on Mar 14, 2027; it does in Phoenix. The request
    /// keeps the time as chosen, so travel changes nothing in it.
    @Test func aTimeTheClockChangeSkipsIsKeptAsChosen() throws {
        func night(_ zone: TimeZone) throws -> PlannedNotification {
            let now = at(20, 0, zone, day: 13, month: 3, year: 2027)
            let reminder = Reminder(id: UUID(), itemId: habit.id, time: TimeOfDay(hour: 2, minute: 30)!, updatedAt: now)
            return try #require(NotificationPlanner.plan(now: now, zone: zone, rolloverHour: 4, items: [habit], facts: [:],
                                                         reminders: [reminder], summaries: .defaults).first)
        }
        let denver = TimeZone(identifier: "America/Denver")!, phoenix = TimeZone(identifier: "America/Phoenix")!
        let gap = try night(denver)
        #expect(gap.fireAt == at(3, 30, denver, day: 14, month: 3, year: 2027))
        #expect((gap.triggerComponents.day, gap.triggerComponents.hour, gap.triggerComponents.minute) == (14, 2, 30))
        #expect(gap.triggerComponents == (try night(phoenix)).triggerComponents)
    }

    // MARK: Shown once a day

    /// The memory after 9:00 was set in New York at 8:00.
    private func set(_ planned: [PlannedNotification]) -> WallClockMemory {
        var memory = WallClockMemory()
        planned.forEach { memory.set($0) }
        return memory
    }

    /// 9:00 shown in New York; at 8:30 in Chicago it is ahead again.
    @Test func aReminderShownIsNotSetAgainAfterFlyingWest() throws {
        var memory = set(plan(at(8), ny, morning: 9))
        let now = at(8, 30, chicago)
        let again = plan(now, chicago, morning: 9)
        #expect(again.count == 2 && again.allSatisfy(memory.allows))
        memory.markShown(pending: [], inCenter: [], now: now, zone: chicago)
        #expect(!again.contains(where: memory.allows))
        // Its title or the day's count changed: still shown.
        let reworded = plan(now, chicago, morning: 9, title: "Stretch more", others: 2)
        #expect(reworded.contains { $0.content == .morning(total: 3) } && !reworded.contains(where: memory.allows))
        // Its time or choice changed: set again (SPEC).
        #expect(plan(now, chicago, reminder: 10, morning: 11).filter(memory.allows).count == 2)
        #expect(plan(now, chicago, todayOnly: true).allSatisfy(memory.allows))
        // Kept through a relaunch.
        let stored = try JSONEncoder().encode(memory)
        let kept = try JSONDecoder().decode(WallClockMemory.self, from: stored)
        #expect(!String(decoding: stored, as: UTF8.self).contains("Stretch"))   // no text of the user's
        #expect(kept == memory && !again.contains(where: kept.allows))
    }

    @Test func oneStillPendingOrNotYetDueWasNotShown() throws {
        let nine = plan(at(8), ny)
        let id = try #require(nine.first?.id)
        var waiting = set(nine)
        waiting.markShown(pending: [id], inCenter: [], now: at(8, 30, chicago), zone: chicago)
        #expect(nine.allSatisfy(waiting.allows))
        // Gone before its time: lost (permission reset), so it is set again.
        var lost = set(nine)
        lost.markShown(pending: [], inCenter: [], now: at(8, 30), zone: ny)
        #expect(nine.allSatisfy(lost.allows))
        // Not set again before 9:00 passed in New York: still not shown.
        lost.markShown(pending: [], inCenter: [], now: at(8, 30, chicago), zone: chicago)
        #expect(nine.allSatisfy(lost.allows))
        // Listed in Notification Center: shown, whatever the clocks say.
        var listed = set(nine)
        listed.markShown(pending: [], inCenter: [id], now: at(8, 30), zone: ny)
        #expect(!nine.contains(where: listed.allows))
    }

    /// Found off before 9:00, which then passed in New York: never shown. One marked shown
    /// before that stays shown.
    @Test func whatPassedWhileNotificationsWereOffWasNotShown() {
        let nine = plan(at(8), ny), now = at(8, 45, chicago)
        var memory = set(nine)
        memory.notificationsAreOff()
        memory.markShown(pending: [], inCenter: [], now: now, zone: chicago)
        #expect(nine.allSatisfy(memory.allows))
        var shown = set(nine)
        shown.markShown(pending: [], inCenter: [], now: at(9, 1), zone: ny)
        shown.notificationsAreOff()
        #expect(!nine.contains(where: shown.allows))
    }

    /// Set in Chicago, shown at 9:00 in New York (8:00 in Chicago), then back west.
    @Test func oneShownAfterFlyingEastIsNotSetAgainBackWest() {
        let nine = plan(at(7, 0, chicago), chicago)
        var memory = set(nine)
        memory.markShown(pending: [], inCenter: [], now: at(9, 5), zone: ny)
        #expect(!plan(at(8, 10, chicago), chicago).contains(where: memory.allows))
    }

    @Test func oneTakenBackWasNotShown() throws {
        let nine = plan(at(8), ny)
        var memory = set(nine)
        memory.takenBack(try #require(nine.first?.id))
        memory.markShown(pending: [], inCenter: [], now: at(8, 30, chicago), zone: chicago)
        #expect(nine.allSatisfy(memory.allows))
    }

    @Test func momentsAreNotRemembered() {
        var memory = set([moment(at(9))])
        #expect(memory == WallClockMemory())
        memory.markShown(pending: [], inCenter: ["clew.focus"], now: at(10), zone: ny)
        #expect(memory.allows(moment(at(11))))
    }

    @Test func oldDaysAreForgottenAfterThreeDays() {
        let nine = plan(at(8), ny)
        var memory = set(nine)
        memory.markShown(pending: [], inCenter: [], now: at(8, 59, day: 14), zone: ny)
        #expect(!nine.contains(where: memory.allows))
        memory.markShown(pending: [], inCenter: [], now: at(9, 1, day: 14), zone: ny)
        #expect(memory == WallClockMemory())
    }
}
