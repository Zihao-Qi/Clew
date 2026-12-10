import ClewCore
import ClewDomain
import Foundation
import Testing

/// 2026-11-`d` at `h:m` in New York (Clew's day rolls over at 4 a.m.).
private func at(_ d: Int, _ h: Int, _ m: Int = 0, zone: String = "America/New_York") -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: zone)!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
}

private let tuesday = LocalDay(string: "2026-11-10")!
private let thursday = LocalDay(string: "2026-11-12")!
private let friday = LocalDay(string: "2026-11-13")!

final class MovingZone: TimeZoneSource, @unchecked Sendable {
    var zone = TimeZone(identifier: "America/New_York")!
    func current() -> TimeZone { zone }
}

/// SPEC "Other days", step 2 (user, 2026-12-09): a task planned on a later day.
@Suite struct PlanAheadTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    let zones = MovingZone()
    var clew: Clew { Clew(store: store, clock: clock, zones: zones) }

    private func task(_ title: String = "write") throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: .today)).id
    }
    private func block(_ id: UUID) -> TimeBlock { store.state.timeBlocks[id]! }
    private func shown(_ day: LocalDay) throws -> [UUID] { try clew.timeline(on: day).blocks.map(\.block.id) }
    private func alerts() throws -> [String] {
        try clew.plannedNotifications().map(\.id).filter { $0.contains("block.") }
    }

    @Test func aTaskPlacedOnALaterDayGetsThatDayAndOneBlockThere() throws {
        let id = try task()
        let today = try clew.placeOnTimeline(itemId: id, start: at(10, 10))
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        #expect(b.localDay == thursday && b.start == at(12, 9) && b.minutes == 30)
        // Its day, as Edit's "On a day": off Today into Goals & Later; today's block removed.
        let day = try clew.laterDay(itemId: id)
        #expect(day == thursday)
        #expect(try clew.today().rows.allSatisfy { $0.id != id })
        #expect(try clew.today().goalsAndLater.contains { $0.id == id })
        #expect(block(today.id).removedAt != nil)
        #expect(try shown(thursday) == [b.id] && (try clew.timeline().blocks.isEmpty))
        // Cut at the day's end; quarter hours only; never today or before.
        let late = try clew.planOnDay(itemId: try task("late"), day: thursday, start: at(13, 3, 45))
        #expect(late.minutes == 15)
        #expect(throws: ClewError.notAllowed) { try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9, 5)) }
        #expect(throws: ClewError.notAllowed) { try clew.planOnDay(itemId: id, day: tuesday, start: at(10, 11)) }
        // An earlier day, with a start inside it (review: the bounds alone refused it).
        let monday = tuesday.adding(days: -1)
        #expect(throws: ClewError.notAllowed) { try clew.planOnDay(itemId: id, day: monday, start: at(9, 11)) }
        #expect(throws: ClewError.notAllowed) { try clew.planOnDay(itemId: id, day: thursday, start: at(11, 9)) }
    }

    @Test func habitsGoalsAndTickedRowsAreRefused() throws {
        let habit = try clew.addItem(NewItem(title: "walk", shape: .habit(.daily))).id
        let goal = try clew.addItem(NewItem(title: "read", shape: .goal(target: 5))).id
        let ticked = try task("ticked")
        _ = try clew.checkIn(itemId: ticked)
        for id in [habit, goal, ticked] {
            #expect(throws: ClewError.notAllowed) { try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9)) }
        }
        #expect(store.state.timeBlocks.isEmpty)
    }

    @Test func placingAgainMovesThePlanAndKeepsItsLength() throws {
        let id = try task()
        let first = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        _ = try clew.resizeBlock(id: first.id, minutes: 60)
        let second = try clew.planOnDay(itemId: id, day: friday, start: at(13, 14))
        #expect(second.id != first.id && second.minutes == 60 && second.localDay == friday)
        #expect(block(first.id).removedAt != nil)
        #expect(try clew.laterDay(itemId: id) == friday)
        #expect(store.state.plans.values.filter { $0.itemId == id && $0.voidedAt == nil && $0.localDay > tuesday }.count == 1)
        #expect(try shown(thursday).isEmpty && (try shown(friday)) == [second.id])
    }

    @Test func itsBlockMovesResizesAndIsRemovedOnItsDayButAddsAndTicksNothing() throws {
        let id = try task()
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        #expect(try clew.moveBlock(id: b.id, start: at(12, 11)).start == at(12, 11))
        #expect(try clew.resizeBlock(id: b.id, minutes: 45).minutes == 45)
        #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: b.id, start: at(13, 11)) }   // another day
        #expect(throws: ClewError.notAllowed) { try clew.addBlock(after: b.id) }
        try clew.removeBlock(id: b.id)
        // Remove block keeps the day: it still waits, with no time.
        #expect(try block(b.id).removedAt != nil && (try clew.laterDay(itemId: id)) == thursday)
    }

    @Test func theDayDroppedOrChangedRemovesItsBlock() throws {
        let a = try task("a"), c = try task("c")
        let ab = try clew.planOnDay(itemId: a, day: thursday, start: at(12, 9))
        let cb = try clew.planOnDay(itemId: c, day: thursday, start: at(12, 10))
        try clew.moveToToday(itemId: a)
        try clew.setLaterDay(itemId: c, day: friday)
        #expect(block(ab.id).removedAt != nil && block(cb.id).removedAt != nil)
        #expect(try clew.laterDay(itemId: c) == friday && (try shown(friday)).isEmpty)
    }

    @Test func aTickWhileItWaitsHidesTheBlockAndItsAlertAndUndoShowsThem() throws {
        let id = try task(), other = try task("other")
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        let o = try clew.planOnDay(itemId: other, day: friday, start: at(13, 9))
        let alert = { (b: TimeBlock) in "\(NotificationPlanner.idPrefix)block.\(b.id.uuidString)" }
        #expect(try alerts().sorted() == [alert(b), alert(o)].sorted())
        _ = try clew.checkIn(itemId: id)
        #expect(try shown(thursday).isEmpty && (try alerts()) == [alert(o)])
        #expect(throws: ClewError.notAllowed) { try clew.moveBlock(id: b.id, start: at(12, 11)) }
        _ = try clew.undoToday(itemId: id)
        #expect(try shown(thursday) == [b.id] && (try alerts()).count == 2)
    }

    @Test func alertsArePlannedWithinTheRemindersDaysOnly() throws {
        let near = try clew.planOnDay(itemId: try task("near"), day: tuesday.adding(days: 6), start: at(16, 9))
        _ = try clew.planOnDay(itemId: try task("far"), day: tuesday.adding(days: 7), start: at(17, 9))
        let planned = try clew.plannedNotifications().filter { $0.id.contains("block.") }
        #expect(planned.map(\.id) == ["\(NotificationPlanner.idPrefix)block.\(near.id.uuidString)"])
        #expect(planned.first?.fireAt == at(16, 9))
    }

    @Test func draggedBackOntoTheListItDropsItsDay() throws {
        let up = try task("up"), down = try task("down")
        let ub = try clew.planOnDay(itemId: up, day: thursday, start: at(12, 9))
        let db = try clew.planOnDay(itemId: down, day: thursday, start: at(12, 10))
        try clew.putPlannedBack(blockId: ub.id, in: .today, after: nil, before: nil)
        try clew.putPlannedBack(blockId: db.id, in: .goalsAndLater, after: nil, before: nil)
        #expect(try clew.today().rows.contains { $0.id == up })
        #expect(try clew.today().goalsAndLater.first?.id == down)
        #expect(try clew.laterDay(itemId: up) == nil && (try clew.laterDay(itemId: down)) == nil)
        #expect(block(ub.id).removedAt != nil && block(db.id).removedAt != nil)
    }

    @Test func onItsDayTheBlockIsTodaysAndTicksAsAny() throws {
        let id = try task()
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        clock.set(at(12, 5))
        try clew.settleBlocks()
        try clew.settlePlans()
        #expect(try block(b.id).removedAt == nil && (try clew.timeline().blocks.map(\.block.id)) == [b.id])
        #expect(try clew.today().rows.contains { $0.id == id })
        clock.set(at(12, 9, 30))
        try clew.settleBlocks()
        #expect(try clew.today().rows.first { $0.id == id }?.isDone == true)
    }

    @Test func aDeleteTakesItsBlockAndUndoBringsItBackUnlessItsTimePassed() throws {
        let id = try task(), gone = try task("gone")
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        let g = try clew.planOnDay(itemId: gone, day: thursday, start: at(12, 10))
        try clew.deleteItem(itemId: id)
        try clew.deleteItem(itemId: gone)
        #expect(try block(b.id).removedAt != nil && (try shown(thursday)).isEmpty && (try alerts()).isEmpty)
        try clew.undeleteItem(itemId: id)
        #expect(try shown(thursday) == [b.id] && (try clew.laterDay(itemId: id)) == thursday)
        // Restored on Thursday after its block ended, before anything settled: it stays
        // removed and ticks nothing (review).
        clock.set(at(12, 11))
        try clew.undeleteItem(itemId: gone)
        try clew.settleBlocks()
        #expect(block(g.id).removedAt != nil && block(g.id).tickId == nil)
        #expect(store.state.checkIns.values.allSatisfy { $0.itemId != gone })
    }

    @Test func anArchiveTakesItsBlock() throws {
        let id = try task()
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        try clew.archive(itemId: id)
        #expect(block(b.id).removedAt != nil)
    }

    @Test func placedAgainOnTheSameDayItsBlockMoves() throws {
        let id = try task()
        let b = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 9))
        let again = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 11))
        #expect(again.id == b.id && again.start == at(12, 11) && block(b.id).removedAt == nil)
        #expect(store.state.plans.values.filter { $0.itemId == id }.count == 1)
    }

    @Test func aNewTaskOnALaterDayWaitsInGoalsAndLater() throws {
        let made = try clew.addOnDay(title: "call", day: thursday, start: at(12, 14), minutes: 45)
        #expect(made.item.state == .later && made.block.minutes == 45 && made.block.localDay == thursday)
        #expect(try clew.today().goalsAndLater.last?.id == made.item.id)
        #expect(try clew.laterDay(itemId: made.item.id) == thursday)
        #expect(throws: ClewError.notAllowed) { try clew.addOnDay(title: "x", day: tuesday, start: at(10, 14)) }
    }

    @Test func aZoneChangeThatPutsItOutsideItsDayRemovesItAndKeepsTheDay() throws {
        let id = try task(), kept = try task("kept")
        let early = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 5))
        let fine = try clew.planOnDay(itemId: kept, day: thursday, start: at(12, 14))
        zones.zone = TimeZone(identifier: "America/Los_Angeles")!   // 5:00 in New York is 2:00 there
        try clew.settleBlocks()
        #expect(try block(early.id).removedAt != nil && (try clew.laterDay(itemId: id)) == thursday)
        #expect(block(fine.id).removedAt == nil)
    }

    @Test func aZoneChangeFirstSeenOnTheDayRemovesItBeforeItTicks() throws {
        let id = try task()
        let early = try clew.planOnDay(itemId: id, day: thursday, start: at(12, 5))
        zones.zone = TimeZone(identifier: "America/Los_Angeles")!
        clock.set(at(12, 9, zone: "America/Los_Angeles"))   // Thursday, after its 2:00 end there
        try clew.settleBlocks()
        try clew.settlePlans()
        #expect(block(early.id).removedAt != nil && block(early.id).tickId == nil)
        // A block placed on its own day is left alone.
        // Thursday's last half hour in Los Angeles is Friday 6:30 in New York: outside
        // Thursday there, but placed on Thursday itself.
        let own = try clew.placeOnTimeline(itemId: try task("own"), start: at(13, 3, 30, zone: "America/Los_Angeles"))
        zones.zone = TimeZone(identifier: "America/New_York")!
        try clew.settleBlocks()
        #expect(block(own.id).removedAt == nil)
    }
}
