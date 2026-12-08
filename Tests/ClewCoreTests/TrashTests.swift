import ClewCore
import ClewDomain
import Foundation
import Testing

private func at(_ d: Int, _ h: Int, month: Int = 11) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h))!
}

/// SPEC 2026-12-08, Settings › Trash.
@Suite struct TrashTests {
    let store = FakeStore()
    let clock = TestClock(at(1, 9))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    @Test func listsWhatWasDeletedInTheLast30DaysNewestFirst() throws {
        let old = try clew.addItem(NewItem(title: "Old task", shape: .today)).id
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let goal = try clew.addItem(NewItem(title: "Read", shape: .goal(target: 30))).id
        let kept = try clew.addItem(NewItem(title: "Still here", shape: .today)).id
        let note = try clew.addNote("Call the bank\nabout the card").id
        clock.set(at(2, 9)); try clew.deleteItem(itemId: old)               // Nov 2: 30 days before Dec 2, 10:00
        clock.set(at(20, 9)); try clew.deleteItem(itemId: task)
        clock.set(at(25, 9)); try clew.deleteNote(id: note)
        clock.set(at(28, 9)); try clew.deleteItem(itemId: goal)
        clock.set(at(2, 10, month: 12))
        let trash = try clew.trash()
        #expect(trash.map(\.id) == [goal, note, task])
        #expect(trash.map(\.kind) == [.item(.goal), .note, .item(.once)])
        #expect(trash.map(\.title) == ["Read", "Call the bank", "Write intro"])
        #expect(!trash.contains { $0.id == kept || $0.id == old })
    }

    @Test func anImportedVideoIsNotInTrash() throws {
        var video = Item(id: UUID(), kind: .link, title: "A video", url: URL(string: "https://youtu.be/x"),
                         schedule: .unscheduled, progress: .none, state: .active, sortKey: 1,
                         source: .extensionYouTube, createdAt: at(1, 9), updatedAt: at(1, 9))
        video.deletedAt = at(1, 9)
        try store.write { try $0.insert(video) }
        #expect(try clew.trash().isEmpty)
    }

    @Test func restoreBringsItBackAndTakesItOutOfTrash() throws {
        let task = try clew.addItem(NewItem(title: "Write intro", shape: .today)).id
        let note = try clew.addNote("Call the bank").id
        try clew.deleteItem(itemId: task)
        try clew.deleteNote(id: note)
        for entry in try clew.trash() { try clew.restore(entry) }
        #expect(try clew.item(id: task) != nil)
        #expect(try clew.today().rows.contains { $0.id == task })
        #expect(try clew.notes().open.contains { $0.id == note })
        #expect(try clew.trash().isEmpty)
    }
}
