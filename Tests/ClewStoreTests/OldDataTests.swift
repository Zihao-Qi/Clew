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

    /// The newest migration while no release has it yet, then nil (README "Release").
    static let unreleased: String? = "v20-from-web"
    /// Columns no release has ever written. Any other column that is empty in a whole file
    /// would let a migration lose it unnoticed: the story needs a case for it.
    static let neverWritten: Set = ["item.note", "item.parentId", "goalRound.voidedAt"]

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

    /// Every migration is in a release's file here, never was a release's newest, or is
    /// named as not released yet.
    @Test func everyReleasedFormatHasItsFile() throws {
        let all = Schema.migrator.migrations
        #expect(all.filter { !Self.formats.contains($0) && !Self.neverReleased.contains($0) } == [Self.unreleased].compactMap { $0 })
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".sql") }
        #expect(files.sorted() == Self.formats.map { "\($0).sql" }.sorted())
        for format in Self.formats {
            let queue = try DatabaseQueue(path: try oldFile(format).path)
            let applied = try queue.read { try Schema.migrator.appliedMigrations($0) }
            #expect(applied == Array(all.prefix { $0 != format }) + [format], "\(format)")
            try queue.close()
        }
    }

    /// Every column has a value somewhere in each file, other than its default, or losing
    /// it would go unnoticed.
    @Test(arguments: formats) func everyColumnIsUsed(_ format: String) throws {
        let queue = try DatabaseQueue(path: try oldFile(format).path)
        let empty = try queue.read { db in
            try tables(db).flatMap { table in
                try db.columns(in: table).filter {
                    try Int.fetchOne(db, sql: "SELECT count(*) FROM \"\(table)\" WHERE \"\($0.name)\" IS NOT \($0.defaultValueSQL ?? "NULL")") == 0
                }
                    .map { "\(table).\($0.name)" }
            }
        }
        // 1.5.0 had no way to take back a plan for today; +4 at once came with making up a day.
        #expect(Set(empty) == Self.neverWritten.union(format == "v9-time-slots" ? ["plan.voidedAt"] : [])
            .union(Self.number(format) < 16 ? ["checkIn.amount"] : []))
        try queue.close()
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
            for table in try tables(db) where !before.contains(where: { $0.0 == table }) {
                #expect(try rows(db, table).isEmpty, "a migration filled \(table)")
            }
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
        #expect(today.rows.map(line) == (n < 11 ? ["Stretch ✓", "Read 30 pages 3/30", "Stand up", "Call Anna", "Prepare the talk", "Tidy the desk"]
            : ["Stretch ✓", "Stand up"] + (n < 17 ? ["Call Anna"] : []) + ["Prepare the talk", "Tidy the desk", "Read 30 pages \(n < 16 ? 3 : 7)/30"]))
        // "Write a letter", reached on Monday, is hidden from Tuesday on (SPEC "A reached goal").
        #expect(today.goalsAndLater.map(line) == ["Short round 1/2", "Learn piano", "A page about birds", "example.com/team/plan-b",
                                                  "Fish, for the aquarium", "Water the plants"]
            + (n >= 16 ? ["Book the train"] : []) + (n >= 17 ? ["Call Anna"] : []))
        #expect(today.waiting.map { "\(name($0.key)) \($0.value)" } == (n >= 17 ? ["Call Anna 2026-11-05"] : []))

        // Tasks: what is deleted, a priority, a habit's time, whose title it is.
        #expect(all.items.filter { $0.deletedAt != nil }.map(\.title).sorted() == ["A post let go", "An old idea"])
        #expect(all.items.filter(\.priority).map(\.title) == (n >= 13 ? ["Write the intro"] : []))
        #expect(all.items.filter { $0.slot != nil }.map { "\($0.title) \($0.slot!.hour):\($0.slot!.minute) \($0.slot!.minutes)" }.sorted() == ["Stand up 11:0 15", "Stretch 18:0 30"])
        #expect(all.items.filter { $0.titleOrigin == .fetched }.map(\.title).sorted() == (["A page about birds", "A post let go", "A post that came back",
            "A post to read", "Bread in a day", "How bridges stand"] + (n >= 16 ? ["A long read"] : [])).sorted())
        // From the web (v20): a page's title, edited or not, and a link's address as the title.
        #expect(all.items.filter { $0.fromWeb == .address }.map(\.title) == ["example.com/team/plan-b"])
        #expect(all.items.filter { $0.fromWeb == .page }.map(\.title).sorted() == (["A page about birds", "A post let go", "A post that came back",
            "A post to read", "Bread in a day", "Fish, for the aquarium", "How bridges stand"] + (n >= 16 ? ["A long read"] : [])).sorted())
        #expect(all.items.first { $0.title == "Gym" }?.schedule == .weekdays([.monday, .thursday]))

        // What was done: day, rating, undone, how.
        let ticks = all.checkIns.map { c in
            "\(c.localDay) \(name(c.itemId)) \(c.source.rawValue)" + (c.amount == 1 ? "" : " +\(c.amount)") + (c.rating.map { " rated \($0)" } ?? "") + (c.voidedAt == nil ? "" : " undone")
        }
        // A bookmark taken off X counts as read; put back, that is undone.
        #expect(ticks.sorted() == (["2026-11-02 A post let go extension.x", "2026-11-02 A post that came back extension.x undone", "2026-11-02 Call Anna user undone", "2026-11-02 Gym user", "2026-11-02 Pay rent user rated 5",
                                    "2026-11-02 Read 30 pages user", "2026-11-02 Read 30 pages user", "2026-11-02 Read 30 pages user",
                                    "2026-11-02 Short round user", "2026-11-02 Short round user", "2026-11-02 Short round user",
                                    "2026-11-02 Write a letter user", "2026-11-02 Write the intro timeline", "2026-11-03 Stretch user"]
            + (n >= 15 ? ["2026-11-02 Pack timeline"] : []) + (n >= 16 ? ["2026-11-02 Read 30 pages addedLater +4", "2026-11-02 Stretch addedLater"] : [])).sorted())
        #expect(all.goalRounds.map { "\($0.localDay) \(name($0.itemId)) \($0.target)" } == ["2026-11-02 Short round 2"])
        #expect(all.focusSessions.map { "\(name($0.itemId)) \($0.minutes)" + ($0.voidedAt == nil ? "" : " removed") }.sorted() == ["Pay rent 25", "Pay rent 90 removed"])
        #expect(all.laterReviews.map { "\(name($0.itemId)) \($0.decision)" + ($0.voidedAt == nil ? "" : " undone") }.sorted()
            == ["A post let go letGo", "A post that came back letGo undone"] + (n < 12 ? ["Learn piano keep"] : []))

        // The timeline: what is still to come, and what became of the other blocks.
        let blocks = all.timeBlocks
        #expect(blocks.filter { $0.decidedAt == nil && $0.removedAt == nil }.map {
            "\($0.localDay) \(name($0.itemId)) \($0.minutes) \($0.origin.rawValue)" + ($0.stepId == nil ? "" : " a step's") + ($0.askedAt == nil ? "" : " asks")
        }.sorted() == (["2026-11-03 Read 30 pages 60 \(n < 11 ? "slot" : "hand")", "2026-11-03 Stand up 15 slot asks", "2026-11-03 Stretch 30 slot"]
            + (n >= 15 ? ["2026-11-03 Prepare the talk 30 hand a step's"] : []) + (n >= 17 ? ["2026-11-05 Call Anna 30 hand"] : [])).sorted())
        #expect(blocks.filter { $0.tickId != nil }.map { name($0.itemId) }.sorted() == (n >= 15 ? ["Pack"] : []) + ["Write the intro"])
        #expect(blocks.filter { $0.coverId != nil }.map { name($0.itemId) } == ["Short round"])
        #expect(blocks.filter { $0.releasedAt != nil }.map { name($0.itemId) } == ["Write a letter"])
        #expect(blocks.filter { $0.removedAt != nil }.map { name($0.itemId) + ($0.touchedAt == nil ? "" : " moved") } == ["Tidy the desk moved"])
        // Days on Today: 1.5.0 kept one for a Later item only; v11 gives tonight's goal one.
        #expect(all.plans.map { "\($0.localDay) \(name($0.itemId)) \($0.source.rawValue)" + ($0.todaySortKey == nil ? " no place" : "") + ($0.voidedAt == nil ? "" : " taken back") }.sorted()
            == (n < 11 ? ["2026-11-02 Water the plants user no place", "2026-11-03 Read 30 pages user no place"]
                : (["2026-11-02 Read 30 pages user", "2026-11-02 Short round user", "2026-11-02 Water the plants user taken back", "2026-11-02 Write a letter user",
                    "2026-11-03 Read 30 pages user"] + (n >= 17 ? ["2026-11-05 Call Anna user no place"] : []))))

        // Reminders, settings, other sites' lists.
        #expect(all.reminders.map { "\(name($0.itemId)) \($0.time.hour):\($0.time.minute) " + ($0.day.map { "on \($0)" } ?? "every day") + ($0.deletedAt == nil ? "" : " removed") }.sorted()
            == ["Pay rent 20:15 every day removed", "Stretch 9:30 every day"] + (n >= 12 ? ["Tidy the desk 19:0 on 2026-11-02"] : []))
        #expect(try !clew.focusOffersBreak() && clew.ratingsEnabled())
        let sites = try clew.collections()
        #expect(sites.first { $0.source == .extensionYouTube }?.toWatch == 2 && sites.first { $0.source == .extensionX }?.toWatch == 2)
        #expect(all.watchProgress.map { "\(name($0.itemId)) \($0.fraction)" } == ["How bridges stand 0.4"])

        // Steps, notes, days: from the format that brought them.
        #expect(all.steps.map { $0.title + ($0.deletedAt == nil ? "" : " removed") }.sorted() == (n >= 15 ? ["A step too many removed", "Clothes", "First draft", "Outline", "Tickets"] : []))
        #expect(all.stepTicks.map { t in
            (all.steps.first { $0.id == t.stepId }?.title ?? "?") + " \(t.source.rawValue)" + (t.voidedAt == nil ? "" : " undone") + (t.finishedCheckInId == nil ? "" : " finished it")
        }.sorted() == (n >= 15 ? ["Clothes user", "Clothes user undone", "Outline user", "Tickets timeline finished it"] : []))
        #expect(all.quickNotes.map { q in
            q.text + (q.duringTitle.map { " during \($0)" } ?? "") + (q.taskId.map { " became \(name($0))" } ?? "")
                + (q.doneAt == nil ? "" : " done") + (q.deletedAt == nil ? "" : " removed")
        }.sorted() == (n >= 16 ? ["Ask about the window during Write the intro", "Book the train became Book the train done", "Buy stamps done", "Never mind removed"] : []))
        #expect(all.dayRecords.map { "\($0.day) \($0.itemIds.map(name).sorted().joined(separator: ", "))" }.sorted() == (n >= 17 ? [
            "2026-11-02 Call Anna, Gym, Pack, Pay rent, Prepare the talk, Read 30 pages, Short round, Stand up, Stretch, Tidy the desk, Write a letter, Write the intro",
            "2026-11-03 Prepare the talk, Read 30 pages, Stand up, Stretch, Tidy the desk"] : []))
        #expect(all.dayReflections.map { "\($0.day) \($0.level ?? 0) \($0.bestItemId.map(name) ?? "")" } == (n >= 18 ? ["2026-11-02 4 Pay rent"] : []))
        #expect(all.dayDiaries.map { "\($0.day) \($0.text)" } == (n >= 19 ? ["2026-11-02 A good start."] : []))
        try store.close()
    }
}
