import ClewDomain
import Foundation
import GRDB

/// Delete for good (SPEC "Trash", 2026-12-26; ARCHITECTURE §7 "Erasing"): the words of
/// some items and notes. The same clearing runs on the data and on every copy of it,
/// whichever version wrote the copy, so nothing here may need the newest schema.
struct Erasure: Equatable {
    var items: [UUID]
    var notes: [UUID]

    /// A note is about these when it is one of them or was written during one of the items.
    private var ofNote: String { "(id IN (\(Self.marks(notes))) OR duringItemId IN (\(Self.marks(items))))" }
    private var noteArguments: StatementArguments { Self.ids(notes) + Self.ids(items) }

    private static func marks(_ ids: [UUID]) -> String { ids.map { _ in "?" }.joined(separator: ",") }
    private static func ids(_ ids: [UUID]) -> StatementArguments { StatementArguments(ids.map(\.uuidString)) }

    /// Clears the words. Rows, facts and all that is not words stay. In a backup from
    /// before the delete the item or note is still live: it becomes deleted too, with its
    /// reminder, so restoring that backup shows no nameless task (its blocks ahead go at
    /// the first settle, as any deleted task's).
    func clear(_ db: Database, at now: Date) throws {
        if !items.isEmpty {
            let marks = Self.marks(items), ids = Self.ids(items)
            try db.execute(sql: """
                UPDATE item SET title = '', url = NULL, note = NULL, externalRef = NULL,
                    deletedAt = COALESCE(deletedAt, ?), updatedAt = ? WHERE id IN (\(marks))
                """, arguments: [now, now] + ids)
            if try db.tableExists("reminder") {
                try db.execute(sql: "UPDATE reminder SET deletedAt = ?, updatedAt = ? WHERE deletedAt IS NULL AND itemId IN (\(marks))",
                               arguments: [now, now] + ids)
            }
            if try db.tableExists("step") {
                try db.execute(sql: "UPDATE step SET title = '', updatedAt = ? WHERE taskId IN (\(marks))", arguments: [now] + ids)
            }
        }
        guard try db.tableExists("quickNote") else { return }
        if !notes.isEmpty {
            try db.execute(sql: "UPDATE quickNote SET text = '', deletedAt = COALESCE(deletedAt, ?), updatedAt = ? WHERE id IN (\(Self.marks(notes)))",
                           arguments: [now, now] + Self.ids(notes))
        }
        // A task's title is copied into the notes written during it, and a trigger keeps
        // it as written. Only here it goes: the trigger is put back, word for word, in
        // the same transaction.
        guard try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM quickNote WHERE duringTitle IS NOT NULL AND \(ofNote))",
                                arguments: noteArguments) == true else { return }
        let trigger = try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = 'quickNote_fixed'")
        if trigger != nil { try db.execute(sql: "DROP TRIGGER quickNote_fixed") }
        try db.execute(sql: "UPDATE quickNote SET duringTitle = NULL, updatedAt = ? WHERE duringTitle IS NOT NULL AND \(ofNote)",
                       arguments: [now] + noteArguments)
        if let trigger { try db.execute(sql: trigger) }
    }

    /// Whether this database has a row of any of them (a backup from before has none).
    func concerns(_ db: Database) throws -> Bool {
        func any(_ table: String, _ condition: String, _ arguments: StatementArguments) throws -> Bool {
            try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE \(condition))", arguments: arguments) ?? false
        }
        if try any("item", "id IN (\(Self.marks(items)))", Self.ids(items)) { return true }
        return try db.tableExists("quickNote") && any("quickNote", ofNote, noteArguments)
    }

    /// Whether none of their words is left in the rows, and none of them is live: asked
    /// after every clearing, in the data too.
    func isCleared(_ db: Database) throws -> Bool {
        func none(_ table: String, _ condition: String, _ arguments: StatementArguments) throws -> Bool {
            guard try db.tableExists(table) else { return true }
            return try Bool.fetchOne(db, sql: "SELECT NOT EXISTS (SELECT 1 FROM \(table) WHERE \(condition))", arguments: arguments) == true
        }
        let marks = Self.marks(items), ids = Self.ids(items)
        return try none("item", """
                id IN (\(marks)) AND (title <> '' OR url IS NOT NULL OR note IS NOT NULL OR externalRef IS NOT NULL OR deletedAt IS NULL)
                """, ids)
            && none("reminder", "itemId IN (\(marks)) AND deletedAt IS NULL", ids)
            && none("step", "taskId IN (\(marks)) AND title <> ''", ids)
            && none("quickNote", "id IN (\(Self.marks(notes))) AND (text <> '' OR deletedAt IS NULL)", Self.ids(notes))
            && none("quickNote", "duringTitle IS NOT NULL AND \(ofNote)", noteArguments)
    }

    /// Everything in the database except what `clear` may change: compared before and
    /// after, so a copy that lost or changed anything else is never kept.
    func contents(_ db: Database) throws -> [String: [Int]] {
        let items = Set(items.map(\.uuidString)), notes = Set(notes.map(\.uuidString))
        /// The columns that may change in a row that is about them.
        func cleared(_ table: String, _ row: Row) -> Set<String> {
            func has(_ column: String, _ ids: Set<String>) -> Bool { (row[column] as String?).map(ids.contains) ?? false }
            switch table {
            case "item" where has("id", items): return ["title", "url", "note", "externalRef", "deletedAt", "updatedAt"]
            case "reminder" where has("itemId", items): return ["deletedAt", "updatedAt"]
            case "step" where has("taskId", items): return ["title", "updatedAt"]
            case "quickNote" where has("id", notes): return ["text", "duringTitle", "deletedAt", "updatedAt"]
            case "quickNote" where has("duringItemId", items): return ["duringTitle", "updatedAt"]
            default: return []
            }
        }
        func hash(_ values: [DatabaseValue]) -> Int {
            var hasher = Hasher()
            for value in values { hasher.combine(value) }
            return hasher.finalize()
        }
        var found = ["": try Row.fetchAll(db, sql: "SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name")
            .map { hash(Array($0.databaseValues)) }]
        let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
        for table in tables {
            // Every table's first column is its key.
            found[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table.quotedDatabaseIdentifier) ORDER BY 1").map { row in
                let cleared = cleared(table, row)
                return hash(zip(row.columnNames, row.databaseValues).map { cleared.contains($0) ? .null : $1 })
            }
        }
        return found
    }

    /// Clears the words in the closed database file at `url` and rebuilds it, so they are
    /// in none of its pages. False, and the file as it was, when it has nothing of them.
    /// Throws when the file isn't a healthy Clew database, when words stayed, or when
    /// anything else changed; the caller works on a copy.
    func rewrite(_ url: URL, at now: Date) throws -> Bool {
        let queue = try DatabaseQueue(path: url.path)
        defer { try? queue.close() }
        return try queue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = DELETE")   // one file, as every backup is
            func healthy() throws -> Bool { try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok" }
            guard try healthy(), try db.tableExists("grdb_migrations"), try db.tableExists("item") else { throw BackupError.damaged }
            guard try concerns(db) else { return false }
            let before = try contents(db)
            try db.inTransaction { try clear(db, at: now); return .commit }
            try db.execute(sql: "VACUUM")
            guard try healthy(), try isCleared(db), try contents(db) == before else { throw BackupError.damaged }
            return true
        }
    }
}

