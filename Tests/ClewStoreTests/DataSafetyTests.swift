import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

/// SPEC 12 (data safety): the copy before an update, refusing a newer database,
/// recovery when the data won't open, and failed backups that say why.
private func day(_ s: String) -> LocalDay { LocalDay(string: s)! }

private struct Box {
    let dir = OwnFolder.place()
    var db: URL { dir.appendingPathComponent("clew.sqlite") }
    var backups: Backups { Backups(databaseURL: db) }

    func clew(_ store: SQLiteStore) -> Clew {
        struct C: ClewDomain.Clock { func now() -> Date { Date(timeIntervalSince1970: 1_800_000_000) } }
        struct Z: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "UTC")! } }
        return Clew(store: store, clock: C(), zones: Z())
    }

    /// A database at today's schema holding the given task titles, closed.
    func make(_ titles: [String]) throws {
        let store = try SQLiteStore.open(at: db, copyBeforeUpdate: nil)
        for t in titles { _ = try clew(store).addItem(NewItem(title: t, shape: .habit(.daily))) }
        try store.close()
    }

    func titles(at url: URL) throws -> [String] {
        let q = try DatabaseQueue(path: url.path)
        defer { try? q.close() }
        return try q.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") }
    }

    /// An unpacked copy of a backup file, to look inside.
    func unpacked(_ entry: Backups.Entry) throws -> URL {
        let url = dir.appendingPathComponent("look-\(UUID().uuidString).sqlite")
        try Backups.decompress(try Data(contentsOf: entry.url)).write(to: url)
        return url
    }

    func applied(at url: URL) throws -> Set<String> {
        let q = try DatabaseQueue(path: url.path)
        defer { try? q.close() }
        return try q.read { try String.fetchSet($0, sql: "SELECT identifier FROM grdb_migrations") }
    }

    /// Everything in the main file, so it can be copied alone.
    func checkpoint() throws {
        let q = try DatabaseQueue(path: db.path)
        try q.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        try q.close()
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: db.path + suffix) }
    }

    func updateCopies() -> [Backups.Entry] { backups.list().filter { $0.kind == .beforeUpdate } }

    /// The file can't be opened as a database (and has no side files).
    func damage() throws {
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: db.path + suffix) }
        try Data(repeating: 0x41, count: 8192).write(to: db)
    }
}

/// Today's migrations plus more: the database then has migrations still to run.
private func migrator(adding extra: [(String, Bool)]) -> DatabaseMigrator {
    var m = Schema.migrator
    for (name, works) in extra {
        m.registerMigration(name) { db in
            guard works else { throw DatabaseError(resultCode: .SQLITE_ERROR, message: "made to fail") }
            try db.create(table: name.replacingOccurrences(of: "-", with: "_")) { t in t.column("x", .integer) }
        }
    }
    return m
}

@Suite(.ownFolder) struct DataSafetyTests {
    // MARK: The copy before an update

