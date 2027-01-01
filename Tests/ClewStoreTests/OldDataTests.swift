import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

/// Data from every format a release had still opens, and reads as it did (ARCHITECTURE §7).
/// The files in OldData were written by those releases' own code (scripts/make-old-data.sh);
/// what they must read as is written here by hand, from Seed.swift.txt's story.
@Suite(.ownFolder) struct OldDataTests {
    /// Each format a release had: its last migration. The files never change; a release with
    /// a new format adds one (README "Release").
    static let formats = ["v9-time-slots", "v12-one-day-reminders", "v13-priority", "v15-step-blocks",
                          "v16-quick-notes", "v17-day-records", "v18-day-reflections", "v19-day-diaries"]
    /// Migrations that were the newest one in no release: before 1.2.0, or passed over by the next release.
    static let neverReleased = ["v1", "v2-rounds-titleOrigin", "v3-reminders-settings", "v4-later-reviews",
                                "v5-five-point-ratings", "v6-watch-progress", "v7-focus-sessions", "v8-time-blocks",
                                "v10-plan-today-key", "v11-goals-without-schedule", "v14-steps"]

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("OldData")
    static func number(_ format: String) -> Int { Int(format.dropFirst().prefix { $0.isNumber })! }

    struct Noon: ClewDomain.Clock {   // Tuesday, November 3, in New York: when the story ends
        func now() -> Date { ISO8601DateFormatter().date(from: "2026-11-03T17:00:00Z")! }
    }
    struct NewYork: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "America/New_York")! } }

    /// The old file as it was on disk, in the test's own folder.
    func oldFile(_ format: String) throws -> URL {
        let url = OwnFolder.place()
        let queue = try DatabaseQueue(path: url.path)
        let sql = try String(contentsOf: Self.folder.appendingPathComponent("\(format).sql"), encoding: .utf8)
        try queue.inDatabase { try $0.execute(sql: sql) }
        try queue.close()
        return url
    }

    func rows(_ db: Database, _ table: String) throws -> [String: Row] {
        let key = try db.primaryKey(table).columns[0]
        return Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT * FROM \"\(table)\"").map { ($0[key] as String, $0) })
    }

    func tables(_ db: Database) throws -> [String] {
        try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name <> 'grdb_migrations' ORDER BY name")
    }

    /// The newest migration may still be in the making; every older one is in a release's
    /// file here or never was a release's newest.
    @Test func everyReleasedFormatHasItsFile() throws {
        let all = Schema.migrator.migrations
        #expect(all.dropLast().filter { !Self.formats.contains($0) && !Self.neverReleased.contains($0) } == [])
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".sql") }
        #expect(files.sorted() == Self.formats.map { "\($0).sql" }.sorted())
        for format in Self.formats {
            let queue = try DatabaseQueue(path: try oldFile(format).path)
            let applied = try queue.read { try Schema.migrator.appliedMigrations($0) }
            #expect(applied == Array(all.prefix { $0 != format }) + [format], "\(format)")
            try queue.close()
        }
    }

    /// Opened, it has exactly the tables, indexes and triggers of new data.
    @Test(arguments: formats) func becomesTodaysFormat(_ format: String) throws {
        let store = try SQLiteStore.open(at: try oldFile(format), copyBeforeUpdate: nil)
        let fresh = try SQLiteStore.inMemory()
        func schema(_ s: SQLiteStore) throws -> [String] {
            try s.writer.read { try String.fetchAll($0, sql: "SELECT type || ' ' || name || ' ' || coalesce(sql, '') FROM sqlite_master ORDER BY type, name") }
        }
        #expect(try schema(store) == schema(fresh))
        #expect(try store.writer.read { try $0.checkForeignKeys() ; return try String.fetchOne($0, sql: "PRAGMA integrity_check") } == "ok")
        try store.close()
    }

    /// Nothing a person wrote is lost or changed: every old value stays, byte for byte,
    /// except what a migration says it changes (v11: goals lose their schedule and slot).
    @Test(arguments: formats) func keepsEveryOldValue(_ format: String) throws {
        let url = try oldFile(format)
        let queue = try DatabaseQueue(path: url.path)
        let before = try queue.read { db in try tables(db).map { ($0, try rows(db, $0)) } }
        try queue.close()
        let store = try SQLiteStore.open(at: url, copyBeforeUpdate: nil)
        #expect(!before.isEmpty)
        try store.writer.read { db in
            for (table, old) in before {
                let new = try rows(db, table)
                let added = new.count - old.count
                #expect(added == (format == "v9-time-slots" && table == "plan" ? 1 : 0), "\(table): \(added) rows more")
                for (key, row) in old {
                    guard let now = new[key] else { Issue.record("\(table) \(key) is gone"); continue }
                    let goalBefore12 = table == "item" && Self.number(format) < 11 && row["kind"] == "goal"
                    for (column, value) in row {
                        if goalBefore12, column == "schedule" {
                            #expect(now[column] as String? == #"{"type":"unscheduled","v":1}"#)
                        } else if goalBefore12, column == "slot" {
                            #expect(now[column] as String? == nil)
                        } else {
                            #expect(now[column] as DatabaseValue == value, "\(table).\(column) of \(key)")
                        }
                    }
                }
            }
        }
        try store.close()
    }

    /// The story, read by today's Clew at its last moment.
    @Test(arguments: formats) func readsAsItWas(_ format: String) throws {
        let n = Self.number(format)
        let store = try SQLiteStore.open(at: try oldFile(format), copyBeforeUpdate: nil)
        let clew = Clew(store: store, clock: Noon(), zones: NewYork())
        let all = try store.read { try $0.allRecords() }
        let title = Dictionary(uniqueKeysWithValues: all.items.map { ($0.id, $0.title) })
        func name(_ id: UUID) -> String { title[id] ?? "?" }

        // The list. Tuesday: no gym. Goals of 1.5.0 wait below since v11; the one with a
        // block still open tonight stays on Today. Since 1.14, Anna waits for Thursday.
        let today = try clew.today()
        func line(_ r: TodayRow) -> String {
            r.item.title + (r.isDone ? " ✓" : "") + (r.item.progress.target.map { " \(r.progressAmount)/\($0)" } ?? "") + (r.item.priority ? " !" : "")
        }
        #expect(today.rows.map(line) == (n < 11 ? ["Stretch ✓", "Read 30 pages 3/30", "Call Anna", "Prepare the talk"]
            : n < 17 ? ["Stretch ✓", "Call Anna", "Prepare the talk", "Read 30 pages 3/30"]
            : ["Stretch ✓", "Prepare the talk", "Read 30 pages 3/30"]))
        #expect(today.goalsAndLater.map(line) == ["Short round 1/2", "Learn piano", "A page about birds", "example.com/team/plan-b", "Fish, for the aquarium"]
            + (n >= 16 ? ["Book the train"] : []) + (n >= 17 ? ["Call Anna"] : []))
        #expect(today.waiting.map { "\(name($0.key)) \($0.value)" } == (n >= 17 ? ["Call Anna 2026-11-05"] : []))

        // Tasks: what is deleted, a priority, a habit's time, whose title it is.
        #expect(all.items.filter { $0.deletedAt != nil }.map(\.title) == ["An old idea"])
        #expect(all.items.filter(\.priority).map(\.title) == (n >= 13 ? ["Write the intro"] : []))
        #expect(all.items.filter { $0.slot != nil }.map { "\($0.title) \($0.slot!.hour):\($0.slot!.minute) \($0.slot!.minutes)" } == ["Stretch 18:0 30"])
        #expect(Set(all.items.filter { $0.titleOrigin == .fetched }.map(\.title)) == Set(["A page about birds", "How bridges stand", "Bread in a day", "A post to read"]
            + (n >= 16 ? ["A long read"] : [])))
        #expect(all.items.first { $0.title == "Gym" }?.schedule == .weekdays([.monday, .thursday]))

        // What was done: day, rating, undone, how.
        let ticks = all.checkIns.map { c in
            "\(c.localDay) \(name(c.itemId)) \(c.source.rawValue)" + (c.rating.map { " rated \($0)" } ?? "") + (c.voidedAt == nil ? "" : " undone")
        }
        #expect(ticks.sorted() == (["2026-11-02 Call Anna user undone", "2026-11-02 Gym user", "2026-11-02 Pay rent user rated 5",
                                    "2026-11-02 Read 30 pages user", "2026-11-02 Read 30 pages user", "2026-11-02 Read 30 pages user",
                                    "2026-11-02 Short round user", "2026-11-02 Short round user", "2026-11-02 Short round user",
                                    "2026-11-02 Write the intro timeline", "2026-11-03 Stretch user"]
            + (n >= 16 ? ["2026-11-02 Stretch addedLater"] : [])).sorted())
        #expect(all.goalRounds.map { "\($0.localDay) \(name($0.itemId)) \($0.target)" } == ["2026-11-02 Short round 2"])
        #expect(all.focusSessions.map { "\(name($0.itemId)) \($0.minutes)" + ($0.voidedAt == nil ? "" : " removed") }.sorted() == ["Pay rent 25", "Pay rent 90 removed"])
        #expect(all.laterReviews.map { "\(name($0.itemId)) \($0.decision.rawValue)" } == (n < 12 ? ["Learn piano keep"] : []))

        // The timeline: what is still to come, and the intro's block that ticked it.
        let open = all.timeBlocks.filter { $0.decidedAt == nil && $0.removedAt == nil }
            .map { "\($0.localDay) \(name($0.itemId)) \($0.minutes) \($0.origin.rawValue)" + ($0.stepId == nil ? "" : " a step's") }
        #expect(open.sorted() == (["2026-11-03 Read 30 pages 60 \(n < 11 ? "slot" : "hand")", "2026-11-03 Stretch 30 slot"]
            + (n >= 15 ? ["2026-11-03 Prepare the talk 30 hand a step's"] : []) + (n >= 17 ? ["2026-11-05 Call Anna 30 hand"] : [])).sorted())
        #expect(all.timeBlocks.filter { $0.tickId != nil }.map { name($0.itemId) } == ["Write the intro"])

        // Reminders, settings, other sites' lists.
        #expect(all.reminders.map { "\(name($0.itemId)) \($0.time.hour):\($0.time.minute)" + ($0.day == nil ? " every day" : " one day") + ($0.deletedAt == nil ? "" : " removed") }.sorted()
            == ["Pay rent 20:15 every day removed", "Stretch 9:30 every day"])
        #expect(try !clew.focusOffersBreak() && clew.ratingsEnabled())
        let sites = try clew.collections()
        #expect(sites.first { $0.source == .extensionYouTube }?.toWatch == 2 && sites.first { $0.source == .extensionX }?.toWatch == 1)
        #expect(all.watchProgress.map { "\(name($0.itemId)) \($0.fraction)" } == ["How bridges stand 0.4"])

        // Steps, notes, days: from the format that brought them.
        #expect(all.steps.map { $0.title + ($0.deletedAt == nil ? "" : " removed") }.sorted() == (n >= 15 ? ["A step too many removed", "First draft", "Outline"] : []))
        #expect(all.stepTicks.map { t in all.steps.first { $0.id == t.stepId }?.title } == (n >= 15 ? ["Outline"] : []))
        #expect(all.quickNotes.map { q in
            q.text + (q.duringTitle.map { " during \($0)" } ?? "") + (q.taskId.map { " became \(name($0))" } ?? "")
                + (q.doneAt == nil ? "" : " done") + (q.deletedAt == nil ? "" : " removed")
        }.sorted() == (n >= 16 ? ["Ask about the window during Write the intro", "Book the train became Book the train done", "Buy stamps done", "Never mind removed"] : []))
        #expect(all.dayRecords.map { "\($0.day) \($0.itemIds.map(name).sorted().joined(separator: ", "))" }.sorted() == (n >= 17 ? [
            "2026-11-02 Call Anna, Gym, Pay rent, Prepare the talk, Read 30 pages, Short round, Stretch, Write the intro",
            "2026-11-03 Prepare the talk, Read 30 pages, Stretch"] : []))
        #expect(all.dayReflections.map { "\($0.day) \($0.level ?? 0) \($0.bestItemId.map(name) ?? "")" } == (n >= 18 ? ["2026-11-02 4 Pay rent"] : []))
        #expect(all.dayDiaries.map { "\($0.day) \($0.text)" } == (n >= 19 ? ["2026-11-02 A good start."] : []))
        try store.close()
    }
}