extension SQLiteStore {
    /// Rebuilds the database file and empties its log, so words cleared from the rows are
    /// in none of its pages either (SQLite leaves them in freed pages; measured
    /// 2026-12-26). Waits for reads to end and holds new ones meanwhile.
    func rebuild() throws {
        try writer.barrierWriteWithoutTransaction { db in
            try db.execute(sql: "VACUUM")
            if writer is DatabasePool { try db.checkpoint(.truncate) }
        }
    }

    /// Whether an item or a note still has its words here; nil when it isn't here at all.
    func hasWords(item id: UUID) throws -> Bool? {
        try writer.read { try Bool.fetchOne($0, sql: "SELECT title <> '' FROM item WHERE id = ?", arguments: [id.uuidString]) }
    }
    func hasWords(note id: UUID) throws -> Bool? {
        try writer.read { try Bool.fetchOne($0, sql: "SELECT text <> '' FROM quickNote WHERE id = ?", arguments: [id.uuidString]) }
    }

    /// Everything deleted for good, as the rows tell it: no name, and deleted.
    func erased() throws -> (items: [UUID], notes: [UUID]) {
        try writer.read { db in
            func ids(_ sql: String) throws -> [UUID] { try String.fetchAll(db, sql: sql).compactMap(UUID.init) }
            return (try ids("SELECT id FROM item WHERE title = '' AND deletedAt IS NOT NULL"),
                    try ids("SELECT id FROM quickNote WHERE text = '' AND deletedAt IS NOT NULL"))
        }
    }
}

// MARK: - The copies

extension Backups {
    /// What is still to be cleared from Clew's files, by ids only, kept beside the
    /// database until it is done, so a quit or a crash only delays it.
    struct Owed: Codable, Equatable {
        var id = UUID()
        var items: [UUID]
        var notes: [UUID]
        /// Its words are known to have gone from the data. Before that it is only meant:
        /// the write may have failed, so no backup is cleared on its word alone.
        var isSure = false
        /// The data file was rebuilt since.
        var isRebuilt = false
        /// The copies cleared since. Every other copy found is still to do, so one renamed
        /// or put back meanwhile is not missed.
        var done: [String] = []
        var erasure: Erasure { Erasure(items: items, notes: notes) }
    }

