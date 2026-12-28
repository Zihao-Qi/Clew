import ClewDomain
import Foundation

/// Which clock a notification follows (ARCHITECTURE §6).
public enum NotificationTiming: Hashable, Sendable {
    /// A moment: a timer's end, a block's start or end. It never moves with the time
    /// zone, and in the repeated hour of an autumn clock change it is the right one.
    case moment
    /// The clock on the wall: reminders and summaries. 9:00 stays 9:00 after travel.
    case wallClock(WallClock)
}

/// A wall-clock notification's date and time, with no time zone.
public struct WallClock: Hashable, Sendable, Codable {
    public let year, month, day, hour, minute: Int
    /// What the user chose: the time, and for a reminder Today or Every day. Told once
    /// a day per choice; its text (a title, a count) is not part of it.
    public let choice: String

    /// The time as chosen, even where a clock change skips it: 2:30 fires at 3:30 there,
    /// and at 2:30 after travel to a zone that has one.
    init(_ time: TimeOfDay, on date: LocalDay, choice: String) {
        year = date.year; month = date.month; day = date.day; hour = time.hour; minute = time.minute
        self.choice = choice
    }

    var components: DateComponents {
        DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
    }

    func instant(in zone: TimeZone) -> Date? { Self.calendar(zone).date(from: components) }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

extension PlannedNotification {
    /// What the system's calendar trigger matches: a moment in UTC, with UTC attached; a
    /// wall-clock time with no zone, so the system reads it in the zone the Mac is in.
    public var triggerComponents: DateComponents {
        switch timing {
        case .moment:
            let utc = TimeZone(secondsFromGMT: 0)!
            var c = WallClock.calendar(utc).dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireAt)
            c.timeZone = utc
            return c
        case .wallClock(let clock):
            return clock.components
        }
    }

    /// Same trigger, text and buttons: nothing to change. A wall-clock time's instant
    /// is left out, so travelling alone replaces no reminder or summary.
    public func fingerprint(title: String, body: String, category: String) -> String {
        let c = triggerComponents
        let policy = switch timing {
        case .moment: "moment"
        case .wallClock: "wall"
        }
        let time = [c.year, c.month, c.day, c.hour, c.minute, c.second].map { String($0 ?? 0) }.joined(separator: "-")
        return "\(policy)|\(time)|\(title)|\(body)|\(category)"
    }
}

/// The wall-clock notifications this Mac set, and which of them it has shown, so that
/// 9:00 coming round again after a flight west is not told twice (SPEC "Gentle
/// reminders"). Kept per device, outside the data. The system reports no delivery to an
/// app that isn't running, so a delivery is worked out: one Clew set, did not take
/// back, whose time came, and that is no longer pending.
public struct WallClockMemory: Hashable, Sendable, Codable {
    struct Entry: Hashable, Sendable, Codable {
        var clock: WallClock
        /// The instant it was due when last planned.
        var fireAt: Date
        var shown = false
    }

    private(set) var entries: [String: Entry] = [:]

    public init() {}

    /// Notifications are off: what is still ahead may never show, so its time passing
    /// will say nothing: it is forgotten. Call `markShown` first, or one shown since the
    /// last look is forgotten too and told twice.
    public mutating func notificationsAreOff() { entries = entries.filter(\.value.shown) }

    /// Marks what was shown since last time. `pending` and `inCenter` are the ids still
    /// waiting and those still listed in Notification Center. One missing before its
    /// time was lost, not shown (permission reset, say): it is forgotten, so it is set
    /// again and its time passing later is no showing (Gemini review).
    public mutating func markShown(pending: Set<String>, inCenter: Set<String>, now: Date, zone: TimeZone) {
        for (id, entry) in entries where !entry.shown && !pending.contains(id) {
            // Due in the zone it was planned in, or in the one the Mac is in now.
            let due = entry.fireAt <= now || entry.clock.instant(in: zone).map { $0 <= now } ?? false
            if due || inCenter.contains(id) { entries[id]?.shown = true } else { entries[id] = nil }
        }
        // Three days: no travel brings an older day back.
        entries = entries.filter { $0.value.fireAt > now.addingTimeInterval(-3 * 86_400) }
    }

    /// Whether `planned` may be set: not when it was shown already, unless its time or
    /// choice has changed since.
    public func allows(_ planned: PlannedNotification) -> Bool {
        guard case .wallClock(let clock) = planned.timing, let entry = entries[planned.id], entry.shown else { return true }
        return entry.clock.choice != clock.choice
    }

    /// `planned` is pending now.
    public mutating func set(_ planned: PlannedNotification) {
        guard case .wallClock(let clock) = planned.timing else { return }
        entries[planned.id] = Entry(clock: clock, fireAt: planned.fireAt)
    }

    /// Clew took it back before it was shown.
    public mutating func takenBack(_ id: String) { entries[id] = nil }
}
