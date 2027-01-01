import ClewCore
import ClewDomain
import Foundation
import GRDB

public enum StoreError: Error, Equatable {
    case corruptRow(table: String, column: String)
}

/// The GRDB implementation of `ClewStore`. One process owns the database (ADR-1).
/// Why the database didn't open, when Clew itself refused (SPEC 12).
public enum StoreOpenError: Error, Equatable {
    /// Written by a newer Clew: it has applied migrations this build doesn't know.
    /// Nothing was changed.
    case newerVersion
    /// The copy before an update couldn't be made, so the data wasn't changed.
    case updateCopyFailed(String)
    /// There is no data file, or an empty one, but Clew has been used here: its backups
    /// are there. Nothing was made in its place (SPEC 12).
    case missing
}

public final class SQLiteStore: ClewStore {
    let writer: any DatabaseWriter

    /// Opens (creating if needed) the database at `url` in WAL mode and migrates it.
    /// A staged restore is applied first, before any connection is open (ARCHITECTURE §7).
    /// Opens (and migrates) the database at `url`. With `copyBeforeUpdate`, a database
    /// that has data and migrations still to run is first copied into Backups as it is
    /// (SPEC 12); if that copy fails, nothing is migrated (`StoreOpenError.updateCopyFailed`).
    /// A database written by a newer Clew is refused before anything touches it
    /// (`StoreOpenError.newerVersion`). Pass nil only where the data is known to be a
    /// copy already (just restored from a backup).
    /// With no file, or an empty one, but backups beside its place, nothing is made
    /// (`StoreOpenError.missing`).
    public static func open(at url: URL, copyBeforeUpdate day: LocalDay?) throws -> SQLiteStore {
        try open(at: url, copyBeforeUpdate: day, migrator: Schema.migrator)
    }

    /// Start fresh, when `open` found the data missing: makes an empty database there. If
    /// the file is back by now, it is opened as it is.
    public static func openFresh(at url: URL, today: LocalDay) throws -> SQLiteStore {
        try Backups(databaseURL: url).keepWhatIsLeft(today: today)
        return try open(at: url, copyBeforeUpdate: today, migrator: Schema.migrator, fresh: true)
    }

    static func open(at url: URL, copyBeforeUpdate day: LocalDay?, migrator: DatabaseMigrator,
                     fresh: Bool = false) throws -> SQLiteStore {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Backups.finishInterruptedRecovery(databaseURL: url)
        var restored = false
        do {
            restored = try Backups.applyPendingRestore(databaseURL: url)
        } catch BackupError.damaged, BackupError.cannotSwap {
            // The staged copy was bad, or couldn't be swapped in, and has been discarded; the
            // current data stays, or is back in its place if a quit had stopped the swap.
        }
        // A Backups folder that can't be read isn't taken for none.
        if !fresh, Backups.isMissingOrEmpty(url),
           (try? Backups(databaseURL: url).listing().isEmpty) != true {
            throw StoreOpenError.missing
        }
        // Checked on a read-only connection first: setting up a pool can write (WAL mode),
        // and data from a newer Clew must not be written at all (GPT review).
        if FileManager.default.fileExists(atPath: url.path),
           try Backups.isFromANewerClew(url, migrator: migrator) {
            throw StoreOpenError.newerVersion
        }
        let pool = try DatabasePool(path: url.path)
        do {
            let (applied, done) = try pool.read { db in
                (try migrator.appliedIdentifiers(db).count, try migrator.hasCompletedMigrations(db))
            }
            // A restore just applied is a backup already (as a Restore in the running app).
            if let day, !restored, applied > 0, !done {
                do {
                    try Backups(databaseURL: url).updateCopy(from: pool, today: day, applied: applied,
                                                             target: migrator.migrations.count)
                } catch {
                    throw StoreOpenError.updateCopyFailed((error as NSError).localizedDescription)
                }
            }
            return try SQLiteStore(writer: pool, migrator: migrator)
        } catch {
            try? pool.close()
            throw error
        }
    }

    /// Closes every connection. The store cannot be used afterwards; a restore swaps the
    /// file only after this.
    public func close() throws {
        if let pool = writer as? DatabasePool { try pool.close() }
        if let queue = writer as? DatabaseQueue { try queue.close() }
    }

    /// An empty in-memory database, for tests.
    public static func inMemory() throws -> SQLiteStore {
        try SQLiteStore(writer: DatabaseQueue())
    }

    init(writer: any DatabaseWriter, migrator: DatabaseMigrator = Schema.migrator) throws {
        self.writer = writer
        try migrator.migrate(writer)
    }

    public func read<T>(_ body: (any StoreReader) throws -> T) throws -> T {
        try writer.read { db in try body(Access(db)) }
    }

    public func write<T>(_ body: (any StoreWriter) throws -> T) throws -> T {
        try writer.write { db in try body(Access(db)) }
    }

    public func observeChanges(_ onChange: @escaping @Sendable () -> Void) -> any StoreObservation {
        let observation = DatabaseRegionObservation(tracking: Table("item"), Table("checkIn"), Table("plan"), Table("goalRound"),
                                                     Table("reminder"), Table("settings"), Table("laterReview"),
                                                     Table("watchProgress"), Table("focusSession"),
                                                     Table("timeBlock"), Table("step"), Table("stepTick"),
                                                     Table("quickNote"), Table("dayReflection"),
                                                     Table("dayDiary"))
        let cancellable = observation.start(in: writer, onError: { _ in }, onChange: { _ in onChange() })
        return Observation(cancellable)
    }
}

private final class Observation: StoreObservation, @unchecked Sendable {
    // AnyDatabaseCancellable is thread-safe; it is only cancelled.
    private let cancellable: AnyDatabaseCancellable
    init(_ cancellable: AnyDatabaseCancellable) { self.cancellable = cancellable }
    func cancel() { cancellable.cancel() }
}