    var owedURL: URL { databaseURL.appendingPathExtension("erasing") }

    /// A damaged list reads as empty, so it never stands in the way of a recovery; `settle`
    /// makes it again from the data.
    func owed() throws -> [Owed] {
        guard owesErasing else { return [] }
        let data = try Data(contentsOf: owedURL)
        return (try? JSONDecoder().decode([Owed].self, from: data)) ?? []
    }

    /// Read, changed and written under one lock: another delete can add to it while the
    /// copies of an earlier one are being cleared.
    private static let owing = NSLock()

    @discardableResult
    private func change<T>(_ body: (inout [Owed]) throws -> T) throws -> T {
        try Self.owing.withLock {
            let before = try owed()
            var now = before
            let result = try body(&now)
            if now != before { try save(now) }
            return result
        }
    }

    private func save(_ owed: [Owed]) throws {
        if owed.isEmpty {
            if FileManager.default.fileExists(atPath: owedURL.path) { try FileManager.default.removeItem(at: owedURL) }
        } else {
            try JSONEncoder().encode(owed).write(to: owedURL, options: .atomic)
        }
    }

    /// Clears the words from the data with `delete`; from just before it Clew owes the
    /// copies too. If that can't be written down, nothing is deleted. One step for a
    /// clearing already running, which would else find the words still there and take
    /// this one off its list.
    public func erase(items: [UUID], notes: [UUID], _ delete: () throws -> Void) throws {
        try Self.owing.withLock {
            let before = try owed()
            var new = Owed(items: items, notes: notes)
            try save(before + [new])
            try delete()
            new.isSure = true
            try? save(before + [new])   // else the next `settle` sees it in the data
        }
    }

    /// Whether any file is still to be cleared.
    public var owesErasing: Bool { FileManager.default.fileExists(atPath: owedURL.path) }

    /// Compares what is owed with the data. Words still there: it was not deleted for good
    /// (the write failed, or Clew stopped before it), so it goes from the list. Not there
    /// at all: it stays only when it is known to have been (the data came from a backup
    /// older than it).
    @discardableResult
    func settle(with store: SQLiteStore) throws -> [Owed] {
        try change { owed in
            if owed.isEmpty, owesErasing {   // an empty list is never kept, so it was damaged
                let erased = try store.erased()
                owed = [Owed(items: erased.items, notes: erased.notes)]
            }
            owed = try owed.compactMap { entry in
                func stays(_ hasWords: Bool?) -> Bool { hasWords.map { !$0 } ?? entry.isSure }
                var now = entry
                now.items = try entry.items.filter { stays(try store.hasWords(item: $0)) }
                now.notes = try entry.notes.filter { stays(try store.hasWords(note: $0)) }
                now.isSure = true
                return now.items.isEmpty && now.notes.isEmpty ? nil : now
            }
            return owed
        }
    }

    /// Clears the words of everything deleted for good from the data file and from every
    /// copy Clew keeps: each is rewritten as a new file, checked, and only then replaces
    /// the old one. One that fails stays as it was and is owed. Returns how many files
    /// are left of what was owed when it began (what is deleted for good meanwhile needs
    /// the next run). One run at a time, and never while a backup or a restore runs.
    /// `beforeCopy` (tests only) runs between the files; what it throws stops everything
    /// there, as a quit would.
    @discardableResult
    public func finishErasing(_ store: SQLiteStore, at now: Date) throws -> Int {
        try finishErasing(store, at: now, beforeCopy: { _ in })
    }

    func finishErasing(_ store: SQLiteStore, at now: Date, beforeCopy: (String) throws -> Void) throws -> Int {
        var mine = try settle(with: store)
        guard !mine.isEmpty else { return 0 }
        /// What this run did, on what is written down now.
        func record(_ body: (inout Owed) -> Void) throws {
            let ids = Set(mine.map(\.id))
            mine = try change { owed in
                for i in owed.indices where ids.contains(owed[i].id) { body(&owed[i]) }
                return owed.filter { ids.contains($0.id) }
            }
        }
        try removeWorkingFiles()
        if mine.contains(where: { !$0.isRebuilt }) {
            try store.rebuild()
            try record { $0.isRebuilt = true }
        }
        var left = 0
        for name in try copies() {
            let about = mine.filter { !$0.done.contains(name) }
            guard !about.isEmpty else { continue }
            try beforeCopy(name)
            let erasure = Erasure(items: about.flatMap(\.items), notes: about.flatMap(\.notes))
            guard (try? clear(erasure, in: name, at: now)) != nil else { left += 1; continue }
            try record { if !$0.done.contains(name) { $0.done.append(name) } }
        }
        if left == 0 {
            let ids = Set(mine.map(\.id))
            try change { owed in owed.removeAll { ids.contains($0.id) } }
        }
        return left
    }

