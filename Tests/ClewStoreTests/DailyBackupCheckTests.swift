import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

private func day(_ s: String) -> LocalDay { LocalDay(string: s)! }

/// SPEC 12 (2026-12-28): damaged data that still opens is never saved as a daily backup,
/// so it can't push the sound ones out; and Restore works on it.
@Suite(.ownFolder) struct DailyBackupCheckTests {
    enum Damage: String, CaseIterable {
        /// A page of garbage in a table that the list can do without.
        case unreadTable
        /// The same in the tasks: Today can't be read.
        case tasks
        /// An index that disagrees with its table: every row still reads.
        case index
    }

    private struct Box {
        let dir = OwnFolder.place()
        var db: URL { dir.appendingPathComponent("clew.sqlite") }
        var backups: Backups { Backups(databaseURL: db) }

        func titles(_ store: SQLiteStore) throws -> [String] {
            try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted()
        }

        /// Two tasks and a diary day, closed, all in the one file.
        func make() throws {
            struct C: ClewDomain.Clock { func now() -> Date { Date(timeIntervalSince1970: 1_800_000_000) } }
            struct Z: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "UTC")! } }
            let store = try SQLiteStore.open(at: db, copyBeforeUpdate: nil)
            let clew = Clew(store: store, clock: C(), zones: Z())
            for title in ["A", "B"] { _ = try clew.addItem(NewItem(title: title, shape: .habit(.daily))) }
            try store.writer.write { try $0.execute(sql: "INSERT INTO dayDiary VALUES ('2026-12-01', 'x', '2026-12-01 10:00:00.000')") }
            try store.close()
            let queue = try DatabaseQueue(path: db.path)
            try queue.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
            try queue.close()
            removeSideFiles()
        }

        func removeSideFiles() { for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: db.path + suffix) } }

        /// Damages the closed file. (A page of 0x41, as from a bad disk block.)
        func damage(_ kind: Damage) throws {
            let name = switch kind {
            case .unreadTable: "dayDiary"
            case .tasks: "item"
            case .index: "sqlite_autoindex_dayDiary_1"
            }
            let queue = try DatabaseQueue(path: db.path)
            let (page, size) = try queue.read { db in
                (try #require(try Int.fetchOne(db, sql: "SELECT rootpage FROM sqlite_master WHERE name = ?", arguments: [name])),
                 try #require(try Int.fetchOne(db, sql: "PRAGMA page_size")))
            }
            try queue.close()
            removeSideFiles()
            var data = try Data(contentsOf: db)
            let range = (page - 1) * size..<page * size
            if kind == .index {
                let key = try #require(data.range(of: Data("2026-12-01".utf8), in: range))
                data.replaceSubrange(key, with: Data("2026-12-02".utf8))
            } else {
                data.replaceSubrange(range, with: Data(repeating: 0x41, count: size))
            }
            try data.write(to: db)
        }

        func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: backups.directory.path).sorted() }
    }

    private func failure(_ box: Box, _ store: SQLiteStore, _ today: String) -> BackupFailure.Kind? {
        do { try box.backups.backUpIfNeeded(store, today: day(today)); return nil } catch { return (error as? BackupFailure)?.kind }
    }

    /// Eight weekly backups that the rotation keeps and an older one it removes at the next
    /// save: all stay while the data is damaged. With sound data the same day, it goes.
    @Test(arguments: Damage.allCases) func damagedDataIsNotSavedAndRemovesNothing(_ kind: Damage) throws {
        let box = Box(), fm = FileManager.default
        try box.make()
        let sound = try Data(contentsOf: box.db)
        try fm.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        for week in 0...8 {
            try Data("w".utf8).write(to: box.backups.directory.appendingPathComponent("clew-\(day("2025-01-01").adding(days: 7 * week)).backup"))
        }
        let old = try box.files()
        try box.damage(kind)
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)     // it opens all the same
        if kind != .tasks { #expect(try box.titles(store) == ["A", "B"]) }
        #expect(failure(box, store, "2026-12-20") == .damaged)
        #expect(failure(box, store, "2026-12-21") == .damaged)
        #expect(try box.files() == old)                                         // and no working file left
        try store.close()

        box.removeSideFiles()
        try sound.write(to: box.db)
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(failure(box, store, "2026-12-21") == nil)
        #expect(try box.files() == (old.dropFirst() + ["clew-2026-12-21.backup"]))
        try store.close()
    }

    /// Damage in the list of tables that comes while Clew runs: the copy can't even be
    /// looked at, and SQLite says why. Damage too, not a failed save.
    @Test func damageThatStopsTheCheckIsDamageToo() throws {
        let box = Box()
        try box.make()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let other = try DatabaseQueue(path: box.db.path)
        try other.write { try $0.execute(sql: "UPDATE dayDiary SET text = 'z'") }
        try other.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        let file = try FileHandle(forUpdating: box.db)
        let data = try Data(contentsOf: box.db), words = Data("CREATE TABLE dayDiary".utf8)
        var from = data.startIndex
        while let next = data.range(of: words, in: from..<data.endIndex) {   // also where a page left an old copy
            try file.seek(toOffset: UInt64(next.lowerBound))
            try file.write(contentsOf: Data("XXXXXX".utf8))
            from = next.upperBound
        }
        #expect(from > data.startIndex)
        try file.close()
        // A write by another connection: the store lets go of the pages it had read before.
        try other.write { try $0.execute(sql: "UPDATE dayDiary SET text = 'y'") }
        try other.close()
        #expect(throws: DatabaseError.self) {
            let copy = try DatabaseQueue()
            try store.writer.backup(to: copy)
            try copy.read { _ = try String.fetchAll($0, sql: "PRAGMA integrity_check") }
        }
        #expect(failure(box, store, "2026-12-20") == .damaged)
        #expect(try box.files().isEmpty)
        try store.close()
    }

    /// Settings › Restore… while the open data is damaged: just when it is needed. The
    /// damaged data is kept as the copy from before the restore.
    @Test(arguments: Damage.allCases) func damagedDataCanBeReplacedByABackup(_ kind: Damage) throws {
        let box = Box()
        try box.make()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let entry = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        try box.damage(kind)
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(failure(box, store, "2026-12-20") == .damaged)
        try box.backups.stageRestore(entry, current: store, today: day("2026-12-20")) {}
        #expect(box.backups.list().contains { $0.kind == .beforeRestore && $0.day == day("2026-12-20") })
        try store.close()
        #expect(try Backups.applyPendingRestore(databaseURL: box.db))
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(failure(box, store, "2026-12-20") == nil)                       // sound again: saved
        try store.close()
    }

    /// An update isn't stopped by it either: the copy before it is made as before.
    @Test func damagedDataIsStillCopiedBeforeAnUpdate() throws {
        let box = Box()
        try box.make()
        try box.damage(.index)
        var newer = Schema.migrator
        newer.registerMigration("zz-new") { try $0.create(table: "zz") { $0.column("x", .integer) } }
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"), migrator: newer)
        #expect(box.backups.list().map(\.kind) == [.beforeUpdate])
        try store.close()
    }
}