// MARK: - Access

private struct Access: StoreWriter {
    let db: Database
    init(_ db: Database) { self.db = db }

    func item(id: UUID) throws -> Item? {
        try Row.fetchOne(db, sql: "SELECT * FROM item WHERE id = ?", arguments: [id.uuidString]).map(Self.item)
    }

    func items(inStates states: Set<ItemState>) throws -> [Item] {
        guard !states.isEmpty else { return [] }
        let marks = Self.marks(states.count)
        return try Row.fetchAll(
            db, sql: "SELECT * FROM item WHERE deletedAt IS NULL AND state IN (\(marks))",
            arguments: StatementArguments(states.map(\.rawValue))
        ).map(Self.item)
    }

    func checkIn(id: UUID) throws -> CheckIn? {
        try Row.fetchOne(db, sql: "SELECT * FROM checkIn WHERE id = ?", arguments: [id.uuidString]).map(Self.checkIn)
    }

    func checkIns(itemIds: [UUID], from: LocalDay) throws -> [CheckIn] {
        guard !itemIds.isEmpty else { return [] }
        var args = itemIds.map(\.uuidString)
        args.append(from.description)
        return try Row.fetchAll(
            db,
            sql: """
                SELECT * FROM checkIn
                WHERE itemId IN (\(Self.marks(itemIds.count))) AND localDay >= ? AND voidedAt IS NULL
                ORDER BY at
                """,
            arguments: StatementArguments(args)
        ).map(Self.checkIn)
    }

