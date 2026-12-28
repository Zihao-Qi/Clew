import ClewCore
import ClewDomain
import Foundation
import GRDB

public enum BackupError: Error, Equatable {
    case compressionUnavailable
    case notABackup
    /// A backup to restore, or the copy for today's, failed `PRAGMA integrity_check` or is
    /// not a Clew database.
    case damaged
    /// Written by a newer Clew (an applied migration this build doesn't know).
    case newerVersion
    /// The staged backup couldn't be swapped in, for this reason: it is dropped, and the
    /// data is as it was.
    case cannotSwap(String)
}

/// Why a daily backup didn't happen (SPEC 12: shown, never silent). Kept per Mac by the
/// app, outside the data.
public struct BackupFailure: Error, Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The copy couldn't be made or written.
        case couldNotSave
        /// The copy didn't pass the check that Restore makes: the data is damaged, and no
        /// backup of it is saved.
        case damaged
        /// The copy was made, but old ones couldn't be removed.
        case couldNotPrune
        /// The Backups folder couldn't be read.
        case folderUnreadable
    }
    public let kind: Kind
    public let detail: String
    public init(_ kind: Kind, _ error: any Error) {
        self.kind = kind
        self.detail = (error as NSError).localizedDescription
    }
}

/// Rolling backups and staged restore (ARCHITECTURE §7). Backups are compressed
/// copies made with SQLite's online backup, one per day, in `Backups/` next to the
/// database. Restore is never live: the chosen backup is staged next to the database
/// and swapped in by `applyPendingRestore` only while the database is closed.
public final class Backups: Sendable {
    /// Three kinds, each with its own rotation: the daily copy, the copy made just
    /// before a restore (so it can be undone), and the copy made just before an update
    /// changes the data (SPEC 12).
    public enum Kind: Int, Comparable, Sendable {
        case daily, beforeRestore, beforeUpdate
        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        var marker: String { self == .beforeRestore ? "-before-restore-" : "-before-update-" }
    }

    public struct Entry: Hashable, Sendable, Identifiable {
        public let url: URL
        public let day: LocalDay
        public let kind: Kind
        public let bytes: Int
        public var id: URL { url }
        /// Made automatically just before a restore, so the restore can be undone (a copy of
        /// damaged data is refused, as any damaged backup).
        public var isSafetyCopy: Bool { kind == .beforeRestore }
    }

    public let databaseURL: URL
    public let directory: URL
    /// Safety copies are kept apart from the daily rotation: the newest few, and every
    /// one from the last week.
    public static let safetyCopiesKept = 3
    /// Several restores in a row, looking for the right day, must not prune the copy of
    /// the data from before the first of them (review 2026-12-07).
    public static let safetyCopyDays = 7
    /// The most kept at all, however recent (and the one being restored).
    public static let safetyCopiesMax = 10

    public init(databaseURL: URL) {
        self.databaseURL = databaseURL
        self.directory = databaseURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
    }

    var pendingRestoreURL: URL { databaseURL.appendingPathExtension("restore") }

    // MARK: Listing

    /// Newest first; empty if the folder can't be read (see `listing()`).
    public func list() -> [Entry] { (try? listing()) ?? [] }

