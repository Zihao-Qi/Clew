import ClewCore
import ClewDomain
@testable import ClewStore
import Foundation
import GRDB
import Testing

private func day(_ s: String) -> LocalDay { LocalDay(string: s)! }
private let now = Date(timeIntervalSince1970: 1_800_000_000)

/// Words found nowhere else, so a search of a file's bytes says whether they are gone.
private let secrets = ["Zqxtitle", "Zqxoldname", "Zqxnote", "zqxlink", "zqxref", "Zqxstep", "Zqxgone", "Zqxthought"]

private struct Box {
    let dir = OwnFolder.place()
    var db: URL { dir.appendingPathComponent("clew.sqlite") }
    var backups: Backups { Backups(databaseURL: db) }
    func backup(_ name: String) -> URL { backups.directory.appendingPathComponent(name) }

    func clew(_ store: SQLiteStore, at date: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> Clew {
        struct C: ClewDomain.Clock { let date: Date; func now() -> Date { date } }
        struct Z: TimeZoneSource { func current() -> TimeZone { TimeZone(identifier: "UTC")! } }
        return Clew(store: store, clock: C(date: date), zones: Z())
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
        try clew.deleteStep(id: try clew.addStep(taskId: item.id, title: "Zqxgone").id)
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
            try clew.deleteForGood(try clew.trash())
        }
    }

    /// Every task's name in the data, "" for one deleted for good.
    func titles(_ store: SQLiteStore) throws -> [String] {
        try store.writer.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") }
    }

