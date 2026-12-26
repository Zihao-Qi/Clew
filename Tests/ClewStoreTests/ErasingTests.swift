import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

private func day(_ s: String) -> LocalDay { LocalDay(string: s)! }
private let now = Date(timeIntervalSince1970: 1_800_000_000)

/// Words found nowhere else, so a search of a file's bytes says whether they are gone.
private let secrets = ["Zqxtitle", "Zqxoldname", "Zqxnote", "zqxlink", "zqxref", "Zqxstep", "Zqxthought"]

private struct Box {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clew-erase-\(UUID().uuidString)")
    var db: URL { dir.appendingPathComponent("clew.sqlite") }
    var backups: Backups { Backups(databaseURL: db) }
    func backup(_ name: String) -> URL { backups.directory.appendingPathComponent(name) }

    func clew(_ store: SQLiteStore) -> Clew {
        struct C: ClewDomain.Clock { func now() -> Date { Date(timeIntervalSince1970: 1_800_000_000) } }
        struct Z: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "UTC")! } }
        return Clew(store: store, clock: C(), zones: Z())
    }

    func open() throws -> SQLiteStore { try SQLiteStore.open(at: db, copyBeforeUpdate: nil) }

    /// A task with every kind of words, ticked, renamed once (its first name stays in a
    /// freed page), with a reminder and a note written during it; a note; and other data.
    struct Filled { let task: UUID, note: UUID, during: UUID, kept: UUID }
    func fill(_ store: SQLiteStore) throws -> Filled {
        let clew = clew(store)
        let kept = try clew.addItem(NewItem(title: "Water plants", shape: .habit(.daily))).id
        _ = try clew.checkIn(itemId: kept)
        var item = try clew.addItem(NewItem(title: "Zqxoldname " + String(repeating: "long ", count: 30),
                                            url: URL(string: "https://zqxlink.example/page"), shape: .today))
        // Longer than a page, so it has overflow pages too.
        item.note = String(repeating: "Zqxnote ", count: 1_500)
        item.externalRef = "zqxref"
        item.updatedAt = now
        try store.write { try $0.update(item) }
        item.title = "Zqxtitle"
        try store.write { try $0.update(item) }
        try clew.setReminder(itemId: item.id, time: TimeOfDay(hour: 9, minute: 0)!, todayOnly: false)
        try clew.addStep(taskId: item.id, title: "Zqxstep")
        let during = try clew.addNote("Buy a stamp", during: (item.id, "Zqxtitle")).id
        _ = try clew.checkIn(itemId: item.id)
        let note = try clew.addNote(String(repeating: "Zqxthought ", count: 80)).id
        return Filled(task: item.id, note: note, during: during, kept: kept)
    }

    /// Delete, then Delete for good, as Trash does it.
    func deleteForGood(_ f: Filled, _ store: SQLiteStore) throws {
        let clew = clew(store)
        try clew.deleteItem(itemId: f.task)
        try clew.deleteNote(id: f.note)
        try backups.erase(items: [f.task], notes: [f.note]) {
            for entry in try clew.trash() { try clew.deleteForGood(entry) }
        }
    }

    /// Every file under the folder that still holds one of the words, unpacked if packed.
    func filesHolding(_ words: [String] = secrets) throws -> [String] {
        let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])!
        return try files.compactMap { $0 as? URL }.filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
            .filter { url in
                var data = try Data(contentsOf: url)
                if url.pathExtension == "backup", let raw = try? Backups.decompress(data) { data = raw }
                return words.contains { data.range(of: Data($0.utf8)) != nil }
            }
            .map(\.lastPathComponent).sorted()
    }

    /// Reads an unpacked copy of a backup.
    func look<T>(_ name: String, _ body: (Database) throws -> T) throws -> T {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("look-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        try Backups.decompress(try Data(contentsOf: backup(name))).write(to: url)
        let q = try DatabaseQueue(path: url.path)
        defer { try? q.close() }
        return try q.read(body)
    }

    /// A backup of a database with the schema up to `version`, holding one task and,
    /// where notes exist, a note written during it.
    func oldBackup(_ name: String, upTo version: String, task: UUID) throws {
        let url = dir.appendingPathComponent("old-\(UUID().uuidString).sqlite")
        try FileManager.default.createDirectory(at: backups.directory, withIntermediateDirectories: true)
        let q = try DatabaseQueue(path: url.path)
        try Schema.migrator.migrate(q, upTo: version)
        try q.write { db in
            for (id, title) in [(task.uuidString, "Zqxtitle"), (UUID().uuidString, "Water plants")] {
                try db.execute(sql: """
                    INSERT INTO item (id, kind, title, note, schedule, progress, state, sortKey, source, createdAt, updatedAt)
                    VALUES (?, 'once', ?, 'n', '{"type":"unscheduled","v":1}', '{"type":"none","v":1}', 'active', 1, 'user', ?, ?)
                    """, arguments: [id, title, now, now])
            }
            if try db.tableExists("quickNote") {
                try db.execute(sql: "INSERT INTO quickNote (id, text, createdAt, duringItemId, duringTitle, updatedAt) VALUES (?, 'Buy a stamp', ?, ?, 'Zqxtitle', ?)",
                               arguments: [UUID().uuidString, now, task.uuidString, now])
            }
        }
        try q.close()
        try Backups.compress(try Data(contentsOf: url)).write(to: backup(name))
        try FileManager.default.removeItem(at: url)
    }
}

