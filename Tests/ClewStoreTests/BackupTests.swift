import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

private func day(_ s: String) -> LocalDay { LocalDay(string: s)! }

/// Each test gets its own folder with a real file database.
private struct Sandbox {
    let dir = OwnFolder.place()
    var db: URL { dir.appendingPathComponent("clew.sqlite") }
    var backups: Backups { Backups(databaseURL: db) }

    func clew(_ store: SQLiteStore) -> Clew {
        struct C: ClewDomain.Clock { func now() -> Date { Date(timeIntervalSince1970: 1_800_000_000) } }
        struct Z: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "UTC")! } }
        return Clew(store: store, clock: C(), zones: Z())
    }

    func titles(_ store: SQLiteStore) throws -> [String] {
        try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.title).sorted()
    }
}

@Suite(.ownFolder) struct BackupTests {
    @Test func oneCompressedBackupPerDay() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let entry = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-09")))
        #expect(entry.day == day("2026-11-09") && !entry.isSafetyCopy)
        #expect(try box.backups.backUpIfNeeded(store, today: day("2026-11-09")) == nil) // not twice a day
        let raw = try Backups.decompress(try Data(contentsOf: entry.url))
        #expect(entry.bytes < raw.count)                                               // really compressed
        #expect(box.backups.list().count == 1)
        // Nothing else stays there: SQLite left a hidden -shm of 32 KB beside each (seen 2026-12-26).
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.backups.directory.path) == ["clew-2026-11-09.backup"])
    }

    @Test func pruningFollowsTheRetentionRule() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let first = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-08-01")))
        let content = try Data(contentsOf: first.url)
        let today = day("2026-11-09")
        let days = (0..<100).map { today.adding(days: -$0) }
        for d in days { try content.write(to: box.backups.directory.appendingPathComponent("clew-\(d).backup")) }
        try box.backups.prune(today: today)
        let left = Set(box.backups.list().map(\.day))
        #expect(left == BackupRetention.keep(days + [first.day], today: today))
        #expect(left.count == 22)
    }

    /// The whole cycle on real files: back up, change, restore (with a safety copy),
    /// then undo the restore from the safety copy.
    @Test func restoreSwapsInTheBackupAndCanBeUndone() throws {
        let box = Sandbox()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))

        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        #expect(try box.titles(store) == ["A", "B"])                       // nothing replaced while open
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)                             // applies the staged restore
        #expect(try box.titles(store) == ["A"])
        #expect(FileManager.default.fileExists(atPath: box.db.path + ".replaced"))

        let safety = try #require(box.backups.list().first { $0.isSafetyCopy })
        try box.backups.stageRestore(safety, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(box.backups.list().filter(\.isSafetyCopy).count == 2)
    }

    @Test func safetyCopiesNeverOverwriteEachOther() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let today = day("2026-11-09")
        var made: [String] = []
        for _ in 0..<6 { made.append(try box.backups.safetyCopy(store, today: today).lastPathComponent) }
        #expect(Set(made).count == 6)                                   // six distinct names
        let kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        #expect(Set(kept) == Set(made))                                 // all from this week stay
    }

    /// Restoring A, then B, then C, then D, looking for the right day: the copy of the data
    /// from before the first restore is still there (review 2026-12-07). A week on, only
    /// the newest few stay.
    @Test func safetyCopiesFromTheLastWeekAreAllKept() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let first = try box.backups.safetyCopy(store, today: day("2026-11-03")).lastPathComponent
        for _ in 0..<4 { try box.backups.safetyCopy(store, today: day("2026-11-09")) }
        var kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        #expect(kept.count == 5 && kept.contains(first))
        let late = try box.backups.safetyCopy(store, today: day("2026-11-17")).lastPathComponent
        kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        // The newest three by number; the other copies are over a week old (Nov 9 < Nov 10).
        #expect(kept.count == Backups.safetyCopiesKept && kept.contains(late) && !kept.contains(first))
    }

    /// "The last 7 days" is seven days, today included. The daily pass never prunes a
    /// safety copy: one may be picked in Restore right now (GPT review 2026-12-07).
    @Test func safetyCopiesAreKeptSevenDaysAndNeverByTheDailyPass() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let gone = try box.backups.safetyCopy(store, today: day("2026-11-03")).lastPathComponent
        let edge = try box.backups.safetyCopy(store, today: day("2026-11-04")).lastPathComponent
        for _ in 0..<2 { try box.backups.safetyCopy(store, today: day("2026-11-01")) }
        try box.backups.prune(today: day("2026-11-10"))
        #expect(box.backups.list().filter(\.isSafetyCopy).count == 4)          // the daily pass left them
        try box.backups.safetyCopy(store, today: day("2026-11-10"))
        let kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        #expect(kept.contains(edge) && !kept.contains(gone) && kept.count == 4)   // Nov 4–10 is the week
    }

    /// However recent, at most ten stay (disk use is bounded).
    @Test func atMostTenSafetyCopiesStay() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        var made: [String] = []
        for _ in 0..<12 { made.append(try box.backups.safetyCopy(store, today: day("2026-11-09")).lastPathComponent) }
        let kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        #expect(Backups.safetyCopiesMax == 10 && Set(kept) == Set(made.suffix(10)))
    }

    /// GPT review 2026-12-03: with the clock set back a day, the new copy has the oldest
    /// date; it is still the newest, and kept.
    @Test func theNewestSafetyCopyIsKeptWhenTheClockWentBack() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        for _ in 0..<3 { try box.backups.safetyCopy(store, today: day("2026-11-01")) }
        let made = try box.backups.safetyCopy(store, today: day("2026-10-25")).lastPathComponent   // set back
        try box.backups.safetyCopy(store, today: day("2026-11-20"))
        let kept = box.backups.list().filter(\.isSafetyCopy).map(\.url.lastPathComponent)
        // The newest three by number, though `made` has the oldest date; the others, over a
        // week old, went.
        #expect(kept.count == Backups.safetyCopiesKept && kept.contains(made))
        #expect(!kept.contains("clew-2026-11-01-before-restore-001.backup"))
    }

    @Test func aDamagedBackupIsRefusedAndNothingChanges() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try FileManager.default.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        let bad = box.backups.directory.appendingPathComponent("clew-2026-11-01.backup")
        try Data("not a database".utf8).write(to: bad)
        let entry = try #require(box.backups.list().first)
        #expect(throws: BackupError.damaged) { try box.backups.stageRestore(entry, current: store, today: day("2026-11-09"), quiet: {}) }
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
        #expect(try box.titles(store) == ["A"])
        #expect(!box.backups.list().contains { $0.isSafetyCopy })   // checked before any copy is made
        let left = try FileManager.default.contentsOfDirectory(atPath: box.dir.path)
        #expect(left.allSatisfy { !$0.contains(".restore") })        // nor a file being checked
    }

    /// A staged file left from an earlier run (Gemini review) is removed first: it must not
    /// be applied at the next launch, whatever happens to this restore.
    @Test func anOldStagedFileIsRemovedFirst() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try Backups.decompress(try Data(contentsOf: backup.url)).write(to: box.backups.pendingRestoreURL)
        try Data("not a database".utf8).write(to: backup.url)               // this restore fails
        #expect(throws: BackupError.damaged) { try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {}) }
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
    }

    /// GPT review 2026-12-02: with three safety copies kept, restoring the oldest made a
    /// fourth and pruned the chosen one before reading it ("damaged").
    @Test func restoringTheOldestSafetyCopyWorks() throws {
        let box = Sandbox()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let today = day("2026-11-09")
        for title in ["A", "B", "C"] {
            _ = try box.clew(store).addItem(NewItem(title: title, shape: .habit(.daily)))
            try box.backups.safetyCopy(store, today: day("2026-10-01"))   // old: pruned past the newest 3
        }
        let safety = box.backups.list().filter(\.isSafetyCopy)
        #expect(safety.count == Backups.safetyCopiesKept)
        let oldest = try #require(safety.last)                               // newest first: holds A only
        try box.backups.stageRestore(oldest, current: store, today: today, quiet: {})
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A"])
    }

    /// The copy made before a restore prunes old ones, but not the one being restored: that
    /// restore may fail (here its staged file is damaged by the next launch), and it may be
    /// the only copy of that data (GPT review 2026-12-26). It can be restored again, and a
    /// later restore of another backup prunes it as any other.
    @Test(arguments: [("2026-10-01", Backups.safetyCopiesKept), ("2026-11-09", Backups.safetyCopiesMax)])
    func aSafetyCopyBeingRestoredIsKept(made: String, limit: Int) throws {
        let box = Sandbox()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        func safety() -> [Backups.Entry] { box.backups.list().filter(\.isSafetyCopy) }          // newest first
        func safetyNames() -> [String] { safety().map(\.url.lastPathComponent) }
        func restore(_ entry: Backups.Entry, damaged: Bool = false) throws {
            try box.backups.stageRestore(entry, current: store, today: day("2026-11-09"), quiet: {})
            try store.close()
            if damaged { try Data("garbage".utf8).write(to: box.backups.pendingRestoreURL) }
            store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        }
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try box.backups.safetyCopy(store, today: day(made))
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        for _ in 1..<limit { try box.backups.safetyCopy(store, today: day(made)) }   // as many as are kept
        let oldest = try #require(safety().last)
        let name = oldest.url.lastPathComponent

        try restore(oldest, damaged: true)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(safetyNames().contains(name) && safetyNames().count == limit + 1)   // one more, for now
        try restore(oldest)
        #expect(try box.titles(store) == ["A"])
        #expect(safetyNames().contains(name) && safetyNames().count == limit + 1)   // the others still go

        try restore(try #require(safety().first))
        #expect(!safetyNames().contains(name) && safetyNames().count == limit)
    }

    /// A Backups folder that can be written but not listed looked empty, so the new safety
    /// copy was number 1 again and was written over the first one, here the very copy being
    /// restored (reviews 2026-12-26). The restore stops instead.
    @Test func aFolderThatCantBeListedStopsTheRestore() throws {
        let box = Sandbox(), fm = FileManager.default
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try box.backups.safetyCopy(store, today: day("2026-11-09"))
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        let first = try #require(box.backups.list().first)
        let content = try Data(contentsOf: first.url)
        try fm.setAttributes([.posixPermissions: 0o333], ofItemAtPath: box.backups.directory.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.backups.directory.path) }
        #expect(throws: (any Error).self) { try box.backups.stageRestore(first, current: store, today: day("2026-11-09"), quiet: {}) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: box.backups.directory.path)
        #expect(try Data(contentsOf: first.url) == content)
        #expect(box.backups.list().count == 1)
        #expect(!fm.fileExists(atPath: box.backups.pendingRestoreURL.path))
    }

    /// A write that `quiet` waits for (an import finishing) is in the safety copy, so
    /// undoing the restore brings it back (GPT review 2026-12-02).
    @Test func aWriteFinishingWhileQuietingIsInTheSafetyCopy() throws {
        let box = Sandbox()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        let clew = box.clew(store)
        var stagedTooEarly = true
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09")) {
            _ = try? clew.addItem(NewItem(title: "Imported", shape: .habit(.daily)))
            // A crash here (no safety copy yet) must not leave a restore for the next launch.
            stagedTooEarly = FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path)
        }
        #expect(!stagedTooEarly)
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A"])
        let safety = try #require(box.backups.list().first { $0.isSafetyCopy })
        try box.backups.stageRestore(safety, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "Imported"])
    }

    /// No safety copy, no restore: the staged file is removed, or the next launch would
    /// apply a restore that cannot be undone.
    @Test func aFailedSafetyCopyStagesNothing() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        let dir = box.backups.directory.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir)   // copies cannot be written
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir) }
        #expect(throws: (any Error).self) { try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {}) }
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
        let left = try FileManager.default.contentsOfDirectory(atPath: box.dir.path)
        #expect(left.allSatisfy { !$0.contains(".restore") })                // nor a file being checked
    }

    /// Compressed correctly, but the contents are not a Clew database: only the
    /// integrity check can catch this one.
    @Test func aWellCompressedButWrongFileIsRefused() throws {
        let box = Sandbox()
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try FileManager.default.createDirectory(at: box.backups.directory, withIntermediateDirectories: true)
        let other = box.dir.appendingPathComponent("other.sqlite")
        let queue = try DatabaseQueue(path: other.path)
        try queue.write { try $0.execute(sql: "CREATE TABLE notes (text TEXT)") }
        try queue.close()
        let wrong = box.backups.directory.appendingPathComponent("clew-2026-11-02.backup")
        try Backups.compress(try Data(contentsOf: other)).write(to: wrong)
        let entry = try #require(box.backups.list().first)
        #expect(throws: BackupError.damaged) { try box.backups.stageRestore(entry, current: store, today: day("2026-11-09"), quiet: {}) }
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
        #expect(try box.titles(store) == ["A"])
    }

    @Test func aDamagedStagedFileAtLaunchIsDiscardedAndTheAppStillOpens() throws {
        let box = Sandbox()
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try store.close()
        try Data("garbage".utf8).write(to: box.backups.pendingRestoreURL)
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A"])
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
    }

    /// The data (A in its file, B maybe only in its log) as a quit in the middle of a swap
    /// leaves it: the first `moved` of its files set aside, the others still in place.
    /// Staged is what the next launch finds.
    private func stoppedSwap(_ box: Sandbox, moved: Int, staged: Data?) throws {
        let fm = FileManager.default, path = box.db.path
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        try store.writer.writeWithoutTransaction { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        let files = ["", "-wal", "-shm"]
        for suffix in files { try fm.copyItem(atPath: path + suffix, toPath: path + ".kept" + suffix) }
        try store.close()
        for suffix in files { try? fm.removeItem(atPath: path + suffix) }
        for (n, suffix) in files.enumerated() {
            try fm.moveItem(atPath: path + ".kept" + suffix, toPath: path + (n < moved ? ".replaced" : "") + suffix)
        }
        try staged?.write(to: box.backups.pendingRestoreURL)
    }

    private func setAside(_ box: Sandbox) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: box.dir.path).filter { $0.contains(".replaced") }.sorted()
    }

    /// Clew quit in the middle of a Restore and the staged file is damaged at the next
    /// launch (a power cut can do both): it started with no tasks, and the data stayed in
    /// `clew.sqlite.replaced`.
    @Test(arguments: [1, 2, 3])
    func aSwapStoppedHalfwayWithADamagedStagedFilePutsTheDataBack(moved: Int) throws {
        let box = Sandbox()
        try stoppedSwap(box, moved: moved, staged: Data("garbage".utf8))
        // And an ended journal (zeros: SQLite plays nothing back).
        if moved == 3 { try Data(count: 512).write(to: URL(fileURLWithPath: box.db.path + ".replaced-journal")) }
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])                         // its log too
        #expect(try setAside(box) == [])
        #expect(!FileManager.default.fileExists(atPath: box.backups.pendingRestoreURL.path))
    }

    /// A log still in its place is the data's own. One set aside too is left from an
    /// earlier restore: it neither replaces that one nor stays, where Delete for good
    /// wouldn't look.
    @Test func aLogFromAnEarlierRestoreIsNotPutBack() throws {
        let box = Sandbox()
        try stoppedSwap(box, moved: 1, staged: Data("garbage".utf8))
        try Data("an earlier restore's".utf8).write(to: URL(fileURLWithPath: box.db.path + ".replaced-wal"))
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(try setAside(box) == [])
    }

    /// Putting the data back fails halfway: the data doesn't open, rather than empty or
    /// without its log, and the next launch finishes it.
    @Test(arguments: ["", "-wal"])
    func dataThatCantBePutBackNeverStartsEmpty(stuck: String) throws {
        let box = Sandbox(), fm = FileManager.default
        try stoppedSwap(box, moved: 3, staged: Data("garbage".utf8))
        let file = box.db.path + ".replaced" + stuck
        try fm.setAttributes([.immutable: true], ofItemAtPath: file)         // can't be moved
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: file) }
        #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(!fm.fileExists(atPath: box.db.path))
        #expect(fm.fileExists(atPath: box.backups.pendingRestoreURL.path))   // says that a swap was stopped
        try fm.setAttributes([.immutable: false], ofItemAtPath: file)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
    }

    /// What an earlier restore set aside goes before this swap begins. If it can't, nothing
    /// is swapped, and its file isn't gone before its log, which Delete for good would miss.
    /// The restore is dropped: once the files can go, no launch does it unasked.
    @Test func aRestoreThatCantBeginIsDroppedAndTheDataOpens() throws {
        let box = Sandbox(), fm = FileManager.default, aside = box.db.path + ".replaced"
        var store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        _ = try box.clew(store).addItem(NewItem(title: "A", shape: .habit(.daily)))
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        _ = try box.clew(store).addItem(NewItem(title: "B", shape: .habit(.daily)))
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        for suffix in ["", "-wal"] { try Data("an earlier restore's".utf8).write(to: URL(fileURLWithPath: aside + suffix)) }
        try fm.setAttributes([.immutable: true], ofItemAtPath: aside + "-wal")
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: aside + "-wal") }
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(!fm.fileExists(atPath: box.backups.pendingRestoreURL.path))
        #expect(try setAside(box) == ["clew.sqlite.replaced", "clew.sqlite.replaced-wal"])
        try store.close()
        try fm.setAttributes([.immutable: false], ofItemAtPath: aside + "-wal")
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        // Asked for again, it works now.
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        // An ended journal (zeros) goes aside with its file: it isn't the backup's.
        try Data(count: 512).write(to: URL(fileURLWithPath: box.db.path + "-journal"))
        store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A"])
        #expect(fm.fileExists(atPath: aside + "-journal"))
        let set = try DatabaseQueue(path: aside)                             // this restore's, its log too
        #expect(try set.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") } == ["A", "B"])
        try set.close()
    }

    /// A healthy backup, staged, whose swap can't go on: the log can't be moved. The data goes
    /// back whole, also if a quit had stopped the swap before (`moved` 1), and the restore is dropped.
    @Test(arguments: [0, 1])
    func aSwapThatCantBeFinishedPutsTheDataBack(moved: Int) throws {
        let box = Sandbox(), fm = FileManager.default, log = box.db.path + "-wal"
        try stoppedSwap(box, moved: moved, staged: try healthyBackup())
        try fm.setAttributes([.immutable: true], ofItemAtPath: log)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: log) }
        #expect { try Backups.applyPendingRestore(databaseURL: box.db) } throws: {
            if case BackupError.cannotSwap(let why) = $0 { why.contains("clew.sqlite-wal") } else { false }
        }
        #expect(!fm.fileExists(atPath: box.backups.pendingRestoreURL.path))
        #expect(try setAside(box) == [])
        try fm.setAttributes([.immutable: false], ofItemAtPath: log)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
    }

    /// With no data to put back, the staged backup is all there is: it stays, and Clew
    /// doesn't start empty.
    @Test func aRestoreWithNoDataBesideItIsNotDropped() throws {
        let box = Sandbox(), fm = FileManager.default, log = box.db.path + "-wal"
        try stoppedSwap(box, moved: 0, staged: try healthyBackup())
        try fm.removeItem(at: box.db)
        try fm.setAttributes([.immutable: true], ofItemAtPath: log)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: log) }
        #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(!fm.fileExists(atPath: box.db.path))
        try fm.setAttributes([.immutable: false], ofItemAtPath: log)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["In the backup"])
    }

    /// A staged file that can be neither swapped in nor removed: the data goes back but
    /// doesn't open, as changes made now would be replaced once the file can be moved.
    /// A damaged one too: it may only have failed to be read this time.
    @Test(arguments: [false, true])
    func dataBesideARestoreThatCantBeDroppedDoesntOpen(damaged: Bool) throws {
        let box = Sandbox(), fm = FileManager.default, staged = box.backups.pendingRestoreURL.path
        try stoppedSwap(box, moved: 0, staged: damaged ? Data("garbage".utf8) : try healthyBackup())
        try fm.setAttributes([.immutable: true], ofItemAtPath: staged)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: staged) }
        #expect(throws: (any Error).self) { try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil) }
        #expect(fm.fileExists(atPath: box.db.path) && fm.fileExists(atPath: box.db.path + "-wal"))
        #expect(try setAside(box) == [])
        try fm.setAttributes([.immutable: false], ofItemAtPath: staged)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == (damaged ? ["A", "B"] : ["In the backup"]))
        #expect(!fm.fileExists(atPath: staged))
    }

    private func healthyBackup() throws -> Data {
        let other = Sandbox()
        let store = try SQLiteStore.open(at: other.db, copyBeforeUpdate: nil)
        _ = try other.clew(store).addItem(NewItem(title: "In the backup", shape: .habit(.daily)))
        let backup = try #require(try other.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try store.close()
        return try Backups.decompress(try Data(contentsOf: backup.url))
    }

    /// The main file is moved first: whether it is in its place says how far a swap got,
    /// and its log (often most of the data) must not be aside without it.
    @Test func aSwapMovesTheMainFileBeforeItsLog() throws {
        let box = Sandbox(), fm = FileManager.default
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try store.close()
        try stoppedSwap(box, moved: 0, staged: try Backups.decompress(try Data(contentsOf: backup.url)))
        try fm.setAttributes([.immutable: true], ofItemAtPath: box.db.path)  // can't be moved
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: box.db.path) }
        #expect { try Backups.applyPendingRestore(databaseURL: box.db) } throws: {
            if case BackupError.cannotSwap = $0 { true } else { false }
        }
        #expect(fm.fileExists(atPath: box.db.path + "-wal"))
        #expect(try setAside(box) == [])
        try fm.setAttributes([.immutable: false], ofItemAtPath: box.db.path)
        #expect(try box.titles(try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)) == ["A", "B"])
    }

    /// The data is in its place: what an earlier restore set aside stays set aside.
    @Test func aDamagedStagedFileLeavesAnEarlierRestoresDataAside() throws {
        let box = Sandbox()
        try stoppedSwap(box, moved: 0, staged: Data("garbage".utf8))
        try Data("an earlier restore's".utf8).write(to: URL(fileURLWithPath: box.db.path + ".replaced"))
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == ["A", "B"])
        #expect(try setAside(box) == ["clew.sqlite.replaced"])
    }

    /// No swap was under way (nothing staged), so the data set aside may be months old:
    /// it isn't passed off as today's.
    @Test func dataSetAsideByAFinishedRestoreIsNotBroughtBack() throws {
        let box = Sandbox()
        try stoppedSwap(box, moved: 3, staged: nil)
        let store = try SQLiteStore.open(at: box.db, copyBeforeUpdate: nil)
        #expect(try box.titles(store) == [])
        #expect(try setAside(box) == ["clew.sqlite.replaced", "clew.sqlite.replaced-shm", "clew.sqlite.replaced-wal"])
    }

    @Test func onlyClewBackupNamesAreListed() {
        #expect(Backups.parse("clew-2026-11-09.backup")! == (day("2026-11-09"), .daily))
        #expect(Backups.parse("clew-2026-11-09-before-restore-2.backup")! == (day("2026-11-09"), .beforeRestore))
        #expect(Backups.parse("clew-2026-11-09-before-update-001-from-18-to-19.backup")! == (day("2026-11-09"), .beforeUpdate))
        #expect(Backups.parse("clew-2026-11-09-before-update-001-from-19.backup") == nil)   // no target: not one of Clew's
        #expect(Backups.parse("clew-2026-13-09.backup") == nil)
        #expect(Backups.parse("other-2026-11-09.backup") == nil)
        #expect(Backups.parse("clew-2026-11-09.sqlite") == nil)
        #expect(Backups.parse("clew-2026-11-09-extra.backup") == nil)
    }
}
