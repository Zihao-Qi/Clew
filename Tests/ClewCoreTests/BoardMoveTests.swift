import ClewCore
import ClewDomain
import Foundation
import Testing

/// 2026-11-`d` at `h:m` in New York (Clew's day rolls over at 4 a.m.).
private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
}
private func day(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 11, day: d)! }

/// SPEC "Board": Moving (step 5). Today is Tuesday Nov 10 unless a test says otherwise.
@Suite struct BoardMoveTests {
    let store = FakeStore()
    let clock = TestClock(at(10, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape = .today, priority: Bool = false) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape, priority: priority)).id
    }
    func place(_ id: UUID) throws -> TaskPlace? { try clew.taskPlaces().places[id] }
    func move(_ id: UUID, _ from: TaskPlace, _ to: TaskPlace) throws -> Bool {
        try clew.moveTask(itemId: id, from: from, to: to, today: day(10))
    }

    @Test func eachTaskThatCanHaveADayHasOnePlace() throws {
        let own = try add("call")
        let later = try add("read", .later)
        let waiting = try add("dentist", .later)
        try clew.setLaterDay(itemId: waiting, day: day(12))
        let habit = try add("walk", .habit(.daily))
        let goal = try add("pages", .goal(target: 10))
        let ticked = try add("post")
        _ = try clew.checkIn(itemId: ticked)
        let places = try clew.taskPlaces()
        #expect(places.today == day(10))
        #expect(places.places == [own: .today, later: .later, waiting: .day(day(12))])
        _ = (habit, goal)
    }

    @Test func aTaskMovesBetweenTodayDaysAndLater() throws {
        let id = try add("call")
        #expect(try move(id, .today, .day(day(12))))
        #expect(try place(id) == .day(day(12)) && clew.today().rows.allSatisfy { $0.id != id })
        #expect(try move(id, .day(day(12)), .day(day(14))))
        #expect(try place(id) == .day(day(14)) && clew.laterDay(itemId: id) == day(14))
        #expect(try move(id, .day(day(14)), .today))
        #expect(try place(id) == .today && clew.laterDay(itemId: id) == nil)   // its day dropped
        #expect(try move(id, .today, .later))
        #expect(try place(id) == .later)
        #expect(try move(id, .later, .today))
        #expect(try clew.today().rows.last?.id == id)                           // at Today's end
    }

    @Test func toItsOwnPlaceNothingHappensAndItsBlockThereStays() throws {
        let id = try add("call")
        let block = try clew.planOnDay(itemId: id, day: day(12), start: at(12, 9))
        #expect(try place(id) == .day(day(12)))
        #expect(try move(id, .day(day(12)), .day(day(12))) == false)
        #expect(store.state.timeBlocks[block.id]?.removedAt == nil)
        #expect(try place(id) == .day(day(12)))
    }

    @Test func aTaskNoLongerWhereTheBoardSawItIsRefusedAndStays() throws {
        let id = try add("call")
        try clew.setLaterDay(itemId: id, day: day(12))                         // moved elsewhere
        #expect(throws: ClewError.taskChanged) { try move(id, .today, .day(day(13))) }
        #expect(try place(id) == .day(day(12)))
        // Ticked since: no place, refused.
        let post = try add("post")
        _ = try clew.checkIn(itemId: post)
        #expect(throws: ClewError.taskChanged) { try move(post, .today, .later) }
        // Deleted since.
        let gone = try add("gone")
        try clew.deleteItem(itemId: gone)
        #expect(throws: ClewError.taskChanged) { try move(gone, .today, .later) }
        // Archived since.
        let paused = try add("paused")
        try clew.archive(itemId: paused)
        #expect(throws: ClewError.taskChanged) { try move(paused, .today, .later) }
        // A habit never has a place.
        let walk = try add("walk", .habit(.daily))
        #expect(throws: ClewError.taskChanged) { try move(walk, .today, .later) }
    }

    @Test func afterTheRolloverAMoveReadBeforeItIsRefused() throws {
        let id = try add("call")
        clock.set(at(11, 4, 1))                                                  // Wednesday now
        #expect(try place(id) == .today)                                         // still there
        #expect(throws: ClewError.taskChanged) { try move(id, .today, .day(day(13))) }
        #expect(try place(id) == .today)
        #expect(try clew.taskPlaces().today == day(11))
    }

    @Test func aDayMustBeAfterToday() throws {
        let id = try add("call")
        #expect(throws: ClewError.notAllowed) { try move(id, .today, .day(day(10))) }
        #expect(throws: ClewError.notAllowed) { try move(id, .today, .day(day(9))) }
        #expect(try place(id) == .today)
    }
}