    /// Every file under the folder that still holds one of the words, unpacked if packed:
    /// its path in the folder.
    func filesHolding(_ words: [String] = secrets) throws -> [String] {
        let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])!
        return try files.compactMap { $0 as? URL }.filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
            .filter { url in
                var data = try Data(contentsOf: url)
                if url.pathExtension == "backup", let raw = try? Backups.decompress(data) { data = raw }
                return words.contains { data.range(of: Data($0.utf8)) != nil }
            }
            .map { String($0.standardizedFileURL.path.dropFirst(dir.standardizedFileURL.path.count + 1)) }.sorted()
    }

    /// Reads an unpacked copy of a backup.
    func look<T>(_ name: String, _ body: (Database) throws -> T) throws -> T {
        let url = OwnFolder.place()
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
@Suite(.ownFolder) struct ErasingTests {
    @Test func theWordsAreInNoFileAndEverythingElseStays() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        // One of each copy Clew keeps, all from before the delete.
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.backups.safetyCopy(store, today: day("2026-11-08"))
        try box.backups.updateCopy(from: store.writer, today: day("2026-11-08"), applied: 18, target: 19)
        try FileManager.default.copyItem(at: box.backup("clew-2026-11-08.backup"), to: box.backup("clew-2026-11-08 copy.backup"))
        // What a restore set aside, its log not folded in, and a copy a crash left half made,
        // with every file SQLite keeps beside it. And a -shm alone, as each backup left until 2026-12-27.
        for suffix in ["", "-wal"] { try FileManager.default.copyItem(atPath: box.db.path + suffix, toPath: box.db.path + ".replaced" + suffix) }
        let crashed = ".\(UUID().uuidString).sqlite"
        let working = ["", "-wal", "-shm", "-journal"].map { crashed + $0 } + [".\(UUID().uuidString).sqlite-shm"]
        for name in working { try FileManager.default.copyItem(atPath: box.db.path + "-wal", toPath: box.backup(name).path) }
        // And files it left half written, under macOS's name for the meantime.
        for path in ["Backups/clew-2026-11-07.backup.sb-1a2b3c4d-AbCdE9", "clew.sqlite.replaced.sb-1a2b3c4d-AbCdE9",
                     "clew.sqlite.restore-checking.sb-1a2b3c4d-AbCdE9", "clew.sqlite.recovering-wal"] {
            try FileManager.default.copyItem(atPath: box.db.path + "-wal", toPath: box.dir.appendingPathComponent(path).path)
        }
        // A backup hidden by hand: a name close to a working file's, but not one.
        try FileManager.default.copyItem(at: box.backup("clew-2026-11-08.backup"), to: box.backup(".old.sqlite.backup"))
        let copies = [".old.sqlite.backup", "clew-2026-11-08 copy.backup", "clew-2026-11-08-before-restore-001.backup",
                      "clew-2026-11-08-before-update-001-from-18-to-19.backup", "clew-2026-11-08.backup"]
        let before = try box.filesHolding()
        #expect(Set(before.filter { !working.map { "Backups/" + $0 }.contains($0) && !$0.contains(".sb-") && !$0.contains("recovering") })
                == Set(copies.map { "Backups/" + $0 } + ["clew.sqlite-wal", "clew.sqlite.replaced-wal"]))
        #expect(before.count == 16)   // and the nine left behind

        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 0)

        #expect(try box.filesHolding() == [])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: box.backups.directory.path)) == Set(copies))   // gone, not emptied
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
        _ = try box.clew(store).addItem(NewItem(title: "Added after the backup", shape: .today))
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
        #expect(try box.backups.owed().map { $0.done.map { $0.prefix(22) } } == [["clew-2026-11-08.backup"]])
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
        let before = try Data(contentsOf: box.backup("clew-2026-11-08.backup"))
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(try Data(contentsOf: box.backup("clew-2026-11-08.backup")) == before)
    }

    /// A copy in which the words didn't go is not called done, however healthy it is; nor
    /// is the data (GPT review 2026-12-26).
    @Test func clearingThatDoesNothingIsNotCalledDone() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let skips = "CREATE TRIGGER skips BEFORE UPDATE OF title ON item WHEN NEW.title = '' BEGIN SELECT RAISE(IGNORE); END;"
        try store.writer.write { try $0.execute(sql: skips) }
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        #expect(throws: (any Error).self) { try box.deleteForGood(f, store) }
        #expect(try store.read { try $0.item(id: f.task) }?.title == "Zqxtitle")
        try store.writer.write { try $0.execute(sql: "DROP TRIGGER skips") }
        for entry in try box.clew(store).trash() {
            try box.backups.erase(items: entry.kind == .note ? [] : [entry.id], notes: entry.kind == .note ? [entry.id] : []) {
                try box.clew(store).deleteForGood([entry])
            }
        }
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(box.backups.owesErasing)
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
        #expect(try box.filesHolding().contains("Backups/clew-2026-11-08.backup"))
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
        // The write fails, or Clew quits before it: seen at the next look.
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
            #expect(try box.filesHolding().filter { !$0.hasPrefix("Backups/Unopened/") } == [])
        }
    }

    /// Clew quit between the delete and noting that it was done: a Restore sees it in the data.
    @Test func aRestoreLooksWhatWasDeletedFirst() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try box.deleteForGood(f, store)
        _ = try box.clew(store).addItem(NewItem(title: "Added after the backup", shape: .today))
        var owed = try box.backups.owed()
        for i in owed.indices { owed[i].isSure = false }
        try JSONEncoder().encode(owed).write(to: box.backups.owedURL)
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        let after = try box.open()
        #expect(try after.read { try $0.item(id: f.task) }?.isErased == true)
        #expect(try box.titles(after) == ["", "Water plants"])   // the backup's, not today's
        #expect(try box.clew(after).trash().isEmpty)
    }

    /// A delete that failed is only meant: recovering the data right after must not make it
    /// real (GPT review 2026-12-26).
    @Test func aDeleteThatFailedIsNotDoneByARecovery() throws {
        for recovering in [false, true] {
            let box = Box()
            let store = try box.open()
            let f = try box.fill(store)
            try box.clew(store).deleteItem(itemId: f.task)
            let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
            // Clew quits after writing it down and before the write.
            try JSONEncoder().encode([Backups.Owed(items: [f.task], notes: [])]).write(to: box.backups.owedURL)
            if recovering {
                try store.close()
                try box.backups.recover(backup, today: day("2026-11-09"))
            } else {
                try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
                try store.close()
            }
            let after = try box.open()
            #expect(try box.clew(after).trash().map(\.title) == ["Zqxtitle"])
            #expect(try box.backups.finishErasing(after, at: now) == 0)
            #expect(try box.clew(after).trash().map(\.title) == ["Zqxtitle"])
            #expect(try box.filesHolding(["Zqxtitle"]).contains("Backups/clew-2026-11-08.backup"))
        }
    }

    /// Asked for something the data doesn't have (it was restored to before it): refused,
    /// and the backups that have it keep it.
    @Test func somethingNotInTheDataIsNotClearedElsewhere() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.clew(store).deleteItem(itemId: f.task)
        let entry = try #require(try box.clew(store).trash().first)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let empty = Box()
        let other = try empty.open()
        try FileManager.default.createDirectory(at: empty.backups.directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: box.backup("clew-2026-11-08.backup"), to: empty.backup("clew-2026-11-08.backup"))
        #expect(throws: ClewError.notAllowed) {
            try empty.backups.erase(items: [entry.id], notes: []) { try empty.clew(other).deleteForGood([entry]) }
        }
        // And when Clew quit before it could be refused.
        try JSONEncoder().encode([Backups.Owed(items: [entry.id], notes: [])]).write(to: empty.backups.owedURL)
        #expect(try empty.backups.finishErasing(other, at: now) == 0)
        #expect(try empty.filesHolding(["Zqxtitle"]) == ["Backups/clew-2026-11-08.backup"])
    }

    /// Clew quits between two copies: what is done stays done, and the rest is finished at
    /// the next launch, under whatever name it has then.
    @Test func aQuitBetweenTheCopiesOrARenameLosesNothing() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        for d in 6...8 { try box.backups.backUpIfNeeded(store, today: day("2026-11-0\(d)")) }
        try box.deleteForGood(f, store)
        #expect(throws: CancellationError.self) {
            try box.backups.finishErasing(store, at: now) { if $0 == "clew-2026-11-07.backup" { throw CancellationError() } }
        }
        #expect(try box.filesHolding() == ["Backups/clew-2026-11-07.backup", "Backups/clew-2026-11-08.backup"])
        try FileManager.default.moveItem(at: box.backup("clew-2026-11-07.backup"), to: box.backup("before the move.backup"))
        var looked: [String] = []
        #expect(try box.backups.finishErasing(store, at: now) { looked.append($0) } == 0)
        #expect(looked == ["before the move.backup", "clew-2026-11-08.backup"])
        #expect(try box.filesHolding() == [] && !box.backups.owesErasing)
    }

    /// A copy put in the place of one already cleared, and one added while Clew works.
    @Test func aCopyPutInAClearedOnesPlaceIsClearedToo() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        for d in 6...8 { try box.backups.backUpIfNeeded(store, today: day("2026-11-0\(d)")) }
        try box.deleteForGood(f, store)
        #expect(throws: CancellationError.self) {
            try box.backups.finishErasing(store, at: now) { if $0 == "clew-2026-11-07.backup" { throw CancellationError() } }
        }
        let fm = FileManager.default
        try fm.removeItem(at: box.backup("clew-2026-11-06.backup"))
        try fm.copyItem(at: box.backup("clew-2026-11-07.backup"), to: box.backup("clew-2026-11-06.backup"))
        var added = false
        #expect(try box.backups.finishErasing(store, at: now) { name in
            guard name == "clew-2026-11-08.backup", !added else { return }
            added = true
            try fm.copyItem(at: box.backup(name), to: box.backup("a copy.backup"))
        } == 0)
        #expect(added && !box.backups.owesErasing)
        #expect(try box.filesHolding() == [])
        #expect(try fm.contentsOfDirectory(atPath: box.backups.directory.path).count == 4)
    }

    /// A copy swapped while Clew looks at it is looked at again; one that never keeps still
    /// is left for the next run.
    @Test func aCopySwappedWhileClewLooksIsLookedAtAgain() throws {
        let box = Box()
        let store = try box.open()
        let clean = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-06"))).url
        let empty = try Data(contentsOf: clean)
        let f = try box.fill(store)
        let dirty = try Data(contentsOf: try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-07"))).url)
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        var owed = Backups.Owed(items: [f.task], notes: [f.note])
        owed.isSure = true
        func again() throws {
            try JSONEncoder().encode([owed]).write(to: box.backups.owedURL)
            try empty.write(to: clean)   // from before the task: nothing to clear
        }
        try again()
        var swaps = 0
        #expect(try box.backups.finishErasing(store, at: now, whileLooking: { name in
            guard name == clean.lastPathComponent, swaps == 0 else { return }
            swaps += 1
            try dirty.write(to: clean)
        }, beforeCopy: { _ in }) == 0)
        #expect(swaps == 1 && !box.backups.owesErasing)
        #expect(try box.filesHolding() == [])

        try again()
        var looks = 0
        #expect(try box.backups.finishErasing(store, at: now, whileLooking: { name in
            guard name == clean.lastPathComponent else { return }
            looks += 1
            guard looks < 20 else { throw CancellationError() }
            try empty.write(to: clean, options: .atomic)
        }, beforeCopy: { _ in }) == 1)
        #expect(box.backups.owesErasing)
    }

    /// The data a restore set aside, locked in Finder: owed, and done once it is unlocked.
    @Test func aLockedCopyIsDoneOnceItIsUnlocked() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let aside = box.db.path + ".replaced"
        for suffix in ["", "-wal"] { try FileManager.default.copyItem(atPath: box.db.path + suffix, toPath: aside + suffix) }
        func lock(_ on: Bool) throws {
            for suffix in ["", "-wal"] { try FileManager.default.setAttributes([.immutable: on], ofItemAtPath: aside + suffix) }
        }
        try lock(true)
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.backups.directory.path) == [])   // no working file
        try lock(false)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
        let cleared = try DatabaseQueue(path: aside)
        #expect(try cleared.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") } == ["", "Water plants"])
        try cleared.close()
    }

    /// A quit while a backup was being cleared for a restore or a recovery leaves a journal
    /// beside it. The next try starts afresh.
    @Test func aJournalLeftBehindDoesntStopTheNextTry() throws {
        for recovering in [false, true] {
            let box = Box()
            let store = try box.open()
            let f = try box.fill(store)
            let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
            try box.deleteForGood(f, store)
            _ = try box.clew(store).addItem(NewItem(title: "Added after the backup", shape: .today))
            let name = recovering ? ".recovering" : ".restore-checking"
            // As SQLite leaves it: a header that says there is something to play back, which
            // it can't do for the read-only look at a backup.
            var journal = Data([0xd9, 0xd5, 0x05, 0xf9, 0x20, 0xa1, 0x63, 0xd7])
            for n in [0, 1, 1, 512, 4096] as [UInt32] { withUnsafeBytes(of: n.bigEndian) { journal.append(contentsOf: $0) } }
            journal.append(Data(count: 512 - journal.count))
            try journal.write(to: URL(fileURLWithPath: box.db.path + name + "-journal"))
            if recovering {
                try store.close()
                try box.backups.recover(backup, today: day("2026-11-09"))
            } else {
                try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
                try store.close()
            }
            #expect(!FileManager.default.fileExists(atPath: box.db.path + name + "-journal"))
            #expect(try box.titles(try box.open()) == ["", "Water plants"])   // the backup's
        }
    }

    /// A working file that can't be removed (locked in Finder) is owed, and stops nothing else.
    @Test func aWorkingFileThatStaysIsOwedAndStopsNothingElse() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let stuck = box.backup("clew-2026-11-07.backup.sb-1a2b3c4d-AbCdE9")
        try FileManager.default.copyItem(atPath: box.db.path + "-wal", toPath: stuck.path)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: stuck.path)
        try box.deleteForGood(f, store)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(try box.filesHolding() == ["Backups/" + stuck.lastPathComponent] && box.backups.owesErasing)
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: stuck.path)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [] && !box.backups.owesErasing)
    }

    /// The list itself damaged: a recovery still works, and the list is made again from what
    /// the data says was deleted for good.
    @Test func aDamagedListIsMadeAgainFromTheData() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let later = try box.clew(store).addItem(NewItem(title: "Zqxstep, a task", shape: .today)).id
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        try box.deleteForGood(f, store)
        try Data("{".utf8).write(to: box.backups.owedURL)
        // The next delete comes before the list is looked at: both are owed.
        try box.clew(store).deleteItem(itemId: later)
        let entry = try #require(try box.clew(store).trash().first)
        try box.backups.erase(items: [later], notes: []) { try box.clew(store).deleteForGood([entry]) }
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [] && !box.backups.owesErasing)
        try store.close()
        try Data("{".utf8).write(to: box.backups.owedURL)
        try box.backups.recover(backup, today: day("2026-11-09"))
        #expect(try box.titles(try box.open()) == ["", "", "Water plants"])
    }

    /// A backup or a folder that can't be read is not taken for one that is gone.
    @Test func whatCantBeReadIsStillOwed() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.deleteForGood(f, store)
        func allow(_ path: String, _ mode: Int) throws { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path) }
        let file = box.backup("clew-2026-11-08.backup").path, folder = box.backups.directory.path
        try allow(folder, 0o000)
        #expect(throws: (any Error).self) { try box.backups.finishErasing(store, at: now) }
        #expect(try box.backups.owed().map(\.isRebuilt) == [true])   // the data waits for no folder
        try allow(folder, 0o700)
        try allow(file, 0o000)
        #expect(try box.backups.finishErasing(store, at: now) == 1)
        #expect(box.backups.owesErasing)
        try allow(file, 0o600)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
    }

    /// A Restore that a quit stopped after moving the main file: what it set aside stays
    /// whole, log and all, and is cleared like any copy.
    @Test func aRestoreStoppedHalfwayKeepsWhatItSetAside() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08")))
        _ = try box.clew(store).addItem(NewItem(title: "Added after the backup", shape: .today))
        // As the quit left them: the main file moved, its log not yet, one from an earlier
        // Restore already gone.
        let fm = FileManager.default, path = box.db.path
        try fm.copyItem(atPath: path, toPath: path + ".replaced")
        try fm.copyItem(atPath: path + "-wal", toPath: path + "-kept")
        try box.backups.stageRestore(backup, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: path + suffix) }
        try fm.moveItem(atPath: path + "-kept", toPath: path + "-wal")
        let after = try box.open()
        let aside = try DatabaseQueue(path: path + ".replaced")
        #expect(try aside.read { try String.fetchAll($0, sql: "SELECT title FROM item ORDER BY title") }
                == ["Added after the backup", "Water plants", "Zqxtitle"])
        try aside.close()
        #expect(try box.titles(after) == ["Water plants", "Zqxtitle"])   // the backup's
        try box.deleteForGood(f, after)
        #expect(try box.backups.finishErasing(after, at: now) == 0)
        #expect(try box.filesHolding() == [])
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
        #expect(try box.backups.owed().map(\.isRebuilt) == [false])
        try reader.writeWithoutTransaction { try $0.execute(sql: "ROLLBACK") }
        try reader.close()
        try box.oldBackup("clew-2026-11-08.backup", upTo: "v19-day-diaries", task: f.task)   // made meanwhile
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [])
    }

    /// If what is owed can't be written down (a full disk; here a locked folder), nothing
    /// is deleted.
    @Test func whatCantBeWrittenDownIsNotDeleted() throws {
        let box = Box()
        let store = try box.open()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: box.dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: box.dir.path) }
        #expect(try box.backups.owed().isEmpty)   // reading works
        var deleted = false
        #expect(throws: (any Error).self) { try box.backups.erase(items: [UUID()], notes: []) { deleted = true } }
        #expect(!deleted)
        try store.close()
    }

    /// Another one deleted for good while the first one's copies are being cleared: the
    /// first run leaves it on the list, and the next one clears it everywhere.
    @Test func oneDeletedWhileAnotherIsBeingClearedIsClearedToo() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let tasks = try ["Zqxtitle 1", "Zqxstep 2"].map { try clew.addItem(NewItem(title: $0, shape: .today)).id }
        for d in 6...8 { try box.backups.backUpIfNeeded(store, today: day("2026-11-0\(d)")) }
        for id in tasks { try clew.deleteItem(itemId: id) }
        let entries = try tasks.map { id in try #require(try clew.trash().first { $0.id == id }) }
        func delete(_ entry: TrashEntry) throws {
            try box.backups.erase(items: [entry.id], notes: []) { try clew.deleteForGood([entry]) }
        }
        try delete(entries[0])
        let left = try box.backups.finishErasing(store, at: now) { if $0 == "clew-2026-11-07.backup" { try delete(entries[1]) } }
        #expect(left == 0)
        #expect(try box.backups.owed().map(\.items) == [[tasks[1]]])
        #expect(try box.filesHolding(["Zqxtitle"]) == [])
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding() == [] && !box.backups.owesErasing)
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
            try clew.deleteForGood([entry])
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

    /// Empty Trash, with far more than one question's worth: what left the list years ago
    /// goes too, from the data and every copy, and nothing else does.
    @Test func hundredsGoAtOnceTheOldOnesToo() throws {
        let box = Box()
        let store = try box.open()
        let f = try box.fill(store)
        let clew = box.clew(store)
        var items: [UUID] = []
        for n in 0..<600 { items.append(try clew.addItem(NewItem(title: "Zqxold \(n)", shape: .today)).id) }
        for id in items { try clew.deleteItem(itemId: id) }
        let oldNote = try clew.addNote("Zqxold thought").id
        try clew.deleteNote(id: oldNote)
        try store.writer.write { db in
            let then = now.addingTimeInterval(-400 * 86_400)
            try db.execute(sql: "UPDATE item SET deletedAt = ? WHERE title LIKE 'Zqxold%'", arguments: [then])
            try db.execute(sql: "UPDATE quickNote SET deletedAt = ? WHERE id = ?", arguments: [then, oldNote.uuidString])
        }
        try box.backups.backUpIfNeeded(store, today: day("2026-11-07"))
        try clew.deleteItem(itemId: f.task); try clew.deleteNote(id: f.note)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let words = secrets + ["Zqxold"]
        #expect(try box.filesHolding(words).count > 1)
        let trash = try clew.wholeTrash()
        #expect(trash.older.count == 601 && trash.older.contains { $0.id == oldNote } && Set(trash.listed.map(\.id)) == [f.task, f.note])
        let notes = trash.all.filter { $0.kind == .note }.map(\.id)
        try box.backups.erase(items: trash.all.map(\.id).filter { !notes.contains($0) }, notes: notes) { try clew.deleteForGood(trash.all) }
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding(words) == [] && !box.backups.owesErasing)
        #expect(try clew.wholeTrash().all.isEmpty)
        #expect(try clew.item(id: f.kept)?.title == "Water plants")
        let copies = try box.backups.copies()
        #expect(copies.count >= 2)
        for copy in copies {
            #expect(try box.look(copy) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM item WHERE title = '' AND deletedAt IS NOT NULL") } == 601)
        }
    }

    /// A step deleted from a task that is kept: its name goes from the data and from every
    /// copy, also one where the step was still there; the task and its other steps stay.
    @Test func aStepOfATaskThatIsKeptGoesFromEveryCopy() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let step = try clew.addStep(taskId: task, title: "Zqxstray").id
        try clew.addStep(taskId: task, title: "Pack")
        let gone = try clew.addItem(NewItem(title: "Zqxtitle", shape: .today)).id
        try clew.deleteStep(id: try clew.addStep(taskId: gone, title: "Zqxtitle too").id)   // goes with its task
        let before = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-07")))
        try clew.deleteStep(id: step); try clew.deleteItem(itemId: gone)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        try box.oldBackup("clew-2026-10-01.backup", upTo: "v13-priority", task: gone)   // no steps then
        let words = ["Zqxstray", "Zqxtitle"]
        #expect(try box.filesHolding(words).count >= 4)
        let trash = try clew.wholeTrash().all
        #expect(trash.map(\.id) == [gone, step])
        try box.backups.erase(items: [gone], notes: [], steps: [step]) { try clew.deleteForGood(trash) }
        // Restored before the copies were cleared: cleared on its way in.
        try box.backups.stageRestore(before, current: store, today: day("2026-11-09"), quiet: {})
        try store.close()
        let after = try box.open()
        #expect(try after.read { try $0.step(id: step) }?.title == "")
        #expect(try box.clew(after).steps(taskId: task).entries.map(\.step.title) == ["Pack"])
        #expect(try box.backups.finishErasing(after, at: now) == 0)
        #expect(try box.filesHolding(words) == [] && !box.backups.owesErasing)
        let rows = try box.look(before.url.lastPathComponent) {
            try Row.fetchAll($0, sql: "SELECT title, deletedAt IS NOT NULL AS gone FROM step WHERE taskId = ? ORDER BY title", arguments: [task.uuidString]).map { "\($0["title"] as String) \($0["gone"] as Bool)" }
        }
        #expect(rows == [" true", "Pack false"])
    }

    /// A note written during a step's block names the step. That goes too, also when the
    /// step was renamed since; the note, its task and what the other notes say stay.
    @Test func aNoteWrittenDuringAStepNamesOnlyItsTask() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let party = try clew.addItem(NewItem(title: "Party", shape: .today)).id
        let stray = try clew.addStep(taskId: task, title: "Zqxolder").id
        try clew.renameStep(id: stray, title: "Zqxstray")
        let boxes = try clew.addStep(taskId: task, title: "Boxes").id
        for kept in ["Pack", "Buy - Boxes"] { try clew.addStep(taskId: task, title: kept) }
        let notes: [(task: UUID, during: String, kept: String)] = [
            (task, "Move house - Zqxstray", "Move house"), (task, "Old house - Zqxolder", "Move house"),
            (task, "Move house - Boxes", "Move house"), (task, "Move house - Pack", "Move house - Pack"),
            (task, "Move house - Buy - Boxes", "Move house - Buy - Boxes"), (task, "Move house", "Move house"),
            (task, "Old house", "Old house"), (party, "Party - Boxes", "Party - Boxes"),
            // An hour before the steps were made: only a step's own name says it is about one.
            (task, "Paris - hotels", "Paris - hotels"), (task, "Move house - Zqxstray", "Move house"),
        ]
        let earlier = box.clew(store, at: now.addingTimeInterval(-3600))
        for (i, n) in notes.enumerated() { try (i < 8 ? clew : earlier).addNote("Note \(i)", during: (n.task, n.during)) }
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-07"))).url
        for step in [stray, boxes] { try clew.deleteStep(id: step) }
        let trash = try clew.wholeTrash().all
        try box.backups.erase(items: [], notes: [], steps: trash.map(\.id)) { try clew.deleteForGood(trash) }
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding(["Zqxstray", "Zqxolder"]) == [] && !box.backups.owesErasing)
        let sql = "SELECT text || ': ' || duringTitle FROM quickNote WHERE deletedAt IS NULL ORDER BY text"
        let expected = notes.enumerated().map { "Note \($0.offset): \($0.element.kept)" }
        #expect(try store.writer.read { try String.fetchAll($0, sql: sql) } == expected)
        #expect(try box.look(backup.lastPathComponent) { try String.fetchAll($0, sql: sql) } == expected)
        // A note still keeps during what it was written.
        #expect(throws: (any Error).self) { try store.writer.write { try $0.execute(sql: "UPDATE quickNote SET duringTitle = 'x'") } }
    }

    /// The list of what is owed was damaged: the steps are found again in the data too.
    @Test func aDamagedListFindsTheStepsAgain() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let step = try clew.addStep(taskId: task, title: "Zqxstray").id
        try clew.deleteStep(id: step)
        try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))
        let trash = try clew.wholeTrash().all
        try box.backups.erase(items: [], notes: [], steps: [step]) { try clew.deleteForGood(trash) }
        try Data("{".utf8).write(to: box.backups.owedURL)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(try box.filesHolding(["Zqxstray"]) == [] && !box.backups.owesErasing)
    }

    /// Clew stopped before the step's name went: it is still deleted only, in every copy.
    @Test func aStepOnlyMeantKeepsItsName() throws {
        let box = Box()
        let store = try box.open()
        let clew = box.clew(store)
        let task = try clew.addItem(NewItem(title: "Move house", shape: .today)).id
        let step = try clew.addStep(taskId: task, title: "Zqxstray").id
        try clew.deleteStep(id: step)
        let backup = try #require(try box.backups.backUpIfNeeded(store, today: day("2026-11-08"))).url
        try JSONEncoder().encode([Backups.Owed(items: [], notes: [], steps: [step])]).write(to: box.backups.owedURL)
        #expect(try box.backups.finishErasing(store, at: now) == 0)
        #expect(!box.backups.owesErasing)
        #expect(try box.look(backup.lastPathComponent) { try String.fetchAll($0, sql: "SELECT title FROM step") } == ["Zqxstray"])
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
