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
    /// Throws when the file isn't a healthy Clew database, or when anything else changed;
    /// the caller works on a copy.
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
            guard try healthy(), try contents(db) == before else { throw BackupError.damaged }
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

    /// Those of `erasure` still to clear in the copies: a row that is there with its words
    /// is not deleted for good (its write failed, or Clew stopped before it), so it goes.
    /// One not there at all stays (the data came from a backup older than it).
    func confirmed(_ erasure: Erasure) throws -> Erasure {
        try writer.read { db in
            func kept(_ sql: String, _ id: UUID) throws -> Bool {
                try Bool.fetchOne(db, sql: sql, arguments: [id.uuidString]) == true
            }
            return Erasure(
                items: try erasure.items.filter { try !kept("SELECT title <> '' FROM item WHERE id = ?", $0) },
                notes: try erasure.notes.filter { try !kept("SELECT text <> '' FROM quickNote WHERE id = ?", $0) })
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
        /// The copies left; nil while the data file itself isn't rebuilt, and then every
        /// copy is (one made meanwhile may hold the words in its freed pages).
        var files: [String]?
        var erasure: Erasure { Erasure(items: items, notes: notes) }
    }

    var owedURL: URL { databaseURL.appendingPathExtension("erasing") }

    func owed() throws -> [Owed] {
        guard FileManager.default.fileExists(atPath: owedURL.path) else { return [] }
        return try JSONDecoder().decode([Owed].self, from: Data(contentsOf: owedURL))
    }

    /// Read, changed and written under one lock: another delete can add to it while the
    /// copies of an earlier one are being cleared.
    private static let owing = NSLock()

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
            try save(try owed() + [Owed(items: items, notes: notes, files: nil)])
            try delete()
        }
    }

    /// Whether any file is still to be cleared.
    public var owesErasing: Bool { FileManager.default.fileExists(atPath: owedURL.path) }

    /// Clears the words of everything deleted for good from the data file and from every
    /// copy Clew keeps: each is rewritten as a new file, checked, and only then replaces
    /// the old one. One that fails stays as it was and is owed. Returns how many files
    /// are left. Never while a backup or a restore runs.
    @discardableResult
    public func finishErasing(_ store: SQLiteStore, at now: Date) throws -> Int {
        var mine = try change { owed in
            owed = try owed.compactMap { entry in
                let still = try store.confirmed(entry.erasure)
                return still.items.isEmpty && still.notes.isEmpty ? nil
                    : Owed(id: entry.id, items: still.items, notes: still.notes, files: entry.files)
            }
            return owed
        }
        guard !mine.isEmpty else { return 0 }
        /// What this run did, on what is written down now.
        func record(_ body: (inout Owed) -> Void) throws {
            let ids = Set(mine.map(\.id))
            mine = try change { owed in
                for i in owed.indices where ids.contains(owed[i].id) { body(&owed[i]) }
                owed.removeAll { $0.files?.isEmpty == true }
                return owed.filter { ids.contains($0.id) }
            }
        }
        removeWorkingFiles()
        if mine.contains(where: { $0.files == nil }) {
            try store.rebuild()
            let copies = try copies()
            try record { if $0.files == nil { $0.files = copies } }
        }
        for name in Set(mine.flatMap { $0.files ?? [] }).sorted() {
            let about = mine.filter { $0.files?.contains(name) == true }
            let erasure = Erasure(items: about.flatMap(\.items), notes: about.flatMap(\.notes))
            guard (try? clear(erasure, in: name, at: now)) != nil else { continue }
            try record { $0.files?.removeAll { $0 == name } }
        }
        return Set(mine.flatMap { $0.files ?? [] }).count
    }

    /// Every copy in Clew's folder: the backups of all kinds (one renamed or copied by
    /// hand too), and the data an earlier restore set aside. Not `Unopened`: those files
    /// didn't open, and Trash says that they are there.
    func copies() throws -> [String] {
        let fm = FileManager.default
        var names: [String] = []
        if fm.fileExists(atPath: directory.path) {
            names = try fm.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".backup") }
        }
        if fm.fileExists(atPath: replacedURL.path) { names.append(replacedURL.lastPathComponent) }
        return names.sorted()
    }

    /// The data set aside by the last restore (`applyPendingRestore`).
    private var replacedURL: URL { URL(fileURLWithPath: databaseURL.path + ".replaced") }

    /// Data that wouldn't open and was kept (`recover`): Delete for good can't change it.
    public var hasUnopened: Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: unopenedDirectory.path)) ?? []).isEmpty
    }

    /// One copy: unpacked beside the others, rewritten, checked, then swapped in.
    private func clear(_ erasure: Erasure, in name: String, at now: Date) throws {
        let fm = FileManager.default
        let isBackup = name != replacedURL.lastPathComponent
        let url = isBackup ? directory.appendingPathComponent(name) : replacedURL
        guard fm.fileExists(atPath: url.path) else { return }   // pruned meanwhile
        let work = directory.appendingPathComponent(".\(UUID().uuidString).sqlite")
        defer { for suffix in Self.sideFiles { try? fm.removeItem(atPath: work.path + suffix) } }
        if isBackup {
            try Self.decompress(try Data(contentsOf: url)).write(to: work)
        } else {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            for suffix in ["", "-wal"] where fm.fileExists(atPath: url.path + suffix) {
                try fm.copyItem(atPath: url.path + suffix, toPath: work.path + suffix)
            }
        }
        guard try erasure.rewrite(work, at: now) else { return }
        let raw = try Data(contentsOf: work)
        if isBackup {
            let packed = try Self.compress(raw)
            guard try Self.decompress(packed) == raw else { throw BackupError.damaged }
            try packed.write(to: url, options: .atomic)
        } else {
            // Its log is in the new file already, and would not fit it: set aside while the
            // file is written, and put back if that fails.
            let log = url.path + "-wal", aside = work.path + "-old"
            let hadLog = fm.fileExists(atPath: log)
            if hadLog { try fm.moveItem(atPath: log, toPath: aside) }
            do {
                try raw.write(to: url, options: .atomic)
            } catch {
                if hadLog { try? fm.moveItem(atPath: aside, toPath: log) }
                throw error
            }
            for path in [aside, url.path + "-shm"] { try? fm.removeItem(atPath: path) }
        }
    }

    /// Before a backup becomes the data: what is still owed is cleared in it first.
    func clearOwed(in url: URL) throws {
        let owed = try owed()
        guard !owed.isEmpty else { return }
        _ = try Erasure(items: owed.flatMap(\.items), notes: owed.flatMap(\.notes)).rewrite(url, at: Date())
    }

    private static let sideFiles = ["", "-wal", "-shm", "-journal"]

    /// Whole copies of the data left by a backup, a restore or a recovery that a crash
    /// stopped. Nothing reads them again, and nothing is running now that made them.
    private func removeWorkingFiles() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasPrefix(".") && name.contains(".sqlite") {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
        for url in [URL(fileURLWithPath: pendingRestoreURL.path + "-checking"), recoveringURL] {
            for suffix in Self.sideFiles { try? fm.removeItem(atPath: url.path + suffix) }
        }
    }
}
