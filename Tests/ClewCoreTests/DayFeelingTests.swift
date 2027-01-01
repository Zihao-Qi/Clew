import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
}
private func day(_ d: Int) -> LocalDay { LocalDay(year: 2026, month: 12, day: d)! }

/// SPEC "How did today feel?" (2026-12-13). Items are made Monday Dec 14, 09:00.
@Suite struct DayFeelingTests {
    let store = FakeStore()
    let clock = TestClock(at(14, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    func add(_ title: String, _ shape: NewItemShape = .today, priority: Bool = false, source: Source = .user) throws -> UUID {
        try clew.addItem(NewItem(title: title, shape: shape, priority: priority), source: source).id
    }
    func feeling() throws -> FeelingToday { try clew.feelingToday(list: try clew.today()) }
    func stored(_ d: LocalDay) -> DayReflection? { store.state.dayReflections[d] }
    func invite(opened: Bool = false) throws -> Bool {
        try clew.lookBackInviteShows(try feeling(), opened: opened, at: clock.now())
    }

    @Test func aLevelIsTodaysAndCanBeChangedAndClearedKeepingTheBest() throws {
        let walk = try add("walk")
        try clew.checkIn(itemId: walk)
        #expect(try clew.setFeeling(4, on: day(14)))
        #expect(stored(day(14))?.level == 4)
        #expect(try clew.setBest(walk, on: day(14)))
        #expect(try feeling().best == walk)
        try clew.setFeeling(2, on: day(14))
        #expect(try feeling().level == 2 && feeling().best == walk)          // changing keeps the best
        try clew.setFeeling(nil, on: day(14))
        #expect(stored(day(14)) == DayReflection(day: day(14), level: nil, bestItemId: walk, updatedAt: at(14, 9)))
        #expect(try feeling().best == nil)                                     // hidden without a level…
        try clew.setFeeling(5, on: day(14))
        #expect(try feeling().best == walk)                                    // … and back with one
        #expect(throws: ClewError.notAllowed) { try clew.setFeeling(6, on: day(14)) }
        // The same face again writes nothing new.
        clock.set(at(14, 10))
        try clew.setFeeling(5, on: day(14))
        #expect(stored(day(14))?.updatedAt == at(14, 9))
        // A cleared level takes no best.
        let read = try add("read")
        try clew.checkIn(itemId: read)
        try clew.setFeeling(nil, on: day(14))
        #expect(try !clew.setBest(read, on: day(14)))
        #expect(stored(day(14))?.bestItemId == walk)
    }

    @Test func onlyTodayIsAnswered() throws {
        // A panel opened before the rollover writes nothing after it.
        #expect(try clew.setFeeling(3, on: day(14)))
        clock.set(at(15, 4, 1))
        #expect(try !clew.setFeeling(5, on: day(14)))
        #expect(stored(day(14))?.level == 3 && stored(day(15)) == nil)
        // An earlier day cannot be given one.
        #expect(try !clew.setFeeling(5, on: day(13)))
        // Past midnight, before 4 a.m., it is still the 14th's.
        clock.set(at(15, 2))
        #expect(try clew.setFeeling(1, on: day(14)))
        #expect(stored(day(14))?.level == 1)
        // Nor a best after the day ended.
        let walk = try add("walk")
        try clew.checkIn(itemId: walk)
        clock.set(at(15, 5))
        #expect(try !clew.setBest(walk, on: day(14)))
        #expect(stored(day(14))?.bestItemId == nil)
    }

    @Test func aDaySeenAfterwardIsFrozenWhenTheClockGoesBack() throws {
        // A best too: a level given, then a later day seen.
        let walk = try add("walk")
        try clew.checkIn(itemId: walk)
        try clew.setFeeling(3, on: day(14))
        clock.set(at(16, 9))
        try clew.recordDay(try clew.today())
        clock.set(at(14, 10))
        #expect(try !clew.setBest(walk, on: day(14)))
        #expect(stored(day(14))?.bestItemId == nil)
        try store.write { try $0.save(DayReflection(day: day(14), level: nil, bestItemId: nil, updatedAt: at(14, 9))) }
        clock.set(at(16, 9))
        try clew.recordDay(try clew.today())
        clock.set(at(14, 9))
        #expect(try !feeling().canAnswer)
        #expect(try !clew.setFeeling(3, on: day(14)))
        #expect(stored(day(14))?.level == nil)
    }

    // The diary (SPEC "A few words", *user* 2026-12-15).
    @Test func aDiaryIsTodaysNeedsNoLevelAndIsNoAnswer() throws {
        let walk = try add("walk")
        try clew.checkIn(itemId: walk)
        #expect(try clew.setDiary("Rain, then sun.\nA long walk.", on: day(14)))
        #expect(store.state.dayDiaries[day(14)] == DayDiary(day: day(14), text: "Rain, then sun.\nA long walk.", updatedAt: at(14, 9)))
        #expect(try feeling().diary == "Rain, then sun.\nA long walk.")
        // Not an answer: no level row, and no evening dot opted into.
        #expect(try stored(day(14)) == nil && feeling().level == nil)
        clock.set(at(14, 21, 30))
        #expect(try !invite())
        // The same text again writes nothing new; a change replaces it.
        #expect(try clew.setDiary("Rain, then sun.\nA long walk.", on: day(14)))
        #expect(store.state.dayDiaries[day(14)]?.updatedAt == at(14, 9))
        #expect(try clew.setDiary("Sun.", on: day(14)))
        #expect(store.state.dayDiaries[day(14)] == DayDiary(day: day(14), text: "Sun.", updatedAt: at(14, 21, 30)))
        // Emptied, it stays a row with no text.
        #expect(try clew.setDiary("", on: day(14)))
        #expect(store.state.dayDiaries[day(14)]?.text == "")
        // Emptying what was never written writes nothing.
        clock.set(at(15, 9))
        #expect(try clew.setDiary("", on: day(15)))
        #expect(store.state.dayDiaries[day(15)] == nil)
        // At most 1,000 characters, as the box counts them (UTF-16).
        #expect(try clew.setDiary(String(repeating: "a", count: 1000), on: day(15)))
        #expect(throws: ClewError.notAllowed) { try clew.setDiary(String(repeating: "a", count: 1001), on: day(15)) }
        #expect(throws: ClewError.notAllowed) { try clew.setDiary(String(repeating: "🙂", count: 501), on: day(15)) }
        #expect(store.state.dayDiaries[day(15)]?.text.count == 1000)
    }

    @Test func onlyTodaysDiaryIsWritten() throws {
        #expect(try clew.setDiary("Monday.", on: day(14)))
        // A panel opened before the rollover writes nothing after it.
        clock.set(at(15, 4, 1))
        #expect(try !clew.setDiary("Still Monday?", on: day(14)))
        #expect(store.state.dayDiaries[day(14)]?.text == "Monday." && store.state.dayDiaries[day(15)] == nil)
        // A later day seen (the clock set back): frozen, as the level.
        clock.set(at(16, 9))
        try clew.recordDay(try clew.today())
        clock.set(at(14, 10))
        #expect(try !clew.setDiary("Changed.", on: day(14)))
        #expect(store.state.dayDiaries[day(14)]?.text == "Monday.")
    }

    @Test func theBestNeedsALevelAndAnItemDoneThatDay() throws {
        let walk = try add("walk")
        let read = try add("read")
        try clew.checkIn(itemId: walk)
        #expect(try !clew.setBest(walk, on: day(14)))                          // no level yet
        try clew.setFeeling(3, on: day(14))
        #expect(throws: ClewError.notAllowed) { try clew.setBest(read, on: day(14)) }   // not done today
        try clew.setBest(walk, on: day(14))
        // Its tick undone hides the star; ticked again, it is back.
        _ = try clew.undoToday(itemId: walk)
        #expect(try feeling().best == nil && stored(day(14))?.bestItemId == walk)
        try clew.checkIn(itemId: walk)
        #expect(try feeling().best == walk)
        // Archived, it is no longer on the list, nor among them.
        let old = try add("old")
        try clew.checkIn(itemId: old)
        try clew.archive(itemId: old)
        #expect(try !feeling().candidates.contains { $0.id == old })
        // Deleted, it leaves the list; restored, it is back.
        try clew.deleteItem(itemId: walk)
        #expect(try feeling().candidates.isEmpty && feeling().best == nil)
        try clew.undeleteItem(itemId: walk)
        #expect(try feeling().best == walk)
        try clew.setBest(nil, on: day(14))
        #expect(try feeling().best == nil)
    }

    @Test func candidatesArePrioritiesFirstThenNewestTickFirst() throws {
        let a = try add("a")
        let b = try add("b")
        let p = try add("p", priority: true)
        let video = try add("video", .later, source: .extensionYouTube)
        let goal = try add("pages", .goal(target: 1))
        try clew.checkIn(itemId: a)
        clock.set(at(14, 10))
        try clew.checkIn(itemId: p)
        clock.set(at(14, 11))
        try clew.checkIn(itemId: b)
        try clew.checkIn(itemId: video)
        clock.set(at(14, 12))
        try clew.checkIn(itemId: goal)
        try clew.startNextRound(itemId: goal)                                  // still done today
        let shown = try feeling().candidates
        #expect(shown.map(\.id) == [p, goal, b, a])
        #expect(shown.map(\.priority) == [true, false, false, false])
        // Same time: by title, whatever the identities (each made here gets a smaller one
        // than the last, so "y", made first, has the larger).
        clock.set(at(14, 13))
        let ids = Descending()
        let made = Clew(store: store, clock: clock, zones: FixedZone("America/New_York"), makeID: { ids.next() })
        let y = try made.addItem(NewItem(title: "y", shape: .today)).id
        let z = try made.addItem(NewItem(title: "z", shape: .today)).id
        #expect(y.uuidString > z.uuidString)
        try clew.checkIn(itemId: z)
        try clew.checkIn(itemId: y)
        #expect(try Array(feeling().candidates.map(\.id).dropFirst().prefix(2)) == [y, z])
        // A goal ticked twice counts by its latest tick.
        let pages = try add("pages", .goal(target: 3))
        let after = try add("after")
        clock.set(at(14, 14))
        try clew.checkIn(itemId: pages)
        clock.set(at(14, 15))
        try clew.checkIn(itemId: after)
        clock.set(at(14, 16))
        try clew.checkIn(itemId: pages)
        #expect(try Array(feeling().candidates.map(\.id).dropFirst().prefix(2)) == [pages, after])
    }

    @Test func sixShowBeforeMoreAndTheBestIsAlwaysAmongThem() throws {
        var ids: [UUID] = []
        for i in 0..<8 {
            clock.set(at(14, 9, i))
            let id = try add("t\(i)")
            try clew.checkIn(itemId: id)
            ids.append(id)
        }
        try clew.setFeeling(4, on: day(14))
        var f = try feeling()
        #expect(f.hasMore && f.shownCandidates(all: false).count == 6 && f.shownCandidates(all: true).count == 8)
        // The oldest (8th) as best takes the 6th place.
        try clew.setBest(ids[0], on: day(14))
        f = try feeling()
        #expect(f.shownCandidates(all: false).map(\.id) == Array(ids.reversed().prefix(5)) + [ids[0]])
    }

    @Test func theEveningDotFollowsItsRules() throws {
        let walk = try add("walk", .habit(.daily))
        // The opt-in: never answered, no dot.
        clock.set(at(14, 21, 30))
        try clew.checkIn(itemId: walk)
        #expect(try !invite())
        // Clearing what was never given writes nothing, and is no opt-in.
        try clew.setFeeling(nil, on: day(14))
        #expect(stored(day(14)) == nil)
        try clew.setFeeling(3, on: day(14))
        try clew.setFeeling(nil, on: day(14))          // a level picked, then cleared: still opted in
        // The next day: before 9 PM none; from 9 PM, with something done and no answer.
        clock.set(at(15, 20, 59))
        try clew.checkIn(itemId: walk)
        #expect(try !invite())
        clock.set(at(15, 21))
        #expect(try invite())
        #expect(try !invite(opened: true))                                     // opened this evening
        clock.set(at(16, 3, 59))
        #expect(try invite())                                                  // past midnight, until the rollover
        let late = try feeling()
        #expect(try !clew.lookBackInviteShows(late, opened: false, at: at(16, 4, 1)))   // read before it, judged after
        try clew.setFeeling(4, on: day(15))
        #expect(try !invite())                                                 // answered
        try clew.setFeeling(nil, on: day(15))
        #expect(try invite())                                                  // cleared: back
        // Nothing done that day: none.
        clock.set(at(16, 22))
        #expect(try !invite())
        // Another hour, and Off.
        try clew.checkIn(itemId: walk)
        try clew.setLookBackInviteHour(23)
        #expect(try clew.lookBackInviteHour() == 23 && !invite())
        try clew.setLookBackInviteHour(nil)
        #expect(try clew.lookBackInviteHour() == nil)
        clock.set(at(16, 23, 30))
        #expect(try !invite())
        #expect(throws: ClewError.notAllowed) { try clew.setLookBackInviteHour(17) }
    }

    @Test func theInviteHourDefaultsToNineAndReadsAnUnknownValueAsTheDefault() throws {
        #expect(try clew.lookBackInviteHour() == 21)
        try store.write { try $0.saveSetting("lookBackInviteHour", json: #""soon""#, updatedAt: at(14, 9)) }
        #expect(try clew.lookBackInviteHour() == 21)
        try store.write { try $0.saveSetting("lookBackInviteHour", json: "7", updatedAt: at(14, 9)) }
        #expect(try clew.lookBackInviteHour() == 21)
        try store.write { try $0.saveSetting("lookBackInviteHour", json: "null", updatedAt: at(14, 9)) }
        #expect(try clew.lookBackInviteHour() == nil)
    }

    @Test func historyShowsEachDaysFaceAndItsBest() throws {
        let walk = try add("walk")
        let read = try add("read")
        try clew.recordDay(try clew.today())
        try clew.checkIn(itemId: walk)
        try clew.checkIn(itemId: read)
        try clew.setFeeling(4, on: day(14))
        try clew.setBest(walk, on: day(14))
        // Today too.
        var month = try clew.daysMonth(year: 2026, month: 12)
        #expect(month.feelings == [day(14): 4])
        #expect(try clew.dayDetail(day(14))?.level == 4 && clew.dayDetail(day(14))?.best == "walk")
        #expect(month.bests == [day(14): "walk"])
        // A day with a face and no ring: it shows, and ‹ reaches its month.
        clock.set(at(15, 9))
        try clew.recordDay(try clew.today())
        month = try clew.daysMonth(year: 2026, month: 12)
        #expect(month.feelings == [day(14): 4])
        #expect(try clew.dayDetail(day(14))?.best == "walk")
        // The best's tick undone hides it there; the level stays.
        try store.write { w in
            for tick in try w.checkIns(from: day(14), through: day(14)) where tick.itemId == walk {
                try w.voidCheckIn(id: tick.id, at: at(15, 9), reason: "test")
            }
        }
        #expect(try clew.dayDetail(day(14))?.level == 4 && clew.dayDetail(day(14))?.best == nil)
        #expect(try clew.daysMonth(year: 2026, month: 12).bests.isEmpty)
        // Deleted, it is no longer named.
        try store.write { try $0.save(DayReflection(day: day(14), level: 4, bestItemId: read, updatedAt: at(15, 9))) }
        try clew.deleteItem(itemId: read)
        #expect(try clew.dayDetail(day(14))?.best == nil && clew.daysMonth(year: 2026, month: 12).bests.isEmpty)
        // A first answer before any ring moves ‹'s stop to its month.
        try store.write { try $0.save(DayReflection(day: LocalDay(year: 2026, month: 10, day: 3)!, level: 2,
                                                     bestItemId: nil, updatedAt: at(15, 9))) }
        #expect(try clew.daysMonth(year: 2026, month: 12).firstMonth == LocalDay(year: 2026, month: 10, day: 1)!)
        // Rows dated after today (the clock set back) are left out.
        try store.write { try $0.save(DayReflection(day: day(20), level: 5, bestItemId: nil, updatedAt: at(15, 9))) }
        #expect(try clew.daysMonth(year: 2026, month: 12).feelings[day(20)] == nil)
    }

    @Test func allDoneIsCountedWhateverTheRingsDrawing() throws {
        let walk = try add("walk")
        try clew.recordDay(try clew.today())
        try clew.checkIn(itemId: walk)
        try clew.setFeeling(5, on: day(14))
        clock.set(at(15, 9))
        #expect(try clew.daysMonth(year: 2026, month: 12).daysAllDone == 1)
    }
}

/// UUIDs counting down from FFFF…: each smaller than the last.
private final class Descending: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0xFFFF_FFFF
    func next() -> UUID {
        lock.withLock {
            n -= 1
            return UUID(uuidString: String(format: "%08X-0000-4000-8000-000000000000", n))!
        }
    }
}