    /// Newest first. Throws if the folder exists but can't be read, so a failing folder
    /// is reported instead of looking empty; a folder not made yet is empty.
    public func listing() throws -> [Entry] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }
        let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        return files.compactMap { url in
            guard let (day, kind) = Self.parse(url.lastPathComponent) else { return nil }
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Entry(url: url, day: day, kind: kind, bytes: bytes)
        }
        .sorted { ($0.day, $0.kind.rawValue, $0.url.lastPathComponent) > ($1.day, $1.kind.rawValue, $1.url.lastPathComponent) }
    }

    /// A copy's number (`…-before-restore-007` and `…-before-update-007-from-18-to-19`
    /// are 7); 0 if it has none.
    static func safetyNumber(_ url: URL) -> Int {
        let name = url.deletingPathExtension().lastPathComponent
        for kind in [Kind.beforeRestore, .beforeUpdate] {
            if let r = name.range(of: kind.marker) {
                return Int(name[r.upperBound...].prefix(while: \.isNumber)) ?? 0
            }
        }
        return 0
    }

    /// The migrations the update would bring the data to (`…-from-18-to-19` is 19): which
    /// update a copy was made for.
    static func targetCount(_ url: URL) -> Int? {
        let name = url.deletingPathExtension().lastPathComponent
        guard let from = name.range(of: "-from-", options: .backwards),
              let to = name.range(of: "-to-", range: from.upperBound..<name.endIndex),
              Int(name[from.upperBound..<to.lowerBound]) != nil else { return nil }
        return Int(name[to.upperBound...])
    }

    /// `clew-2026-11-09.backup`, `clew-2026-11-09-before-restore-007.backup` or
    /// `clew-2026-11-09-before-update-001-from-18-to-19.backup`.
    static func parse(_ name: String) -> (LocalDay, Kind)? {
        guard name.hasPrefix("clew-"), name.hasSuffix(".backup") else { return nil }
        let core = name.dropFirst("clew-".count).dropLast(".backup".count)
        guard core.count >= 10, let day = LocalDay(string: String(core.prefix(10))) else { return nil }
        let rest = core.dropFirst(10)
        if rest.isEmpty { return (day, .daily) }
        if rest.hasPrefix("-before-restore") { return (day, .beforeRestore) }
        if rest.hasPrefix("-before-update-"), targetCount(URL(fileURLWithPath: name)) != nil { return (day, .beforeUpdate) }
        return nil
    }

    // MARK: Making backups

    /// Makes today's backup if there is none yet, then prunes. Returns the new entry.
    /// Throws a `BackupFailure` that says which step failed (SPEC 12: never silent). A copy
    /// that Restore would refuse isn't saved, and then nothing old is removed: damaged data
    /// that still opens would push the sound backups out, one a day.
    @discardableResult
    public func backUpIfNeeded(_ store: SQLiteStore, today: LocalDay) throws -> Entry? {
        let existing: [Entry]
        do { existing = try listing() } catch { throw BackupFailure(.folderUnreadable, error) }
        guard !existing.contains(where: { $0.day == today && $0.kind == .daily }) else { return nil }
        let url: URL
        do { url = try backUp(store.writer, name: "clew-\(today).backup", checked: true) } catch {
            throw BackupFailure(Self.saysDamaged(error) ? .damaged : .couldNotSave, error)
        }
        do { try prune(today: today) } catch { throw BackupFailure(.couldNotPrune, error) }
        // By name: listed URLs may differ in form (/var vs /private/var). The copy is saved
        // even if the folder can't be listed again now (GPT review).
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return list().first { $0.url.lastPathComponent == url.lastPathComponent }
            ?? Entry(url: url, day: today, kind: .daily, bytes: bytes)
    }

    /// The copy made just before an update changes the data (SPEC 12), from the database
    /// as it is before migrating (`reader` is the un-migrated pool), with `applied`
    /// migrations already in it, for the update to `target` migrations. Made at every
    /// launch that has migrations to run (the data may have changed in between, e.g. in
    /// an older Clew). The first copy for this update is never pruned while it is the
    /// update being made, so failing launches never push it out.
    @discardableResult
    func updateCopy(from reader: any DatabaseReader, today: LocalDay, applied: Int, target: Int) throws -> URL {
        let copies = try listing().filter { $0.kind == .beforeUpdate }
        let n = (copies.map { Self.safetyNumber($0.url) }.max() ?? 0) + 1
        let url = try backUp(reader, name: String(format: "clew-%@-before-update-%03d-from-%d-to-%d.backup",
                                                  today.description, n, applied, target))
        // Pruned only when the first copy for this update is known: a listing that failed
        // here must not leave it unprotected (GPT review).
        if let first = (try? listing())?.filter({ $0.kind == .beforeUpdate && Self.targetCount($0.url) == target })
            .min(by: { Self.safetyNumber($0.url) < Self.safetyNumber($1.url) }) {
            pruneCopies(.beforeUpdate, today: today, keeping: first.url.lastPathComponent)
        }
        return url
    }

    /// A copy taken just before a restore. `chosen` is the backup being restored: if it is
    /// an old safety copy it isn't pruned now. The restore may still fail, and it may be the
    /// only copy of that data (GPT review 2026-12-26). The next restore of another backup
    /// prunes it as any other.
    @discardableResult
    func safetyCopy(_ store: SQLiteStore, today: LocalDay, restoring chosen: Entry? = nil) throws -> URL {
        // Numbered past the highest ever kept (not "how many today + 1": older copies
        // are pruned, so a count could repeat a name and overwrite a copy). A folder that
        // can't be listed stops the restore: taken as empty, this would be number 1, over
        // an older copy (reviews 2026-12-26).
        let n = (try listing().filter(\.isSafetyCopy).map { Self.safetyNumber($0.url) }.max() ?? 0) + 1
        let url = try backUp(store.writer, name: String(format: "clew-%@-before-restore-%03d.backup", today.description, n))
        // The newest by number, not by date: with the clock set back, the copy just made
        // has an earlier date than the others and must still be kept (GPT review 2026-12-03).
        pruneCopies(.beforeRestore, today: today, keeping: chosen?.url.lastPathComponent)
        return url
    }

    /// Copies of one kind (before a restore, or before an update) past the newest few
    /// and older than the last week, and any past the newest `safetyCopiesMax` (disk use
    /// stays bounded). Each kind has its own rotation: one never pushes out the other.
    /// `keeping` names one copy never removed (the first copy for the update being made, or
    /// the one being restored).
    func pruneCopies(_ kind: Kind, today: LocalDay, keeping protected: String? = nil) {
        let safety = list().filter { $0.kind == kind }.sorted { Self.safetyNumber($0.url) > Self.safetyNumber($1.url) }
        let recent = today.adding(days: -Self.safetyCopyDays)    // the last 7 days are after this
        for (i, old) in safety.enumerated() where i >= Self.safetyCopiesKept && old.url.lastPathComponent != protected {
            guard old.day <= recent || i >= Self.safetyCopiesMax else { continue }
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// `checked`: only for the daily copy. The copies before a restore and an update are made
    /// of damaged data too, or it couldn't be restored just when that is needed.
    private func backUp(_ reader: any DatabaseReader, name: String, checked: Bool = false) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let raw = directory.appendingPathComponent(".\(UUID().uuidString).sqlite")
        defer { try? Self.removeWhole(raw) }   // SQLite leaves a -shm beside it
        let copy = try DatabaseQueue(path: raw.path)
        try reader.backup(to: copy)   // SQLite online backup: consistent while in use
        // The copy inherits WAL mode from the live database; make it one self-contained
        // file (a WAL-mode file cannot be opened read-only without its side files).
        try copy.writeWithoutTransaction { try $0.execute(sql: "PRAGMA journal_mode = DELETE") }
        try copy.close()
        if checked, try !Self.passesCheck(raw) { throw BackupError.damaged }
        let target = directory.appendingPathComponent(name)
        try Self.compress(try Data(contentsOf: raw)).write(to: target, options: .atomic)
        return target
    }

    /// Deletes daily backups that `BackupRetention` no longer keeps. Never a safety copy:
    /// one may be picked in Restore right now, and must stay until it is read (GPT review
    /// 2026-12-07); those are pruned only on a restore, after the read.
    public func prune(today: LocalDay) throws {
        let dailies = try listing().filter { $0.kind == .daily }
        let keep = BackupRetention.keep(dailies.map(\.day), today: today)
        for entry in dailies where !keep.contains(entry.day) {
            try FileManager.default.removeItem(at: entry.url)
        }
    }

    // MARK: Restore

    /// Step 1 of a restore: unpack the chosen backup next to the database and check it,
    /// then stop other writers (`quiet`) and take a safety copy of the current data, and
    /// only then stage it. Nothing is replaced yet.
    /// The chosen backup is read and checked before the safety copy is made, and that one's
    /// pruning leaves it (GPT reviews 2026-12-02 and 2026-12-26: restoring the oldest of
    /// three safety copies deleted it). `quiet` runs before the copy, so a write it waits
    /// for is in the copy, and none comes after (an import accepted in between was in
    /// neither the restored data nor the copy). It is checked under another name and staged
    /// last: the next launch applies a staged restore, so one staged before its safety copy
    /// could not be undone after a crash (Gemini review).
    public func stageRestore(_ entry: Entry, current store: SQLiteStore, today: LocalDay,
                             quiet: () -> Void) throws {
        guard Self.parse(entry.url.lastPathComponent) != nil else { throw BackupError.notABackup }
        let fm = FileManager.default
        // One left from an earlier run must not be applied with this run's safety copy.
        if fm.fileExists(atPath: pendingRestoreURL.path) { try fm.removeItem(at: pendingRestoreURL) }
        let checking = URL(fileURLWithPath: pendingRestoreURL.path + "-checking")
        try Self.removeWhole(checking)   // and what a quit left beside one
        defer { try? Self.removeWhole(checking) }
        let raw = try Self.decompress(try Data(contentsOf: entry.url))
        try raw.write(to: checking, options: .atomic)
        guard Self.isHealthyClewDatabase(checking) else { throw BackupError.damaged }
        // A backup from a newer Clew would be refused at the next open, with today's
        // data already swapped out (SPEC 12).
        if try Self.isFromANewerClew(checking, migrator: Schema.migrator) { throw BackupError.newerVersion }
        // Something deleted for good whose words this backup still holds (its own
        // rewriting failed or hasn't come yet) must not come back with it.
        try settle(with: store)
        try clearOwed(in: checking)
        try Self.flush(checking)
        quiet()
        try safetyCopy(store, today: today, restoring: entry)
        try fm.moveItem(at: checking, to: pendingRestoreURL)
    }

    /// Step 2, with the database closed (at launch, or after `SQLiteStore.close()`):
    /// checks the staged file again and swaps it in. The replaced files are kept as
    /// `*.replaced`. Returns false if nothing was staged. A staged file that is damaged is
    /// dropped (`BackupError.damaged`) and the data from before stays, or comes back if a
    /// swap was stopped after setting it aside. So is one that can't be swapped in
    /// (`BackupError.cannotSwap`): left staged, a later launch would swap it in after
    /// Clew had said that it failed (GPT review 2026-12-26).
    @discardableResult
    public static func applyPendingRestore(databaseURL: URL) throws -> Bool {
        let fm = FileManager.default
        let pending = databaseURL.appendingPathExtension("restore")
        guard fm.fileExists(atPath: pending.path) else { return false }
        guard isHealthyClewDatabase(pending) else {
            try putBackSetAside(databaseURL: databaseURL)
            try fm.removeItem(at: pending)   // or the data stays closed: see `dropUnswapped`
            throw BackupError.damaged
        }
        do {
            try swapIn(pending, databaseURL: databaseURL)
            return true
        } catch {
            try dropUnswapped(pending, databaseURL: databaseURL, after: error)
            throw BackupError.cannotSwap(error.localizedDescription)
        }
    }

    private static func swapIn(_ pending: URL, databaseURL: URL) throws {
        let fm = FileManager.default
        // No main file: a swap a crash stopped after moving it. What it moved stays, and
        // only the rest is moved (GPT review 2026-12-26: the moved file was removed then).
        // An earlier restore's goes first, or nothing is moved: a log of it left there
        // could come back beside this data (review 2026-12-26).
        let aside = URL(fileURLWithPath: databaseURL.path + ".replaced")
        if fm.fileExists(atPath: databaseURL.path) { try removeWhole(aside) }
        for suffix in sideFiles {
            let current = URL(fileURLWithPath: databaseURL.path + suffix)
            let replaced = URL(fileURLWithPath: aside.path + suffix)
            guard fm.fileExists(atPath: current.path) else { continue }
            try? fm.removeItem(at: replaced)
            try fm.moveItem(at: current, to: replaced)
        }
        try fm.moveItem(at: pending, to: databaseURL)
    }

    /// Only once the data is in its place: without it Clew would start empty, so then the
    /// restore stays staged and `error` is thrown. The same if the staged file can't be
    /// removed: data opened beside it could be changed, and replaced at a later launch (by a
    /// damaged one too, if it only failed to be read this time; reviews 2026-12-27).
    private static func dropUnswapped(_ pending: URL, databaseURL: URL, after error: any Error) throws {
        try putBackSetAside(databaseURL: databaseURL)
        guard FileManager.default.fileExists(atPath: databaseURL.path) else { throw error }
        try FileManager.default.removeItem(at: pending)
    }

    /// A swap stopped after setting the data aside, whose staged file won't be used: the
    /// data goes back to its place, or Clew would start with none. Only while that staged
    /// file is still there, so callers drop it after this: with no swap under way,
    /// `*.replaced` is from an earlier restore and may be months old.
    /// The main file goes last, as it is what says that the work is done: a quit before
    /// that starts here again, and its log is never left behind. A side file still in its
    /// place was not moved yet, so one set aside too is an earlier restore's.
    private static func putBackSetAside(databaseURL: URL) throws {
        let fm = FileManager.default
        let aside = databaseURL.path + ".replaced"
        guard !fm.fileExists(atPath: databaseURL.path), fm.fileExists(atPath: aside) else { return }
        for suffix in sideFiles.reversed() where fm.fileExists(atPath: aside + suffix) {
            if fm.fileExists(atPath: databaseURL.path + suffix) {
                try fm.removeItem(atPath: aside + suffix)
            } else {
                try fm.moveItem(atPath: aside + suffix, toPath: databaseURL.path + suffix)
            }
        }
    }

    // MARK: Recovery (the data won't open)

    /// Where a recovery keeps the files that wouldn't open, one folder per attempt.
    /// Clew never removes them.
    public var unopenedDirectory: URL { directory.appendingPathComponent("Unopened", isDirectory: true) }
    var recoveringURL: URL { databaseURL.appendingPathExtension("recovering") }
    var recoveryMarkerURL: URL { databaseURL.appendingPathExtension("recovery") }

    /// Brings `entry` back when the data can't be opened, so there is no store to copy
    /// from (SPEC 12). The backup is unpacked, checked and migrated on its own first;
    /// only then are the current files (with those beside it) moved into a new folder under
    /// `Unopened`, never overwriting an earlier attempt's, and the backup moved in. A
    /// marker names the folder until the swap is done, so an interrupted swap is put
    /// right at the next open (`finishInterruptedRecovery`).
    public func recover(_ entry: Entry, today: LocalDay) throws {
        try recover(entry, today: today, migrator: Schema.migrator)
    }

    /// `interrupt` (tests only) stops the swap right after the main file moved, as a crash
    /// there would.
    func recover(_ entry: Entry, today: LocalDay, migrator: DatabaseMigrator,
                 interrupt: (() throws -> Void)? = nil) throws {
        guard Self.parse(entry.url.lastPathComponent) != nil else { throw BackupError.notABackup }
        let fm = FileManager.default
        try Self.finishInterruptedRecovery(databaseURL: databaseURL)   // one left from a crash
        try Self.removeWhole(recoveringURL)
        let raw = try Self.decompress(try Data(contentsOf: entry.url))
        try raw.write(to: recoveringURL, options: .atomic)
        do {
            guard Self.isHealthyClewDatabase(recoveringURL) else { throw BackupError.damaged }
            if try Self.isFromANewerClew(recoveringURL, migrator: migrator) { throw BackupError.newerVersion }
            try clearOwed(in: recoveringURL)   // as for a Restore
            let queue = try DatabaseQueue(path: recoveringURL.path)
            do {
                try migrator.migrate(queue)
            } catch {
                try? queue.close()
                throw error
            }
            try queue.close()
        } catch {
            try? Self.removeWhole(recoveringURL)
            throw error
        }
        // A restore staged earlier and never applied would replace this one at the next
        // open: the choice made now wins (GPT review). Only once this backup passed. What
        // its swap had set aside goes back first, to be kept with the rest below.
        if fm.fileExists(atPath: pendingRestoreURL.path) {
            try Self.putBackSetAside(databaseURL: databaseURL)
            try fm.removeItem(at: pendingRestoreURL)
        }
        dropEmptyFiles()
        let folder = unopenedFolder(today)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Self.flush(recoveringURL)
            try folder.path.write(to: recoveryMarkerURL, atomically: true, encoding: .utf8)
            try Self.flush(recoveryMarkerURL)
            for suffix in Self.sideFiles {
                let current = URL(fileURLWithPath: databaseURL.path + suffix)
                if fm.fileExists(atPath: current.path) {
                    try fm.moveItem(at: current, to: folder.appendingPathComponent(databaseURL.lastPathComponent + suffix))
                    if suffix.isEmpty { try interrupt?() }
                }
            }
            try fm.moveItem(at: recoveringURL, to: databaseURL)
            Self.removeIfEmpty(folder)
            try fm.removeItem(at: recoveryMarkerURL)
        } catch {
            try? Self.finishInterruptedRecovery(databaseURL: databaseURL)   // settle it now
            throw error
        }
    }

    /// At open, before anything else: a recovery that stopped part-way is settled. The
    /// candidate was checked and migrated before the marker was written, so a swap that
    /// had begun is finished, never undone: undoing would need the kept files back, and
    /// a folder that can't be read then would leave no data at all (GPT review). The
    /// main file moves first, so with it still in place nothing had moved yet and the
    /// candidate is dropped. Otherwise side files still in place join the
    /// kept ones first, never left beside the backup, and then the backup moves in. If
    /// that can't be done, this throws and nothing else is touched.
    static func finishInterruptedRecovery(databaseURL: URL) throws {
        let fm = FileManager.default
        let marker = databaseURL.appendingPathExtension("recovery")
        guard fm.fileExists(atPath: marker.path) else { return }
        let recovering = databaseURL.appendingPathExtension("recovering")
        if fm.fileExists(atPath: recovering.path) {
            let folder = URL(fileURLWithPath: try String(contentsOf: marker, encoding: .utf8), isDirectory: true)
            if fm.fileExists(atPath: databaseURL.path) {
                try fm.removeItem(at: recovering)
            } else {
                for suffix in sideFiles.dropFirst() {
                    let place = URL(fileURLWithPath: databaseURL.path + suffix)
                    if fm.fileExists(atPath: place.path) {
                        try fm.moveItem(at: place, to: folder.appendingPathComponent(databaseURL.lastPathComponent + suffix))
                    }
                }
                try fm.moveItem(at: recovering, to: databaseURL)
            }
        }
        if let kept = try? String(contentsOf: marker, encoding: .utf8) { removeIfEmpty(URL(fileURLWithPath: kept)) }
        try fm.removeItem(at: marker)
    }

    /// A folder made for a recovery with nothing to keep (the data was missing): left there,
    /// Trash would say that Clew kept files (`hasUnopened`).
    private static func removeIfEmpty(_ folder: URL) {
        let fm = FileManager.default
        if (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? fm.removeItem(at: folder) }
    }

    /// No data file, or one of 0 bytes, as a disk that filled up or a power cut can leave.
    /// SQLite takes an empty file for a new database, and removes the log beside it.
    public static func isMissingOrEmpty(_ url: URL) -> Bool {
        let fm = FileManager.default
        return !fm.fileExists(atPath: url.path) || (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) == 0
    }

    /// Start fresh: the log of the missing file may be all that is left of the last changes,
    /// and SQLite removes one beside a new file. It is kept, as a recovery would.
    func keepWhatIsLeft(today: LocalDay) throws {
        let fm = FileManager.default
        guard Self.isMissingOrEmpty(databaseURL) else { return }
        dropEmptyFiles()
        let left = Self.sideFiles.dropFirst().filter { fm.fileExists(atPath: databaseURL.path + $0) }
        guard !left.isEmpty else { return }
        let folder = unopenedFolder(today)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for suffix in left {
            try fm.moveItem(at: URL(fileURLWithPath: databaseURL.path + suffix),
                            to: folder.appendingPathComponent(databaseURL.lastPathComponent + suffix))
        }
    }

    /// With the data file gone or empty, that empty file holds nothing, nor does an empty log
    /// beside its place, nor the log's index alone. A clean quit leaves the last two; kept,
    /// they would count as kept data. Each goes only if its own size is known to be 0.
    private func dropEmptyFiles() {
        let fm = FileManager.default, path = databaseURL.path
        guard Self.isMissingOrEmpty(databaseURL) else { return }
        for suffix in ["", "-wal", "-journal"] where (try? fm.attributesOfItem(atPath: path + suffix)[.size] as? Int) == 0 {
            try? fm.removeItem(atPath: path + suffix)
        }
        if !fm.fileExists(atPath: path + "-wal") { try? fm.removeItem(atPath: path + "-shm") }
    }

    private func unopenedFolder(_ today: LocalDay) -> URL {
        unopenedDirectory.appendingPathComponent("\(today)-\(UUID().uuidString.prefix(8))", isDirectory: true)
    }

    /// The file has a migration applied that this Clew doesn't know.
    /// Read only: closing a writable connection can checkpoint a WAL left by that newer
    /// Clew into the file (GPT review). A WAL-mode file without its -shm can't be opened
    /// that way (SQLITE_CANTOPEN), so then a plain connection reads it:
    /// refusing to open the data would be worse, and a newer Clew's unsaved WAL with its
    /// -shm gone is the only case it can't keep apart.
    static func isFromANewerClew(_ url: URL, migrator: DatabaseMigrator) throws -> Bool {
        func check(readonly: Bool) throws -> Bool {
            var config = Configuration()
            config.readonly = readonly
            let queue = try DatabaseQueue(path: url.path, configuration: config)
            defer { try? queue.close() }
            return try queue.read { try migrator.hasBeenSuperseded($0) }
        }
        do {
            return try check(readonly: true)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CANTOPEN {
            return try check(readonly: false)
        }
    }

    /// Written to the disk itself before the file becomes the data: after a power cut it
    /// could be there but empty, and SQLite takes an empty file for a new database.
    /// (No test can cut the power.)
    private static func flush(_ url: URL) throws {
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        #if canImport(Darwin)
        if fcntl(file.fileDescriptor, F_FULLFSYNC) != -1 { return }
        #endif
        try file.synchronize()
    }

    static func isHealthyClewDatabase(_ url: URL) -> Bool { (try? passesCheck(url)) ?? false }

    /// Throws if the check couldn't be made: for damage (`saysDamaged`) or another reason.
    private static func passesCheck(_ url: URL) throws -> Bool {
        var config = Configuration()
        config.readonly = true
        let queue = try DatabaseQueue(path: url.path, configuration: config)
        defer { try? queue.close() }
        return try queue.read { db in
            try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok"
                && (try db.tableExists("grdb_migrations")) && (try db.tableExists("item"))
        }
    }

    /// The data itself, not a full disk or a file that can't be read.
    private static func saysDamaged(_ error: any Error) -> Bool {
        if let error = error as? DatabaseError { return [.SQLITE_CORRUPT, .SQLITE_NOTADB].contains(error.resultCode) }
        return error as? BackupError == .damaged
    }

    // MARK: Compression (LZFSE: about 4x smaller for Clew's data)

    static func compress(_ data: Data) throws -> Data {
        #if canImport(Darwin)
        return try (data as NSData).compressed(using: .lzfse) as Data
        #else
        throw BackupError.compressionUnavailable
        #endif
    }

    static func decompress(_ data: Data) throws -> Data {
        #if canImport(Darwin)
        do { return try (data as NSData).decompressed(using: .lzfse) as Data } catch { throw BackupError.damaged }
        #else
        throw BackupError.compressionUnavailable
        #endif
    }
}
