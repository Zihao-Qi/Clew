#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SQLite3
import SwiftUI

extension Snapshot {
    /// `CLEW_DATA_TEST=1`: data safety (SPEC 12) through the app model, on temporary
    /// databases (never the user's). Data that won't open shows what failed and the
    /// backups in the menu; Restore then Replace (real clicks) brings one back, keeps the
    /// file that wouldn't open and leaves a working model. Data from a newer Clew is
    /// refused and left alone. A failed copy before an update leaves the data unmigrated
    /// until Try again succeeds. A failed daily backup is shown, told once a day in the
    /// menu, and cleared by the next backup that works. Damaged data that still opens isn't
    /// backed up, and says so. A missing data file offers the
    /// backups or a fresh start, and opens again once it is back.
    /// `CLEW_DATA_RENDER=1` prints the error screens as PNG, for a visual review.
    static func startDataTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            AppModel.foldDefaults = UserDefaults(suiteName: "clew-data-test")!
            var failures = 0
            var lostFront = false
            var number = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name, !ok && lostFront ? "(another app took the front during the run)" : "")
                fflush(stdout)
            }
            @MainActor func waitFor(_ ok: () -> Bool) async throws {
                for _ in 0..<40 where !ok() { try await Task.sleep(for: .milliseconds(100)) }
            }
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("clew-data-test-\(UUID().uuidString)")
            /// (`exit` runs no `defer`: the folder stayed.)
            func end(_ code: Int32) -> Never {
                try? fm.removeItem(at: root)
                exit(code)
            }
            /// A database at today's schema with these tasks, closed; with a daily backup
            /// if asked.
            func make(_ name: String, _ titles: [String], backup: Bool = false) throws -> URL {
                let url = root.appendingPathComponent(name).appendingPathComponent("clew.sqlite")
                let store = try SQLiteStore.open(at: url, copyBeforeUpdate: nil)
                let clew = Clew(store: store, clock: SystemClock(), zones: SystemTimeZone())
                for t in titles { _ = try clew.addItem(NewItem(title: t, shape: .habit(.daily))) }
                if backup { try Backups(databaseURL: url).backUpIfNeeded(store, today: LocalDay(string: "2026-12-01")!) }
                try store.close()
                return url
            }
            func sql(_ url: URL, _ text: String) {
                var db: OpaquePointer?
                guard sqlite3_open(url.path, &db) == SQLITE_OK else { return }
                sqlite3_exec(db, text, nil, nil, nil)
                sqlite3_close(db)
            }
            /// Where the first page of a table or an index is in the closed file, all of it there.
            func firstPage(_ name: String, in url: URL) throws -> (Data, Range<Int>) {
                sql(url, "PRAGMA wal_checkpoint(TRUNCATE)")
                var db: OpaquePointer?, st: OpaquePointer?
                sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil)
                sqlite3_prepare_v2(db, "SELECT rootpage FROM sqlite_master WHERE name = '\(name)'", -1, &st, nil)
                let page = sqlite3_step(st) == SQLITE_ROW ? Int(sqlite3_column_int(st, 0)) : 0
                sqlite3_finalize(st)
                sqlite3_close(db)
                for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: url.path + suffix) }
                guard page > 0 else { throw CocoaError(.fileReadCorruptFile) }
                let data = try Data(contentsOf: url), size = Int(data[16]) << 8 | Int(data[17])
                return (data, (page - 1) * size..<page * size)
            }
            /// One diary day, and its index says another. Every row still reads; the check
            /// that Restore makes fails.
            func disagree(_ url: URL) throws {
                sql(url, "INSERT INTO dayDiary VALUES ('2026-11-01', 'x', '2026-11-01 10:00:00.000')")
                let (sound, page) = try firstPage("sqlite_autoindex_dayDiary_1", in: url)
                var data = sound
                guard let key = data.range(of: Data("2026-11-01".utf8), in: page) else { throw CocoaError(.fileReadCorruptFile) }
                data.replaceSubrange(key, with: Data("2026-11-02".utf8))
                try data.write(to: url)
            }
            func applied(_ url: URL) -> [String] {
                var db: OpaquePointer?
                var out: [String] = []
                guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
                var st: OpaquePointer?
                sqlite3_prepare_v2(db, "SELECT identifier FROM grdb_migrations", -1, &st, nil)
                while sqlite3_step(st) == SQLITE_ROW { out.append(String(cString: sqlite3_column_text(st, 0))) }
                sqlite3_finalize(st)
                sqlite3_close(db)
                return out
            }
            @MainActor func titles(_ model: AppModel) -> [String] { (model.today?.rows ?? []).map(\.item.title).sorted() }
            /// The menu of a model, off the screen.
            @MainActor func menu(_ model: AppModel) -> NSWindow {
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -7_000, width: 340, height: 420),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: RootView(model: model)
                    .frame(width: 340, height: 420, alignment: .top))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                return window
            }
            do {
                // 1. Data that won't open, then a recovery from the menu.
                let url = try make("damaged", ["Water plants"], backup: true)
                let junk = Data(repeating: 0x41, count: 8192)
                for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: url.path + suffix) }
                try junk.write(to: url)
                let model = AppModel(databaseAt: url, notify: false)
                if case .cannotOpen = model.dataTrouble?.reason {
                    report("data that won't open says so instead of showing the list", true)
                } else {
                    report("data that won't open says so instead of showing the list", false)
                }
                let window = menu(model)
                let backup = model.troubleBackups().first?.url.lastPathComponent ?? "none"
                @MainActor func frame(_ key: String) -> CGRect? { DebugFrames.frames[key] }
                /// Settings › Data for `model` shows `text` as the backup warning.
                @MainActor func settingsSays(_ model: AppModel, _ text: String, offersRestore: Bool = false) async throws {
                    let window = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 720, height: 520),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                    window.contentView = NSHostingView(rootView: SettingsView(model: model, pane: .data))
                    window.orderFront(nil)
                    try await waitFor { frame("backupFailureText:" + text) != nil }
                    report("Settings says: \(text)", frame("backupFailureText:" + text) != nil)
                    if offersRestore {
                        try await waitFor { frame("backupFailureRestore") != nil }
                        report("and points to Restore…", frame("backupFailureRestore") != nil)
                    }
                    window.orderOut(nil)
                }
                try await waitFor { frame("troubleRestore:\(backup)") != nil }
                report("the menu lists the backup with Restore", frame("troubleRestore:\(backup)") != nil
                       && frame("troubleExplanation") != nil)
                @MainActor func press(_ key: String, in other: NSWindow? = nil) async throws {
                    let window = other ?? window
                    try await waitFor { frame(key) != nil }
                    guard let r = frame(key) else { report("found \(key)", false); return }
                    for _ in 0..<10 where !(window.isKeyWindow && NSApp.isActive) {
                        lostFront = true
                        NSApp.activate(ignoringOtherApps: true)
                        window.makeKeyAndOrderFront(nil)
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    let p = NSPoint(x: r.midX, y: window.frame.height - r.midY)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        number += 1
                        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: number, clickCount: 1,
                                                           pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
                        if type == .leftMouseDown { try await Task.sleep(for: .milliseconds(120)) }
                    }
                    try await Task.sleep(for: .milliseconds(400))
                }
                // 14. The data file is missing or empty, though there are backups (called at the end;
                // here, as it uses `press`).
                @MainActor func missingData() async throws {
                    /// Data with an older and a newer backup, whose file is then moved away.
                    // (In two different weeks: older weeks keep one backup each.)
                    // Its log stays beside its place, unless `log` is false.
                    func gone(_ name: String, log: Bool = true) throws -> URL {
                        let url = try make(name, ["Water plants"], backup: true)
                        let store = try SQLiteStore.open(at: url, copyBeforeUpdate: nil)
                        let clew = Clew(store: store, clock: SystemClock(), zones: SystemTimeZone())
                        _ = try clew.addItem(NewItem(title: "Call mum", shape: .habit(.daily)))
                        try Backups(databaseURL: url).backUpIfNeeded(store, today: LocalDay(string: "2026-12-09")!)
                        _ = try clew.addItem(NewItem(title: "Read", shape: .habit(.daily)))
                        try store.close()
                        try fm.moveItem(atPath: url.path, toPath: url.path + ".away")
                        if !log { for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: url.path + suffix) } }
                        return url
                    }
                    let url = try gone("missing")
                    let model = AppModel(databaseAt: url, notify: false)
                    report("a missing data file isn't started empty",
                           model.dataTrouble?.reason == .missing && !fm.fileExists(atPath: url.path))
                    func offers(_ day: String) -> Bool { frame("missingBackup:" + SettingsView.dayText(LocalDay(string: day)!)) != nil }
                    /// Its places are forgotten before the next window is looked at.
                    @MainActor func put(away window: NSWindow) async throws {
                        try await waitFor { frame("missingFresh") == nil && frame("missingFreshStart") == nil }
                        window.orderOut(nil)
                    }
                    /// The menu closes and opens again, as its own window tells it.
                    @MainActor func reopen(_ window: NSWindow) {
                        for name in [NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification] {
                            NotificationCenter.default.post(name: name, object: window)
                        }
                    }
                    var window = menu(model)
                    try await waitFor { frame("missingRestore") != nil }
                    report("the menu offers the newest backup, and Start fresh", offers("2026-12-09")
                           && frame("missingRestore") != nil && frame("missingFresh") != nil && frame("missingMenu") != nil
                           && frame("missingExplanation:The file is missing. Choose a backup to restore.") != nil)
                    let rendering = ProcessInfo.processInfo.environment["CLEW_DATA_RENDER"] != nil
                    if rendering { try await renderData(window, "data-missing") }
                    try await press("missingFresh", in: window)
                    // (After a press, wait for what it shows: a busy Mac can take longer than
                    // `press` does.)
                    try await waitFor { frame("missingFreshStart") != nil && frame("missingRestore") == nil }
                    report("Start fresh asks first", frame("missingFreshStart") != nil && frame("missingRestore") == nil
                           && model.dataTrouble?.reason == .missing && !fm.fileExists(atPath: url.path))
                    if rendering { try await renderData(window, "data-start-fresh"); return }
                    try await press("missingFreshCancel", in: window)
                    try await waitFor { frame("missingRestore") != nil }
                    report("Cancel goes back to the backups", frame("missingRestore") != nil && model.dataTrouble?.reason == .missing)
                    // Opening the menu looks for the file, and only for it: with the backups gone
                    // too for a while, it isn't started empty.
                    let backups = Backups(databaseURL: url).directory.path
                    try fm.moveItem(atPath: backups, toPath: backups + ".away")
                    reopen(window)
                    report("still missing, the menu still says so",
                           model.dataTrouble?.reason == .missing && !fm.fileExists(atPath: url.path))
                    try fm.moveItem(atPath: backups + ".away", toPath: backups)
                    try fm.moveItem(atPath: url.path + ".away", toPath: url.path)
                    reopen(window)
                    report("a file put back opens with the menu",
                           model.dataTrouble == nil && titles(model) == ["Call mum", "Read", "Water plants"])
                    try await put(away: window)

                    // Restore: one press, the newest unless another is chosen.
                    for older in [false, true] {
                        let url = try gone(older ? "missing-older" : "missing-newest", log: older)
                        let model = AppModel(databaseAt: url, notify: false)
                        window = menu(model)
                        try await waitFor { frame("missingRestore") != nil }
                        if older {
                            // The check can't open a menu: chosen as its item does.
                            if let entry = model.troubleBackups().last { DebugFrames.chooseBackup?(entry.url) }
                            try await waitFor { offers("2026-12-01") }
                            report("the menu shows the backup chosen", offers("2026-12-01") && !offers("2026-12-09"))
                        }
                        try await press("missingRestore", in: window)
                        try await waitFor { model.dataTrouble == nil }
                        report("Restore brings back the \(older ? "chosen" : "newest") backup",
                               model.dataTrouble == nil && titles(model) == (older ? ["Water plants"] : ["Call mum", "Water plants"])
                               && model.add(NewItem(title: "Walk", shape: .habit(.daily))))
                        // Trash says that Clew keeps data only if it does: macOS leaves the log
                        // after a quit, with the last changes in it.
                        report("and Trash \(older ? "says that the log is kept" : "says nothing of kept data")",
                               (model.unopenedFiles != nil) == older)
                        try await put(away: window)
                    }

                    // A damaged backup says so until another is chosen. The file back while the
                    // menu is open: Restore opens it, and replaces nothing.
                    let back = try gone("missing-back")
                    try junk.write(to: Backups(databaseURL: back).directory.appendingPathComponent("clew-2026-12-10.backup"))
                    let returning = AppModel(databaseAt: back, notify: false)
                    window = menu(returning)
                    try await waitFor { offers("2026-12-10") }
                    try await press("missingRestore", in: window)
                    try await waitFor { frame("missingFailure") != nil }
                    report("a damaged backup says so", frame("missingFailure") != nil && returning.dataTrouble?.reason == .missing)
                    if let entry = returning.troubleBackups().last { DebugFrames.chooseBackup?(entry.url) }
                    try await waitFor { offers("2026-12-01") && frame("missingFailure") == nil }
                    report("but not of the one chosen next", offers("2026-12-01") && frame("missingFailure") == nil)
                    try fm.moveItem(atPath: back.path + ".away", toPath: back.path)
                    try await press("missingRestore", in: window)
                    try await waitFor { returning.dataTrouble == nil }
                    report("a file that is back opens instead of the backup",
                           titles(returning) == ["Call mum", "Read", "Water plants"] && returning.unopenedFiles == nil)
                    try await put(away: window)

                    // The file is there with nothing in it: the same screen, which says so. It isn't
                    // taken for one put back, by an opening of the menu or by Restore.
                    let hollow = try gone("empty")
                    try Data().write(to: hollow)
                    func isHollow() -> Bool { (try? Data(contentsOf: hollow))?.isEmpty == true }
                    let emptied = AppModel(databaseAt: hollow, notify: false)
                    window = menu(emptied)
                    try await waitFor { frame("missingRestore") != nil }
                    report("an empty data file says so and offers the backups", emptied.dataTrouble?.reason == .missing
                           && offers("2026-12-09") && isHollow()
                           && frame("missingExplanation:The file is empty. Choose a backup to restore.") != nil)
                    let kept = Backups(databaseURL: hollow).directory.path
                    try fm.moveItem(atPath: kept, toPath: kept + ".away")
                    reopen(window)
                    report("still empty, the menu still says so", emptied.dataTrouble?.reason == .missing && isHollow())
                    try fm.moveItem(atPath: kept + ".away", toPath: kept)
                    try await press("missingRestore", in: window)
                    try await waitFor { emptied.dataTrouble == nil }
                    report("Restore brings back the backup for an empty file",
                           emptied.dataTrouble == nil && titles(emptied) == ["Call mum", "Water plants"])
                    try await put(away: window)

                    let empty = try gone("missing-fresh")
                    let fresh = AppModel(databaseAt: empty, notify: false)
                    window = menu(fresh)
                    try await waitFor { frame("missingFresh") != nil }
                    try await press("missingFresh", in: window)
                    try await press("missingFreshStart", in: window)
                    try await waitFor { fresh.dataTrouble == nil }
                    report("Start fresh opens an empty list that takes a task", fresh.dataTrouble == nil && titles(fresh).isEmpty
                           && fresh.add(NewItem(title: "Walk", shape: .habit(.daily))) && titles(fresh) == ["Walk"])
                    let left = Set(Backups(databaseURL: empty).list().map(\.day.description))
                    report("and the backups are still there", left.isSuperset(of: ["2026-12-01", "2026-12-09"]))
                    try await put(away: window)
                }
                if ProcessInfo.processInfo.environment["CLEW_DATA_RENDER"] != nil {
                    try await renderData(window, "data-trouble")
                    window.orderOut(nil)
                    try await missingData()
                    end(0)
                }
                try await press("troubleRestore:\(backup)")
                try await waitFor { frame("troubleReplace:\(backup)") != nil }
                report("Restore asks before replacing anything", frame("troubleReplace:\(backup)") != nil
                       && model.dataTrouble != nil)
                try await press("troubleReplace:\(backup)")
                try await waitFor { model.dataTrouble == nil }
                report("Replace brings the backup back and the list returns",
                       model.dataTrouble == nil && titles(model) == ["Water plants"])
                let kept = (try? fm.contentsOfDirectory(at: Backups(databaseURL: url).unopenedDirectory,
                                                       includingPropertiesForKeys: nil)) ?? []
                report("the file that wouldn't open is kept",
                       kept.count == 1 && (try? Data(contentsOf: kept[0].appendingPathComponent("clew.sqlite"))) == junk)
                _ = model.add(NewItem(title: "Call mum", shape: .habit(.daily)))
                report("the recovered data takes a change", titles(model) == ["Call mum", "Water plants"])
                window.orderOut(nil)

                // 2. Data from a newer Clew: refused, nothing changed, nothing copied.
                let newer = try make("newer", ["A"])
                sql(newer, "INSERT INTO grdb_migrations (identifier) VALUES ('v99-from-the-future')")
                let before = try Data(contentsOf: newer)
                let refused = AppModel(databaseAt: newer, notify: false)
                report("data from a newer Clew is refused", refused.dataTrouble?.reason == .newerVersion)
                report("and left as it was, with no copy",
                       (try? Data(contentsOf: newer)) == before
                       && !Backups(databaseURL: newer).list().contains { $0.kind == .beforeUpdate })

                // 3. An update whose copy fails: not migrated until Try again works.
                let old = try make("update", ["B"])
                sql(old, "DROP TABLE dayDiary; DELETE FROM grdb_migrations WHERE identifier = 'v19-day-diaries'")
                let backups = Backups(databaseURL: old)
                try Data("in the way".utf8).write(to: backups.directory)
                let blocked = AppModel(databaseAt: old, notify: false)
                if case .updateCopyFailed = blocked.dataTrouble?.reason {
                    report("a copy that fails before an update says so", true)
                } else {
                    report("a copy that fails before an update says so", false)
                }
                report("and the data isn't migrated", !applied(old).contains("v19-day-diaries"))
                try fm.removeItem(at: backups.directory)
                blocked.tryAgain()
                report("Try again copies, then migrates",
                       blocked.dataTrouble == nil && applied(old).contains("v19-day-diaries")
                       && backups.list().contains { $0.kind == .beforeUpdate } && titles(blocked) == ["B"])

                // 4. A daily backup that fails: shown until one works, told once a day.
                // The retry wait as shipped first, then none (the check can't wait 10 minutes).
                defer { AppModel.backupRetryDelay = 600 }
                let daily = try make("daily", ["C"])
                let dailyBackups = Backups(databaseURL: daily)
                try Data("in the way".utf8).write(to: dailyBackups.directory)
                let noisy = AppModel(databaseAt: daily, notify: false)
                try await waitFor { noisy.backupFailure != nil }
                report("a failed backup is recorded, with the step that failed",
                       noisy.backupFailure?.kind == .folderUnreadable
                       && AppModel.foldDefaults.data(forKey: AppModel.backupKey("backupFailure", for: daily)) != nil)
                report("the menu says so", noisy.notice?.contains("backup") == true)
                let settings = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 720, height: 520),
                                        styleMask: [.titled], backing: .buffered, defer: false)
                settings.contentView = NSHostingView(rootView: SettingsView(model: noisy, pane: .data))
                settings.orderFront(nil)
                try await waitFor { frame("backupFailure") != nil }
                report("Settings › Data shows it", frame("backupFailure") != nil
                       && frame("backupFailureText:" + String(localized: "The Backups folder couldn't be read.")) != nil)
                try fm.removeItem(at: dailyBackups.directory)
                await noisy.backupSettled(); noisy.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("not tried again within ten minutes",
                       noisy.backupFailure != nil && !dailyBackups.list().contains { $0.kind == .daily })
                let relaunched = AppModel(databaseAt: daily, notify: false)
                try await Task.sleep(for: .milliseconds(800))
                report("nor after a relaunch",
                       relaunched.backupFailure != nil && !dailyBackups.list().contains { $0.kind == .daily })
                // The failure five minutes ago: still waiting. Eleven: tried, and it works.
                AppModel.foldDefaults.set(Date().addingTimeInterval(-300), forKey: AppModel.backupKey("backupFailedAt", for: daily))
                let fiveLater = AppModel(databaseAt: daily, notify: false)
                try await Task.sleep(for: .milliseconds(800))
                report("still waiting five minutes on",
                       fiveLater.backupFailure != nil && !dailyBackups.list().contains { $0.kind == .daily })
                // Eleven minutes on and failing again: tried, and the wait starts over.
                let failedAtKey = AppModel.backupKey("backupFailedAt", for: daily)
                @MainActor func failedAgo() -> TimeInterval { -((AppModel.foldDefaults.object(forKey: failedAtKey) as? Date)?.timeIntervalSinceNow ?? -9999) }
                try Data("in the way".utf8).write(to: dailyBackups.directory)
                AppModel.foldDefaults.set(Date().addingTimeInterval(-660), forKey: failedAtKey)
                let failsAgain = AppModel(databaseAt: daily, notify: false)
                try await waitFor { failedAgo() < 60 }
                report("a retry that fails starts the wait over", failedAgo() < 60)
                try fm.removeItem(at: dailyBackups.directory)
                await failsAgain.backupSettled(); failsAgain.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("so the next look waits too",
                       failsAgain.backupFailure != nil && !dailyBackups.list().contains { $0.kind == .daily })
                AppModel.foldDefaults.set(Date().addingTimeInterval(-660), forKey: AppModel.backupKey("backupFailedAt", for: daily))
                let elevenLater = AppModel(databaseAt: daily, notify: false)
                try await waitFor { elevenLater.backupFailure == nil }
                report("tried again after ten minutes",
                       elevenLater.backupFailure == nil && dailyBackups.list().contains { $0.kind == .daily })
                try fm.removeItem(at: dailyBackups.directory)                    // so the next ones run again
                AppModel.backupRetryDelay = 0
                try Data("in the way".utf8).write(to: dailyBackups.directory)
                noisy.notice = nil
                await noisy.backupSettled(); noisy.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("once a day, not at every failure", noisy.notice == nil && noisy.backupFailure != nil)
                // Told before a rollover, seen after it: counts for the day it was seen.
                let noticedKey = AppModel.backupKey("backupFailureNoticedOn", for: daily)
                let toldOn = AppModel.foldDefaults.string(forKey: noticedKey)
                AppModel.foldDefaults.set("2000-01-01", forKey: noticedKey)
                noisy.notice = nil
                noisy.menuOpened(onList: false)
                noisy.menuClosed()
                report("an opening without the warning counts nothing",
                       AppModel.foldDefaults.string(forKey: noticedKey) == "2000-01-01")
                noisy.notice = AppModel.backupNotice
                noisy.menuOpened(onList: false)
                noisy.notice = nil          // gone before closing, e.g. on Add
                noisy.menuClosed()
                report("a warning shown counts for the day it was shown",
                       AppModel.foldDefaults.string(forKey: noticedKey) == toldOn && toldOn != nil)
                AppModel.foldDefaults.set("2000-01-01", forKey: noticedKey)
                noisy.notice = "Something else"
                noisy.menuOpened(onList: false)
                noisy.menuClosed()
                report("another line shown counts nothing", AppModel.foldDefaults.string(forKey: noticedKey) == "2000-01-01")
                // A backup started before a rollover fails with the menu open: told, and
                // counted for the day it is told.
                noisy.menuOpened(onList: false)
                noisy.notice = nil
                let yesterday = LocalDay(string: toldOn ?? "")?.adding(days: -1) ?? LocalDay(string: "2000-01-02")!
                noisy.recordBackup(failure: BackupFailure(.couldNotSave, Why()), made: false, saved: false, prunedAgain: false, today: yesterday)
                report("a failure with the menu open is told there, for the day it's told",
                       noisy.notice == AppModel.backupNotice && AppModel.foldDefaults.string(forKey: noticedKey) == toldOn)
                noisy.menuClosed()
                // Travelled west: the Clew day went back. Told already, so not again.
                let later = LocalDay(string: AppModel.foldDefaults.string(forKey: AppModel.backupKey("backupFailureNoticedOn", for: daily)) ?? "")?.adding(days: 1)
                AppModel.foldDefaults.set(later?.description, forKey: AppModel.backupKey("backupFailureNoticedOn", for: daily))
                await noisy.backupSettled(); noisy.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("nor again when the day goes back", noisy.notice == nil
                       && AppModel.foldDefaults.string(forKey: AppModel.backupKey("backupFailureNoticedOn", for: daily)) == later?.description)
                try fm.removeItem(at: dailyBackups.directory)
                await noisy.backupSettled(); noisy.refresh()
                try await waitFor { noisy.backupFailure == nil }
                report("a backup that works clears it",
                       noisy.backupFailure == nil && AppModel.foldDefaults.data(forKey: AppModel.backupKey("backupFailure", for: daily)) == nil
                       && dailyBackups.list().contains { $0.kind == .daily })
                try await waitFor { frame("backupFailure") == nil }
                report("and Settings › Data stops showing it", frame("backupFailure") == nil)
                settings.orderOut(nil)

                // 5. Old backups that couldn't be removed: removed again the same day, after
                // the lock goes, or after an unreadable folder in between.
                /// A database whose Backups hold eight weeks the rotation keeps and an older
                /// copy that can't be deleted (a folder holding a read-only folder).
                func lockedOld(_ name: String) throws -> (URL, Backups, URL) {
                    let url = try make(name, ["D"])
                    let backups = Backups(databaseURL: url)
                    try fm.createDirectory(at: backups.directory, withIntermediateDirectories: true)
                    let start = LocalDay(string: "2025-01-01")!
                    for week in 1...8 {
                        try Data("w".utf8).write(to: backups.directory.appendingPathComponent("clew-\(start.adding(days: 7 * week)).backup"))
                    }
                    let locked = backups.directory.appendingPathComponent("clew-2025-01-01.backup/locked", isDirectory: true)
                    try fm.createDirectory(at: locked, withIntermediateDirectories: true)
                    try Data("x".utf8).write(to: locked.appendingPathComponent("f"))
                    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
                    return (url, backups, locked)
                }
                // Told yesterday: a new day tells again.
                let (pruned, _, locked) = try lockedOld("prune")
                AppModel.foldDefaults.set("2000-01-01", forKey: AppModel.backupKey("backupFailureNoticedOn", for: pruned))
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
                let stuck = AppModel(databaseAt: pruned, notify: false)
                try await waitFor { stuck.backupFailure != nil }
                report("old backups that couldn't be removed are told apart", stuck.backupFailure?.kind == .couldNotPrune)
                report("and a new day tells again", stuck.notice != nil)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
                await stuck.backupSettled(); stuck.refresh()
                try await waitFor { stuck.backupFailure == nil }
                report("removing them again the same day clears it", stuck.backupFailure == nil
                       && !fm.fileExists(atPath: locked.path))
                report("and the menu no longer says it failed", stuck.notice == nil)

                let (pruned2, backups2, locked2) = try lockedOld("prune2")
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked2.path) }
                let stuck2 = AppModel(databaseAt: pruned2, notify: false)
                try await waitFor { stuck2.backupFailure?.kind == .couldNotPrune }
                try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: backups2.directory.path)
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups2.directory.path) }
                await stuck2.backupSettled(); stuck2.refresh()
                try await waitFor { stuck2.backupFailure?.kind == .folderUnreadable }
                report("a later failure of another kind is shown as that kind", stuck2.backupFailure?.kind == .folderUnreadable)
                report("and kept as that kind for a relaunch",
                       AppModel(databaseAt: pruned2, notify: false).backupFailure?.kind == .folderUnreadable)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups2.directory.path)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked2.path)
                await stuck2.backupSettled(); stuck2.refresh()
                try await waitFor { stuck2.backupFailure == nil }
                report("and after an unreadable folder in between", stuck2.backupFailure == nil
                       && !fm.fileExists(atPath: locked2.path))

                // 6. Today's copy already there (the day went back): a save failure stays,
                // also behind an unreadable-folder one since; an unreadable-folder one alone
                // goes once the folder reads; a save that works clears a save failure.
                let saved = try make("saved", ["E"])
                let savedStore = try SQLiteStore.open(at: saved, copyBeforeUpdate: nil)
                let savedDay = Clew(store: savedStore, clock: SystemClock(), zones: SystemTimeZone()).currentDay()
                try Backups(databaseURL: saved).backUpIfNeeded(savedStore, today: savedDay)
                try savedStore.close()
                struct Why: Error {}
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.couldNotSave, Why())), forKey: AppModel.backupKey("backupFailure", for: saved))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupSavePending", for: saved))
                let notSaved = AppModel(databaseAt: saved, notify: false)
                try await Task.sleep(for: .milliseconds(800))
                report("a save failure isn't cleared without a save", notSaved.backupFailure?.kind == .couldNotSave)
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.folderUnreadable, Why())), forKey: AppModel.backupKey("backupFailure", for: saved))
                let masked = AppModel(databaseAt: saved, notify: false)
                try await Task.sleep(for: .milliseconds(800))
                report("nor behind an unreadable folder since", masked.backupFailure != nil)
                AppModel.foldDefaults.removeObject(forKey: AppModel.backupKey("backupSavePending", for: saved))
                let readable = AppModel(databaseAt: saved, notify: false)
                try await waitFor { readable.backupFailure == nil }
                report("an unreadable folder alone is cleared once it reads", readable.backupFailure == nil)
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.couldNotSave, Why())), forKey: AppModel.backupKey("backupFailure", for: saved))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupSavePending", for: saved))
                try fm.removeItem(at: Backups(databaseURL: saved).directory)   // so a new copy is made
                let savesNow = AppModel(databaseAt: saved, notify: false)
                try await waitFor { savesNow.backupFailure == nil }
                report("a save that works clears a save failure", savesNow.backupFailure == nil
                       && AppModel.foldDefaults.object(forKey: AppModel.backupKey("backupSavePending", for: saved)) == nil)

                // 7. A real save failure (a read-only Backups folder), then today's copy there
                // by another way (the day went back): the save is still owed.
                let unsaved = try make("unsaved", ["F"])
                let unsavedBackups = Backups(databaseURL: unsaved)
                try fm.createDirectory(at: unsavedBackups.directory, withIntermediateDirectories: true)
                try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: unsavedBackups.directory.path)
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unsavedBackups.directory.path) }
                let cantSave = AppModel(databaseAt: unsaved, notify: false)
                try await waitFor { cantSave.backupFailure != nil }
                report("a copy that can't be saved is told apart", cantSave.backupFailure?.kind == .couldNotSave)
                try await settingsSays(cantSave, String(localized: "The last backup couldn't be saved."))
                // Then the folder can't be read for a while.
                try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unsavedBackups.directory.path)
                await cantSave.backupSettled(); cantSave.refresh()
                try await waitFor { cantSave.backupFailure?.kind == .folderUnreadable }
                report("an unreadable folder after it is shown", cantSave.backupFailure?.kind == .folderUnreadable)
                let unsavedStore = try SQLiteStore.open(at: unsaved, copyBeforeUpdate: nil)
                let unsavedDay = Clew(store: unsavedStore, clock: SystemClock(), zones: SystemTimeZone()).currentDay()
                try unsavedStore.close()
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: unsavedBackups.directory.path)
                try Data("old".utf8).write(to: unsavedBackups.directory.appendingPathComponent("clew-\(unsavedDay).backup"))
                try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: unsavedBackups.directory.path)
                await cantSave.backupSettled(); cantSave.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("and still owed when today's copy is there another way", cantSave.backupFailure != nil)

                // 8. A save failure, then the copy saves but old ones can't be removed, then
                // they can: all settled.
                let (savedLater, laterBackups, laterLocked) = try lockedOld("savedlater")
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: laterLocked.path) }
                try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: laterBackups.directory.path)
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: laterBackups.directory.path) }
                let settles = AppModel(databaseAt: savedLater, notify: false)
                try await waitFor { settles.backupFailure?.kind == .couldNotSave }
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: laterBackups.directory.path)
                await settles.backupSettled(); settles.refresh()
                try await waitFor { settles.backupFailure?.kind == .couldNotPrune }
                report("a copy saved but old ones kept is shown as that", settles.backupFailure?.kind == .couldNotPrune)
                try await settingsSays(settles, String(localized: "Today's backup was saved, but old backups couldn't be removed."))
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: laterLocked.path)
                await settles.backupSettled(); settles.refresh()
                try await waitFor { settles.backupFailure == nil }
                report("and removing them settles everything", settles.backupFailure == nil)

                // 9. A prune still owed, then a new day's copy saves and prunes: settled.
                let newDay = try make("newday", ["G"])
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.couldNotPrune, Why())), forKey: AppModel.backupKey("backupFailure", for: newDay))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupPrunePending", for: newDay))
                let nextDay = AppModel(databaseAt: newDay, notify: false)
                try await waitFor { nextDay.backupFailure == nil }
                report("a new day's copy settles a prune still owed", nextDay.backupFailure == nil
                       && AppModel.foldDefaults.object(forKey: AppModel.backupKey("backupPrunePending", for: newDay)) == nil)
                // At once, with no refresh after it (none is due when nothing else changes).
                let today = LocalDay(string: "2026-12-20")!   // only the notice uses the day
                nextDay.recordBackup(failure: BackupFailure(.couldNotPrune, Why()), made: false, saved: true, prunedAgain: false, today: today)
                nextDay.recordBackup(failure: nil, made: true, saved: true, prunedAgain: false, today: today.adding(days: 1))
                report("at once, with no second look", nextDay.backupFailure == nil
                       && AppModel.foldDefaults.object(forKey: AppModel.backupKey("backupPrunePending", for: newDay)) == nil)

                // 10. A save and a prune still owed, today's copy there another way: a prune
                // retry, failing or working, never settles the save.
                let (owed, owedBackups, owedLocked) = try lockedOld("owed")
                defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: owedLocked.path) }
                let owedStore = try SQLiteStore.open(at: owed, copyBeforeUpdate: nil)
                let owedDay = Clew(store: owedStore, clock: SystemClock(), zones: SystemTimeZone()).currentDay()
                try owedStore.close()
                try Data("old".utf8).write(to: owedBackups.directory.appendingPathComponent("clew-\(owedDay).backup"))
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.couldNotSave, Why())),
                                          forKey: AppModel.backupKey("backupFailure", for: owed))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupSavePending", for: owed))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupPrunePending", for: owed))
                let owing = AppModel(databaseAt: owed, notify: false)
                try await waitFor { owing.backupFailure?.kind == .couldNotPrune }
                report("a prune retry that fails keeps the save owed", owing.backupFailure?.kind == .couldNotPrune
                       && AppModel.foldDefaults.bool(forKey: AppModel.backupKey("backupSavePending", for: owed)))
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: owedLocked.path)
                await owing.backupSettled(); owing.refresh()
                try await waitFor { AppModel.foldDefaults.object(forKey: AppModel.backupKey("backupPrunePending", for: owed)) == nil }
                try await Task.sleep(for: .milliseconds(300))
                report("and one that works still shows the failure", owing.backupFailure != nil
                       && AppModel.foldDefaults.object(forKey: AppModel.backupKey("backupPrunePending", for: owed)) == nil)

                // 11. A Restore whose backup passes the first check and not the second, as it
                // is swapped in: Settings doesn't say "Restored". (An unfinished journal under
                // the staged file's name does it: only the second check meets it.)
                let twice = try make("twice", ["Water plants"], backup: true)
                let restoring = AppModel(databaseAt: twice, notify: false)
                await restoring.backupSettled()
                _ = restoring.add(NewItem(title: "Call mum", shape: .habit(.daily)))
                let chosen = try Backups(databaseURL: twice).listing().first { $0.day == LocalDay(string: "2026-12-01") }
                let journal = URL(fileURLWithPath: twice.path + ".restore-journal")
                try junk.write(to: journal)
                if let chosen {
                    let said = await restoring.restore(chosen)
                    report("a backup damaged as it is swapped in: Restore says it failed: \(said)",
                           said == String(localized: "Restore failed. Your data is as it was. Try again."))
                    report("and the data is as it was, and takes a change",
                           titles(restoring) == ["Call mum", "Water plants"] && restoring.dataTrouble == nil
                           && restoring.add(NewItem(title: "Read", shape: .habit(.daily))) && titles(restoring).count == 3)
                    try fm.removeItem(at: journal)
                    let again = await restoring.restore(chosen)
                    report("trying again restores it, and says so: \(again)",
                           titles(restoring) == ["Water plants"] && again.hasPrefix("Restored the backup from "))
                    // Only a damaged backup is called damaged. Another failure says what it is.
                    let folder = Backups(databaseURL: twice).directory
                    let bad = folder.appendingPathComponent("clew-2026-11-30.backup")
                    try junk.write(to: bad)
                    _ = restoring.add(NewItem(title: "Read", shape: .habit(.daily)))
                    let badEntry = try Backups(databaseURL: twice).listing().first { $0.day == LocalDay(string: "2026-11-30") }
                    let damaged = badEntry == nil ? "not listed" : await restoring.restore(badEntry!)
                    report("a damaged backup is called damaged: \(damaged)",
                           damaged == String(localized: "That backup is damaged, so nothing was changed."))
                    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
                    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
                    let blocked = await restoring.restore(chosen)
                    report("a folder that can't be written isn't called a damaged backup: \(blocked)",
                           blocked.hasPrefix("Restore failed. Your data is as it was. ") && !blocked.hasSuffix("Try again."))
                    report("and the data is as it was after either", titles(restoring) == ["Read", "Water plants"])
                } else {
                    report("the backup to restore is listed", false)
                }

                // 12. Data that is damaged and still opens (an index that disagrees with its
                // table): today's backup isn't saved, and the warning says why. It stays when
                // today's copy is there another way, until Restore… brings a sound backup back.
                let odd = try make("odd", ["Water plants"], backup: true)
                try disagree(odd)
                let oddBackups = Backups(databaseURL: odd)
                let damagedModel = AppModel(databaseAt: odd, notify: false)
                try await waitFor { damagedModel.backupFailure != nil }
                report("damaged data that still opens isn't backed up",
                       titles(damagedModel) == ["Water plants"] && damagedModel.backupFailure?.kind == .damaged
                       && oddBackups.list().map(\.day) == [LocalDay(string: "2026-12-01")])
                report("the menu says the data is damaged", damagedModel.notice == String(localized: "Clew's data is damaged. Settings › Data says more."))
                try await settingsSays(damagedModel, String(localized: "Clew's data is damaged, so it wasn't backed up."), offersRestore: true)
                /// What the Restore window says about undoing.
                @MainActor func restoreSays(_ model: AppModel, _ text: String) async throws {
                    let window = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 380, height: 420),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                    window.contentView = NSHostingView(rootView: RestoreSheet(model: model, entries: model.backupList(), restore: { _ in }, cancel: {}))
                    window.orderFront(nil)
                    try await waitFor { frame("restoreUndo:" + text) != nil }
                    report("the Restore window says: \(text)", frame("restoreUndo:" + text) != nil)
                    window.orderOut(nil)
                }
                let oddNoticed = AppModel.backupKey("backupFailureNoticedOn", for: odd)
                AppModel.foldDefaults.set("2000-01-01", forKey: oddNoticed)
                damagedModel.menuOpened(onList: false)
                damagedModel.menuClosed()
                report("shown in the menu, it counts for the day", AppModel.foldDefaults.string(forKey: oddNoticed) != "2000-01-01")
                let another = oddBackups.directory.appendingPathComponent("clew-\(damagedModel.today?.day.description ?? "none").backup")
                try junk.write(to: another)
                await damagedModel.backupSettled(); damagedModel.refresh()
                try await Task.sleep(for: .milliseconds(800))
                report("the warning stays while no sound backup was saved", damagedModel.backupFailure?.kind == .damaged)
                try fm.removeItem(at: another)
                if let entry = oddBackups.list().first(where: { $0.day == LocalDay(string: "2026-12-01") }) {
                    // With the wait as shipped: the restored data doesn't wait for it.
                    AppModel.backupRetryDelay = 600
                    // Another failure since: the data is no less damaged.
                    damagedModel.recordBackup(failure: BackupFailure(.couldNotSave, Why()), made: false, saved: false, prunedAgain: false,
                                              today: LocalDay(string: "2026-12-20")!)
                    report("damage is remembered after another failure, and kept for a relaunch",
                           damagedModel.backupFailure?.kind == .couldNotSave && damagedModel.dataDamaged
                           && AppModel.foldDefaults.bool(forKey: AppModel.backupKey("backupFoundDamage", for: odd)))
                    try await restoreSays(damagedModel, String(localized: "Your current data is saved first, but it's damaged, so Clew may not be able to bring it back."))
                    damagedModel.notice = AppModel.damageNotice
                    let said = await damagedModel.restore(entry)
                    report("Restore works on damaged data: \(said)", said.hasPrefix("Restored the backup from "))
                    try await waitFor { damagedModel.backupFailure == nil }
                    report("and the next backup clears the warning, in the menu too",
                           damagedModel.backupFailure == nil && damagedModel.notice == nil && titles(damagedModel) == ["Water plants"]
                           && oddBackups.list().filter { $0.kind == .daily }.count == 2)
                    try await restoreSays(damagedModel, String(localized: "Your current data is saved as a backup first, so a restore can be undone."))
                } else {
                    report("the backup from before the damage is listed", false)
                }
                // The same after a recovery, when the damage got worse and the data won't open.
                let worse = try make("worse", ["Water plants"], backup: true)
                for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: worse.path + suffix) }
                try junk.write(to: worse)
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.damaged, Why())), forKey: AppModel.backupKey("backupFailure", for: worse))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupSavePending", for: worse))
                AppModel.foldDefaults.set(Date(), forKey: AppModel.backupKey("backupFailedAt", for: worse))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupFoundDamage", for: worse))
                let recovering = AppModel(databaseAt: worse, notify: false)
                let knewDamage = recovering.dataDamaged
                recovering.notice = AppModel.damageNotice
                let failed = recovering.troubleBackups().first.map { recovering.recover($0) }
                report("damage is known after a relaunch, and not said of recovered data", knewDamage && !recovering.dataDamaged && recovering.notice == nil)
                try await waitFor { recovering.backupFailure == nil }
                report("recovered data is backed up at once too", failed == .some(nil) && titles(recovering) == ["Water plants"] && recovering.backupFailure == nil
                       && Backups(databaseURL: worse).list().filter { $0.kind == .daily }.count == 2)
                // And when today has a copy already (after travelling west): a save is still owed,
                // but the data brought back isn't called damaged.
                let west = try make("west", ["Water plants"], backup: true), westBackups = Backups(databaseURL: west)
                if let old = westBackups.list().first, let day = damagedModel.today?.day {
                    try fm.copyItem(at: old.url, to: westBackups.directory.appendingPathComponent("clew-\(day.description).backup"))
                }
                for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: west.path + suffix) }
                try junk.write(to: west)
                AppModel.foldDefaults.set(try JSONEncoder().encode(BackupFailure(.damaged, Why())), forKey: AppModel.backupKey("backupFailure", for: west))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupSavePending", for: west))
                AppModel.foldDefaults.set(true, forKey: AppModel.backupKey("backupFoundDamage", for: west))
                let travelled = AppModel(databaseAt: west, notify: false)
                _ = travelled.troubleBackups().first.map { travelled.recover($0) }
                await travelled.backupSettled()
                report("today's copy is there already, and a save is still owed", titles(travelled) == ["Water plants"]
                       && travelled.backupFailure?.kind == .damaged && westBackups.list().filter { $0.kind == .daily }.count == 2)
                let owedText = String(localized: "The last backup couldn't be saved.")
                DebugFrames.frames["backupFailureText:" + owedText] = nil   // an earlier step's
                try await settingsSays(travelled, owedText)
                AppModel.backupRetryDelay = 0
                // Damage in the tasks: Today can't be read, and the menu says why when it opens.
                let unread = try make("unread", ["Water plants"])
                let (whole, tasks) = try firstPage("item", in: unread)
                var bytes = whole
                bytes.replaceSubrange(tasks, with: Data(repeating: 0x41, count: tasks.count))
                try bytes.write(to: unread)
                let unreadable = AppModel(databaseAt: unread, notify: false)
                report("damaged tasks: the list can't be read", unreadable.today == nil && unreadable.dataTrouble == nil
                       && unreadable.notice == String(localized: "Couldn't load today's list."))
                try await waitFor { unreadable.backupFailure != nil }
                await unreadable.backupSettled()
                unreadable.menuOpened(onList: false)
                report("and the menu still says that the data is damaged when it opens",
                       unreadable.backupFailure?.kind == .damaged && unreadable.notice == AppModel.damageNotice)
                await unreadable.backupSettled()
                unreadable.menuClosed()
                // A sound copy saved, and old ones that couldn't be removed: not damaged now.
                unreadable.notice = AppModel.damageNotice
                unreadable.recordBackup(failure: BackupFailure(.couldNotPrune, Why()), made: false, saved: true, prunedAgain: false,
                                        today: LocalDay(string: "2026-12-20")!)
                report("a sound copy saved ends the menu's word about damage, whatever else failed", unreadable.notice == nil && !unreadable.dataDamaged)

                // 13. A Restore that can't begin (a file an earlier one set aside can't be
                // removed): the data stays open, Settings says why, and no launch does it later.
                let unmoved = try make("unmoved", ["Water plants"], backup: true)
                let leftover = URL(fileURLWithPath: unmoved.path + ".replaced-wal")
                try junk.write(to: leftover)
                try fm.setAttributes([.immutable: true], ofItemAtPath: leftover.path)
                defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: leftover.path) }
                let staying = AppModel(databaseAt: unmoved, notify: false)
                await staying.backupSettled()
                _ = staying.add(NewItem(title: "Call mum", shape: .habit(.daily)))
                if let entry = try Backups(databaseURL: unmoved).listing().first(where: { $0.day == LocalDay(string: "2026-12-01") }) {
                    let said = await staying.restore(entry)
                    report("a restore that can't begin says what failed: \(said)",
                           said.hasPrefix("Restore failed. Your data is as it was. ") && said.contains(leftover.lastPathComponent))
                    report("and the data stays open, and takes a change",
                           staying.dataTrouble == nil && titles(staying) == ["Call mum", "Water plants"]
                           && staying.add(NewItem(title: "Read", shape: .habit(.daily))))
                    try fm.setAttributes([.immutable: false], ofItemAtPath: leftover.path)
                    let relaunched = AppModel(databaseAt: unmoved, notify: false)
                    report("and a later launch doesn't restore it", titles(relaunched) == ["Call mum", "Read", "Water plants"])
                } else {
                    report("the backup that can't be restored is listed", false)
                }
                try await missingData()
            } catch {
                report("ran without error: \(error)", false)
            }
            print(failures == 0 ? "data check passed" : "data check: \(failures) failed")
            end(failures == 0 ? 0 : 1)
        }
    }

    /// `CLEW_DATA_RENDER=1`: the menu's error screens, light then dark, as PNG.
    @MainActor private static func renderData(_ w: NSWindow, _ name: String) async throws {
        guard let v = w.contentView else { return }
        for look in [NSAppearance.Name.aqua, .darkAqua] {
            w.appearance = NSAppearance(named: look)
            v.wantsLayer = true
            v.effectiveAppearance.performAsCurrentDrawingAppearance {
                v.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            }
            try await Task.sleep(for: .milliseconds(500))
            guard let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: bitmap)
            if let png = bitmap.representation(using: .png, properties: [:]) {
                print("PNG \(name)-\(look == .aqua ? "light" : "dark").png \(png.base64EncodedString())")
                fflush(stdout)
            }
        }
    }
}
#endif