    func roundStarts(itemIds: [UUID]) throws -> [UUID: Date] {
        guard !itemIds.isEmpty else { return [:] }
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT itemId, MAX(startedAt) AS start FROM goalRound
                WHERE itemId IN (\(Self.marks(itemIds.count))) AND voidedAt IS NULL
                GROUP BY itemId
                """,
            arguments: StatementArguments(itemIds.map(\.uuidString))
        )
        var result: [UUID: Date] = [:]
        for row in rows {
            result[try Self.uuid(row, "itemId", table: "goalRound")] = row["start"]
        }
        return result
    }

    func progressAmounts(itemIds: [UUID]) throws -> [UUID: Int] {
        guard !itemIds.isEmpty else { return [:] }
        // Dates are stored as UTC "yyyy-MM-dd HH:mm:ss.SSS" text, which sorts in time order.
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT c.itemId, SUM(c.amount) AS total
                FROM checkIn c
                LEFT JOIN (
                    SELECT itemId, MAX(startedAt) AS start FROM goalRound
                    WHERE voidedAt IS NULL GROUP BY itemId
                ) r ON r.itemId = c.itemId
                WHERE c.itemId IN (\(Self.marks(itemIds.count))) AND c.voidedAt IS NULL
                  AND (r.start IS NULL OR c.at >= r.start)
                GROUP BY c.itemId
                """,
            arguments: StatementArguments(itemIds.map(\.uuidString))
        )
        var result: [UUID: Int] = [:]
        for row in rows {
            result[try Self.uuid(row, "itemId", table: "checkIn")] = row["total"]
        }
        return result
    }

    func plans(on day: LocalDay) throws -> [Plan] {
        try Row.fetchAll(db, sql: "SELECT * FROM plan WHERE localDay = ? AND voidedAt IS NULL ORDER BY at, id",
                         arguments: [day.description]).map(Self.plan)
    }

    func plans(from day: LocalDay) throws -> [Plan] {
        try Row.fetchAll(db, sql: "SELECT * FROM plan WHERE localDay >= ? AND voidedAt IS NULL ORDER BY at, id",
                         arguments: [day.description]).map(Self.plan)
    }

    func plans(itemId: UUID) throws -> [Plan] {
        try Row.fetchAll(db, sql: "SELECT * FROM plan WHERE itemId = ? ORDER BY at", arguments: [itemId.uuidString])
            .map(Self.plan)
    }

    func goalRounds(itemId: UUID) throws -> [GoalRound] {
        try Row.fetchAll(db, sql: "SELECT * FROM goalRound WHERE itemId = ? ORDER BY startedAt",
                         arguments: [itemId.uuidString]).map(Self.goalRound)
    }

    func insert(_ g: GoalRound) throws {
        try db.execute(
            sql: """
                INSERT INTO goalRound (id, itemId, startedAt, localDay, target, source, voidedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [g.id.uuidString, g.itemId.uuidString, g.startedAt, g.localDay.description, g.target,
                        g.source.rawValue, g.voidedAt]
        )
    }

    func doneByDay(through day: LocalDay) throws -> [LocalDay: Int] {
        let sources = DoneCount.collectionSources.map(\.rawValue).sorted()
        let rows = try Row.fetchAll(db, sql: """
            SELECT c.localDay AS day, COUNT(DISTINCT c.itemId) AS n
            FROM checkIn c JOIN item i ON i.id = c.itemId
            WHERE c.voidedAt IS NULL AND c.localDay <= ? AND i.source NOT IN (\(Self.marks(sources.count)))
            GROUP BY c.localDay
            """, arguments: StatementArguments([day.description] + sources))
        var counts: [LocalDay: Int] = [:]
        for row in rows {
            guard let d = LocalDay(string: row["day"]) else { throw StoreError.corruptRow(table: "checkIn", column: "localDay") }
            counts[d] = row["n"]
        }
        return counts
    }

    func goals() throws -> [Item] {
        try Row.fetchAll(db, sql: "SELECT * FROM item WHERE kind = 'goal'").map(Self.item)
    }

    func activeDays(from: LocalDay) throws -> Set<LocalDay> {
        // A step tick alone makes a day active too (SPEC 2026-11-21), while it stands: a
        // tick that finished its task stands only while that check-in does.
        let days = try String.fetchAll(
            db, sql: """
                SELECT localDay FROM checkIn WHERE localDay >= ?
                  AND source <> 'addedLater'                  -- active days are days Clew was used:
                                                              -- a tick undone or taken back later too
                UNION
                SELECT s.localDay FROM stepTick s LEFT JOIN checkIn c ON c.id = s.finishedCheckInId
                WHERE s.voidedAt IS NULL AND s.localDay >= ? AND (s.finishedCheckInId IS NULL OR c.voidedAt IS NULL)
                """,
            arguments: [from.description, from.description]
        )
        return Set(try days.map { text in
            guard let day = LocalDay(string: text) else { throw StoreError.corruptRow(table: "checkIn", column: "localDay") }
            return day
        })
    }

    func allRecords() throws -> ExportRecords {
        ExportRecords(
            items: try Row.fetchAll(db, sql: "SELECT * FROM item ORDER BY createdAt, id").map(Self.item),
            checkIns: try Row.fetchAll(db, sql: "SELECT * FROM checkIn ORDER BY at, id").map(Self.checkIn),
            plans: try Row.fetchAll(db, sql: "SELECT * FROM plan ORDER BY at, id").map(Self.plan),
            goalRounds: try Row.fetchAll(db, sql: "SELECT * FROM goalRound ORDER BY startedAt, id").map(Self.goalRound),
            reminders: try Row.fetchAll(db, sql: "SELECT * FROM reminder ORDER BY updatedAt, id").map(Self.reminder),
            settings: try Row.fetchAll(db, sql: "SELECT * FROM settings ORDER BY key").map { row in
                SettingRecord(key: try Self.required(row, "key", table: "settings"),
                              value: try Self.required(row, "value", table: "settings"),
                              updatedAt: try Self.required(row, "updatedAt", table: "settings"))
            },
            laterReviews: try Row.fetchAll(db, sql: "SELECT * FROM laterReview ORDER BY at, id").map(Self.laterReview),
            watchProgress: try Row.fetchAll(db, sql: "SELECT * FROM watchProgress ORDER BY itemId").map(Self.watchProgress),
            focusSessions: try Row.fetchAll(db, sql: "SELECT * FROM focusSession ORDER BY at, id").map(Self.focusSession),
            timeBlocks: try Row.fetchAll(db, sql: "SELECT * FROM timeBlock ORDER BY placedAt, id").map(Self.timeBlock),
            steps: try Row.fetchAll(db, sql: "SELECT * FROM step ORDER BY createdAt, id").map(Self.step),
            stepTicks: try Row.fetchAll(db, sql: "SELECT * FROM stepTick ORDER BY at, id").map(Self.stepTick),
            quickNotes: try Row.fetchAll(db, sql: "SELECT * FROM quickNote ORDER BY createdAt, id").map(Self.quickNote),
            dayRecords: try Row.fetchAll(db, sql: "SELECT * FROM dayRecord ORDER BY localDay").map(Self.dayRecord),
            dayReflections: try Row.fetchAll(db, sql: "SELECT * FROM dayReflection ORDER BY localDay").map(Self.dayReflection),
            dayDiaries: try Row.fetchAll(db, sql: "SELECT * FROM dayDiary ORDER BY localDay").map(Self.dayDiary)
        )
    }

    func laterReviews(itemIds: [UUID]) throws -> [LaterReview] {
        guard !itemIds.isEmpty else { return [] }
        return try Row.fetchAll(
            db, sql: "SELECT * FROM laterReview WHERE voidedAt IS NULL AND itemId IN (\(Self.marks(itemIds.count))) ORDER BY at",
            arguments: StatementArguments(itemIds.map(\.uuidString))
        ).map(Self.laterReview)
    }


    func items(source: Source) throws -> [Item] {
        try Row.fetchAll(db, sql: "SELECT * FROM item WHERE source = ?", arguments: [source.rawValue]).map(Self.item)
    }

    func watchProgress(itemIds: [UUID]) throws -> [UUID: WatchProgress] {
        guard !itemIds.isEmpty else { return [:] }
        let rows = try Row.fetchAll(
            db, sql: "SELECT * FROM watchProgress WHERE itemId IN (\(Self.marks(itemIds.count)))",
            arguments: StatementArguments(itemIds.map(\.uuidString))
        ).map(Self.watchProgress)
        return Dictionary(rows.map { ($0.itemId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func focusSessions(itemIds: [UUID]) throws -> [FocusSession] {
        guard !itemIds.isEmpty else { return [] }
        return try Row.fetchAll(
            db, sql: "SELECT * FROM focusSession WHERE voidedAt IS NULL AND itemId IN (\(Self.marks(itemIds.count))) ORDER BY at, id",
            arguments: StatementArguments(itemIds.map(\.uuidString))
        ).map(Self.focusSession)
    }

    func checkIns(from: LocalDay, through: LocalDay) throws -> [CheckIn] {
        try Row.fetchAll(
            db, sql: "SELECT * FROM checkIn WHERE voidedAt IS NULL AND localDay >= ? AND localDay <= ? ORDER BY at, id",
            arguments: [from.description, through.description]
        ).map(Self.checkIn)
    }

    func focusSessions(from: LocalDay, through: LocalDay) throws -> [FocusSession] {
        try Row.fetchAll(
            db, sql: "SELECT * FROM focusSession WHERE voidedAt IS NULL AND localDay >= ? AND localDay <= ? ORDER BY at, id",
            arguments: [from.description, through.description]
        ).map(Self.focusSession)
    }

    func focusSession(id: UUID) throws -> FocusSession? {
        try Row.fetchOne(db, sql: "SELECT * FROM focusSession WHERE id = ?", arguments: [id.uuidString]).map(Self.focusSession)
    }

    func insert(_ s: FocusSession) throws {
        try db.execute(
            sql: "INSERT INTO focusSession (id, itemId, localDay, at, minutes, kind, voidedAt) VALUES (?, ?, ?, ?, ?, ?, ?)",
            arguments: [s.id.uuidString, s.itemId.uuidString, s.localDay.description, s.at, s.minutes, s.kind.rawValue, s.voidedAt]
        )
    }

    func timeBlocks(from: LocalDay) throws -> [TimeBlock] {
        try Row.fetchAll(db, sql: "SELECT * FROM timeBlock WHERE localDay >= ? ORDER BY start, id",
                         arguments: [from.description]).map(Self.timeBlock)
    }

    func pendingTimeBlocks() throws -> [TimeBlock] {
        try Row.fetchAll(db, sql: "SELECT * FROM timeBlock WHERE decidedAt IS NULL AND removedAt IS NULL ORDER BY start, id")
            .map(Self.timeBlock)
    }

    func timeBlock(id: UUID) throws -> TimeBlock? {
        try Row.fetchOne(db, sql: "SELECT * FROM timeBlock WHERE id = ?", arguments: [id.uuidString]).map(Self.timeBlock)
    }

    func save(_ b: TimeBlock) throws {
        try db.execute(
            sql: """
                INSERT INTO timeBlock (id, itemId, localDay, start, minutes, placedAt, updatedAt, decidedAt, tickId,
                                       coverId, removedAt, origin, touchedAt, askedAt, releasedAt, stepId, stepTickId)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET start = excluded.start, minutes = excluded.minutes,
                    updatedAt = excluded.updatedAt, decidedAt = excluded.decidedAt, tickId = excluded.tickId,
                    coverId = excluded.coverId, removedAt = excluded.removedAt, touchedAt = excluded.touchedAt,
                    askedAt = excluded.askedAt, releasedAt = excluded.releasedAt, stepId = excluded.stepId,
                    stepTickId = excluded.stepTickId
                """,
            arguments: [b.id.uuidString, b.itemId.uuidString, b.localDay.description, b.start, b.minutes, b.placedAt,
                        b.updatedAt, b.decidedAt, b.tickId?.uuidString, b.coverId?.uuidString, b.removedAt,
                        b.origin.rawValue, b.touchedAt, b.askedAt, b.releasedAt, b.stepId?.uuidString,
                        b.stepTickId?.uuidString]
        )
    }

    func steps(taskIds: [UUID]) throws -> [Step] {
        guard !taskIds.isEmpty else { return [] }
        return try Row.fetchAll(
            db, sql: "SELECT * FROM step WHERE deletedAt IS NULL AND taskId IN (\(Self.marks(taskIds.count))) ORDER BY sortKey, createdAt, id",
            arguments: StatementArguments(taskIds.map(\.uuidString))
        ).map(Self.step)
    }

    func step(id: UUID) throws -> Step? {
        try Row.fetchOne(db, sql: "SELECT * FROM step WHERE id = ?", arguments: [id.uuidString]).map(Self.step)
    }

    func quickNotes() throws -> [QuickNote] {
        try Row.fetchAll(db, sql: "SELECT * FROM quickNote WHERE deletedAt IS NULL ORDER BY createdAt, id")
            .map(Self.quickNote)
    }

    func quickNotes(createdFrom from: Date, before: Date) throws -> [QuickNote] {
        try Row.fetchAll(db, sql: "SELECT * FROM quickNote WHERE deletedAt IS NULL AND createdAt >= ? AND createdAt < ? ORDER BY createdAt, id",
                         arguments: [from, before]).map(Self.quickNote)
    }

    func firstQuickNoteAt() throws -> Date? {
        try Date.fetchOne(db, sql: "SELECT MIN(createdAt) FROM quickNote WHERE deletedAt IS NULL")
    }

    func dayRecords(from: LocalDay, through: LocalDay) throws -> [DayRecord] {
        try Row.fetchAll(db, sql: "SELECT * FROM dayRecord WHERE localDay >= ? AND localDay <= ? ORDER BY localDay",
                         arguments: [from.description, through.description]).map(Self.dayRecord)
    }

    func firstRecordedDay(through: LocalDay) throws -> LocalDay? {
        let text = try String.fetchOne(
            db, sql: "SELECT localDay FROM dayRecord WHERE localDay <= ? AND itemIds != '[]' ORDER BY localDay LIMIT 1",
            arguments: [through.description])
        return try text.map { text in
            guard let day = LocalDay(string: text) else { throw StoreError.corruptRow(table: "dayRecord", column: "localDay") }
            return day
        }
    }

    func save(_ r: DayRecord) throws {
        try db.execute(
            sql: """
                INSERT INTO dayRecord (localDay, itemIds, priorityIds, updatedAt) VALUES (?, ?, ?, ?)
                ON CONFLICT(localDay) DO UPDATE SET itemIds = excluded.itemIds, priorityIds = excluded.priorityIds,
                    updatedAt = excluded.updatedAt
                """,
            arguments: [r.day.description, Self.idList(r.itemIds), Self.idList(r.priorityIds), r.updatedAt]
        )
    }

    func dayReflections(from: LocalDay, through: LocalDay) throws -> [DayReflection] {
        try Row.fetchAll(db, sql: "SELECT * FROM dayReflection WHERE localDay >= ? AND localDay <= ? ORDER BY localDay",
                         arguments: [from.description, through.description]).map(Self.dayReflection)
    }

    func firstReflectedDay(through: LocalDay) throws -> LocalDay? {
        let text = try String.fetchOne(
            db, sql: "SELECT localDay FROM dayReflection WHERE localDay <= ? AND level IS NOT NULL ORDER BY localDay LIMIT 1",
            arguments: [through.description])
        return try text.map { text in
            guard let day = LocalDay(string: text) else { throw StoreError.corruptRow(table: "dayReflection", column: "localDay") }
            return day
        }
    }

    func firstAnsweredDay(through: LocalDay) throws -> LocalDay? {
        let text = try String.fetchOne(
            db, sql: "SELECT localDay FROM dayReflection WHERE localDay <= ? ORDER BY localDay LIMIT 1",
            arguments: [through.description])
        return try text.map { text in
            guard let day = LocalDay(string: text) else { throw StoreError.corruptRow(table: "dayReflection", column: "localDay") }
            return day
        }
    }

    func save(_ r: DayReflection) throws {
        try db.execute(
            sql: """
                INSERT INTO dayReflection (localDay, level, bestItemId, updatedAt) VALUES (?, ?, ?, ?)
                ON CONFLICT(localDay) DO UPDATE SET level = excluded.level, bestItemId = excluded.bestItemId,
                    updatedAt = excluded.updatedAt
                """,
            arguments: [r.day.description, r.level, r.bestItemId?.uuidString, r.updatedAt]
        )
    }

    func dayDiaries(from: LocalDay, through: LocalDay) throws -> [DayDiary] {
        try Row.fetchAll(db, sql: "SELECT * FROM dayDiary WHERE localDay >= ? AND localDay <= ? ORDER BY localDay",
                         arguments: [from.description, through.description]).map(Self.dayDiary)
    }

    func save(_ d: DayDiary) throws {
        try db.execute(
            sql: """
                INSERT INTO dayDiary (localDay, text, updatedAt) VALUES (?, ?, ?)
                ON CONFLICT(localDay) DO UPDATE SET text = excluded.text, updatedAt = excluded.updatedAt
                """,
            arguments: [d.day.description, d.text, d.updatedAt]
        )
    }

    private static func dayDiary(_ row: Row) throws -> DayDiary {
        let t = "dayDiary"
        let dayText: String = try required(row, "localDay", table: t)
        guard let day = LocalDay(string: dayText) else { throw StoreError.corruptRow(table: t, column: "localDay") }
        return DayDiary(day: day, text: try required(row, "text", table: t), updatedAt: try required(row, "updatedAt", table: t))
    }

    private static func dayReflection(_ row: Row) throws -> DayReflection {
        let t = "dayReflection"
        let dayText: String = try required(row, "localDay", table: t)
        guard let day = LocalDay(string: dayText) else { throw StoreError.corruptRow(table: t, column: "localDay") }
        let level: Int? = row["level"]
        if let level, !DayReflection.levels.contains(level) { throw StoreError.corruptRow(table: t, column: "level") }
        return DayReflection(day: day, level: level, bestItemId: try optionalUUID(row, "bestItemId", table: t),
                             updatedAt: try required(row, "updatedAt", table: t))
    }

    /// A JSON array of UUID strings, as `dayRecord` keeps its ids.
    private static func idList(_ ids: [UUID]) -> String {
        "[" + ids.map { "\"\($0.uuidString)\"" }.joined(separator: ",") + "]"
    }

    private static func dayRecord(_ row: Row) throws -> DayRecord {
        let t = "dayRecord"
        let dayText: String = try required(row, "localDay", table: t)
        guard let day = LocalDay(string: dayText) else { throw StoreError.corruptRow(table: t, column: "localDay") }
        func ids(_ column: String) throws -> [UUID] {
            let text: String = try required(row, column, table: t)
            guard let strings = try? JSONDecoder().decode([String].self, from: Data(text.utf8)) else {
                throw StoreError.corruptRow(table: t, column: column)
            }
            return try strings.map { s in
                guard let id = UUID(uuidString: s) else { throw StoreError.corruptRow(table: t, column: column) }
                return id
            }
        }
        return DayRecord(day: day, itemIds: try ids("itemIds"), priorityIds: try ids("priorityIds"),
                         updatedAt: try required(row, "updatedAt", table: t))
    }

    func quickNote(id: UUID) throws -> QuickNote? {
        try Row.fetchOne(db, sql: "SELECT * FROM quickNote WHERE id = ?", arguments: [id.uuidString]).map(Self.quickNote)
    }

    func deletedItems(since: Date) throws -> [Item] {
        try Row.fetchAll(db, sql: "SELECT * FROM item WHERE deletedAt IS NOT NULL AND deletedAt >= ?",
                         arguments: [since]).map(Self.item)
    }

    func deletedSteps() throws -> [Step] {
        try Row.fetchAll(db, sql: """
            SELECT step.* FROM step JOIN item ON item.id = step.taskId
            WHERE step.deletedAt IS NOT NULL AND step.title <> '' AND item.deletedAt IS NULL
            """).map(Self.step)
    }

    func erase(items: [UUID], notes: [UUID], steps: [UUID], at: Date) throws {
        let erasure = Erasure(items: items, notes: notes, steps: steps)
        try erasure.clear(db, at: at)
        guard try erasure.isCleared(db) else { throw BackupError.damaged }   // rolls back
    }

    func deletedQuickNotes(since: Date) throws -> [QuickNote] {
        try Row.fetchAll(db, sql: "SELECT * FROM quickNote WHERE deletedAt IS NOT NULL AND deletedAt >= ?",
                         arguments: [since]).map(Self.quickNote)
    }

    func save(_ n: QuickNote) throws {
        try db.execute(
            sql: """
                INSERT INTO quickNote (id, text, createdAt, duringItemId, duringTitle, doneAt, taskId, madeTo,
                                       updatedAt, deletedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET text = excluded.text, createdAt = excluded.createdAt,
                    duringItemId = excluded.duringItemId, duringTitle = excluded.duringTitle,
                    doneAt = excluded.doneAt, taskId = excluded.taskId, madeTo = excluded.madeTo,
                    updatedAt = excluded.updatedAt, deletedAt = excluded.deletedAt
                """,
            arguments: [n.id.uuidString, n.text, n.createdAt, n.duringItemId?.uuidString, n.duringTitle, n.doneAt,
                        n.taskId?.uuidString, n.madeTo?.rawValue, n.updatedAt, n.deletedAt]
        )
    }

    func stepTicks(taskIds: [UUID]) throws -> [StepTick] {
        guard !taskIds.isEmpty else { return [] }
        return try Row.fetchAll(
            db, sql: "SELECT * FROM stepTick WHERE voidedAt IS NULL AND taskId IN (\(Self.marks(taskIds.count))) ORDER BY at, id",
            arguments: StatementArguments(taskIds.map(\.uuidString))
        ).map(Self.stepTick)
    }

    func save(_ s: Step) throws {
        try db.execute(
            sql: """
                INSERT INTO step (id, taskId, title, sortKey, createdAt, updatedAt, deletedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET taskId = excluded.taskId, createdAt = excluded.createdAt,
                    title = excluded.title, sortKey = excluded.sortKey,
                    updatedAt = excluded.updatedAt, deletedAt = excluded.deletedAt
                """,
            arguments: [s.id.uuidString, s.taskId.uuidString, s.title, s.sortKey, s.createdAt, s.updatedAt, s.deletedAt]
        )
    }

    func insert(_ t: StepTick) throws {
        try db.execute(
            sql: """
                INSERT INTO stepTick (id, stepId, taskId, localDay, at, source, finishedCheckInId, voidedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [t.id.uuidString, t.stepId.uuidString, t.taskId.uuidString, t.localDay.description, t.at,
                        t.source.rawValue, t.finishedCheckInId?.uuidString, t.voidedAt]
        )
    }

    func voidStepTick(id: UUID, at: Date) throws {
        // The trigger rejects re-voiding.
        try db.execute(sql: "UPDATE stepTick SET voidedAt = ? WHERE id = ?", arguments: [at, id.uuidString])
    }

    func voidFocusSession(id: UUID, at: Date) throws {
        // The trigger rejects re-voiding.
        try db.execute(sql: "UPDATE focusSession SET voidedAt = ? WHERE id = ?", arguments: [at, id.uuidString])
    }

    func save(_ p: WatchProgress) throws {
        // Newest observation wins (ARCHITECTURE §8).
        try db.execute(sql: """
            INSERT INTO watchProgress (itemId, fraction, observedAt, source) VALUES (?, ?, ?, ?)
            ON CONFLICT(itemId) DO UPDATE SET fraction = excluded.fraction, observedAt = excluded.observedAt,
                source = excluded.source
            WHERE excluded.observedAt >= watchProgress.observedAt
            """, arguments: [p.itemId.uuidString, p.fraction, p.observedAt, p.source.rawValue])
    }

    func voidLaterReview(id: UUID, at: Date) throws {
        // The trigger rejects re-voiding.
        try db.execute(sql: "UPDATE laterReview SET voidedAt = ? WHERE id = ?", arguments: [at, id.uuidString])
    }

    func insert(_ r: LaterReview) throws {
        try db.execute(
            sql: "INSERT INTO laterReview (id, itemId, decision, at, localDay, source, voidedAt) VALUES (?, ?, ?, ?, ?, ?, ?)",
            arguments: [r.id.uuidString, r.itemId.uuidString, r.decision.rawValue, r.at, r.localDay.description,
                        r.source.rawValue, r.voidedAt]
        )
    }

    func reminders() throws -> [Reminder] {
        try Row.fetchAll(db, sql: "SELECT * FROM reminder WHERE deletedAt IS NULL ORDER BY itemId").map(Self.reminder)
    }

    func setting(_ key: String) throws -> String? {
        try String.fetchOne(db, sql: "SELECT value FROM settings WHERE key = ?", arguments: [key])
    }

    func save(_ r: Reminder) throws {
        try db.execute(
            sql: """
                INSERT INTO reminder (id, itemId, hour, minute, enabled, day, updatedAt, deletedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET itemId = excluded.itemId, hour = excluded.hour,
                    minute = excluded.minute, enabled = excluded.enabled, day = excluded.day,
                    updatedAt = excluded.updatedAt, deletedAt = excluded.deletedAt
                """,
            arguments: [r.id.uuidString, r.itemId.uuidString, r.time.hour, r.time.minute, r.enabled,
                        r.day?.description, r.updatedAt, r.deletedAt]
        )
    }

    func saveSetting(_ key: String, json: String, updatedAt: Date) throws {
        try db.execute(
            sql: """
                INSERT INTO settings (key, value, updatedAt) VALUES (?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value, updatedAt = excluded.updatedAt
                """,
            arguments: [key, json, updatedAt]
        )
    }

    func maxSortKey() throws -> Double? {
        // Live plans' Today keys too, so "Today's end" is past both (SPEC 2026-11-15).
        try Double.fetchOne(db, sql: """
            SELECT MAX(k) FROM (SELECT sortKey AS k FROM item
                                UNION ALL SELECT todaySortKey FROM plan WHERE voidedAt IS NULL)
            """)
    }

    func insert(_ item: Item) throws {
        try db.execute(
            sql: """
                INSERT INTO item (id, kind, title, url, note, parentId, schedule, progress, state, plannedDay,
                                  sortKey, source, externalRef, createdAt, updatedAt, deletedAt, titleOrigin, slot,
                                  priority, fromWeb)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: try Self.itemArguments(item)
        )
    }

    func update(_ item: Item) throws {
        var args = try Self.itemArguments(item)
        args += [item.id.uuidString]
        try db.execute(
            sql: """
                UPDATE item SET id = ?, kind = ?, title = ?, url = ?, note = ?, parentId = ?, schedule = ?,
                    progress = ?, state = ?, plannedDay = ?, sortKey = ?, source = ?, externalRef = ?,
                    createdAt = ?, updatedAt = ?, deletedAt = ?, titleOrigin = ?, slot = ?, priority = ?, fromWeb = ?
                WHERE id = ?
                """,
            arguments: args
        )
    }

    func insert(_ c: CheckIn) throws {
        try db.execute(
            sql: """
                INSERT INTO checkIn (id, itemId, localDay, at, timeZoneId, amount, rating, ratedAt, source,
                                     voidedAt, voidReason)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                c.id.uuidString, c.itemId.uuidString, c.localDay.description, c.at, c.timeZoneId, c.amount,
                c.rating, c.ratedAt, c.source.rawValue, c.voidedAt, c.voidReason,
            ]
        )
    }

    func voidCheckIn(id: UUID, at: Date, reason: String) throws {
        // The trigger rejects re-voiding; the WHERE clause is not what enforces it.
        try db.execute(
            sql: "UPDATE checkIn SET voidedAt = ?, voidReason = ? WHERE id = ?",
            arguments: [at, reason, id.uuidString]
        )
    }

    func rateCheckIn(id: UUID, rating: Int, at: Date) throws {
        try db.execute(sql: "UPDATE checkIn SET rating = ?, ratedAt = ? WHERE id = ?",
                       arguments: [rating, at, id.uuidString])
    }

    func insert(_ p: Plan) throws {
        try db.execute(
            sql: "INSERT INTO plan (id, itemId, localDay, at, source, todaySortKey, voidedAt) VALUES (?, ?, ?, ?, ?, ?, ?)",
            arguments: [p.id.uuidString, p.itemId.uuidString, p.localDay.description, p.at, p.source.rawValue,
                        p.todaySortKey, p.voidedAt]
        )
    }

    func voidPlan(id: UUID, at: Date) throws {
        // The trigger rejects re-voiding.
        try db.execute(sql: "UPDATE plan SET voidedAt = ? WHERE id = ?", arguments: [at, id.uuidString])
    }

    // MARK: Mapping

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static func json(_ value: some Encodable) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func decodeJSON<T: Decodable>(_ type: T.Type, _ row: Row, _ column: String) throws -> T {
        guard let text: String = row[column] else { throw StoreError.corruptRow(table: "item", column: column) }
        return try JSONDecoder().decode(T.self, from: Data(text.utf8))
    }

    private static func itemArguments(_ i: Item) throws -> StatementArguments {
        [
            i.id.uuidString, i.kind.rawValue, i.title, i.url?.absoluteString, i.note, i.parentId?.uuidString,
            try json(i.schedule), try json(i.progress), i.state.rawValue, i.plannedDay?.description,
            i.sortKey, i.source.rawValue, i.externalRef, i.createdAt, i.updatedAt, i.deletedAt,
            i.titleOrigin.rawValue, try i.slot.map(json), i.priority,
            i.fromWeb.rawValue,
        ]
    }

    private static func item(_ row: Row) throws -> Item {
        let t = "item"
        return Item(
            id: try uuid(row, "id", table: t),
            kind: try raw(row, "kind", table: t),
            title: try required(row, "title", table: t),
            titleOrigin: try raw(row, "titleOrigin", table: t),
            fromWeb: try raw(row, "fromWeb", table: t),
            url: (row["url"] as String?).flatMap(URL.init(string:)),
            note: row["note"],
            parentId: try optionalUUID(row, "parentId", table: t),
            schedule: try decodeJSON(Schedule.self, row, "schedule"),
            progress: try decodeJSON(ProgressSpec.self, row, "progress"),
            state: try raw(row, "state", table: t),
            plannedDay: try optionalDay(row, "plannedDay", table: t),
            sortKey: try required(row, "sortKey", table: t),
            source: try raw(row, "source", table: t),
            externalRef: row["externalRef"],
            slot: try (row["slot"] as String?).map { try JSONDecoder().decode(TimeSlot.self, from: Data($0.utf8)) },
            priority: try required(row, "priority", table: t),
            createdAt: try required(row, "createdAt", table: t),
            updatedAt: try required(row, "updatedAt", table: t),
            deletedAt: row["deletedAt"]
        )
    }

    private static func checkIn(_ row: Row) throws -> CheckIn {
        let t = "checkIn"
        return CheckIn(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            localDay: try day(row, "localDay", table: t),
            at: try required(row, "at", table: t),
            timeZoneId: try required(row, "timeZoneId", table: t),
            amount: try required(row, "amount", table: t),
            rating: row["rating"],
            ratedAt: row["ratedAt"],
            source: try raw(row, "source", table: t),
            voidedAt: row["voidedAt"],
            voidReason: row["voidReason"]
        )
    }

    private static func goalRound(_ row: Row) throws -> GoalRound {
        let t = "goalRound"
        return GoalRound(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            startedAt: try required(row, "startedAt", table: t),
            localDay: try day(row, "localDay", table: t),
            target: try required(row, "target", table: t),
            source: try raw(row, "source", table: t),
            voidedAt: row["voidedAt"]
        )
    }

    private static func reminder(_ row: Row) throws -> Reminder {
        let t = "reminder"
        guard let time = TimeOfDay(hour: try required(row, "hour", table: t), minute: try required(row, "minute", table: t))
        else { throw StoreError.corruptRow(table: t, column: "hour") }
        return Reminder(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            time: time,
            enabled: try required(row, "enabled", table: t),
            day: try optionalDay(row, "day", table: t),
            updatedAt: try required(row, "updatedAt", table: t),
            deletedAt: row["deletedAt"]
        )
    }

    private static func watchProgress(_ row: Row) throws -> WatchProgress {
        let t = "watchProgress"
        return WatchProgress(
            itemId: try uuid(row, "itemId", table: t),
            fraction: try required(row, "fraction", table: t),
            observedAt: try required(row, "observedAt", table: t),
            source: try raw(row, "source", table: t)
        )
    }

    private static func timeBlock(_ row: Row) throws -> TimeBlock {
        let t = "timeBlock"
        return TimeBlock(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            localDay: try day(row, "localDay", table: t),
            start: try required(row, "start", table: t),
            minutes: try required(row, "minutes", table: t),
            placedAt: try required(row, "placedAt", table: t),
            updatedAt: try required(row, "updatedAt", table: t),
            decidedAt: row["decidedAt"],
            tickId: try optionalUUID(row, "tickId", table: t),
            coverId: try optionalUUID(row, "coverId", table: t),
            removedAt: row["removedAt"],
            origin: try raw(row, "origin", table: t),
            touchedAt: row["touchedAt"],
            askedAt: row["askedAt"],
            releasedAt: row["releasedAt"],
            stepId: try optionalUUID(row, "stepId", table: t),
            stepTickId: try optionalUUID(row, "stepTickId", table: t)
        )
    }

    private static func quickNote(_ row: Row) throws -> QuickNote {
        let t = "quickNote"
        let madeTo: String? = row["madeTo"]
        return QuickNote(
            id: try uuid(row, "id", table: t),
            text: try required(row, "text", table: t),
            createdAt: try required(row, "createdAt", table: t),
            duringItemId: try optionalUUID(row, "duringItemId", table: t),
            duringTitle: row["duringTitle"],
            doneAt: row["doneAt"],
            taskId: try optionalUUID(row, "taskId", table: t),
            madeTo: madeTo.flatMap(QuickNote.MadeTo.init(rawValue:)),
            updatedAt: try required(row, "updatedAt", table: t),
            deletedAt: row["deletedAt"]
        )
    }

    private static func step(_ row: Row) throws -> Step {
        let t = "step"
        return Step(
            id: try uuid(row, "id", table: t),
            taskId: try uuid(row, "taskId", table: t),
            title: try required(row, "title", table: t),
            sortKey: try required(row, "sortKey", table: t),
            createdAt: try required(row, "createdAt", table: t),
            updatedAt: try required(row, "updatedAt", table: t),
            deletedAt: row["deletedAt"]
        )
    }

    private static func stepTick(_ row: Row) throws -> StepTick {
        let t = "stepTick"
        return StepTick(
            id: try uuid(row, "id", table: t),
            stepId: try uuid(row, "stepId", table: t),
            taskId: try uuid(row, "taskId", table: t),
            localDay: try day(row, "localDay", table: t),
            at: try required(row, "at", table: t),
            source: try raw(row, "source", table: t),
            finishedCheckInId: try optionalUUID(row, "finishedCheckInId", table: t),
            voidedAt: row["voidedAt"]
        )
    }

    private static func focusSession(_ row: Row) throws -> FocusSession {
        let t = "focusSession"
        return FocusSession(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            localDay: try day(row, "localDay", table: t),
            at: try required(row, "at", table: t),
            minutes: try required(row, "minutes", table: t),
            kind: try raw(row, "kind", table: t),
            voidedAt: row["voidedAt"]
        )
    }

    private static func laterReview(_ row: Row) throws -> LaterReview {
        let t = "laterReview"
        return LaterReview(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            decision: try raw(row, "decision", table: t),
            at: try required(row, "at", table: t),
            localDay: try day(row, "localDay", table: t),
            source: try raw(row, "source", table: t),
            voidedAt: row["voidedAt"]
        )
    }

    private static func plan(_ row: Row) throws -> Plan {
        let t = "plan"
        return Plan(
            id: try uuid(row, "id", table: t),
            itemId: try uuid(row, "itemId", table: t),
            localDay: try day(row, "localDay", table: t),
            at: try required(row, "at", table: t),
            source: try raw(row, "source", table: t),
            todaySortKey: row["todaySortKey"],
            voidedAt: row["voidedAt"]
        )
    }

    fileprivate static func required<T: DatabaseValueConvertible>(_ row: Row, _ column: String, table: String) throws -> T {
        guard let value: T = row[column] else { throw StoreError.corruptRow(table: table, column: column) }
        return value
    }

    private static func raw<T: RawRepresentable>(_ row: Row, _ column: String, table: String) throws -> T
    where T.RawValue == String {
        guard let text: String = row[column], let value = T(rawValue: text) else {
            throw StoreError.corruptRow(table: table, column: column)
        }
        return value
    }

    fileprivate static func uuid(_ row: Row, _ column: String, table: String) throws -> UUID {
        guard let text: String = row[column], let id = UUID(uuidString: text) else {
            throw StoreError.corruptRow(table: table, column: column)
        }
        return id
    }

    private static func optionalUUID(_ row: Row, _ column: String, table: String) throws -> UUID? {
        guard let text: String = row[column] else { return nil }
        guard let id = UUID(uuidString: text) else { throw StoreError.corruptRow(table: table, column: column) }
        return id
    }

    private static func day(_ row: Row, _ column: String, table: String) throws -> LocalDay {
        guard let day = try optionalDay(row, column, table: table) else {
            throw StoreError.corruptRow(table: table, column: column)
        }
        return day
    }

    private static func optionalDay(_ row: Row, _ column: String, table: String) throws -> LocalDay? {
        guard let text: String = row[column] else { return nil }
        guard let day = LocalDay(string: text) else { throw StoreError.corruptRow(table: table, column: column) }
        return day
    }

    private static func marks(_ n: Int) -> String {
        Array(repeating: "?", count: n).joined(separator: ", ")
    }
}