    @Test func anUpdateCopyHoldsTheDataAsItWasBeforeMigrating() throws {
        let box = Box()
        try box.make(["A", "B"])
        let known = try box.applied(at: box.db)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"),
                                         migrator: migrator(adding: [("zz-new", true)]))
        try store.close()
        let copy = try #require(box.updateCopies().first)
        #expect(copy.day == day("2026-12-20") && box.updateCopies().count == 1)
        let inside = try box.unpacked(copy)
        #expect(try box.applied(at: inside) == known)                    // the old schema
        #expect(try box.titles(at: inside) == ["A", "B"])                // and its rows
        #expect(try box.applied(at: box.db) == known.union(["zz-new"]))  // the live one migrated
    }

    @Test func noUpdateCopyForANewOrUpToDateDatabase() throws {
        let box = Box()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))   // new: nothing to save
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))       // up to date
        try store.close()
        #expect(box.updateCopies().isEmpty)
    }

    @Test func aFailedUpdateCopyMigratesNothing() throws {
        let box = Box()
        try box.make(["A"])
        let known = try box.applied(at: box.db)
        try Data("in the way".utf8).write(to: box.backups.directory)     // Backups can't be a folder
        #expect(throws: StoreOpenError.self) {
            try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"),
                                 migrator: migrator(adding: [("zz-new", true)]))
        }
        #expect(try box.applied(at: box.db) == known)                    // not migrated
    }

    @Test func aDatabaseFromANewerClewIsRefusedAndLeftAlone() throws {
        let box = Box()
        try box.make(["A"])
        let q = try DatabaseQueue(path: box.db.path)
        try q.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')") }
        let cookie = try q.read { try Int.fetchOne($0, sql: "PRAGMA schema_version") }
        try q.close()
        let before = try box.applied(at: box.db)
        #expect(throws: StoreOpenError.newerVersion) {
            try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"),
                                 migrator: migrator(adding: [("zz-new", true)]))
        }
        #expect(try box.applied(at: box.db) == before)                   // nothing migrated
        #expect(box.updateCopies().isEmpty)                              // nor copied
        let after = try DatabaseQueue(path: box.db.path)
        #expect(try after.read { try Int.fetchOne($0, sql: "PRAGMA schema_version") } == cookie)   // nor its schema touched
        try after.close()
    }

    @Test func aNewerClewsUncheckpointedWALIsLeftAlone() throws {
        // A newer Clew stopped with committed writes still in its WAL.
        let box = Box()
        let other = Box()
        try other.make(["A"])
        let pool = try DatabasePool(path: other.db.path)
        try pool.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')") }
        try FileManager.default.createDirectory(at: box.dir, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            try FileManager.default.copyItem(atPath: other.db.path + suffix, toPath: box.db.path + suffix)
        }
        try pool.close()
        let main = try Data(contentsOf: box.db)
        let wal = try Data(contentsOf: URL(fileURLWithPath: box.db.path + "-wal"))
        #expect(!wal.isEmpty)
        #expect(throws: StoreOpenError.newerVersion) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20")) }
        #expect(try Data(contentsOf: box.db) == main)                    // not checkpointed into the file
        #expect(try Data(contentsOf: URL(fileURLWithPath: box.db.path + "-wal")) == wal)
    }

    @Test func aWALDatabaseWithoutItsSideFilesStillOpens() throws {
        let box = Box()
        let other = Box()
        try other.make(["A"])
        try FileManager.default.createDirectory(at: box.dir, withIntermediateDirectories: true)
        try other.checkpoint()
        try FileManager.default.copyItem(at: other.db, to: box.db)        // the main file alone
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["A"])
        try store.close()
    }

    @Test func repeatedFailingLaunchesKeepTheFirstUpdateCopy() throws {
        let box = Box()
        try box.make(["A"])
        let known = try box.applied(at: box.db)
        let failing = migrator(adding: [("zz-fails", false)])
        for _ in 0..<12 {
            #expect(throws: (any Error).self) {
                try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"), migrator: failing)
            }
        }
        let numbers = box.updateCopies().map { Backups.safetyNumber($0.url) }
        #expect(numbers.contains(1) && numbers.count == 11)              // the first, and the newest ten
        let first = try #require(box.updateCopies().first { Backups.safetyNumber($0.url) == 1 })
        #expect(try box.applied(at: box.unpacked(first)) == known)
    }

    @Test func dataChangedBetweenFailedUpdatesIsCopiedAgain() throws {
        let box = Box()
        try box.make(["A"])
        let failing = migrator(adding: [("zz-fails", false)])
        #expect(throws: (any Error).self) {
            try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"), migrator: failing)
        }
        // Back in the older Clew, a task added; then the update tried again.
        let older = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(older).addItem(NewItem(title: "B", shape: .habit(.daily)))
        try older.close()
        #expect(throws: (any Error).self) {
            try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-21"), migrator: failing)
        }
        let newest = try #require(box.updateCopies().max { Backups.safetyNumber($0.url) < Backups.safetyNumber($1.url) })
        #expect(try box.titles(at: box.unpacked(newest)) == ["A", "B"])
    }

    @Test func theFirstCopyOfAnUpdateOutlastsSlowPartialMigrations() throws {
        let box = Box()
        try box.make(["A"])
        let known = try box.applied(at: box.db)
        final class Flag: @unchecked Sendable { var failAt = 0 }
        let flag = Flag()
        var m = Schema.migrator
        for j in 1...4 {
            m.registerMigration("zz-\(j)") { db in
                if j == flag.failAt { throw DatabaseError(resultCode: .SQLITE_ERROR, message: "made to fail") }
                try db.create(table: "zz\(j)") { t in t.column("x", .integer) }
            }
        }
        // Each launch, days apart, gets one migration further before failing; the last works.
        for (launch, d) in ["2026-12-01", "2026-12-05", "2026-12-09"].enumerated() {
            flag.failAt = launch + 2
            #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day(d), migrator: m) }
        }
        flag.failAt = 0
        try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-15"), migrator: m).close()
        let first = try #require(box.updateCopies().first { Backups.safetyNumber($0.url) == 1 })
        #expect(try box.applied(at: box.unpacked(first)) == known)       // from before the update began
    }

    @Test func aRestoreAppliedAtLaunchNeedsNoSecondCopy() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try box.backups.stageRestore(backup, current: store, today: day("2026-12-20")) {}
        try store.close()                                                // quit before the swap
        let reopened = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"),
                                            migrator: migrator(adding: [("zz-new", true)]))
        try reopened.close()
        #expect(box.updateCopies().isEmpty)
        #expect(try box.applied(at: box.db).contains("zz-new"))
    }

    @Test func aPartialMigrationMakesASecondCopyAndKeepsTheFirst() throws {
        let box = Box()
        try box.make(["A"])
        let known = try box.applied(at: box.db)
        let halfway = migrator(adding: [("zz-works", true), ("zz-fails", false)])
        for _ in 0..<2 {
            #expect(throws: (any Error).self) {
                try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"), migrator: halfway)
            }
        }
        let copies = box.updateCopies().sorted { Backups.safetyNumber($0.url) < Backups.safetyNumber($1.url) }
        #expect(copies.count == 2)
        #expect(try box.applied(at: box.unpacked(copies[0])) == known)                         // before the update
        #expect(try box.applied(at: box.unpacked(copies[1])) == known.union(["zz-works"]))     // the half-way state
    }

    @Test func updateCopiesHaveTheirOwnRotation() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        try box.backups.safetyCopy(store, today: day("2026-12-20"))
        for applied in 1...12 { try box.backups.updateCopy(from: store.writer, today: day("2026-12-20"), applied: applied, target: applied + 1) }
        let numbers = Set(box.updateCopies().map { Backups.safetyNumber($0.url) })
        #expect(numbers == Set(3...12))                                         // at most 10, the newest
        #expect(box.backups.list().filter(\.isSafetyCopy).count == 1)           // a restore's copy untouched
        #expect(try box.backups.backUpIfNeeded(store, today: day("2026-12-20")) != nil)   // today's daily still made
        try store.close()
    }

    @Test func theDailyPruneLeavesOldUpdateCopies() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        try box.backups.updateCopy(from: store.writer, today: day("2025-01-01"), applied: 18, target: 19)
        // Nine older weeks (the rotation keeps eight), then today.
        for week in 0..<9 { try box.backups.backUpIfNeeded(store, today: day("2026-09-01").adding(days: 7 * week)) }
        try box.backups.backUpIfNeeded(store, today: day("2026-12-20"))
        #expect(box.updateCopies().map(\.day) == [day("2025-01-01")])
        try store.close()
    }

    // MARK: Recovery when the data won't open

    @Test func recoveryBringsABackupBackAndKeepsTheFilesThatWouldntOpen() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        try box.damage()
        try Data("side".utf8).write(to: URL(fileURLWithPath: box.db.path + "-wal"))
        #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20")) }
        try Data("shared".utf8).write(to: URL(fileURLWithPath: box.db.path + "-shm"))
        try Data("undo".utf8).write(to: URL(fileURLWithPath: box.db.path + "-journal"))
        try box.backups.recover(backup, today: day("2026-12-20"))
        let reopened = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try reopened.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["A"])
        try reopened.close()
        let kept = try FileManager.default.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil)
        #expect(kept.count == 1)
        let folder = try #require(kept.first)
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite")) == Data(repeating: 0x41, count: 8192))
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-wal")) == Data("side".utf8))
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-shm")) == Data("shared".utf8))
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-journal")) == Data("undo".utf8))
    }

    @Test func twoRecoveriesInARowKeepBothSetsOfFiles() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        for _ in 0..<2 {
            try box.damage()
            try box.backups.recover(backup, today: day("2026-12-20"))
        }
        let kept = try FileManager.default.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil)
        #expect(kept.count == 2)
        for folder in kept { #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("clew.sqlite").path)) }
    }

    @Test func recoveryMigratesTheBackupFirstAndChangesNothingIfThatFails() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        try box.damage()
        #expect(throws: (any Error).self) {
            try box.backups.recover(backup, today: day("2026-12-20"), migrator: migrator(adding: [("zz-fails", false)]))
        }
        #expect(try Data(contentsOf: box.db) == Data(repeating: 0x41, count: 8192))       // untouched
        #expect(!FileManager.default.fileExists(atPath: box.backups.unopenedDirectory.path))
        try box.backups.recover(backup, today: day("2026-12-20"), migrator: migrator(adding: [("zz-new", true)]))
        #expect(try box.applied(at: box.db).contains("zz-new"))                           // migrated before the swap
    }

    @Test func aDamagedOrNewerBackupIsRefusedAndNothingChanges() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.writer.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')") }
        let newer = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-20")))
        try store.close()
        try box.damage()
        try Data("not compressed".utf8).write(to: backup.url)
        #expect(throws: BackupError.damaged) { try box.backups.recover(backup, today: day("2026-12-21")) }
        #expect(throws: BackupError.newerVersion) { try box.backups.recover(newer, today: day("2026-12-21")) }
        #expect(try Data(contentsOf: box.db) == Data(repeating: 0x41, count: 8192))
        #expect(!FileManager.default.fileExists(atPath: box.backups.unopenedDirectory.path))
    }

    @Test func recoveryWinsOverARestoreStagedEarlier() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let older = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-18")))
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        let newer = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try box.backups.stageRestore(older, current: store, today: day("2026-12-20")) {}
        try store.close()                                                // the swap never happened
        try box.damage()
        try box.backups.recover(newer, today: day("2026-12-20"))
        let reopened = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try reopened.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted() == ["A", "B"])
        try reopened.close()
    }

    @Test func aRecoveryStoppedAfterTheOriginalsMovedEndsWithTheBackup() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        try box.damage()
        struct Stop: Error {}
        #expect(throws: Stop.self) {
            try box.backups.recover(backup, today: day("2026-12-20"), migrator: Schema.migrator) { throw Stop() }
        }
        let reopened = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try reopened.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["A"])
        try reopened.close()
    }

    @Test func aRefusedRecoveryKeepsAStagedRestore() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let older = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-18")))
        try store.writer.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')") }
        let newer = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.writer.write { try $0.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v99-from-the-future'") }
        try box.backups.stageRestore(older, current: store, today: day("2026-12-20")) {}
        try store.close()
        #expect(throws: BackupError.newerVersion) { try box.backups.recover(newer, today: day("2026-12-20")) }
        #expect(FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
    }

    /// The error screen after a Restore that stopped with the data (A, and B only in its
    /// log) set aside. Returns the backup to choose there, with A alone.
    private func stoppedRestore(_ box: Box) throws -> Backups.Entry {
        let fm = FileManager.default, path = box.db.path
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.writer.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        for suffix in ["", "-wal"] { try fm.copyItem(atPath: path + suffix, toPath: path + ".replaced" + suffix) }
        try box.backups.stageRestore(backup, current: store, today: day("2026-12-20")) {}
        try store.close()
        for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: path + suffix) }
        return backup
    }

    /// Choosing a backup there drops the stopped restore. The data it had set aside goes
    /// back first, so it is there if this one fails.
    @Test func aRecoveryThatFailsAfterAStoppedRestoreLeavesTheData() throws {
        let box = Box(), fm = FileManager.default, path = box.db.path
        let backup = try stoppedRestore(box)
        // It can't go back: the restore stays staged, the only sign that a swap was stopped.
        try fm.setAttributes([.immutable: true], ofItemAtPath: path + ".replaced-wal")
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: path + ".replaced-wal") }
        #expect(throws: (any Error).self) { try box.backups.recover(backup, today: day("2026-12-20")) }
        #expect(!fm.fileExists(atPath: path) && fm.fileExists(atPath: box.backups.pendingRestoreURL.path))
        try fm.setAttributes([.immutable: false], ofItemAtPath: path + ".replaced-wal")

        try Data().write(to: box.backups.unopenedDirectory)                 // no folder can be made there
        #expect(throws: (any Error).self) { try box.backups.recover(backup, today: day("2026-12-20")) }
        #expect(!fm.fileExists(atPath: box.backups.pendingRestoreURL.path))
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted() == ["A", "B"])
        try store.close()
    }

    /// And if it works, the data is kept whole with the files that wouldn't open.
    @Test func aRecoveryAfterAStoppedRestoreKeepsTheDataAndItsLog() throws {
        let box = Box(), fm = FileManager.default
        try box.backups.recover(try stoppedRestore(box), today: day("2026-12-20"))
        #expect(try box.titles(at: box.db) == ["A"])
        let kept = try #require(try fm.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil).first)
        #expect(try box.titles(at: kept.appendingPathComponent("clew.sqlite")) == ["A", "B"])
        #expect(try fm.contentsOfDirectory(atPath: box.dir.path).filter { $0.contains(".replaced") } == [])
    }

    /// As in a restore's swap, the main file is moved first, or its log could end up in
    /// `Unopened` without it.
    @Test func aRecoveryMovesTheMainFileBeforeItsLog() throws {
        let box = Box(), fm = FileManager.default
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.close()
        try Data("log".utf8).write(to: URL(fileURLWithPath: box.db.path + "-wal"))
        try fm.setAttributes([.immutable: true], ofItemAtPath: box.db.path)  // can't be moved
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: box.db.path) }
        #expect(throws: (any Error).self) { try box.backups.recover(backup, today: day("2026-12-20")) }
        #expect(try Data(contentsOf: URL(fileURLWithPath: box.db.path + "-wal")) == Data("log".utf8))
        #expect(!fm.fileExists(atPath: box.backups.recoveryMarkerURL.path))
    }

    /// With nothing staged, what is set aside is an earlier restore's: not moved here either.
    @Test func aRecoveryLeavesAnEarlierRestoresDataAside() throws {
        let box = Box(), fm = FileManager.default
        let backup = try stoppedRestore(box)
        try fm.removeItem(at: box.backups.pendingRestoreURL)
        try box.backups.recover(backup, today: day("2026-12-20"))
        #expect(try box.titles(at: box.db) == ["A"])
        #expect(try fm.contentsOfDirectory(atPath: box.dir.path).filter { $0.contains(".replaced") }.sorted()
                == ["clew.sqlite.replaced", "clew.sqlite.replaced-wal"])
    }

    @Test func aWellCompressedFileThatIsntClewsIsNotRecovered() throws {
        let box = Box()
        try box.make(["A"])
        try box.damage()
        let other = box.dir.appendingPathComponent("other.sqlite")
        let queue = try DatabaseQueue(path: other.path)
        try queue.write { try $0.execute(sql: "CREATE TABLE notes (text TEXT)") }
        try queue.close()
        try FileManager.default.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        try Backups.compress(try Data(contentsOf: other)).write(to: box.backups.directory.appendingPathComponent("clew-2026-12-19.backup"))
        let entry = try #require(box.backups.list().first)
        #expect(throws: BackupError.damaged) { try box.backups.recover(entry, today: day("2026-12-20")) }
        #expect(try Data(contentsOf: box.db) == Data(repeating: 0x41, count: 8192))
    }

    /// A checked backup at the recovery's candidate place, made by another box.
    private func candidate(_ box: Box, titled title: String) throws {
        let other = Box()
        try other.make([title])
        try other.checkpoint()
        try FileManager.default.copyItem(at: other.db, to: box.backups.recoveringURL)
    }

    @Test func aRecoveryStoppedMidSwapIsFinishedAtTheNextOpen() throws {
        let box = Box()
        try box.make(["Original"])
        try box.checkpoint()                                             // its data in the main file
        let fm = FileManager.default
        // The main file moved aside, its -wal not yet, the backup not yet moved in.
        let folder = box.backups.unopenedDirectory.appendingPathComponent("2026-12-20-test", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try candidate(box, titled: "Recovered")
        try folder.path.write(to: box.backups.recoveryMarkerURL, atomically: true, encoding: .utf8)
        try fm.moveItem(at: box.db, to: folder.appendingPathComponent("clew.sqlite"))
        try Data("left behind".utf8).write(to: URL(fileURLWithPath: box.db.path + "-wal"))
        try Data("shared".utf8).write(to: URL(fileURLWithPath: box.db.path + "-shm"))
        try Data("undo".utf8).write(to: URL(fileURLWithPath: box.db.path + "-journal"))
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["Recovered"])
        try store.close()
        #expect(!fm.fileExists(atPath: box.backups.recoveryMarkerURL.path))
        #expect(!fm.fileExists(atPath: box.backups.recoveringURL.path))
        let look = box.dir.appendingPathComponent("look.sqlite")                       // without the junk -wal
        try fm.copyItem(at: folder.appendingPathComponent("clew.sqlite"), to: look)
        #expect(try box.titles(at: look) == ["Original"])                                     // kept
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-wal")) == Data("left behind".utf8))
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-shm")) == Data("shared".utf8))
        #expect(try Data(contentsOf: folder.appendingPathComponent("clew.sqlite-journal")) == Data("undo".utf8))
    }

    @Test func aRecoveryStoppedBeforeAnythingMovedKeepsTheData() throws {
        let box = Box()
        try box.make(["Original"])
        let fm = FileManager.default
        let folder = box.backups.unopenedDirectory.appendingPathComponent("2026-12-20-test", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try candidate(box, titled: "Recovered")
        try folder.path.write(to: box.backups.recoveryMarkerURL, atomically: true, encoding: .utf8)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["Original"])
        try store.close()
        #expect(!fm.fileExists(atPath: box.backups.recoveryMarkerURL.path))
        #expect(!fm.fileExists(atPath: box.backups.recoveringURL.path))
        #expect(!fm.fileExists(atPath: folder.path))                     // empty, so removed
    }

    @Test func aRecoveryThatCantBeFinishedNeverStartsEmpty() throws {
        let box = Box()
        try box.make(["Original"])
        let fm = FileManager.default
        let opened = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let other = try #require(try box.backups.backUpIfNeeded(opened, today: day("2026-12-19")))
        try opened.close()
        let folder = box.backups.unopenedDirectory.appendingPathComponent("2026-12-20-test", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try candidate(box, titled: "Recovered")
        try folder.path.write(to: box.backups.recoveryMarkerURL, atomically: true, encoding: .utf8)
        try fm.moveItem(at: box.db, to: folder.appendingPathComponent("clew.sqlite"))
        try Data("left behind".utf8).write(to: URL(fileURLWithPath: box.db.path + "-wal"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)   // the -wal can't join it
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(!fm.fileExists(atPath: box.db.path))                     // no empty database made
        #expect(fm.fileExists(atPath: box.backups.recoveryMarkerURL.path) && fm.fileExists(atPath: box.backups.recoveringURL.path))
        // Choosing another backup then is refused too: the pending one is finished
        // first, and the -wal stays beside its file's place, not in a second folder.
        let pending = try Data(contentsOf: box.backups.recoveringURL)
        let marker = try Data(contentsOf: box.backups.recoveryMarkerURL)
        #expect(throws: (any Error).self) { try box.backups.recover(other, today: day("2026-12-20")) }
        #expect(try Data(contentsOf: box.backups.recoveringURL) == pending)       // the same one, untouched
        #expect(try Data(contentsOf: box.backups.recoveryMarkerURL) == marker)
        #expect(try fm.contentsOfDirectory(atPath: box.backups.unopenedDirectory.path) == ["2026-12-20-test"])
        #expect(fm.fileExists(atPath: box.db.path + "-wal"))
    }

    @Test func aRecoveryStoppedAfterTheSwapIsKeptAtTheNextOpen() throws {
        let box = Box()
        try box.make(["Recovered"])
        let fm = FileManager.default
        let folder = box.backups.unopenedDirectory.appendingPathComponent("2026-12-20-test", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 8192).write(to: folder.appendingPathComponent("clew.sqlite"))
        try folder.path.write(to: box.backups.recoveryMarkerURL, atomically: true, encoding: .utf8)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["Recovered"])
        try store.close()
        #expect(!fm.fileExists(atPath: box.backups.recoveryMarkerURL.path))
        #expect(fm.fileExists(atPath: folder.appendingPathComponent("clew.sqlite").path))   // the unopened file stays
    }

    @Test func aRestoreOfABackupFromANewerClewIsRefusedBeforeAnythingChanges() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        try store.writer.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')") }
        let newer = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-12-19")))
        try store.writer.write { try $0.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = 'v99-from-the-future'") }
        #expect(throws: BackupError.newerVersion) {
            try box.backups.stageRestore(newer, current: store, today: day("2026-12-20")) {}
        }
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))   // nothing staged
        #expect(box.backups.list().filter(\.isSafetyCopy).isEmpty)                              // nor copied
        try store.close()
    }

    // MARK: The data file is missing or empty

    /// Data with "A" in a backup and in the file, and "B" only in the file's log, closed as a
    /// quit leaves it (the log is still there).
    private func dataWithABackup(_ box: Box) throws {
        let live = Box()
        let store = try SQLiteStore.open(at: live.db, copyBeforeUpdate: nil)
        _ = try live.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try store.writer.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        try live.backups.backUpIfNeeded(store, today: day("2026-12-19"))
        _ = try live.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        try FileManager.default.copyItem(at: live.dir, to: box.dir)          // with its log, as it is now
        try store.close()
        try #require(try Data(contentsOf: URL(fileURLWithPath: box.db.path + "-wal")).count > 0)
    }

    /// Removes the data file (or, `file: "empty"`, all that is in it), and the log or what is in it.
    private func leave(_ left: String, of box: Box, file: String = "missing") throws {
        let fm = FileManager.default
        try fm.removeItem(at: box.db)
        if file == "empty" { try Data().write(to: box.db) }
        switch left {
        case "all of the log": break
        case "an empty log": try Data().write(to: URL(fileURLWithPath: box.db.path + "-wal"))
        default:
            for suffix in ["-wal", "-shm"] { try fm.removeItem(atPath: box.db.path + suffix) }
            if left == "a journal" { try Data("pages".utf8).write(to: URL(fileURLWithPath: box.db.path + "-journal")) }
        }
        try #require(fm.fileExists(atPath: box.db.path + "-shm") == left.hasSuffix("log"))
    }

    @Test func missingDataWithBackupsNeverStartsEmpty() throws {
        let box = Box(), fm = FileManager.default, away = box.dir.appendingPathComponent("away")
        try dataWithABackup(box)
        try fm.moveItem(at: box.db, to: away)
        for _ in 1...2 {                                                     // a second launch too
            #expect(throws: StoreOpenError.missing) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20")) }
            #expect(!fm.fileExists(atPath: box.db.path))
        }
        try fm.moveItem(at: away, to: box.db)                                // put back: all of it, the log's too
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted() == ["A", "B"])
        try store.close()
    }

    /// SQLite would take the empty file for a new database, and remove the log.
    @Test func emptyDataWithBackupsNeverStartsEmpty() throws {
        let box = Box(), wal = URL(fileURLWithPath: box.db.path + "-wal")
        try dataWithABackup(box)
        let file = try Data(contentsOf: box.db), log = try Data(contentsOf: wal)
        try Data().write(to: box.db)
        for _ in 1...2 {                                                     // a second launch too
            #expect(throws: StoreOpenError.missing) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20")) }
            #expect(try Data(contentsOf: box.db).isEmpty)
            #expect(try Data(contentsOf: wal) == log)
        }
        try file.write(to: box.db)                                           // put back: all of it, the log's too
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted() == ["A", "B"])
        try store.close()
    }

    /// Only 0 bytes is empty: a file cut short has something in it, so it won't open, and a
    /// recovery keeps it.
    @Test func aDataFileCutShortIsNotTakenForAnEmptyOne() throws {
        let box = Box(), short = Data(repeating: 0x41, count: 100)
        try dataWithABackup(box)
        try leave("nothing", of: box)
        try short.write(to: box.db)
        #expect(throws: DatabaseError.self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20")) }
        try box.backups.recover(try #require(box.backups.list().first), today: day("2026-12-20"))
        let kept = try #require(try FileManager.default.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil).first)
        #expect(try Data(contentsOf: kept.appendingPathComponent("clew.sqlite")) == short)
    }

    /// Nobody has used Clew here: an empty Backups folder says no more than none, nor does an
    /// empty file, which a first launch that was cut short leaves.
    @Test(arguments: ["missing", "empty"])
    func aFirstLaunchStartsEmpty(file: String) throws {
        let box = Box()
        try FileManager.default.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        if file == "empty" { try Data().write(to: box.db) }
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.isEmpty)
        try store.close()
    }

    @Test(arguments: ["missing", "empty"])
    func missingDataWithBackupsThatCantBeReadDoesntStartEmpty(file: String) throws {
        let box = Box(), fm = FileManager.default
        try dataWithABackup(box)
        try leave("all of the log", of: box, file: file)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: box.backups.directory.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.backups.directory.path) }
        #expect(throws: StoreOpenError.missing) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(Backups.isMissingOrEmpty(box.db) && fm.fileExists(atPath: box.db.path) == (file == "empty"))   // as it was
    }

    /// A staged restore that turns out damaged, with no data beside it.
    @Test(arguments: ["missing", "empty"])
    func aDamagedRestoreWithNoDataBesideItDoesntStartEmpty(file: String) throws {
        let box = Box(), fm = FileManager.default
        try dataWithABackup(box)
        try leave("all of the log", of: box, file: file)
        try Data("garbage".utf8).write(to: box.backups.pendingRestoreURL)
        #expect(throws: StoreOpenError.missing) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(Backups.isMissingOrEmpty(box.db) && fm.fileExists(atPath: box.db.path) == (file == "empty"))   // as it was
        #expect(!fm.fileExists(atPath: box.backups.pendingRestoreURL.path))  // looked at first, and dropped
    }

    /// The backup comes back. Kept files are only there if there were some: a folder left
    /// empty would have Trash say that Clew keeps data it couldn't open. So would an empty
    /// log and its index, which a quit leaves, or the empty file itself.
    @Test(arguments: ["all of the log", "a journal", "an empty log", "nothing"], ["missing", "empty"])
    func aBackupComesBackForMissingData(left: String, file: String) throws {
        let box = Box(), fm = FileManager.default, logLeft = ["all of the log", "a journal"].contains(left)
        let logSuffix = left == "a journal" ? "-journal" : "-wal"
        try dataWithABackup(box)
        try leave(left, of: box, file: file)
        let log = logLeft ? try Data(contentsOf: URL(fileURLWithPath: box.db.path + logSuffix)) : nil
        try box.backups.recover(try #require(box.backups.list().first), today: day("2026-12-20"))
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["A"])
        #expect(box.backups.hasUnopened == logLeft)
        let kept = try? fm.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil).first
        #expect(kept.flatMap { try? Data(contentsOf: $0.appendingPathComponent("clew.sqlite" + logSuffix)) } == log)
        #expect(kept.map { fm.fileExists(atPath: $0.appendingPathComponent("clew.sqlite").path) } != true)
        try store.close()
    }

    /// The same when a quit stopped that recovery, before the backup moved in or right after.
    @Test(arguments: [false, true])
    func aStoppedRecoveryOfMissingDataLeavesNoEmptyFolder(movedIn: Bool) throws {
        let box = Box(), fm = FileManager.default
        let folder = box.backups.unopenedDirectory.appendingPathComponent("2026-12-20-test", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try candidate(box, titled: "Recovered")
        try folder.path.write(to: box.backups.recoveryMarkerURL, atomically: true, encoding: .utf8)
        if movedIn { try fm.moveItem(at: box.backups.recoveringURL, to: box.db) }
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title) == ["Recovered"])
        #expect(!box.backups.hasUnopened)
        try store.close()
    }

    /// Start fresh: nothing of the missing data, its log kept, the backup still there.
    @Test(arguments: ["missing", "empty"])
    func startingFreshIsEmptyAndKeepsTheLogAndTheBackups(file: String) throws {
        let box = Box(), fm = FileManager.default
        try dataWithABackup(box)
        try leave("all of the log", of: box, file: file)
        let log = try Data(contentsOf: URL(fileURLWithPath: box.db.path + "-wal"))
        let store = try SQLiteStore.openFresh(at: box.db, today: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.isEmpty)
        let kept = try #require(try fm.contentsOfDirectory(at: box.backups.unopenedDirectory, includingPropertiesForKeys: nil).first)
        #expect(try Data(contentsOf: kept.appendingPathComponent("clew.sqlite-wal")) == log)
        #expect(box.backups.list().map(\.day) == [day("2026-12-19")])
        try store.close()
        let again = try SQLiteStore.open(at: box.db, copyBeforeUpdate: day("2026-12-20"))   // an ordinary launch after it
        try again.close()
    }

    @Test(arguments: ["an empty log", "nothing"], ["missing", "empty"])
    func startingFreshKeepsNoEmptyFiles(left: String, file: String) throws {
        let box = Box()
        try dataWithABackup(box)
        try leave(left, of: box, file: file)
        let store = try SQLiteStore.openFresh(at: box.db, today: day("2026-12-20"))
        #expect(!box.backups.hasUnopened)
        try store.close()
    }

    /// Put back just before Start fresh was pressed: the data opens, all of it.
    @Test func startingFreshNeverReplacesDataThatIsBack() throws {
        let box = Box()
        try dataWithABackup(box)
        let store = try SQLiteStore.openFresh(at: box.db, today: day("2026-12-20"))
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted() == ["A", "B"])
        #expect(!box.backups.hasUnopened)
        try store.close()
    }

    // MARK: Failed backups say why

    @Test func aBackupFolderThatCantBeReadIsReported() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        try Data("in the way".utf8).write(to: box.backups.directory)
        #expect(throws: BackupFailure.self) { try box.backups.backUpIfNeeded(store, today: day("2026-12-20")) }
        do { try box.backups.backUpIfNeeded(store, today: day("2026-12-20")) } catch let f as BackupFailure {
            #expect(f.kind == .folderUnreadable)
        }
        try store.close()
    }

    @Test func aBackupThatCantBeWrittenIsReported() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let fm = FileManager.default
        try fm.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: box.backups.directory.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.backups.directory.path) }
        var kind: BackupFailure.Kind?
        do { try box.backups.backUpIfNeeded(store, today: day("2026-12-20")) } catch let f as BackupFailure { kind = f.kind }
        #expect(kind == .couldNotSave)
        try store.close()
    }

    @Test func oldBackupsThatCantBeRemovedAreReported() throws {
        let box = Box()
        try box.make(["A"])
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let fm = FileManager.default
        // Eight weekly copies the retention keeps, and an older one past them that can't
        // be deleted: a folder holding a read-only folder with a file in it.
        try fm.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        for week in 1...8 {
            try Data("w".utf8).write(to: box.backups.directory.appendingPathComponent("clew-\(day("2025-01-01").adding(days: 7 * week)).backup"))
        }
        let old = box.backups.directory.appendingPathComponent("clew-2025-01-01.backup", isDirectory: true)
        let locked = old.appendingPathComponent("locked", isDirectory: true)
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locked.appendingPathComponent("f"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        var kind: BackupFailure.Kind?
        do { try box.backups.backUpIfNeeded(store, today: day("2026-12-20")) } catch let f as BackupFailure { kind = f.kind }
        #expect(kind == .couldNotPrune)
        #expect(box.backups.list().contains { $0.day == day("2026-12-20") && $0.kind == .daily })   // today's was made
        try store.close()
    }
}
