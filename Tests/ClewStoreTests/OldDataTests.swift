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
                          "v16-quick-notes", "v17-day-records", "v18-day-reflections", "v19-day-diaries",
                          "v20-from-web"]
    /// Migrations that were the newest one in no release: before 1.2.0, or passed over by the next release.
    static let neverReleased = ["v1", "v2-rounds-titleOrigin", "v3-reminders-settings", "v4-later-reviews",
                                "v5-five-point-ratings", "v6-watch-progress", "v7-focus-sessions", "v8-time-blocks",
                                "v10-plan-today-key", "v11-goals-without-schedule", "v14-steps"]

    /// The newest migration while no release has it yet, then nil (README "Release").
    static let unreleased: String? = nil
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
        /// The words that are there, with a space between.
        func line(_ words: String?...) -> String { words.compactMap { $0 }.joined(separator: " ") }
        /// In format `m` and later.
        func since(_ m: Int, _ lines: String...) -> [String] { n >= m ? lines : [] }
        func before(_ m: Int, _ lines: String...) -> [String] { n < m ? lines : [] }
        func inAnyOrder(_ found: [String], _ expected: [String]..., at place: SourceLocation = #_sourceLocation) {
            let expected = expected.flatMap { $0 }.sorted(), found = found.sorted()
            #expect(found == expected, sourceLocation: place)
        }
        func time(_ hour: Int, _ minute: Int) -> String { "\(hour):\(minute)" }

        // The list. Tuesday: no gym. Goals of 1.5.0 wait below since v11; the one with a
        // block still open tonight stays on Today. Since 1.14, Anna waits for Thursday.
        let today = try clew.today()
        func row(_ r: TodayRow) -> String {
            line(r.item.title, r.isDone ? "✓" : nil, r.item.progress.target.map { "\(r.progressAmount)/\($0)" }, r.item.priority ? "!" : nil)
        }
        let pages = n < 16 ? "Read 30 pages 3/30" : "Read 30 pages 7/30"
        let onToday: [[String]] = [["Stretch ✓"], before(11, pages), ["Stand up"], before(17, "Call Anna"),
                                   ["Prepare the talk", "Tidy the desk"], since(11, pages)]
        #expect(today.rows.map(row) == onToday.flatMap { $0 })
        // "Write a letter", reached on Monday, is hidden from Tuesday on (SPEC "A reached goal").
        let below: [[String]] = [["Short round 1/2", "Learn piano", "A page about birds", "example.com/team/plan-b", "Fish, for the aquarium",
                                  "Water the plants"], since(16, "Book the train"), since(17, "Call Anna")]
        #expect(today.goalsAndLater.map(row) == below.flatMap { $0 })
        inAnyOrder(today.waiting.map { line(name($0.key), $0.value.description) }, since(17, "Call Anna 2026-11-05"))

        // Tasks: what is deleted, a priority, a habit's time, whose title it is.
        inAnyOrder(all.items.filter { $0.deletedAt != nil }.map(\.title), ["A post let go", "An old idea"])
        inAnyOrder(all.items.filter(\.priority).map(\.title), since(13, "Write the intro"))
        inAnyOrder(all.items.compactMap { i in i.slot.map { line(i.title, time($0.hour, $0.minute), "\($0.minutes)") } },
                   ["Stand up 11:0 15", "Stretch 18:0 30"])
        inAnyOrder(all.items.filter { $0.titleOrigin == .fetched }.map(\.title),
                   ["A page about birds", "A post let go", "A post that came back", "A post to read", "Bread in a day", "How bridges stand"],
                   since(16, "A long read"))
        // From the web (v20): a page's title, edited or not, and a link's address as the title.
        inAnyOrder(all.items.filter { $0.fromWeb == .address }.map(\.title), ["example.com/team/plan-b"])
        inAnyOrder(all.items.filter { $0.fromWeb == .page }.map(\.title),
                   ["A page about birds", "A post let go", "A post that came back", "A post to read", "Bread in a day", "Fish, for the aquarium",
                    "How bridges stand"], since(16, "A long read"))
        #expect(all.items.first { $0.title == "Gym" }?.schedule == .weekdays([.monday, .thursday]))

        // What was done: day, how, how much, rating, undone. A bookmark taken off X counts as
        // read; put back, that is undone.
        let ticks: [String] = all.checkIns.map { c in
            line(c.localDay.description, name(c.itemId), c.source.rawValue, c.amount == 1 ? nil : "+\(c.amount)",
                 c.rating.map { "rated \($0)" }, c.voidedAt == nil ? nil : "undone")
        }
        inAnyOrder(ticks, ["2026-11-02 A post let go extension.x", "2026-11-02 A post that came back extension.x undone",
                           "2026-11-02 Call Anna user undone", "2026-11-02 Gym user", "2026-11-02 Pay rent user rated 5"],
                   Array(repeating: "2026-11-02 Read 30 pages user", count: 3), Array(repeating: "2026-11-02 Short round user", count: 3),
                   ["2026-11-02 Write a letter user", "2026-11-02 Write the intro timeline", "2026-11-03 Stretch user"],
                   since(15, "2026-11-02 Pack timeline"),
                   since(16, "2026-11-02 Read 30 pages addedLater +4", "2026-11-02 Stretch addedLater"))
        inAnyOrder(all.goalRounds.map { line($0.localDay.description, name($0.itemId), "\($0.target)") }, ["2026-11-02 Short round 2"])
        inAnyOrder(all.focusSessions.map { line(name($0.itemId), "\($0.minutes)", $0.voidedAt == nil ? nil : "removed") },
                   ["Pay rent 25", "Pay rent 90 removed"])
        inAnyOrder(all.laterReviews.map { line(name($0.itemId), $0.decision.rawValue, $0.voidedAt == nil ? nil : "undone") },
                   ["A post let go letGo", "A post that came back letGo undone"], before(12, "Learn piano keep"))

        // The timeline: what is still to come, and what became of the other blocks.
        let blocks = all.timeBlocks
        let open: [String] = blocks.filter { $0.decidedAt == nil && $0.removedAt == nil }.map { b in
            line(b.localDay.description, name(b.itemId), "\(b.minutes)", b.origin.rawValue, b.stepId == nil ? nil : "a step's", b.askedAt == nil ? nil : "asks")
        }
        inAnyOrder(open, ["2026-11-03 Stand up 15 slot asks", "2026-11-03 Stretch 30 slot"],
                   before(11, "2026-11-03 Read 30 pages 60 slot"), since(11, "2026-11-03 Read 30 pages 60 hand"),
                   since(15, "2026-11-03 Prepare the talk 30 hand a step's"), since(17, "2026-11-05 Call Anna 30 hand"))
        inAnyOrder(blocks.filter { $0.tickId != nil }.map { name($0.itemId) }, ["Write the intro"], since(15, "Pack"))
        inAnyOrder(blocks.filter { $0.coverId != nil }.map { name($0.itemId) }, ["Short round"])
        inAnyOrder(blocks.filter { $0.releasedAt != nil }.map { name($0.itemId) }, ["Write a letter"])
        inAnyOrder(blocks.filter { $0.removedAt != nil }.map { line(name($0.itemId), $0.touchedAt == nil ? nil : "moved") }, ["Tidy the desk moved"])
        // Days on Today: 1.5.0 kept one for a Later item only; v11 gives tonight's goal one.
        let plans: [String] = all.plans.map { p in
            line(p.localDay.description, name(p.itemId), p.source.rawValue, p.todaySortKey == nil ? "no place" : nil, p.voidedAt == nil ? nil : "taken back")
        }
        inAnyOrder(plans, before(11, "2026-11-02 Water the plants user no place", "2026-11-03 Read 30 pages user no place"),
                   since(11, "2026-11-02 Read 30 pages user", "2026-11-02 Short round user", "2026-11-02 Water the plants user taken back",
                         "2026-11-02 Write a letter user", "2026-11-03 Read 30 pages user"),
                   since(17, "2026-11-05 Call Anna user no place"))

        // Reminders, settings, other sites' lists.
        let reminders: [String] = all.reminders.map { r in
            line(name(r.itemId), time(r.time.hour, r.time.minute), r.day.map { "on \($0)" } ?? "every day", r.deletedAt == nil ? nil : "removed")
        }
        inAnyOrder(reminders, ["Pay rent 20:15 every day removed", "Stretch 9:30 every day"], since(12, "Tidy the desk 19:0 on 2026-11-02"))
        #expect(try !clew.focusOffersBreak())
        #expect(try clew.ratingsEnabled())
        let sites = try clew.collections()
        #expect(sites.first { $0.source == .extensionYouTube }?.toWatch == 2)
        #expect(sites.first { $0.source == .extensionX }?.toWatch == 2)
        inAnyOrder(all.watchProgress.map { line(name($0.itemId), "\($0.fraction)") }, ["How bridges stand 0.4"])

        // Steps, notes, days: from the format that brought them.
        inAnyOrder(all.steps.map { line($0.title, $0.deletedAt == nil ? nil : "removed") },
                   since(15, "A step too many removed", "Clothes", "First draft", "Outline", "Tickets"))
        let steps = Dictionary(uniqueKeysWithValues: all.steps.map { ($0.id, $0.title) })
        inAnyOrder(all.stepTicks.map { t in
            line(steps[t.stepId] ?? "?", t.source.rawValue, t.voidedAt == nil ? nil : "undone", t.finishedCheckInId == nil ? nil : "finished it")
        }, since(15, "Clothes user", "Clothes user undone", "Outline user", "Tickets timeline finished it"))
        inAnyOrder(all.quickNotes.map { q in
            line(q.text, q.duringTitle.map { "during \($0)" }, q.taskId.map { "became \(name($0))" }, q.doneAt == nil ? nil : "done", q.deletedAt == nil ? nil : "removed")
        }, since(16, "Ask about the window during Write the intro", "Book the train became Book the train done", "Buy stamps done", "Never mind removed"))
        inAnyOrder(all.dayRecords.map { line($0.day.description, $0.itemIds.map(name).sorted().joined(separator: ", ")) }, since(17,
            "2026-11-02 Call Anna, Gym, Pack, Pay rent, Prepare the talk, Read 30 pages, Short round, Stand up, Stretch, Tidy the desk, Write a letter, Write the intro",
            "2026-11-03 Prepare the talk, Read 30 pages, Stand up, Stretch, Tidy the desk"))
        inAnyOrder(all.dayReflections.map { line($0.day.description, $0.level.map { "\($0)" }, $0.bestItemId.map(name)) }, since(18, "2026-11-02 4 Pay rent"))
        inAnyOrder(all.dayDiaries.map { line($0.day.description, $0.text) }, since(19, "2026-11-02 A good start."))
        try store.close()
    }
}