    /// Every copy in Clew's folder: the backups of all kinds (one renamed or copied by
    /// hand too), and the data an earlier restore set aside. Not `Unopened`: those files
    /// didn't open, and Trash says that they are there.
    func copies() throws -> [String] {
        let backups = try names(in: directory).filter { $0.hasSuffix(".backup") }
        return (backups + (try names(in: folder).filter { $0 == replacedURL.lastPathComponent })).sorted()
    }

    /// The names in a folder, none when there is no such folder. One that can't be read is
    /// not an empty one: it throws, and what is owed stays owed.
    private func names(in folder: URL) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    private var folder: URL { databaseURL.deletingLastPathComponent() }

    /// The data set aside by the last restore (`applyPendingRestore`).
    private var replacedURL: URL { URL(fileURLWithPath: databaseURL.path + ".replaced") }

    /// Data that wouldn't open and was kept (`recover`): Delete for good can't change it.
    public var hasUnopened: Bool { (try? names(in: unopenedDirectory))?.isEmpty != true }

    /// One copy: unpacked beside the others, rewritten, checked, then swapped in.
    private func clear(_ erasure: Erasure, in name: String, at now: Date) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let work = directory.appendingPathComponent(".\(UUID().uuidString).sqlite")
        defer { for suffix in Self.sideFiles { try? fm.removeItem(atPath: work.path + suffix) } }
        if name == replacedURL.lastPathComponent {
            for suffix in ["", "-wal", "-journal"] where fm.fileExists(atPath: replacedURL.path + suffix) {
                try fm.copyItem(atPath: replacedURL.path + suffix, toPath: work.path + suffix)
            }
            guard try erasure.rewrite(work, at: now) else { return }
            // Its own log is folded in first (SQLite's part, safe to stop at any moment), so
            // that one file replaces one file: a log of its own left beside the new file
            // would not fit it, and one moved away could be lost by a quit in between.
            let old = try DatabaseQueue(path: replacedURL.path)
            try old.writeWithoutTransaction { try $0.execute(sql: "PRAGMA journal_mode = DELETE") }
            try old.close()
            for suffix in ["-wal", "-journal"] where fm.fileExists(atPath: replacedURL.path + suffix) { throw BackupError.damaged }
            try Data(contentsOf: work).write(to: replacedURL, options: .atomic)
        } else {
            let url = directory.appendingPathComponent(name)
            try Self.decompress(try Data(contentsOf: url)).write(to: work)
            guard try erasure.rewrite(work, at: now) else { return }
            let raw = try Data(contentsOf: work), packed = try Self.compress(raw)
            guard try Self.decompress(packed) == raw else { throw BackupError.damaged }
            try packed.write(to: url, options: .atomic)
        }
    }

    /// Before a backup becomes the data: what is known to be deleted for good is cleared in
    /// it first. What was only meant is not (its item may still be in Trash).
    func clearOwed(in url: URL) throws {
        let owed = try owed().filter(\.isSure)
        guard !owed.isEmpty else { return }
        _ = try Erasure(items: owed.flatMap(\.items), notes: owed.flatMap(\.notes)).rewrite(url, at: Date())
    }

    private static let sideFiles = ["", "-wal", "-shm", "-journal"]

    /// What a backup, a restore or a recovery that a crash stopped left: whole copies of
    /// the data not packed yet, and files half written, under the name macOS gives them
    /// until they are whole (`x.sb-1a2b3c4d-AbCdEf`). Nothing reads them again, and nothing
    /// is running now that made them. Only names exactly like those: a backup renamed by
    /// hand stays. One that can't be removed throws, and all stays owed.
    private func removeWorkingFiles() throws {
        let staged = [pendingRestoreURL.lastPathComponent + "-checking", recoveringURL.lastPathComponent]
        let inBackups = try names(in: directory).filter { name in
            if let whole = Self.halfWritten(name) { return whole.hasSuffix(".backup") }
            guard name.hasPrefix("."), UUID(uuidString: String(name.dropFirst().prefix(36))) != nil else { return false }
            return Self.sideFiles.contains { name.dropFirst(37) == ".sqlite" + $0 }
        }
        let beside = try names(in: folder).filter { name in
            if let whole = Self.halfWritten(name) { return (staged + [replacedURL.lastPathComponent]).contains(whole) }
            return staged.contains { base in Self.sideFiles.contains { name == base + $0 } }
        }
        for url in inBackups.map(directory.appendingPathComponent) + beside.map(folder.appendingPathComponent) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// The name a file being written was to get, if `name` is macOS's for the meantime.
    private static func halfWritten(_ name: String) -> String? {
        name.wholeMatch(of: #/(.+)\.sb-[0-9a-f]{8}-[A-Za-z0-9]{6}/#).map { String($0.1) }
    }
}
