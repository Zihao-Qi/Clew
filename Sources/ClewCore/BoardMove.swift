import ClewDomain
import Foundation

/// Where a task that can have a day is (SPEC "Board": Moving, step 5).
public enum TaskPlace: Hashable, Sendable {
    /// On Today: its own, or moved there for today.
    case today
    /// In Goals & Later, waiting for this day.
    case day(LocalDay)
    /// In Goals & Later with no day.
    case later
}

extension Clew {
    /// Each task that can have a day (a once task or link, nothing ticked, not in a
    /// collection), its place now, and the day that is today, in one read.
    public func taskPlaces() throws -> (today: LocalDay, places: [UUID: TaskPlace]) {
        let today = currentDay()
        return try storeForQueries.read { r in (today, Self.places(in: try todayList(r, on: today))) }
    }

    static func places(in list: TodayList) -> [UUID: TaskPlace] {
        var places: [UUID: TaskPlace] = [:]
        for row in list.rows where canHaveDay(row) { places[row.id] = .today }
        for row in list.goalsAndLater where canHaveDay(row) {
            places[row.id] = list.waiting[row.id].map(TaskPlace.day) ?? .later
        }
        return places
    }

    /// The Board's move: from the place it saw, on the day it read as today, to
    /// another. In one write it checks the task is still there (else `taskChanged`,
    /// nothing moved), then does Move to Today, "On a day" or Move to Later. To the
    /// same place: nothing (false). A day must be after today.
    @discardableResult
    public func moveTask(itemId: UUID, from: TaskPlace, to: TaskPlace, today seen: LocalDay) throws -> Bool {
        let now = clockForQueries.now()
        let today = currentDay()
        guard today == seen else { throw ClewError.taskChanged }
        if case .day(let day) = to, day <= today { throw ClewError.notAllowed }
        return try storeForQueries.write { w in
            let list = try todayList(w, on: today)
            guard Self.places(in: list)[itemId] == from else { throw ClewError.taskChanged }
            guard to != from else { return false }
            switch to {
            case .today:
                // As Move to Today: at Today's end (a priority at the end of the priorities).
                try place(itemId: itemId, in: .today, after: list.rows.last?.id, before: nil, day: today, now: now, w)
            case .day(let day):
                try setLaterDay(itemId: itemId, day: day, today: today, now: now, w)
            case .later:
                try setLaterDay(itemId: itemId, day: nil, today: today, now: now, w)
            }
            return true
        }
    }
}