/// Delete for good (SPEC "Trash", ARCHITECTURE §7 "Erasing").
@Suite struct ErasingTests {
    @Test func theWordsAreInNoFileAndEverythingElseStays() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        // One of each copy Clew keeps, all from before the delete.
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.backups.safetyCopy(store, today: day("2026-11-08"))
        try box.backups.updateCopy(from: store.writer, today: day("2026-11-08"), applied: 18, target: 19)
        try FileManager.default.copyItem(at: box.backup("clew-2026-11-08.backup"), to: box.backup("clew-2026-11-08 copy.backup"))
        // What a restore set aside, its log not folded in, and a copy a crash left half made.
        for suffix in ["", "-wal"] { try FileManager.default.copyItem(atPath: box.db.path + suffix, toPath: box.db.path + ".replaced" + suffix) }
        try FileManager.default.copyItem(atPath: box.db.path + "-wal", toPath: box.backup(".\(UUID().uuidString).sqlite").path)
        let copies = ["clew-2026-11-08 copy.backup", "clew-2026-11-08-before-restore-001.backup",
                      "clew-2026-11-08-before-update-001-from-18-to-19.backup", "clew-2026-11-08.backup"]
        let before = try box.filesHolding()
        #expect(before.count == 7 && before[0].hasPrefix("."))
        #expect(Array(before.dropFirst()) == copies + ["clew.sqlite-wal", "clew.sqlite.replaced-wal"])

        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 0)

        #expect(try box.filesHolding() == [])
        #expect(!box.backups.owesErasing)
        #expect(box.backups.list().count == 3)
        for name in copies {
            try box.look(name) { (db: Database) throws in
                #expect(try String.fetchAll(db, sql: "SELECT title FROM item ORDER BY title") == ["", "Water plants"])
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM checkIn WHERE voidedAt IS NULL") == 2)
                #expect(try String.fetchAll(db, sql: "SELECT text FROM quickNote ORDER BY text") == ["", "Buy a stamp"])
                #expect(try String.fetchOne(db, sql: "PRAGMA journal_mode") == "delete")
            }
        }
        let aside = try DatabaseQueue(path: box.db.path + ".replaced")
        #expect(try aside.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") } == ["", "Water plants"])
        try aside.close()
        #expect(try box.clew(store).notes().open.map(\.text) == ["Buy a stamp"])
        #expect(try store.read { try $0.checkIns(itemIds: [f.task, f.kept], from: day("2020-01-01")) }.count == 2)
    }

    /// The rule that a note keeps what it was written during still holds afterwards.
    @Test func theNoteRuleIsPutBack() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let rule = "SELECT sql FROM sqlite_master WHERE name = 'quickNote_fixed'"
        let before = try store.writer.read { try String.fetchOne($0, sql: rule) }
        try box.deleteForGood(f, store)
        #expect(try store.read { try $0.quickNote(id: f.during) }?.duringTitle == nil)
        let after = try store.writer.read { try String.fetchOne($0, sql: rule) }
        #expect(before != nil && after == before)
        #expect(throws: DatabaseError.self) {
            try store.writer.write { try $0.execute(sql: "UPDATE quickNote SET duringTitle = 'x' WHERE id = ?", arguments: [f.during.uuidString]) }
        }
    }

    /// Restoring a backup from before the delete brings back no nameless task or alert.
    @Test func aBackupFromBeforeTheDeleteRestoresWithoutIt() throws {
        let box = Box()
        var store = try box.open()
        let f = try box.fill(store)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try box.deleteForGood(f, store)
        try box.backups.finishErasing(store, at: now)
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        store = try box.open()
        #expect(try store.read { try $0.items(inStates: Set(ItemState.allCases)) }.map(\.id) == [f.kept])
        #expect(try store.read { try $0.reminders() }.isEmpty)
        #expect(try store.read { try $0.quickNotes() }.map(\.id) == [f.during])
        #expect(try store.read { try $0.item(id: f.task) }?.isErased == true)
    }

    @Test(arguments: ["v1", "v4-later-reviews", "v14-steps", "v16-quick-notes"])
    func aBackupFromAnOlderClewIsClearedAndStillOpens(_ version: String) throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.oldBackup("clew-2026-01-02.backup", upTo: version, task: f.task)
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
        try box.look("clew-2026-01-02.backup") { (db: Database) throws in
            #expect(try String.fetchAll(db, sql: "SELECT title FROM item ORDER BY title") == ["", "Water plants"])
            let applied = try Schema.migrator.appliedIdentifiers(db)
            #expect(applied.contains(version) && !applied.contains("v19-day-diaries"))
        }
        // The next Clew can still restore it.
        let entry = try #require(box.backups.list().first)
        try box.backups.stageRestore(entry, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        #expect(try box.open().read { try $0.items(inStates: [.active]) }.map(\.title) == ["Water plants"])
    }

    @Test func aDamagedBackupStaysAsItWasAndIsTriedAgain() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-07"))
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let good = try Data(contentsOf: box.backup("clew-2026-11-07.backup"))
        let bad = Data("not a backup".utf8)
        try bad.write(to: box.backup("clew-2026-11-07.backup"))
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(try box.filesHolding() == [])                               // the other is done
        #expect(try Data(contentsOf: box.backup("clew-2026-11-07.backup")) == bad)
        #expect(try box.backups.owed().map(\.files) == [["clew-2026-11-07.backup"]])
        // Readable again (a disk that was away): cleared then.
        try good.write(to: box.backup("clew-2026-11-07.backup"))
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
        #expect(!box.backups.owesErasing)
    }

    /// A copy in which clearing changed anything else is not kept.
    @Test func aRewriteThatChangesAnythingElseIsRefused() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try store.writer.write { try $0.execute(sql: """
            CREATE TRIGGER bad AFTER UPDATE OF title ON item WHEN NEW.title = '' BEGIN
                UPDATE item SET sortKey = sortKey + 1 WHERE id = '\(f.kept.uuidString)';
            END;
            """) }
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try store.writer.write { try $0.execute(sql: "DROP TRIGGER bad") }
        let before = try Data(contentsOf: box.backup("clew-2026-11-08.backup"))
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(try Data(contentsOf: box.backup("clew-2026-11-08.backup")) == before)
    }

    /// The same for the row itself: only its words may go, never when it was made or done.
    @Test func aRewriteThatChangesTheRowsFactsIsRefused() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try store.writer.write { try $0.execute(sql: """
            CREATE TRIGGER bad AFTER UPDATE OF title ON item WHEN NEW.title = '' BEGIN
                UPDATE item SET kind = 'link' WHERE id = NEW.id;
            END;
            """) }
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try store.writer.write { try $0.execute(sql: "DROP TRIGGER bad") }
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
    }

    /// Clew quit right after the button: the next launch finishes it.
    @Test func aQuitOnlyDelaysIt() throws {
        let box = Box()
        var store = try box.open()
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.deleteForGood(f, store)
        try store.close()
        #expect(box.backups.owesErasing)
        #expect(try box.filesHolding().contains("clew-2026-11-08.backup"))
        store = try box.open()
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
    }

    /// The words never went (the write failed, or a crash came first): it is still in
    /// Trash, so its backups keep it.
    @Test func whatIsStillInTrashKeepsItsBackups() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let before = try Data(contentsOf: box.backup("clew-2026-11-08.backup"))
        try box.clew(store).deleteItem(itemId: f.task)
        #expect(throws: CancellationError.self) { try box.backups.erase(items: [f.task], notes: []) { throw CancellationError() } }
        #expect(box.backups.owesErasing)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(!box.backups.owesErasing)
        #expect(try Data(contentsOf: box.backup("clew-2026-11-08.backup")) == before)
        #expect(try box.clew(store).trash().map(\.title) == ["Zqxtitle"])
    }

    /// A backup whose own clearing hasn't come yet brings nothing back, by Restore or by
    /// the recovery of data that won't open.
    @Test func aBackupStillOwedIsClearedBeforeItBecomesTheData() throws {
        for recovering in [false, true] {
            let box = Box()
            let store = try box.open()
            let f = try box.fill(store)
            let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
            try box.deleteForGood(f, store)
            if recovering {
                try store.close()
                try box.backups.recover(backup, today: day("2026-11-09"))
            } else {
                try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
                try store.close()
            }
            let after = try box.open()
            #expect(try after.read { try $0.item(id: f.task) }?.isErased == true)
            #expect(try box.filesHolding().contains("clew.sqlite") == false)
            #expect(try box.backups.finishErasing(after, at: now) == 0)
            // Recovery keeps the files that wouldn't open: Trash says so.
            #expect(box.backups.hasUnopened == recovering)
            let holding = try box.filesHolding()
            #expect(recovering ? holding.allSatisfy { $0.hasPrefix("clew.sqlite") } : holding.isEmpty)
        }
    }

    /// The data came from a backup made before the task was: the words still go from the
    /// copies that have them.
    @Test func dataOlderThanTheTaskStillClearsTheCopies() throws {
        let box = Box()
        var store = try box.open()
        let empty = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-01")))
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.deleteForGood(f, store)
        try box.backups.stageRestore(empty, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        store = try box.open()
        #expect(try store.read { try $0.item(id: f.task) } == nil)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
    }

    /// While something reads the data its log can't be emptied: nothing counts as done,
    /// and a backup made meanwhile is cleared too.
    @Test func aRebuildThatFailsOwesEveryCopy() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        var open = Configuration()
        open.allowsUnsafeTransactions = true
        let reader = try DatabaseQueue(path: box.db.path, configuration: open)
        try reader.writeWithoutTransaction { db in
            try db.execute(sql: "BEGIN")
            _ = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item")
        }
        try box.deleteForGood(f, store)
        #expect(throws: DatabaseError.self) { try box.backups.finishErasing(store, at: now) }
        #expect(try box.backups.owed().map(\.files) == [nil])
        try reader.writeWithoutTransaction { try $0.execute(sql: "ROLLBACK") }
        try reader.close()
        try box.oldBackup("clew-2026-11-08.backup", upTo: "v19-day-diaries", task: f.task)   // made meanwhile
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
    }

    /// If what is owed can't be written down, nothing is deleted.
    @Test func whatCantBeWrittenDownIsNotDeleted() throws {
        let box = Box()
        let store = try box.open()
        try FileManager.default.createDirectory(at: box.backups.owedURL, withIntermediateDirectories: true)
        var deleted = false
        #expect(throws: (any Error).self) { try box.backups.erase(items: [UUID()], notes: []) { deleted = true } }
        #expect(!deleted)
        try store.close()
    }

    /// Another one deleted for good while the first one's copies are being cleared: both
    /// end up cleared everywhere.
    @Test func oneDeletedWhileAnotherIsBeingClearedIsClearedToo() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let tasks = try (0..<12).map { try clew.addItem(NewItem(title: "Zqxtitle \($0)", shape: .today)).id }
        for d in 1...9 { try box.backups.backUpIfNeeded(store, today: day("2026-11-0\(d)")) }
        for id in tasks { try clew.deleteItem(itemId: id) }
        let entries = try clew.trash()
        let clearing = DispatchQueue(label: "clearing"), group = DispatchGroup()
        for entry in entries {
            try box.backups.erase(items: [entry.id], notes: []) { try clew.deleteForGood(entry) }
            clearing.async(group: group) { _ = try? box.backups.finishErasing(store, at: now) }
        }
        group.wait()
        #expect(!box.backups.owesErasing)
        #expect(try box.filesHolding() == [])
    }

    /// A clearing that starts in the middle of a delete waits for it: else it would find
    /// the words still there and take it off the list.
    @Test func aClearingWaitsForADeleteUnderWay() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let task = try clew.addItem(NewItem(title: "Zqxtitle", shape: .today)).id
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try clew.deleteItem(itemId: task)
        let entry = try #require(try clew.trash().first)
        let clearing = DispatchGroup()
        try box.backups.erase(items: [task], notes: []) {
            DispatchQueue.global().async(group: clearing) { _ = try? box.backups.finishErasing(store, at: now) }
            _ = clearing.wait(timeout: .now() + 0.3)
            try clew.deleteForGood(entry)
        }
        clearing.wait()
        #expect(!box.backups.owesErasing)
        #expect(try box.filesHolding() == [])
    }

    /// A backup from before the task is left alone, byte for byte.
    @Test func aBackupWithNothingOfItIsNotRewritten() throws {
        let box = Box()
        let store = try box.open()
        try box.backups.backUpIfNeeded(store, today: day("2026-11-01"))
        let url = box.backup("clew-2026-11-01.backup")
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        let f = try box.fill(store)
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == old)
    }

    /// The note of what is owed holds ids, never words.
    @Test func whatIsOwedHoldsNoWords() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.deleteForGood(f, store)
        let text = try String(contentsOf: box.backups.owedURL, encoding: .utf8)
        #expect(text.contains(f.task.uuidString) && !secrets.contains { text.contains($0) })
    }
}
