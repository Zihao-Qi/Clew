import AppKit
import ClewAgent
import ClewCore
import ClewDomain
import ClewStore
import Foundation
import os
import Observation
import SwiftUI

struct SystemClock: Clock {
    func now() -> Date { Date() }
}

struct SystemTimeZone: TimeZoneSource {
    func current() -> TimeZone { TimeZone.current }
}

/// The composition root's view model. It holds no business logic: every action is a
/// ClewCore command, and every value shown comes from a ClewCore query.
@MainActor @Observable
final class AppModel {
    private(set) var today: TodayList? {
        // The rollover closes What next?'s panel (SPEC "What next?": While it shows).
        didSet { if oldValue?.day != today?.day, oldValue != nil { whatNext.close() } }
    }
    /// How much of each video on today's list was watched (0–1), from Watch Later.
    private(set) var watched: [UUID: Double] = [:]
    /// Imported lists (YouTube Watch Later), shown below the tasks.
    private(set) var collections: [CollectionSummary] = []
    /// How rows draw progress (Settings › General).
    private(set) var barStyle = Clew.defaultBarStyle
    /// Ring or Count in the menu bar (SPEC 2026-11-18).
    private(set) var menuBarStyle = Clew.defaultMenuBarStyle
    /// The global shortcut that opens the list (Settings › General). `nil` if cleared.
    private(set) var openListShortcut: OpenShortcut? = .default
    /// The shortcut that writes a note (SPEC "Notes"); nil when cleared.
    private(set) var writeNoteShortcut: OpenShortcut? = .writeNoteDefault
    /// Notes (SPEC "Notes"): open ones newest first, done ones most recently done first.
    private(set) var openNotes: [QuickNote] = []
    /// A press in the Notes peek asks the menu to open the Notes page.
    var notesPageRequest = 0
    private(set) var doneNotes: [QuickNote] = []
    /// Set when the data can't be opened; the menu shows what failed and the backups
    /// instead of the list (SPEC 12).
    private(set) var dataTrouble: DataTrouble?
    /// The last daily backup failed, and why; kept on this Mac until one succeeds (SPEC 12).
    /// Read when the data opens (a debug check's placeholder model never reads this
    /// Mac's record).
    private(set) var backupFailure: BackupFailure?
    /// A short, transient message for a rejected action.
    var notice: String?
    /// Goals whose "goal reached" line was closed with Done. UI-only; the goal leaves
    /// the list at rollover anyway.
    private(set) var dismissedCelebrations: Set<UUID> = []

    /// The Chrome extension's connection (live app only).
    private(set) var browser: BrowserConnection?
    /// Clew's AI (docs/AGENT.md): the ChatGPT sign-in and its jobs (live app only).
    private(set) var ai: AIModel?
    #if DEBUG
    /// The debug AI check and render use an AI with recorded answers.
    func useAI(_ ai: AIModel) {
        self.ai = ai
        watchNotesAccess(ai)
    }
    #endif
    /// The About pane and the opt-in update check (SPEC 2026-11-13); per Mac.
    let updates: Updates

    /// True when the user turned Clew's notifications off in System Settings.
    private(set) var notificationsDenied = false

    @ObservationIgnored private var clew: Clew?
    /// Set only for the real database (not for previews or the debug snapshot).
    @ObservationIgnored private var store: SQLiteStore?
    @ObservationIgnored private(set) var backups: Backups?
    @ObservationIgnored private var backupTask: Task<Void, Never>?
    /// Clearing the copies of what was deleted for good (ARCHITECTURE §7 "Erasing"),
    /// never at the same time as a backup.
    @ObservationIgnored private var eraseTask: Task<Void, Never>?
    /// The newest of them: an earlier one that ends leaves the state to it.
    @ObservationIgnored private var eraseRun = 0
    @ObservationIgnored private var eraseTriedOn: LocalDay?
    /// What Trash says about it.
    private(set) var erasing = ErasingState.done
    /// A failed backup is tried again after a while, not at every refresh.
    @ObservationIgnored private var backupFailedAt: Date?
    /// A backup found the data damaged, and since then no sound copy was saved and no backup
    /// brought back: another failure after it doesn't make the data sound (GPT review). Kept
    /// per Mac, as the failure is.
    private(set) var dataDamaged = false
    /// The data file whose backup record is read and kept.
    @ObservationIgnored private var backupRecordURL: URL?
    /// How the data is opened again: Try again, after a recovery, and (true) Start fresh.
    @ObservationIgnored private var reopen: ((Bool) -> Void)?
    /// The browser, AI, shortcuts and update check started (once: a reopen after a failed
    /// Restore only attaches the data again).
    @ObservationIgnored private var liveStarted = false
    @ObservationIgnored private var notifications: NotificationsAdapter?
    @ObservationIgnored private var observation: (any StoreObservation)?
    @ObservationIgnored private var rolloverTimer: Timer?
    @ObservationIgnored private var focusEndTimer: Timer?
    @ObservationIgnored private var focusTick: Timer?
    /// The current second while a timer runs, so the timed row and the menu bar count
    /// down. A TimelineView inside the menu bar label made SwiftUI redraw the status
    /// item without end (100% CPU, seen 2026-11-10); one tick a second does not.
    private(set) var clockTick = Date()
    /// The running focus timer or break (SPEC 2026-11-10), if any.
    private(set) var focus: FocusTimer?
    private(set) var focusOffersBreak = true
    /// Today's timeline (SPEC 2026-11-10), shown above the list when it is on. The list,
    /// What next? and the alerts use it whichever day the card shows.
    private(set) var timeline: TimelineDay?
    /// The day the card shows (SPEC "Other days", 2026-12-09): nil is today. The menu
    /// closing and the rollover bring it back to today.
    private(set) var shownDay: LocalDay?
    /// The card's timeline: today's, or another day's, whose blocks are read only.
    private(set) var shownTimeline: TimelineDay?
    /// The card shows a day other than today.
    var showsOtherDay: Bool { shownTimeline.map { $0.day != timeline?.day } ?? false }
    /// A later day shows (SPEC "Other days", step 2): tasks are planned there.
    var showsLaterDay: Bool {
        guard let shown = shownTimeline?.day, let today = timeline?.day else { return false }
        return shown > today
    }
    /// An earlier day shows (SPEC "Other days", step 3): what was done is recorded there.
    var showsEarlierDay: Bool { showsOtherDay && !showsLaterDay }
    private(set) var timelineShown = true
    private(set) var blockAlerts = true
    /// Where the timeline was scrolled (its top quarter hour) when the list was left for
    /// another page (details, an event, Edit…): back on the list it shows the same hours
    /// (*user*, 2026-12-01), on the day it was saved for. The menu closing forgets it: each
    /// opening starts at now.
    @ObservationIgnored var timelineTopOnReturn: (day: LocalDay, quarter: Int)?
    /// The list's rows: today's tasks minus those on the timeline (SPEC 2026-11-10: a
    /// placed task lives on the timeline only). `today` keeps them all, for done/total.
    /// A task whose every open step is on the timeline leaves too (SPEC 2026-11-22).
    var listRows: [TodayRow] {
        let rows = today?.rows ?? []
        guard timelineShown, let day = timeline else { return rows }
        let placed = day.placedItems.union(day.tasksWithAllStepsPlaced(steps))
        guard !placed.isEmpty else { return rows }
        return rows.filter { !placed.contains($0.id) }
    }
    /// Today's row for a task, wherever it is shown (Goals & Later too).
    func row(_ itemId: UUID) -> TodayRow? {
        today?.rows.first { $0.id == itemId } ?? today?.goalsAndLater.first { $0.id == itemId }
    }
    /// Goals & Later (SPEC 2026-11-15): goals and Later items, below Today.
    var goalsAndLater: [TodayRow] { today?.goalsAndLater ?? [] }
    func isBelow(_ row: TodayRow) -> Bool { goalsAndLater.contains { $0.id == row.id } }
    func isMoved(_ row: TodayRow) -> Bool { today?.moved.contains(row.id) == true }
    /// Today's calendar events laid out with the blocks (SPEC "Calendar events"), while
    /// calendar events are on and Clew may read Calendar.
    private(set) var calendarEvents: TimelineEvents?
    func watchNotesAccess(_ ai: AIModel) {
        ai.onNotesAccessChange = { [weak self] in
            self?.notesAccessChanges += 1
        }
    }
    /// Bumped when the Notes choice changes: the Notes page ends what it no longer allows.
    private(set) var notesAccessChanges = 0

    /// What next?'s panel.
    let whatNext = WhatNextPanelState()

    // MARK: How did today feel? (SPEC 2026-12-13)

    /// Today's answer and what can be its best.
    private(set) var feeling: FeelingToday?
    /// The panel shows, for `feelingDay`, the day it opened on (SPEC: only that day).
    private(set) var feelingOpen = false
    @ObservationIgnored private(set) var feelingDay: LocalDay?
    /// More… pressed: every candidate shows until the panel closes.
    var feelingShowsAll = false
    /// The face just picked, for its small bounce.
    private(set) var feelingBounce: Int?
    /// The diary as typed and not yet read back saved (SPEC "A few words", *user*
    /// 2026-12-15); nil when the box shows what is stored.
    private(set) var diaryDraft: String?
    @ObservationIgnored private var diarySave: Task<Void, Never>?
    @ObservationIgnored private var quitObserver: (any NSObjectProtocol)?
    /// What the diary box shows.
    var diaryText: String { diaryDraft ?? feeling?.diary ?? "" }
    /// The evening dot on the Reflect button.
    private(set) var lookBackInvite = false
    /// Settings › General › Invite me to look back: 18…23, or nil (Off).
    private(set) var lookBackInviteHour: Int? = Clew.defaultLookBackInviteHour
    /// The day whose evening the panel was opened in: its dot stays away until the rollover,
    /// a relaunch too (GPT 6.3 review). Per Mac, with the fold state's defaults.
    @ObservationIgnored private var lookedBackOn: LocalDay? {
        get { Self.foldDefaults.string(forKey: "lookedBackOn").flatMap(LocalDay.init(string:)) }
        set { Self.foldDefaults.set(newValue?.description, forKey: "lookedBackOn") }
    }
    @ObservationIgnored private var inviteTimer: Timer?
    /// The day a late rollover refresh was last made for (once a day, scheduleRollover).
    @ObservationIgnored private var lateRefreshFor: LocalDay?
    /// What next?'s pick being shown (SPEC "What next?"): its row in the list, or with no
    /// row its one block on the timeline, highlighted for about a second; `revealRequests`
    /// asks the list (or the block) to scroll and to take VoiceOver.
    private(set) var highlightedRow: UUID?
    private(set) var highlightedBlock: UUID?
    private(set) var revealRequests = 0
    private(set) var revealing: UUID?
    private(set) var revealedBlock: UUID?
    /// The time Clew's clock says: the wall clock in the app, a chosen one in its checks
    /// (2026-12-03: the timeline checks failed in the last hours before 4 a.m.).
    func now() -> Date { clew?.now() ?? Date() }

    func requestReveal(_ itemId: UUID, now given: Date? = nil) {
        let now = given ?? self.now()
        // What it shows is on today's timeline (SPEC "Other days").
        showToday()
        revealing = itemId
        if listRows.contains(where: { $0.id == itemId }) {
            highlightedRow = itemId
            revealedBlock = nil
        } else {
            highlightedRow = nil
            revealedBlock = whatNextBlock(itemId, now: now)?.id
        }
        highlightedBlock = revealedBlock
        revealRequests += 1
        let mine = revealRequests
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if revealRequests == mine { highlightedRow = nil; highlightedBlock = nil }
        }
    }
    private(set) var calendarShown = false
    private(set) var calendarPromptClosed = false
    private(set) var calendarAccess: CalendarAccess = .notAsked
    /// macOS Calendar, read only. Replaced by made-up events in the debug snapshot.
    @ObservationIgnored var calendarSource: CalendarReading? = nil
    /// Tasks ticked by a block for an earlier day while the Mac slept.
    private(set) var lateTicks: [LateTick] = []
    @ObservationIgnored private var blockEdgeTimer: Timer?
    @ObservationIgnored private var systemObservers: [NSObjectProtocol] = []

    /// The live app: the database in the sandbox container.
    convenience init() {
        self.init(clew: nil)
        reopen = { [weak self] in self?.startLive(fresh: $0) }
        startLive()
    }

    /// Opens the data and starts what goes with it. Again after Try again or a recovery:
    /// nothing was started while the data couldn't be opened.
    private func startLive(fresh: Bool = false) {
        guard clew == nil else { return }
        let url: URL
        do { url = try Self.databaseURL() } catch {
            dataTrouble = DataTrouble(reason: .cannotOpen(error.localizedDescription), databaseURL: nil)
            return
        }
        guard openData(at: url, notify: true, fresh: fresh), let clew else { return }
        if liveStarted {
            browser?.use(clew)
            try? clew.settleWriteNoteShortcut()
            refresh()
            return
        }
        liveStarted = true
        browser = BrowserConnection(clew: clew)
        ai = AIModel()
        if let ai { watchNotesAccess(ai) }
        calendarSource = EventKitCalendar()
        OpenShortcutHotkey.shared.start()
        try? clew.settleWriteNoteShortcut()
        OpenShortcutHotkey.noteAction = { NoteBox.shared.open() }
        OpenShortcutHotkey.note.start()
        NoteBox.shared.model = self
        updates.start()
        refresh()
    }

    /// The real app's model for the database at `url` (the debug restore and data checks
    /// pass a temporary one).
    convenience init(databaseAt url: URL, notify: Bool = true) {
        self.init(clew: nil, notify: notify)
        reopen = { [weak self] in _ = self?.openData(at: url, notify: notify, fresh: $0) }
        openData(at: url, notify: notify)
    }

    /// Opens the database (copying it first if an update will change it) and attaches
    /// it; on failure says why and offers the backups instead (SPEC 12).
    @discardableResult
    private func openData(at url: URL, notify: Bool, fresh: Bool = false) -> Bool {
        backupRecordURL = url
        backupFailure = loadBackupFailure()
        backupFailedAt = Self.foldDefaults.object(forKey: key(Self.backupFailedAtKey)) as? Date
        dataDamaged = Self.foldDefaults.bool(forKey: key(Self.foundDamageKey))
        do {
            let store = fresh ? try SQLiteStore.openFresh(at: url, today: Self.calendarDay())
                : try SQLiteStore.open(at: url, copyBeforeUpdate: Self.calendarDay())
            let clew = Clew(store: store, clock: SystemClock(), zones: SystemTimeZone())
            self.clew = clew
            self.store = store
            self.backups = Backups(databaseURL: url)
            eraseTriedOn = nil
            dataTrouble = nil
            if notify, notifications == nil {
                notifications = NotificationsAdapter { [weak self] action in self?.handle(action) }
            }
            observation = clew.observeChanges { [weak self] in Task { @MainActor in self?.refreshSoon() } }
            refresh() // with backups attached: makes today's backup if needed
            return true
        } catch {
            dataTrouble = DataTrouble(error, databaseURL: url)
            return false
        }
    }

    /// Today's date for naming a backup made before the data opens (the rollover hour
    /// is a setting inside the data, so plain midnight here).
    static func calendarDay() -> LocalDay { LocalDay(of: Date(), in: .current, rolloverHour: 0) }

    /// `notify: false` keeps a model (e.g. the debug snapshot's) away from real notifications.
    init(clew: Clew?, notify: Bool = true, updates: Updates? = nil) {
        self.clew = clew
        self.updates = updates ?? Updates()
        if notify, clew != nil {
            notifications = NotificationsAdapter { [weak self] action in self?.handle(action) }
        }
        observation = clew?.observeChanges { [weak self] in
            Task { @MainActor in self?.refreshSoon() }
        }
        refresh()
        observeSystemTime()
        // Quitting within half a second of typing keeps the diary (Gemini review).
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveDiary(refresh: false) }
        }
    }

    static func databaseURL() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return support.appendingPathComponent("Clew", isDirectory: true).appendingPathComponent("clew.sqlite")
    }

    // MARK: - Queries

    /// A change written to the database: one refresh a moment later for a whole burst
    /// (a page of imports is many writes), not one each (review, 2026-12-08).
    private func refreshSoon() {
        guard pendingRefresh == nil else { return }
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: Self.refreshDelay)
            guard !Task.isCancelled, let self else { return }
            self.refresh()
        }
    }
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    static let refreshDelay = Duration.milliseconds(150)
    /// How many refreshes ran (the Articles check counts a burst's).
    @ObservationIgnored private(set) var refreshes = 0
    /// Observed: bumped by every refresh with data, so a window showing more than the menu
    /// (the Board) reads again after any change.
    private(set) var refreshGeneration = 0
    /// The Board's place (SPEC "Board"): the week and month shown, and the view and part
    /// last used while Clew runs.
    var boardWeek: LocalDay?
    var boardMonth: LocalDay?
    var boardScope: BoardScope = .week
    var boardPart: BoardPart = .all
    /// The day whose + Add task box is open: one in the window at a time (SPEC "Board").
    var boardAdding: LocalDay?
    #if DEBUG
    /// The Board check picks a right-click item ("<day>:<task or note id>", "Delete"):
    /// a right-click menu cannot be driven. What that menu offered, after a pick.
    var boardMenuPick: BoardMenuPick?
    var boardMenuOffered: [String] = []
    struct BoardMenuPick: Equatable { let key: String; let item: String }
    #endif

    func refresh() {
        // It reads everything written so far, so a refresh still waiting is not needed.
        pendingRefresh?.cancel()
        pendingRefresh = nil
        refreshes += 1
        guard let clew else { return }
        // The Board reads its days again after each (SPEC "Board": Fresh).
        refreshGeneration &+= 1
        // Each step timed; a slow refresh writes one line to this Mac's log, step names
        // and milliseconds only (SPEC 2026-11-19).
        var timings = StepTimings(now: { ProcessInfo.processInfo.systemUptime })
        defer {
            if let line = timings.report("refresh") {
                Self.performanceLog.notice("\(line, privacy: .public)")
            }
        }
        let began = now()
        do {
            // A block whose end passed ticks first (it writes only when something
            // changes, so the refresh its write causes does nothing more).
            _ = try? clew.settleBlocks()
            // A day for Later that has come goes to Today's end (SPEC 2026-11-17).
            _ = try? clew.settlePlans()
            timings.mark("settle")
            let list = try clew.today()
            today = list
            // The day's ring for Settings › History, from this very list (SPEC
            // 2026-12-07; it writes only when the list changed).
            try? clew.recordDay(list)
            timings.mark("today")
            ratingsOn = (try? clew.ratingsEnabled()) ?? false
            watched = try clew.watchProgress(itemIds: list.rows.map(\.id))
            timings.mark("watched")
            barStyle = (try? clew.barStyle()) ?? Clew.defaultBarStyle
            menuBarStyle = (try? clew.menuBarStyle()) ?? Clew.defaultMenuBarStyle
            do { openListShortcut = try clew.openListShortcut() } catch { }
            OpenShortcutHotkey.shared.apply(openListShortcut)
            do { writeNoteShortcut = try clew.writeNoteShortcut() } catch { }
            OpenShortcutHotkey.note.apply(writeNoteShortcut)
            if let notes = try? clew.notes() { (openNotes, doneNotes) = notes }
            timings.mark("settings")
            steps = try clew.steps(taskIds: (list.rows + list.goalsAndLater).map(\.id))
            timings.mark("steps")
            collections = try clew.collections()
            timings.mark("collections")
            focusOffersBreak = (try? clew.focusOffersBreak()) ?? true
            timelineShown = (try? clew.timelineShown()) ?? true
            blockAlerts = (try? clew.blockAlerts()) ?? true
            let before = timeline?.day
            timeline = try clew.timeline()
            // The rollover brings the card back to today (SPEC "Other days").
            if let before, before != timeline?.day { shownDay = nil }
            readShownDay(clew)
            timings.mark("timeline")
            lateTicks = try clew.lateTicks()
            timings.mark("lateTicks")
            readCalendar(clew)
            timings.mark("calendar")
            focus = try clew.focusTimer()
            if let running = focus {
                // A break that is over simply ends; a timer whose task left Today (done
                // elsewhere, deleted, moved to Later) ends with it.
                let over = running.phase == .rest && running.isOver(at: now())
                if over || !list.rows.contains(where: { $0.id == running.itemId }) {
                    _ = try? clew.stopFocus()
                    focus = nil
                }
            }
            // A closed congratulation stays closed only while that goal stays reached, so
            // reaching a raised target or a next round congratulates again.
            let reached = Set((list.rows + list.goalsAndLater).filter(\.isGoalReached).map(\.id))
            dismissedCelebrations.formIntersection(reached)
            timings.mark("focus")
            readDarumaNews(clew)
            timings.mark("daruma")
            readFeeling(clew, list: list)
            timings.mark("feeling")
        } catch {
            // Damaged data often can't be read either; that line then says more (reviews).
            if notice != Self.damageNotice { notice = String(localized: "Couldn't load today's list.") }
            timings.mark("failed")   // the step that threw, not the next one (review)
        }
        scheduleRollover()
        scheduleFocusEnd()
        scheduleBlockEdge(since: began)
        tickWhileFocusing()
        timings.mark("schedule")
        reconcileNotifications()
        timings.mark("notifications")
        backUpIfNeeded()
        eraseIfOwed()
        timings.mark("backup")
    }

    /// Slow refreshes (SPEC 2026-11-19): this Mac's own log, never sent anywhere.
    private static let performanceLog = Logger(subsystem: "io.github.zihao-qi.clew", category: "performance")

    // MARK: - Backups (ARCHITECTURE §7)

    /// Once a day, off the main thread: launch, rollover, wake and every refresh check.
    private func backUpIfNeeded() {
        guard let store, let backups, let clew, backupTask == nil, eraseTask == nil else { return }
        let today = clew.currentDay()
        // After a failure, once in ten minutes (each attempt copies the whole database).
        if let backupFailedAt, Date().timeIntervalSince(backupFailedAt) < Self.backupRetryDelay { return }
        // Old copies that couldn't be removed are removed again once today's copy exists
        // (no new copy then prunes them), even if another failure showed since (GPT review).
        let retryPrune = Self.foldDefaults.bool(forKey: key(Self.prunePendingKey))
        backupTask = Task.detached(priority: .utility) { [weak self] in
            var failure: BackupFailure?
            var made = false
            var prunedAgain = false
            var saved = false   // a new copy saved, whether or not old ones were then removed
            do { made = try backups.backUpIfNeeded(store, today: today) != nil; saved = made } catch {
                failure = error as? BackupFailure ?? BackupFailure(.couldNotSave, error)
                saved = failure?.kind == .couldNotPrune   // pruning runs only after the copy saved
            }
            if failure == nil, !made, retryPrune {
                do { try backups.prune(today: today); prunedAgain = true } catch { failure = BackupFailure(.couldNotPrune, error) }
            }
            await MainActor.run { [failure, made, saved, prunedAgain] in
                self?.backupTask = nil
                self?.recordBackup(failure: failure, made: made, saved: saved, prunedAgain: prunedAgain, today: today)
            }
        }
    }

    /// Other data now, from a backup: the wait after a failure isn't for it. Settings said
    /// for ten more minutes that the data is damaged, beside "Restored" (reviews). Nor is
    /// the damage found in the data from before.
    private func backUpWithoutWaiting() {
        backupFailedAt = nil
        Self.foldDefaults.removeObject(forKey: key(Self.backupFailedAtKey))
        setDamaged(false)
    }

    private func setDamaged(_ damaged: Bool) {
        dataDamaged = damaged
        Self.foldDefaults.set(damaged, forKey: key(Self.foundDamageKey))
        if !damaged, notice == Self.damageNotice { notice = nil }
    }

    /// A failure stays shown in Settings › Data until a backup succeeds, and the menu
    /// says so once a day (SPEC 12). Kept on this Mac, outside the data.
    /// What is still owed is kept per Mac: a save (a copy failed to save) until a new
    /// copy is made, a prune until pruning works. A warning goes only when the folder was
    /// read (no failure this time) and nothing is owed, so no other failure in between
    /// can hide one still owed (GPT review).
    func recordBackup(failure: BackupFailure?, made: Bool, saved: Bool, prunedAgain: Bool, today: LocalDay) {
        // Nothing failed now or before: nothing to record or clear (what is owed is only
        // ever set with a failure on record).
        guard failure != nil || backupFailure != nil else { return }
        let d = Self.foldDefaults
        if saved { d.removeObject(forKey: key(Self.savePendingKey)) }
        // Sound now, also when old copies then couldn't be removed (GPT review).
        if saved { setDamaged(false) }
        if failure?.kind == .damaged { setDamaged(true) }
        if made || prunedAgain { d.removeObject(forKey: key(Self.prunePendingKey)) }
        if failure?.kind == .couldNotSave || failure?.kind == .damaged { d.set(true, forKey: key(Self.savePendingKey)) }
        if failure?.kind == .couldNotPrune { d.set(true, forKey: key(Self.prunePendingKey)) }
        let fixed = failure == nil && !d.bool(forKey: key(Self.savePendingKey)) && !d.bool(forKey: key(Self.prunePendingKey))
        if let failure {
            backupFailedAt = Date()
            Self.foldDefaults.set(backupFailedAt, forKey: key(Self.backupFailedAtKey))   // a relaunch waits too
            backupFailure = failure
            Self.foldDefaults.set(try? JSONEncoder().encode(failure), forKey: key(Self.backupFailureKey))
            // A later day only: after travelling west the Clew day can go back (GPT review).
            // The day it is told, which a backup started before a rollover isn't.
            let toldOn = clew?.currentDay() ?? today
            if Self.foldDefaults.string(forKey: key(Self.backupNoticeKey)).flatMap(LocalDay.init(string:)).map({ toldOn > $0 }) ?? true {
                Self.foldDefaults.set(toldOn.description, forKey: key(Self.backupNoticeKey))
                notice = failure.kind == .damaged ? Self.damageNotice : Self.backupNotice
            }
        } else if fixed {
            backupFailedAt = nil
            backupFailure = nil
            Self.foldDefaults.removeObject(forKey: key(Self.backupFailureKey))
            Self.foldDefaults.removeObject(forKey: key(Self.backupFailedAtKey))
            if notice == Self.backupNotice { notice = nil }   // not told after it works (GPT review)
        }
    }
    /// Seconds before a failed backup is tried again (the data check sets 0).
    static var backupRetryDelay: TimeInterval = 600
    private static let backupFailureKey = "backupFailure"
    private static let backupNoticeKey = "backupFailureNoticedOn"
    private static let backupFailedAtKey = "backupFailedAt"
    private static let prunePendingKey = "backupPrunePending"
    private static let savePendingKey = "backupSavePending"
    private static let foundDamageKey = "backupFoundDamage"
    static var backupNotice: String { String(localized: "Today's backup failed. Settings › Data says why.") }
    static var damageNotice: String { String(localized: "Clew's data is damaged. Settings › Data says more.") }
    private var tellsOfABackup: Bool { notice == Self.backupNotice || notice == Self.damageNotice }
    /// Backup records are kept per data file (the app has one; the data check opens
    /// several at once, and their records must not mix).
    static func backupKey(_ name: String, for url: URL) -> String { "\(name):\(url.path)" }
    private func key(_ name: String) -> String { backupRecordURL.map { Self.backupKey(name, for: $0) } ?? name }
    private func loadBackupFailure() -> BackupFailure? {
        Self.foldDefaults.data(forKey: key(Self.backupFailureKey)).flatMap { try? JSONDecoder().decode(BackupFailure.self, from: $0) }
    }

    /// The backups offered when the data can't be opened.
    func troubleBackups() -> [Backups.Entry] {
        dataTrouble?.databaseURL.map { Backups(databaseURL: $0).list() } ?? []
    }

    /// Brings a backup back while the data can't be opened: the backup is checked and
    /// migrated on its own first, the files that wouldn't open are kept, then the data is
    /// opened again, with everything that goes with it. Returns a sentence if it failed.
    func recover(_ entry: Backups.Entry) -> String? {
        guard let url = dataTrouble?.databaseURL else { return String(localized: "Restore isn't available.") }
        // Missing, and back while the menu was open: it opens, never replaced unasked (reviews).
        if lookForMissingData() { return nil }
        do {
            try Backups(databaseURL: url).recover(entry, today: Self.calendarDay())
        } catch BackupError.newerVersion {
            return String(localized: "That backup is from a newer Clew. Update Clew to restore it.")
        } catch BackupError.damaged {
            return String(localized: "That backup is damaged, so nothing was changed.")
        } catch {
            return String(localized: "Restore failed, so nothing was changed: \(error.localizedDescription)")
        }
        backUpWithoutWaiting()
        tryAgain()
        return nil
    }

    /// Opens the data again (the error screen's Try again).
    func tryAgain() {
        guard clew == nil else { return }
        reopen?(false)
    }

    /// The missing-data screen's Start fresh: an empty list; the backups stay.
    func startFresh() {
        guard clew == nil, dataTrouble?.reason == .missing else { return }
        reopen?(true)
    }

    /// The data file was missing or empty. Put back by now, it is opened: looked for at each opening
    /// of the menu, so that screen needs no Try again (SPEC 12).
    @discardableResult
    private func lookForMissingData() -> Bool {
        guard let trouble = dataTrouble, trouble.reason == .missing, let url = trouble.databaseURL,
              !Backups.isMissingOrEmpty(url) else { return false }
        tryAgain()
        return true
    }

    func backupList() -> [Backups.Entry] { backups?.list() ?? [] }

    /// Restore: the chosen backup is checked, imports pause, a safety copy of the current
    /// data is taken and the backup staged, then the database is closed, swapped and
    /// reopened. Nothing is swapped under
    /// an open database. Returns a sentence for the user.
    #if DEBUG
    /// The data check: a backup still running ends first (a refresh meanwhile starts none).
    func backupSettled() async { await backupTask?.value }
    func erasingSettled() async { await eraseTask?.value }
    /// The alerts check: its own notification centre, on a model that has none.
    func use(_ notifications: NotificationsAdapter) { self.notifications = notifications }
    #endif

    func restore(_ entry: Backups.Entry) async -> String {
        // A backup still running would finish after the swap and save the old data as
        // today's backup; wait for it first. So would clearing the copies: it would work
        // on files being swapped.
        while let running = eraseTask ?? backupTask { await running.value }
        guard let store, let backups, let clew else { return String(localized: "Restore isn't available.") }
        // Imports pause (and one running finishes) before the safety copy, and stay
        // paused through the swap: the client retries them (GPT review 2026-12-02).
        do {
            try backups.stageRestore(entry, current: store, today: clew.currentDay()) { browser?.use(nil) }
        } catch BackupError.newerVersion {
            browser?.use(clew)
            return String(localized: "That backup is from a newer Clew. Update Clew to restore it.")
        } catch BackupError.damaged {
            browser?.use(clew)
            return String(localized: "That backup is damaged, so nothing was changed.")
        } catch {   // a full disk, or a folder that can't be read or written
            browser?.use(clew)
            // Not "nothing was changed": the safety copy may be made by now, and old ones
            // cleared for it (GPT review 2026-12-26).
            return String(localized: "Restore failed. Your data is as it was. \(error.localizedDescription)")
        }
        observation?.cancel()
        observation = nil
        self.clew = nil
        self.store = nil
        do {
            try store.close()
            // It is checked once more as it is swapped in. If it is damaged by now, it is
            // dropped and the data is as it was: never "Restored" then. The same if it can't
            // be swapped in.
            var restored = false, reason: String?
            do { restored = try Backups.applyPendingRestore(databaseURL: backups.databaseURL) } catch BackupError.damaged {}
            catch BackupError.cannotSwap(let why) { reason = why }
            // The restored data is a backup already: no second copy before migrating it.
            let reopened = try SQLiteStore.open(at: backups.databaseURL, copyBeforeUpdate: nil)
            let fresh = Clew(store: reopened, clock: SystemClock(), zones: SystemTimeZone())
            self.store = reopened
            self.clew = fresh
            browser?.use(fresh)
            observation = fresh.observeChanges { [weak self] in Task { @MainActor in self?.refreshSoon() } }
            // A backup from before Notes: the note shortcut's first choice, saved (SPEC "Notes").
            try? fresh.settleWriteNoteShortcut()
            eraseTriedOn = nil
            if restored { backUpWithoutWaiting() }
            refresh()
            if let reason { return String(localized: "Restore failed. Your data is as it was. \(reason)") }
            guard restored else { return String(localized: "Restore failed. Your data is as it was. Try again.") }
            let date = SettingsView.dayText(entry.day)
            return String(localized: "Restored the backup from \(date). Your data from before is saved as a backup too.")
        } catch {
            dataTrouble = DataTrouble(error, databaseURL: backups.databaseURL)
            return String(localized: "Restore failed. The menu shows your backups.")
        }
    }

    /// Runs after every refresh: launch, every command, rollover, wake, and clock or
    /// time-zone change (ARCHITECTURE §6).
    private func reconcileNotifications() {
        guard let clew, let notifications else { return }
        // Yesterday's reminders go even if a read below fails (SPEC 2026-12-08).
        let today = clew.currentDay()
        let asking = try? clew.askingBlockIds()
        Task {
            await notifications.withdrawStale(keeping: asking, today: today)
            // Asked at every refresh, so a quit right after Delete for good leaves none.
            await notifications.withdraw { id, block in (try? clew.isDeletedForGood(id, block: block)) == true }
        }
        guard let plan = try? clew.plannedNotifications() else { return }
        notifications.reconcile(plan)
    }

    // MARK: - Notifications

    func reminder(for itemId: UUID) -> Reminder? { try? clew?.reminder(forItem: itemId) }
    func summaries() -> SummarySettings { (try? clew?.summaries()) ?? .defaults }

    @discardableResult
    func setReminder(_ itemId: UUID, _ time: TimeOfDay?, todayOnly: Bool = false) -> Bool {
        if time != nil { askForNotifications() }
        return run { try $0.setReminder(itemId: itemId, time: time, todayOnly: todayOnly) }
    }

    /// "Today" at a time already past today (SPEC 2026-11-15): checked before Edit saves
    /// anything.
    func reminderTimePassed(_ time: TimeOfDay) -> Bool { clew?.isPastToday(time) ?? false }

    func setSummaries(_ settings: SummarySettings) {
        if settings.morningEnabled || settings.eveningEnabled { askForNotifications() }
        run { try $0.setSummaries(settings) }
    }

    /// Permission is asked the first time something could notify, never at launch.
    private func askForNotifications() {
        guard let notifications else { return }
        Task {
            let granted = await notifications.requestPermission()
            notificationsDenied = !granted
            if granted { refresh() }
        }
    }

    func checkNotificationPermission() {
        guard let notifications, let clew, (try? clew.wantsNotifications()) == true else {
            notificationsDenied = false
            return
        }
        Task { notificationsDenied = await notifications.isDenied() }
    }

    private func handle(_ action: NotificationsAdapter.Action) {
        switch action {
        case .done(let id, let notificationId): run { try $0.reminderDone(itemId: id, notificationId: notificationId) }
        case .answer(let blockId): run { try $0.answerSlotBlock(id: blockId) }
        case .open(let id):
            // From the database, not today's rows: the notification may be clicked after
            // rollover, or for an item that is not on today's list any more.
            if let url = (try? clew?.item(id: id))??.url { open(url) }
        case .clicked(let notificationId):
            notificationClick = (try? clew?.clicked(notificationId: notificationId)) ?? .list
            openMenu()
        }
    }

    @ObservationIgnored private var openingMenu = false

    /// Opens the menu unless it is open (SPEC 2026-12-08): a clicked notification, a
    /// second copy of Clew started, or Clew opened again from Finder or Spotlight. Once per
    /// burst: a second request while it opens must not toggle it closed. A notification's
    /// page the menu did not take (it failed to open) is dropped, so it never greets a
    /// later opening.
    func openMenu() {
        guard !isMenuOpen, !openingMenu else { return }
        openingMenu = true
        MenuBarExtraToggle.toggle()
        Task {
            try? await Task.sleep(for: .seconds(2))
            openingMenu = false
            if !isMenuOpen { notificationClick = nil }
        }
    }

    /// Where a clicked notification asked the menu to be; the menu's root takes it and
    /// clears it (SPEC 2026-12-08).
    var notificationClick: NotificationClick?

    func activeDays() -> ActiveDays? { try? clew?.activeDays() }

    // MARK: - Last week's card (SPEC 2026-11-15)

    /// The card's lines, taken when the menu opened on the list; fixed for that opening.
    /// nil in a card that shows only "What Clew noticed".
    private(set) var weekCard: WeekRecap?
    /// The card is open in this opening, with or without last week's lines.
    private(set) var weekCardOpen = false
    /// "What Clew noticed" (SPEC, AI-N): the rows chosen when the card appeared; never refilled.
    private(set) var noticed: [Note] = []
    /// Only while AI is ready: losing it removes the section at once.
    var noticedShown: [Note] { ai?.isReady == true ? noticed : [] }
    /// A card is never left empty: a notes-only card closes when its section goes.
    var showsWeekCard: Bool { weekCardOpen && (weekCard != nil || !noticedShown.isEmpty) }
    /// Between the menu window becoming key and losing it: one opening.
    @ObservationIgnored private var menuSessionOpen = false
    /// The menu is open (between its opening and closing).
    var isMenuOpen: Bool { menuSessionOpen }
    /// Counts the menu's closings, so views that stay mounted (the details) can drop
    /// what must not greet the next opening, such as suggestions (SPEC "Suggest steps").
    private(set) var menuCloses = 0

    /// The menu's own window became key: a new opening. On the list, it takes last
    /// week's card if one is due, and marks the week shown only when it took one.
    func menuOpened(onList: Bool) {
        guard !menuSessionOpen else { return }
        menuSessionOpen = true
        lookForMissingData()
        closeWeekCard()
        // The one refresh of an opening, on any screen: the menu shows today as it is
        // now (SPEC 2026-11-19). Blocks settle first, so a Sunday block that ended counts.
        refresh()
        // A backup warning shown counts for the day it is shown (it may have been told
        // before a rollover), so it isn't told again that day (GPT review). One told while
        // the menu is open is stored for that day when told.
        if tellsOfABackup, let clew {
            Self.foldDefaults.set(clew.currentDay().description, forKey: key(Self.backupNoticeKey))
        }
        // Not while the Keychain is asked: the card shows once, and would leave out what
        // Clew noticed. The next opening shows it.
        guard onList, let clew, ai?.isWaiting != true else { return }
        guard let due = try? clew.weekCardDue() else { return }
        let notes = ai.map { $0.isReady ? Memory.noticed($0.memory.notes) : [] } ?? []
        guard due.recap != nil || !notes.isEmpty else { return }
        weekCard = due.recap
        noticed = notes
        weekCardOpen = true
        try? clew.markWeekCardShown(lastWeek: due.lastWeek)
    }

    private func closeWeekCard() {
        weekCard = nil
        weekCardOpen = false
        noticed = []
    }

    /// True or Not really on a row of "What Clew noticed": the row leaves at once; the
    /// answer applies only if the note is still as it was shown.
    func answerNoticed(_ note: Note, true yes: Bool) {
        noticed.removeAll { $0.id == note.id }
        ai?.answer(note, true: yes)
        if !showsWeekCard { closeWeekCard() }
    }

    /// The menu window lost the keyboard or closed: the opening is over.
    func menuClosed() {
        menuSessionOpen = false
        menuCloses += 1
        timelineTopOnReturn = nil
        // Each opening starts on today (SPEC "Other days"); the opening's refresh reads it.
        if shownDay != nil, let clew {
            shownDay = nil
            readShownDay(clew)
            readCalendar(clew)
        }
        whatNext.close()
        closeFeeling()
        renamingStep = nil
        closeWeekCard()
        // A refusal line never greets the next opening or the next day (SPEC 2026-11-17).
        notice = nil
        stopDaruma()
    }

    /// × on the card, or leaving the list: it does not come back this week.
    func dropWeekCard() { closeWeekCard() }

    /// Settings › Progress: last week, whatever the switch says and whether shown.
    func lastWeek() -> WeekRecap? { (try? clew?.lastWeek()) ?? nil }
    /// Settings › Progress › Done so far (SPEC 2026-11-18).
    func doneSoFar() -> DoneSoFar? { try? clew?.doneSoFar() }
    /// Settings › History (SPEC 2026-12-07).
    func daysMonth(year: Int, month: Int) -> DaysMonth? { try? clew?.daysMonth(year: year, month: month) }
    func dayDetail(_ day: LocalDay) -> DayDetail? { (try? clew?.dayDetail(day)) ?? nil }
    func board(from: LocalDay, through: LocalDay) -> [BoardDay]? { try? clew?.board(from: from, through: through) }
    func boardFirstMonth() -> LocalDay? { try? clew?.boardFirstMonth() }
    /// Each task that can have a day, and where it is, with the day read as today
    /// (SPEC "Board": Moving, step 5).
    func boardTaskPlaces() -> (today: LocalDay, places: [UUID: TaskPlace])? { try? clew?.taskPlaces() }
    func progressRange() -> ProgressRange { (try? clew?.progressRange()) ?? .all }
    func setProgressRange(_ range: ProgressRange) { run { try $0.setProgressRange(range) } }
    /// A goal's days as Bars or Heatmap, for all goals.
    func goalChart() -> GoalChart { (try? clew?.goalChart()) ?? .bars }
    func setGoalChart(_ chart: GoalChart) { run { try $0.setGoalChart(chart) } }
    func weekCardOn() -> Bool { (try? clew?.weekCardOn()) ?? true }
    func setWeekCardOn(_ on: Bool) { run { try $0.setWeekCardOn(on) } }

    #if DEBUG
    /// The snapshot shows the card without a real menu opening.
    func showWeekCardForSnapshot() {
        weekCard = (try? clew?.lastWeek()) ?? nil
        weekCardOpen = weekCard != nil
    }
    #endif

    /// Read fresh on every render; the details page is small.
    func details(for itemId: UUID) -> ItemDetails? { (try? clew?.details(itemId: itemId)) ?? nil }

    // MARK: - Making up a missed day (SPEC 2026-12-02)

    /// The earlier days a habit or goal can be made up for; nil when it cannot be.
    func makeUpDays(_ item: Item) -> ClosedRange<LocalDay>? {
        guard Clew.canMakeUp(item) else { return nil }
        return clew?.makeUpDays(for: item)
    }
    func missedDay(_ itemId: UUID, _ day: LocalDay) -> MissedDay? { try? clew?.missedDay(itemId: itemId, day: day) }

    /// Adds it at once. Nil when added; otherwise the quiet line saying why not.
    func makeUp(_ itemId: UUID, day: LocalDay, amount: Int) -> String? {
        guard let clew else { return nil }
        do {
            try clew.makeUp(itemId: itemId, day: day, amount: amount)
            refresh()
            return nil
        } catch let error as ClewError {
            return Self.makeUpRefusal(error, day: day) ?? Self.message(for: error)
        } catch {
            return String(localized: "That didn't save. Try again.")
        }
    }
    private static func makeUpRefusal(_ error: ClewError, day: LocalDay) -> String? {
        switch error {
        case .alreadyDone: String(localized: "Already done on \(day.shortLabel)")
        case .goalReached: String(localized: "This round is reached. Start the next round first.")
        case .onlyLeft(let left): String(localized: "Only \(left) left in this round")
        default: nil
        }
    }

    /// Removes a tick added later (voided). Nil when removed; otherwise why not.
    func removeMadeUp(_ checkInId: UUID) -> String? {
        guard let clew else { return nil }
        do {
            try clew.removeMadeUp(checkInId: checkInId)
            refresh()
            return nil
        } catch let error as ClewError {
            return Self.message(for: error)
        } catch {
            return String(localized: "That didn't save. Try again.")
        }
    }

    func exportData() -> Data? { try? clew?.exportDocument().encoded() }

    // MARK: - The Board's editing (SPEC "Board", step 4)

    /// The Board's refusal line, at its foot: it goes by itself after 3 s.
    private(set) var boardRefusal: String?
    @ObservationIgnored private var boardRefusalClear: Task<Void, Never>?

    func boardSay(_ text: String) {
        boardRefusal = text
        AccessibilityNotification.Announcement(text).post()
        boardRefusalClear?.cancel()
        boardRefusalClear = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.boardRefusal = nil
        }
    }

    /// A Board command: refreshed when done; a refusal goes to the Board's line, in the
    /// words the menu uses for it (`said` for the Board's own).
    @discardableResult
    private func boardRun(said: (ClewError) -> String? = { _ in nil }, _ command: (Clew) throws -> Void) -> Bool {
        guard let clew else { return false }
        do {
            try command(clew)
            refresh()
            return true
        } catch let error as ClewError {
            boardSay(said(error) ?? Self.message(for: error))
            return false
        } catch {
            boardSay(String(localized: "That didn't save. Try again."))
            return false
        }
    }

    /// The Board's Delete, as the menu's Edit (SPEC "Board": Right-click): "Deleted “…” ·
    /// Undo" at the Board's foot; a refusal there too. One deleted already
    /// (elsewhere, just before) does nothing (review).
    func boardDelete(_ id: UUID) {
        guard let item = (try? clew?.item(id: id)) ?? nil, item.deletedAt == nil else {
            refresh()
            return
        }
        guard boardRun({ try $0.deleteItem(itemId: id) }) else { return }
        showDeleted(id, item.title, isStep: false)
    }

    func boardUndoDelete() {
        guard let deleted = lastDeleted else { return }
        lastDeleted = nil
        boardRun { deleted.isStep ? try $0.undeleteStep(id: deleted.id) : try $0.undeleteItem(itemId: deleted.id) }
    }

    /// A note's Delete on the Board, as the Notes page's: "Deleted note · Undo".
    func boardDeleteNote(_ id: UUID) {
        guard boardRun({ try $0.deleteNote(id: id) }) else { return }
        showDeletedNote(id)
    }

    func boardUndoDeleteNote() {
        guard let id = lastDeletedNote else { return }
        lastDeletedNote = nil
        boardRun { try $0.undeleteNote(id: id) }
    }

    /// A task moved on the Board, by a drag or its menu (SPEC "Board": Moving): from
    /// the place the Board saw, on the day it read as today. Changed elsewhere first:
    /// "This task has changed." and the board reads again. True when it moved.
    @discardableResult
    func boardMove(_ itemId: UUID, title: String, from: TaskPlace, to: TaskPlace, seen: LocalDay) -> Bool {
        var moved = false
        let ran = boardRun { moved = try $0.moveTask(itemId: itemId, from: from, to: to, today: seen) }
        guard ran else {
            refresh()
            return false
        }
        if moved {
            let to = BoardDayName.spoken(to, today: seen)
            AccessibilityNotification.Announcement(String(localized: "Moved \(title) to \(to)")).post()
        }
        return moved
    }

    /// Today's circle: what the menu's circle does (a goal +1, otherwise done ↔ undo),
    /// asking no rating (the menu is closed). A reached goal's does nothing.
    func boardTap(_ itemId: UUID) {
        guard let row = row(itemId) else {
            boardSay(String(localized: "That can't be done right now."))
            return
        }
        if row.item.kind == .goal || !row.isDone {
            guard !row.isGoalReached else { return }
            var tick: CheckIn?
            guard boardRun({ tick = try $0.checkIn(itemId: itemId) }), let tick else { return }
            remember(.taskTicked, row.item, tick: tick.id)
        } else {
            boardNotFinished(itemId)
        }
    }

    /// A past day's empty circle: done on that day (*user*, 2026-12-16 habits, 2027-01-02
    /// every kind). Just taken back there, it is that Undo: the time and the rating it had
    /// come back too; if the task changed since, a new one (both reviews).
    func boardMarkDone(_ item: Item, day: LocalDay) {
        if let taken = lastTakenBack?.taken, taken.itemId == item.id, taken.ticks.first?.localDay == day {
            lastTakenBack = nil
            if (try? clew?.putBack(taken)) != nil { return refresh() }
        }
        boardRun(said: { Self.makeUpRefusal($0, day: day) }) { try $0.markDone(itemId: item.id, on: day) }
    }

    /// What was done on a past day taken back, the task kept (*user*, 2026-12-16 habits,
    /// 2027-01-01 every kind); the unsent memory of it dropped, as the menu's undo. Undo
    /// for a few seconds.
    func boardTakeBack(_ item: Item, day: LocalDay) {
        var taken: TakenBack?
        guard boardRun({ taken = try $0.takeBack(itemId: item.id, day: day) }), let taken else { return }
        for tick in taken.ticks { ai?.untick(tick.id) }
        lastTakenBack = (taken, item.title)
        lastTakenBackTask?.cancel()
        lastTakenBackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.lastTakenBack = nil
        }
    }

    func boardUndoTakeBack() {
        guard let (taken, _) = lastTakenBack else { return }
        lastTakenBack = nil
        boardRun { try $0.putBack(taken) }
    }

    /// Today's "Not finished" on the Board: the latest of today's ticks, as the menu's undo
    /// (a goal's last +1, which its circle can't take back).
    func boardNotFinished(_ itemId: UUID) {
        guard let last = row(itemId)?.lastTickToday?.id else { return refresh() }
        var undone: CheckIn?
        if boardRun({ undone = try $0.undoToday(itemId: itemId) }), undone != nil { ai?.untick(last) }
        if ratingPrompt?.itemId == itemId { ratingPrompt = nil }
    }

    /// + Add task: to Today, or waiting for a later day, as Add with just that text (a
    /// link becomes a link). Nothing typed: nothing.
    @discardableResult
    func boardAdd(_ text: String, on day: LocalDay) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let today = currentDay else { return false }
        let parsed = QuickEntry.parse(text)
        let new = day == today
            ? NewItem(title: parsed.title, url: parsed.url, shape: .today)
            : NewItem(title: parsed.title, url: parsed.url, shape: .later, laterDay: day)
        return boardRun { _ = try $0.addItem(new) }
    }

    /// Today's face from the Board: picks it, or clears the one picked (as Reflect). The
    /// column's day, never the clock's: after the rollover it is refused (review).
    func boardFeeling(_ level: Int, on day: LocalDay) {
        let clearing = feeling?.day == day && feeling?.level == level
        var written = false
        guard boardRun({ written = try $0.setFeeling(clearing ? nil : level, on: day) }) else { return }
        if !written { boardSay(String(localized: "This day can no longer be changed.")) }
    }

    /// Today's few words from the Board (as Reflect: 1,000 characters, kept as typed),
    /// for the column's day: after the rollover they are refused, never written onto the
    /// next day (review). True when stored (or already so).
    @discardableResult
    func boardSaveDiary(_ text: String, on day: LocalDay) -> Bool {
        guard let clew, DayDiary.fits(text) else { return false }
        if feeling?.day == day, feeling?.diary == text { return true }
        do {
            if try clew.setDiary(text, on: day) {
                if feeling?.day == day { feeling?.diary = text }
                refresh()
                return true
            }
            boardSay(String(localized: "This day can no longer be changed."))
        } catch {
            boardSay(String(localized: "That didn't save. Try again."))
        }
        return false
    }

    /// A note's Add to Today / Add to Later, as the Notes page's (SPEC "Board").
    func boardMakeTask(fromNote id: UUID, in place: QuickNote.MadeTo) {
        let made = boardRun(said: { $0 == .notAllowed ? String(localized: "This note has changed.") : nil }) {
            _ = try $0.makeTask(fromNote: id, in: place)
        }
        // Changed elsewhere: the board reads again, so the note shows as it is (SPEC).
        if !made { refresh() }
    }


    /// Letting go is a win (SPEC §5), and the line says so.


    // MARK: - Commands

    /// One click on a row's circle: `+1` for a goal, otherwise done ↔ undo.
    func tap(_ row: TodayRow) {
        if row.item.kind == .goal || !row.isDone {
            var tick: CheckIn?
            guard run({ tick = try $0.checkIn(itemId: row.id) }), let tick else { return }
            remember(.taskTicked, row.item, tick: tick.id)
            if Clew.hintsRatingAfterTick(row.item) { offerRating(itemId: row.id) }
        } else {
            let last = row.lastTickToday?.id
            var undone: CheckIn?
            if run({ undone = try $0.undoToday(itemId: row.id) }), undone != nil { ai?.untick(last) }
            if ratingPrompt?.itemId == row.id { ratingPrompt = nil }
        }
    }

    // MARK: - Collections (SPEC 2026-11-09)

    func collection(_ source: Source) -> CollectionDetails? { (try? clew?.collection(source)) ?? nil }

    /// The circle on a collection's video: tick it, or undo a tick made today.
    func toggleFinished(_ entry: CollectionEntry) {
        if entry.doneToday {
            run { try $0.undoToday(itemId: entry.id) }
        } else if entry.doneAt == nil {
            run { try $0.checkIn(itemId: entry.id) }
        }
    }

    /// A video that left the list counted as finished; the user says it wasn't.
    func markNotFinished(_ id: UUID) { run { try $0.markNotFinished(itemId: id) } }

    func collectionsOff() -> Set<Source> { (try? clew?.collectionsOff()) ?? [] }
    func setCollection(_ source: Source, on: Bool) { run { try $0.setCollection(source, on: on) } }

    // MARK: - Focus timer (SPEC 2026-11-10)

    func startFocus(_ row: TodayRow, minutes: Int) {
        askForNotifications()
        // Focus on a Goals & Later row moves it to Today first (SPEC 2026-11-15).
        if isBelow(row) { guard run({ try $0.moveToToday(itemId: row.id) }) else { return } }
        run { try $0.startFocus(itemId: row.id, minutes: minutes) }
    }
    func pauseFocus() { run { try $0.pauseFocus() } }
    func resumeFocus() { run { try $0.resumeFocus() } }
    func extendFocus() { run { try $0.extendFocus() } }
    func startBreak() {
        let ended = focus
        guard run({ try $0.startBreak() }) else { return }
        rememberFocus(ended)   // the focus that just ended is time worked (review)
    }
    func stopFocus() {
        let ended = focus
        guard run({ try $0.stopFocus() }) else { return }
        rememberFocus(ended)
    }
    /// "Done" when time is up: the tick (or +1) the user asked for, never an undo, then
    /// the timer ends.
    func finishFocus(_ row: TodayRow) {
        let ended = focus
        // A task already done today gets its existing tick back: not a new one (review).
        let alreadyDone = row.isDone && row.item.kind != .goal
        var tick: CheckIn?
        guard run({ tick = try $0.finishFocus() }) else { return }
        rememberFocus(ended)
        if let tick, !alreadyDone { remember(.taskTicked, row.item, tick: tick.id) }
        if tick != nil { offerRating(itemId: row.id) }
    }

    /// Focus time ended, in whole minutes, if a focus (not a break) was running.
    private func rememberFocus(_ timer: FocusTimer?) {
        guard let timer, timer.phase == .focus, let item = item(timer.itemId) else { return }
        let spent = (timer.pausedAt ?? now()).timeIntervalSince(timer.startedAt) - timer.pausedFor
        let minutes = Int((min(spent, timer.length) / 60).rounded())
        if minutes > 0 { remember(.focusEnded, item, value: minutes) }
    }
    func setFocusOffersBreak(_ on: Bool) { run { try $0.setFocusOffersBreak(on) } }

    // MARK: - Other days (SPEC "Other days", 2026-12-09)

    /// The card's timeline for `shownDay`: today's itself, or another day's read.
    private func readShownDay(_ clew: Clew) {
        guard let day = shownDay, day != timeline?.day else {
            shownDay = nil
            shownTimeline = timeline
            return
        }
        shownTimeline = (try? clew.timeline(on: day)) ?? timeline
    }

    /// ‹ › and the swipe: one day earlier or later, no limit. Only the card is read
    /// again (the day and Calendar's events), not the whole model.
    func showDay(by days: Int) {
        guard let clew, let from = shownTimeline?.day ?? timeline?.day else { return }
        shownDay = from.adding(days: days)
        readShownDay(clew)
        readCalendar(clew)
    }

    /// The timeline of Clew's day that `instant` falls in (an event's page edits on it).
    func timelineDay(of instant: Date) -> TimelineDay? {
        guard let clew else { return nil }
        let day = LocalDay(of: instant, in: .current, rolloverHour: rolloverHour)
        return day == timeline?.day ? timeline : try? clew.timeline(on: day)
    }

    /// The Today button.
    func showToday() {
        guard let clew, shownDay != nil else { return }
        shownDay = nil
        readShownDay(clew)
        readCalendar(clew)
    }

    // MARK: - Calendar events (SPEC 2026-11-10, day timeline step 2)

    private func readCalendar(_ clew: Clew) {
        calendarShown = (try? clew.calendarShown()) ?? false
        calendarPromptClosed = (try? clew.calendarPromptClosed()) ?? false
        guard let source = calendarSource else { calendarEvents = nil; return }
        calendarAccess = source.access
        guard calendarShown, calendarAccess == .granted, let day = shownTimeline else { calendarEvents = nil; return }
        source.observe { [weak self] in self?.refresh() }
        let hidden = (try? clew.hiddenCalendars()) ?? []
        calendarEvents = Clew.timelineEvents(source.events(from: day.start, to: day.end), day: day, hidden: hidden)
    }

    /// "Show your calendar": turns calendar events on and asks macOS for access (only
    /// now, never at launch).
    func showCalendar() {
        run { try $0.setCalendarShown(true) }
        guard let source = calendarSource, source.access == .notAsked else { return }
        Task {
            _ = await source.requestAccess()
            refresh()
        }
    }

    func setCalendarShown(_ on: Bool) {
        if on { showCalendar() } else { run { try $0.setCalendarShown(false) } }
    }

    func closeCalendarPrompt() { run { try $0.closeCalendarPrompt() } }
    func calendars() -> [CalendarInfo] { calendarSource?.calendars() ?? [] }
    func hiddenCalendars() -> Set<String> { (try? clew?.hiddenCalendars()) ?? [] }
    func setCalendar(_ id: String, hidden: Bool) { run { try $0.setCalendar(id, hidden: hidden) } }

    // MARK: - Editing an event (SPEC 2026-11-19)

    /// A change to an event, before or after it is saved.
    struct EventChange: Equatable {
        enum Kind: Equatable { case moved, changed }
        let event: CalendarEvent
        let title: String
        let start: Date
        let end: Date
        let kind: Kind
    }

    /// A drag on a repeating event, waiting at its new place for "This event only / All
    /// future events".
    private(set) var pendingEventChange: EventChange?
    /// The change saved last, for a few seconds: "Moved “Standup” · Undo". `event` is the
    /// event as it is now; `title`, `start`, `end` what Undo puts back.
    private(set) var lastEventChange: (change: EventChange, span: EventSpan)?
    @ObservationIgnored private var lastEventChangeTask: Task<Void, Never>?

    /// A drag's change: saved at once, or for a repeating event held for the question.
    func proposeEventChange(_ change: EventChange) {
        guard change.start != change.event.start || change.end != change.event.end else { return }
        if change.event.repeats {
            pendingEventChange = change
        } else {
            changeEvent(change, span: .thisEvent)
        }
    }

    func answerPendingEventChange(_ span: EventSpan?) {
        guard let change = pendingEventChange else { return }
        pendingEventChange = nil
        if let span { changeEvent(change, span: span) }
    }

    /// Saves `change` in Calendar and offers Undo. False if Calendar refused it.
    @discardableResult
    func changeEvent(_ change: EventChange, span: EventSpan) -> Bool {
        guard let source = calendarSource,
              let id = source.change(change.event, title: change.title, start: change.start, end: change.end, span: span)
        else {
            notice = String(localized: "Calendar didn't take the change. The event may have changed elsewhere.")
            refresh()
            return false
        }
        let now = CalendarEvent(id: id, calendarId: change.event.calendarId, title: change.title, start: change.start,
                                end: change.end, isAllDay: false, color: change.event.color, canEdit: true,
                                repeats: change.event.repeats)
        let undo = EventChange(event: now, title: change.event.title, start: change.event.start,
                               end: change.event.end, kind: change.kind)
        lastEventChange = (undo, span)
        lastEventChangeTask?.cancel()
        lastEventChangeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, self?.lastEventChange?.change.event.id == id else { return }
            self?.lastEventChange = nil
        }
        refresh()
        return true
    }

    /// Puts back the event's title and times, with the same choice for a repeating one.
    func undoEventChange() {
        guard let last = lastEventChange else { return }
        lastEventChange = nil
        lastEventChangeTask?.cancel()
        // Only while it is as this change left it: a change made since, in Calendar or
        // elsewhere, is not overwritten (GPT review). Its id holds its start.
        let left = last.change.event
        let now = calendarSource?.events(from: left.start.addingTimeInterval(-1), to: left.end.addingTimeInterval(1))
            .first { $0.id == left.id }
        if now?.title != left.title || now?.end != left.end {
            notice = String(localized: "Calendar didn't take the change. The event may have changed elsewhere.")
        } else if calendarSource?.change(last.change.event, title: last.change.title, start: last.change.start,
                                  end: last.change.end, span: last.span) == nil {
            notice = String(localized: "Calendar didn't take the change. The event may have changed elsewhere.")
        }
        refresh()
    }

    // MARK: - Day timeline (SPEC 2026-11-10)

    /// A row dropped on an hour, or "Put on timeline…".
    @discardableResult
    func place(_ itemId: UUID, at start: Date, minutes: Int? = nil) -> Bool {
        if blockAlerts { askForNotifications() }
        return run { try $0.placeOnTimeline(itemId: itemId, start: start, minutes: minutes) }
    }
    /// A step dropped on an hour (SPEC 2026-11-21).
    @discardableResult
    func placeStep(_ stepId: UUID, at start: Date, minutes: Int? = nil) -> Bool {
        if blockAlerts { askForNotifications() }
        return run { try $0.placeStepOnTimeline(stepId: stepId, start: start, minutes: minutes) }
    }
    /// VoiceOver's "Put on timeline" on a step: the next quarter hour (the day's last one if
    /// none is left), 30 minutes cut at the day's end.
    func placeStepAtNextQuarter(_ stepId: UUID) {
        guard let day = timeline else { return }
        let minutes = now().timeIntervalSince(day.start) / 60
        let next = (minutes / Double(Clew.blockStepMinutes)).rounded(.down) + 1
        placeStep(stepId, at: Clew.quarterStart(minutesIn: next * Double(Clew.blockStepMinutes), day: day))
    }
    /// The step a block or the Delete key refers to, if `id` is a step's.
    func stepEntry(_ id: UUID) -> TaskSteps.Entry? {
        steps.values.lazy.flatMap(\.entries).first { $0.id == id }
    }

    /// The timeline's name box, on Return (SPEC 2026-11-13): a today task and its block, in
    /// one step. A link's page title is kept as fetched unless it was edited.
    @discardableResult
    func addOnTimeline(_ parsed: QuickEntry.Parsed, at start: Date, minutes: Int) -> Bool {
        if blockAlerts { askForNotifications() }
        return run {
            try $0.addOnTimeline(title: parsed.title, titleOrigin: parsed.titleOrigin, fromWeb: parsed.fromWeb,
                                 url: parsed.url, start: start, minutes: minutes)
        }
    }
    @discardableResult
    func moveBlock(_ id: UUID, to start: Date, minutes: Int? = nil) -> Bool {
        run { try $0.moveBlock(id: id, start: start, minutes: minutes) }
    }
    func resizeBlock(_ id: UUID, minutes: Int) { run { try $0.resizeBlock(id: id, minutes: minutes) } }
    func addBlock(after id: UUID) { run { try $0.addBlock(after: id) } }
    func canAddBlock(after block: TimeBlock) -> Bool { clew?.canAddBlock(after: block) ?? false }
    @discardableResult
    func removeBlock(_ id: UUID) -> Bool { run { try $0.removeBlock(id: id) } }
    /// The task's block of today that has not ended (Edit's "On today's timeline").
    func openBlock(_ itemId: UUID) -> TimeBlock? { (try? clew?.openBlock(itemId: itemId)) ?? nil }

    /// A block dragged onto the list: off the timeline, and the task (if it has no other
    /// blocks) lands in the gap it was dropped in, `slot` among the list's rows.
    func putBack(_ blockId: UUID, itemId: UUID, at slot: Int) {
        let visible = listRows.map(\.id)
        guard run({ try $0.removeBlock(id: blockId) }) else { return }
        guard listRows.contains(where: { $0.id == itemId }), let all = today?.rows.map(\.id) else { return }
        let (after, before) = Clew.insertNeighbours(at: slot, in: visible, within: all, excluding: itemId)
        run { try $0.place(itemId: itemId, in: .today, after: after, before: before) }
    }

    /// A block dragged onto Goals & Later (SPEC 2026-11-15): off the timeline; a moved
    /// item moves back, a once task or link with no tick goes to Later, in the gap
    /// (`slot` among Goals & Later's rows); anything else stays at Today's end.
    func putBackBelow(_ blockId: UUID, itemId: UUID, at slot: Int) {
        // Only what may go down does (decided before the block is removed, which would
        // undo an ended block's tick): a moved item, or an unticked once task or link.
        guard let row = row(itemId), isMoved(row)
                || ((row.item.kind == .once || row.item.kind == .link) && row.item.state == .active && row.progressAmount == 0)
        else {
            let reason = self.row(itemId).flatMap { StaysOnToday.reason(for: $0, moved: isMoved($0)) }
            putBack(blockId, itemId: itemId, at: listRows.count)
            // Only a habit's block says why; a task's block took its tick with it (SPEC
            // 2026-11-17). Not when putting it back failed: that line stays.
            if reason == .habit, notice == nil { notice = Self.message(for: .habit) }
            return
        }
        let below = goalsAndLater.map(\.id).filter { $0 != itemId }
        guard run({ try $0.removeBlock(id: blockId) }) else { return }
        let placed = (try? clew?.place(itemId: itemId, in: .goalsAndLater,
                                        after: slot > 0 && slot - 1 < below.count ? below[slot - 1] : nil,
                                        before: slot < below.count ? below[slot] : nil)) != nil
        if !placed, let last = today?.rows.last(where: { $0.id != itemId })?.id {
            run { try $0.place(itemId: itemId, in: .today, after: last, before: nil) }
        }
        refresh()
    }
    // MARK: - Planned on a later day (SPEC "Other days", step 2)

    /// Why `row` cannot be planned on a later day, or nil if it can.
    func planRefusal(_ row: TodayRow) -> String? {
        if Clew.canHaveDay(row) { return nil }
        if (row.item.kind == .once || row.item.kind == .link) && (row.todayAmount > 0 || row.isDone) {
            return Self.message(for: .doneToday)
        }
        return String(localized: "Only a task or link can be planned on a later day.")
    }
    /// A row dropped on a later day's hours: it waits for that day, with its block there.
    @discardableResult
    func plan(_ itemId: UUID, at start: Date, minutes: Int? = nil) -> Bool {
        guard let day = shownTimeline?.day, showsLaterDay else { return false }
        if blockAlerts { askForNotifications() }
        return run { try $0.planOnDay(itemId: itemId, day: day, start: start, minutes: minutes) }
    }
    /// The name box on a later day's hours: a new task waiting for that day.
    @discardableResult
    func addOnShownDay(_ parsed: QuickEntry.Parsed, at start: Date, minutes: Int) -> Bool {
        guard let day = shownTimeline?.day, showsLaterDay else { return false }
        if blockAlerts { askForNotifications() }
        return run {
            try $0.addOnDay(title: parsed.title, titleOrigin: parsed.titleOrigin, fromWeb: parsed.fromWeb,
                            url: parsed.url, day: day, start: start, minutes: minutes)
        }
    }
    /// A later day's block dragged onto the list: its day dropped, the task in the gap
    /// (`slot` among Today's shown rows, or among Goals & Later's with `below`).
    func putPlannedBack(_ blockId: UUID, itemId: UUID, at slot: Int, below: Bool) {
        if below {
            // `slot` counts the task's own row, which is in Goals & Later already (review:
            // dropped before the next row, it landed after it).
            let rows = goalsAndLater.map(\.id)
            var after = slot > 0 && slot - 1 < rows.count ? rows[slot - 1] : nil
            var before = slot < rows.count ? rows[slot] : nil
            if after == itemId { after = slot > 1 ? rows[slot - 2] : nil }
            if before == itemId { before = slot + 1 < rows.count ? rows[slot + 1] : nil }
            run { try $0.putPlannedBack(blockId: blockId, in: .goalsAndLater, after: after, before: before) }
        } else {
            let visible = listRows.map(\.id), all = today?.rows.map(\.id) ?? []
            let (after, before) = Clew.insertNeighbours(at: slot, in: visible, within: all, excluding: itemId)
            run { try $0.putPlannedBack(blockId: blockId, in: .today, after: after, before: before) }
        }
    }
    /// The task's block planned on a later day, if any.
    func blockAhead(_ itemId: UUID) -> TimeBlock? { (try? clew?.blockAhead(itemId: itemId)) ?? nil }
    /// A task waiting in Goals & Later.
    func waitingRow(_ itemId: UUID) -> TodayRow? { goalsAndLater.first { $0.id == itemId } }

    // MARK: - Recorded on an earlier day (SPEC "Other days", step 3)

    /// The recording made last, for a few seconds: "Recorded “Write” for Tue, Dec 8 · Undo".
    /// `made`: a task made there, which Undo deletes.
    private(set) var lastRecorded: (blockId: UUID, title: String, day: LocalDay, made: Bool)?
    @ObservationIgnored private var lastRecordedTask: Task<Void, Never>?

    /// Why `row` cannot be recorded on the earlier day shown, or nil if it can.
    func recordRefusal(_ row: TodayRow) -> String? {
        guard let day = shownTimeline?.day, showsEarlierDay,
              let refusal = (try? clew?.recordRefusal(itemId: row.id, day: day)) ?? nil else { return nil }
        switch refusal {
        case .kind: return String(localized: "Only a task, link, habit or goal with a total can be recorded on an earlier day.")
        case .doneToday: return Self.message(for: .doneToday)
        case .notYet: return String(localized: "Not in Clew yet on \(day.shortLabel).")
        case .alreadyDone: return String(localized: "Already done on \(day.shortLabel)")
        case .roundReached: return String(localized: "This round is reached. Start the next round first.")
        }
    }
    /// A row dropped on an earlier day's hours: done that day, with its block there.
    @discardableResult
    func record(_ itemId: UUID, at start: Date, minutes: Int? = nil) -> Bool {
        guard let day = shownTimeline?.day, showsEarlierDay, let title = row(itemId)?.item.title else { return false }
        var block: TimeBlock?
        guard run({ block = try $0.recordOnDay(itemId: itemId, day: day, start: start, minutes: minutes) }),
              let block else { return false }
        showRecorded(block.id, title, day, made: false)
        return true
    }
    /// The name box on an earlier day's hours: a new task, done that day.
    @discardableResult
    func recordOnShownDay(_ parsed: QuickEntry.Parsed, at start: Date, minutes: Int) -> Bool {
        guard let day = shownTimeline?.day, showsEarlierDay else { return false }
        var made: (item: Item, block: TimeBlock)?
        guard run({
            made = try $0.addRecordedOnDay(title: parsed.title, titleOrigin: parsed.titleOrigin, fromWeb: parsed.fromWeb,
                                           url: parsed.url, day: day, start: start, minutes: minutes)
        }), let made else { return false }
        showRecorded(made.block.id, made.item.title, day, made: true)
        return true
    }
    private func showRecorded(_ blockId: UUID, _ title: String, _ day: LocalDay, made: Bool) {
        lastRecorded = (blockId, title, day, made)
        lastRecordedTask?.cancel()
        lastRecordedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, self?.lastRecorded?.blockId == blockId else { return }
            self?.lastRecorded = nil
        }
    }
    /// The notice's Undo: the tick and the block taken back; a task made there deleted.
    func undoRecording() {
        guard let last = lastRecorded else { return }
        lastRecorded = nil
        lastRecordedTask?.cancel()
        run { try $0.undoRecording(blockId: last.blockId, deleting: last.made) }
    }
    /// A recorded block dragged onto the list: its tick taken back, a task in the gap
    /// (`slot` among Today's shown rows, or among Goals & Later's with `below`).
    func putRecordedBack(_ blockId: UUID, itemId: UUID, at slot: Int, below: Bool) {
        if below {
            let rows = goalsAndLater.map(\.id).filter { $0 != itemId }
            run {
                try $0.putRecordedBack(blockId: blockId, in: .goalsAndLater,
                                       after: slot > 0 && slot - 1 < rows.count ? rows[slot - 1] : nil,
                                       before: slot < rows.count ? rows[slot] : nil)
            }
        } else {
            let visible = listRows.map(\.id), all = today?.rows.map(\.id) ?? []
            let (after, before) = Clew.insertNeighbours(at: slot, in: visible, within: all, excluding: itemId)
            run { try $0.putRecordedBack(blockId: blockId, in: .today, after: after, before: before) }
        }
    }

    func blockNotFinished(_ id: UUID) { run { try $0.blockNotFinished(id: id) } }
    func undoLateTicks(_ itemId: UUID) { run { try $0.undoLateTicks(itemId: itemId) } }
    func dismissLateTicks(_ itemId: UUID) { run { try $0.dismissLateTicks(itemId: itemId) } }
    func setTimelineShown(_ on: Bool) { run { try $0.setTimelineShown(on) } }
    func setBlockAlerts(_ on: Bool) {
        if on { askForNotifications() }
        run { try $0.setBlockAlerts(on) }
    }

    // MARK: Focus time (SPEC 2026-11-10, step 2)

    func focusSummary(for itemId: UUID) -> FocusSummary? {
        _ = today   // read so the details page re-renders after every change
        return try? clew?.focusSummary(itemId: itemId)
    }

    /// Clew's today as a date for the picker: before the 4 a.m. rollover it is still
    /// yesterday, so the picker never offers a day Clew counts as the future (Gemini
    /// review 2026-11-10).
    var focusLatestDay: Date {
        guard let day = clew?.currentDay() else { return Date() }
        var c = DateComponents()
        c.year = day.year
        c.month = day.month
        c.day = day.day
        c.hour = 12
        return Calendar.current.date(from: c) ?? Date()
    }

    /// Time worked by hand on `date`'s calendar day.
    @discardableResult
    func addFocusTime(_ itemId: UUID, on date: Date, minutes: Int) -> Bool {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day, let day = LocalDay(year: y, month: m, day: d) else { return false }
        return run { try $0.addFocusTime(itemId: itemId, day: day, minutes: minutes) }
    }

    func removeFocusSession(_ id: UUID) { run { try $0.removeFocusSession(id: id) } }

    var focusRecordsTime: Bool { (try? clew?.focusRecordsTime()) ?? true }
    func setFocusRecordsTime(_ on: Bool) { run { try $0.setFocusRecordsTime(on) } }

    // MARK: - Rating dots (SPEC §4; off by default)

    /// A row showing its rating dots as a hint after a tick (they also show on hover).
    struct RatingPrompt: Equatable {
        let itemId: UUID
        var rating: Int?
    }

    /// The row currently showing rating dots, if any.
    private(set) var ratingPrompt: RatingPrompt?
    private(set) var ratingsOn = false
    @ObservationIgnored private var ratingPromptTask: Task<Void, Never>?

    private func offerRating(itemId: UUID) {
        guard ratingsOn else { return }
        let prompt = RatingPrompt(itemId: itemId)
        ratingPrompt = prompt
        hideRatingPrompt(after: .seconds(4), unlessChangedFrom: prompt)
    }

    /// Rates today's latest live tick of the row (rating again changes it).
    func rate(_ row: TodayRow, _ rating: Int) {
        guard let tick = row.lastTickToday else { return }
        guard run({ try $0.rate(checkInId: tick.id, rating: rating) }) else { return }
        remember(.rated, row.item, value: rating, tick: tick.id)
        let prompt = RatingPrompt(itemId: row.id, rating: rating)
        ratingPrompt = prompt
        hideRatingPrompt(after: .milliseconds(1200), unlessChangedFrom: prompt)
    }

    private func hideRatingPrompt(after delay: Duration, unlessChangedFrom prompt: RatingPrompt) {
        ratingPromptTask?.cancel()
        ratingPromptTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, self?.ratingPrompt == prompt else { return }
            withAnimation(.easeOut(duration: 0.3)) { self?.ratingPrompt = nil }
        }
    }

    func setRatingsEnabled(_ on: Bool) {
        run { try $0.setRatingsEnabled(on) }
    }

    func setBarStyle(_ style: ProgressBarStyle) {
        run { try $0.setBarStyle(style) }
    }

    func setMenuBarStyle(_ style: MenuBarStyle) {
        run { try $0.setMenuBarStyle(style) }
    }

    /// A refusal to show under the recorder, or nil (SPEC "Notes": never the note's).
    @discardableResult
    func setOpenListShortcut(_ shortcut: OpenShortcut?) -> String? {
        setShortcut { try $0.setOpenListShortcut(shortcut) }
            .map { _ in String(localized: "Already used to write a note.") }
    }

    @discardableResult
    func setWriteNoteShortcut(_ shortcut: OpenShortcut?) -> String? {
        setShortcut { try $0.setWriteNoteShortcut(shortcut) }
            .map { _ in String(localized: "Already used to open the list.") }
    }

    /// Runs a shortcut change; returns `.shortcutTaken` when the other shortcut has it.
    private func setShortcut(_ change: (Clew) throws -> Void) -> ClewError? {
        guard let clew else { return nil }
        do {
            try change(clew)
            refresh()
            return nil
        } catch ClewError.shortcutTaken {
            return .shortcutTaken
        } catch {
            notice = String(localized: "That didn't save. Try again.")
            return nil
        }
    }

    func undo(_ row: TodayRow) {
        let last = row.lastTickToday?.id
        var undone: CheckIn?
        if run({ undone = try $0.undoToday(itemId: row.id) }), undone != nil { ai?.untick(last) }
        if ratingPrompt?.itemId == row.id { ratingPrompt = nil }
    }

    /// Drop `dragged` onto `target`: it takes the target's place. Coming from above it
    /// lands after the target; from below, before it.
    @discardableResult
    func drop(_ dragged: UUID, onto target: TodayRow) -> Bool {
        guard let all = today?.rows.map(\.id),
              let (above, below) = Clew.dropNeighbours(dragged: dragged, onto: target.id, in: listRows.map(\.id),
                                                        within: all)
        else { return false }
        // `place` keeps a moved row's place in its plan (SPEC 2026-11-15).
        return run { try $0.place(itemId: dragged, in: .today, after: above, before: below) }
    }

    /// Move Up / Move Down: one place in the row's own list (they stop at its ends).
    func move(_ row: TodayRow, by step: Int) {
        withAnimation(Self.moveAnimation) { moveOne(row, by: step) }
    }
    private func moveOne(_ row: TodayRow, by step: Int) {
        if isBelow(row) {
            let rows = goalsAndLater
            guard let index = rows.firstIndex(where: { $0.id == row.id }), rows.indices.contains(index + step) else { return }
            let others = rows.filter { $0.id != row.id }.map(\.id)
            let slot = index + step
            run { try $0.place(itemId: row.id, in: .goalsAndLater,
                               after: slot > 0 ? others[slot - 1] : nil,
                               before: slot < others.count ? others[slot] : nil) }
            return
        }
        let rows = listRows
        guard let index = rows.firstIndex(where: { $0.id == row.id }), canMove(row, by: step) else { return }
        drop(row.id, onto: rows[index + step])
    }
    /// Move Up / Move Down stop at the row's own list's ends, and on Today at its group's
    /// (priorities first, SPEC 2026-11-19).
    func canMove(_ row: TodayRow, by step: Int) -> Bool {
        if isBelow(row) {
            guard let index = goalsAndLater.firstIndex(where: { $0.id == row.id }) else { return false }
            return goalsAndLater.indices.contains(index + step)
        }
        let rows = listRows
        guard let index = rows.firstIndex(where: { $0.id == row.id }), rows.indices.contains(index + step) else { return false }
        return rows[index + step].item.priority == row.item.priority
    }
    /// Moves chosen from a menu slide the row to its new place (user, 2026-11-18); a
    /// drag lands where it was dropped, so it is not animated.
    static let moveAnimation = Animation.snappy(duration: 0.3)
    func moveToLater(_ row: TodayRow) { withAnimation(Self.moveAnimation) { _ = run { try $0.moveToLater(itemId: row.id) } } }

    // MARK: A day for Later (SPEC 2026-11-17)

    /// The hour a Clew day starts (4 a.m.).
    var rolloverHour: Int { clew?.rolloverHour ?? 4 }
    /// Today's Clew day (it starts at the rollover).
    var currentDay: LocalDay? { clew?.currentDay() }
    func canHaveDay(_ row: TodayRow) -> Bool { clew != nil && Clew.canHaveDay(row) }
    /// The day a Goals & Later row waits for.
    func waitingDay(_ row: TodayRow) -> LocalDay? { today?.waiting[row.id] }
    @discardableResult
    func setLaterDay(_ itemId: UUID, _ day: LocalDay?) -> Bool {
        withAnimation(Self.moveAnimation) { run { try $0.setLaterDay(itemId: itemId, day: day) } }
    }
    func laterDay(_ itemId: UUID) -> LocalDay? { (try? clew?.laterDay(itemId: itemId)) ?? nil }
    // MARK: Priority tasks (SPEC 2026-11-19)

    /// Marking or unmarking moves the row to its group, so it slides there.
    func setPriority(_ row: TodayRow, _ on: Bool) {
        withAnimation(Self.moveAnimation) { _ = run { try $0.setPriority(itemId: row.id, on) } }
    }
    /// Edit offers Priority for a task on Today, a habit, or one already marked.
    func canBePriority(_ item: Item) -> Bool {
        item.priority || today?.rows.contains { $0.id == item.id } == true
            || (item.kind == .habit && item.state == .active)
    }
    /// The row shows the mark: a priority on Today (Goals & Later shows none).
    func showsPriority(_ row: TodayRow) -> Bool { row.item.priority && !isBelow(row) }

    func moveToToday(_ row: TodayRow) { withAnimation(Self.moveAnimation) { _ = run { try $0.moveToToday(itemId: row.id) } } }
    func moveBack(_ row: TodayRow) { withAnimation(Self.moveAnimation) { _ = run { try $0.moveBack(itemId: row.id) } } }

    /// A row dropped in the two lists shown as one (SPEC 2026-11-15): `order` is the
    /// visible rows top to bottom with nil for the "Goals & Later" label; the dragged row
    /// moved from `from` to `to`. Above the label it is Today, below it Goals & Later;
    /// it lands in the gap it was dropped in.
    @discardableResult
    func drop(_ dragged: UUID, in order: [UUID?], from: Int, to: Int) -> Bool {
        guard order.indices.contains(from), order.indices.contains(to), from != to, order[from] == dragged else { return false }
        var moved = order
        moved.remove(at: from)
        moved.insert(dragged, at: to)
        let label = moved.firstIndex(where: { $0 == nil }) ?? moved.count
        guard let at = moved.firstIndex(of: dragged) else { return false }
        if at < label {
            let visible = moved[..<label].compactMap { $0 }
            let all = today?.rows.map(\.id) ?? []
            let (after, before) = Clew.insertNeighbours(at: at, in: visible, within: all, excluding: dragged)
            return run { try $0.place(itemId: dragged, in: .today, after: after, before: before) }
        }
        let below = moved[(label + 1)...].compactMap { $0 }
        let slot = at - label - 1
        let placed = run { try $0.place(itemId: dragged, in: .goalsAndLater,
                                        after: slot > 0 ? below[slot - 1] : nil,
                                        before: slot + 1 < below.count ? below[slot + 1] : nil) }
        // Refused: say why, when it is a habit or a task done today (SPEC 2026-11-17).
        // Only in place of the general line (a failed save keeps its own), and asked of
        // the list as it is now (the rollover may have just passed).
        if !placed, notice == Self.message(for: ClewError.notAllowed) {
            refresh()
            if let row = row(dragged), !isBelow(row), let reason = StaysOnToday.reason(for: row, moved: isMoved(row)) {
                notice = Self.message(for: reason)
            }
        }
        return placed
    }
    /// The note deleted last, for a few seconds: "Deleted note · Undo" (SPEC "Notes").
    var lastDeletedNote: UUID?
    @ObservationIgnored var lastDeletedNoteTask: Task<Void, Never>?

    /// What was taken back last on the Board, for a few seconds: "Not finished: “…” · Undo".
    private(set) var lastTakenBack: (taken: TakenBack, title: String)?
    @ObservationIgnored private var lastTakenBackTask: Task<Void, Never>?

    /// The task deleted last, for a few seconds: "Deleted “…” · Undo" (SPEC 2026-11-10).
    private(set) var lastDeleted: (id: UUID, title: String, isStep: Bool)?
    @ObservationIgnored private var lastDeletedTask: Task<Void, Never>?

    func delete(_ id: UUID) {
        let title = (try? clew?.item(id: id))??.title
        guard run({ try $0.deleteItem(itemId: id) }) else { return }
        guard let title else { return }
        showDeleted(id, title, isStep: false)
    }

    /// "Deleted “…” · Undo" for a few seconds, for a task or a step.
    private func showDeleted(_ id: UUID, _ title: String, isStep: Bool) {
        lastDeleted = (id, title, isStep)
        lastDeletedTask?.cancel()
        lastDeletedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, self?.lastDeleted?.id == id else { return }
            self?.lastDeleted = nil
        }
    }

    func undoDelete() {
        guard let deleted = lastDeleted else { return }
        lastDeleted = nil
        if deleted.isStep {
            run { try $0.undeleteStep(id: deleted.id) }
        } else {
            run { try $0.undeleteItem(itemId: deleted.id) }
        }
    }

    /// Settings › Trash (SPEC 2026-12-08): what was deleted in the last 30 days; nil if
    /// it could not be read (not shown as an empty Trash; Gemini review).
    func trash() -> [TrashEntry]? {
        guard let clew else { return nil }
        return try? clew.trash()
    }

    /// With what left the list after 30 days, for Empty Trash (SPEC 2026-12-26).
    func wholeTrash() -> TrashContents? {
        guard let clew else { return nil }
        return try? clew.wholeTrash()
    }

    /// Restore in Trash: as Undo would. Why it failed, if it did, for Trash to show; the
    /// menu's notice is left alone (Gemini review).
    func restore(_ entry: TrashEntry) -> String? {
        guard let clew else { return String(localized: "That didn't save. Try again.") }
        do {
            try clew.restore(entry)
            refresh()
            return nil
        } catch let error as ClewError {
            return Self.message(for: error)
        } catch {
            return String(localized: "That didn't save. Try again.")
        }
    }

    /// Delete for good in Trash, one thing or all (SPEC 2026-12-26): the words go from the
    /// data now, and from the copies Clew keeps in the background. All of them or, if one
    /// can't, none. Why it failed, if it did.
    func deleteForGood(_ entries: [TrashEntry]) -> String? {
        guard let clew else { return String(localized: "That didn't save. Try again.") }
        var items: [UUID] = [], notes: [UUID] = [], steps: [UUID] = []
        for entry in entries {
            switch entry.kind {
            case .item: items.append(entry.id)
            case .note: notes.append(entry.id)
            case .step: steps.append(entry.id)
            }
        }
        // Even if this fails: what is still in Trash then goes from the list.
        defer { if backups?.owesErasing == true { finishErasing() } }
        func delete() throws {
            // The AI's record first: a quit in between must not leave the names there.
            ai?.memory.forget(entries)
            try clew.deleteForGood(entries)
        }
        do {
            // Refused when it isn't what Trash showed, before anything goes or is written down.
            guard try Set(entries).isSubset(of: clew.wholeTrash().all) else { throw ClewError.notAllowed }
            // Written down before, so a quit right after can't leave the copies as they are.
            if let backups {
                try backups.erase(items: items, notes: notes, steps: steps, delete)
            } else {
                try delete()
            }
        } catch let error as ClewError {
            return Self.message(for: error)
        } catch {
            return String(localized: "That didn't save. Try again.")
        }
        // An Undo still on screen has nothing left to bring back.
        if let id = lastDeleted?.id, items.contains(id) || steps.contains(id) { lastDeleted = nil }
        if let id = lastDeletedNote, notes.contains(id) { lastDeletedNote = nil }
        refresh()   // takes down the alerts that name them too
        return nil
    }

    /// Once a day, and at launch: what a quit or a failure left.
    private func eraseIfOwed() {
        guard eraseTask == nil, let backups, let today = clew?.currentDay(), eraseTriedOn != today else { return }
        eraseTriedOn = today
        if backups.owesErasing { finishErasing() } else { erasing = .done }
    }

    /// Clears the copies, off the main thread, after a backup or an earlier run ends.
    private func finishErasing() {
        guard let store, let backups else { return }
        erasing = .running
        eraseRun += 1
        let run = eraseRun, earlier = eraseTask, backup = backupTask
        eraseTask = Task.detached(priority: .utility) { [weak self] in
            await earlier?.value
            await backup?.value
            let left = try? backups.finishErasing(store, at: Date())
            await MainActor.run { [weak self] in
                guard let self, self.eraseRun == run else { return }
                self.erasing = left.map { $0 == 0 ? .done : .left($0) } ?? .failed
                self.eraseTask = nil
                self.eraseIfOwed()      // a new day began meanwhile
                self.backUpIfNeeded()   // held back meanwhile
            }
        }
    }

    /// Files Clew once couldn't open and kept (SPEC 12); nil when there are none.
    var unopenedFiles: URL? { backups.flatMap { $0.hasUnopened ? $0.unopenedDirectory : nil } }

    /// Settings › History › Goals reached (SPEC 2026-12-09); nil if it could not be read.
    func goalsReached() -> [GoalReached]? {
        guard let clew else { return nil }
        return try? clew.goalsReached()
    }

    /// Settings › History › Daruma (SPEC "Daruma", 2026-12-10); nil if it could not be read.
    func darumaShelf() -> [Daruma]? {
        guard let clew else { return nil }
        return try? clew.darumaShelf()
    }

    /// Next round from Goals reached: why it failed, if it did, for the section to show.
    func startNextRound(goalId: UUID) -> String? {
        guard let clew else { return String(localized: "That didn't save. Try again.") }
        do {
            try clew.startNextRound(itemId: goalId)
            refresh()
            return nil
        } catch let error as ClewError {
            return Self.message(for: error)
        } catch {
            return String(localized: "That didn't save. Try again.")
        }
    }

    // MARK: - Steps in a task (SPEC 2026-11-21)

    /// The steps of the tasks on the list (tasks without steps are missing).
    private(set) var steps: [UUID: TaskSteps] = [:]
    func steps(of id: UUID) -> TaskSteps? { steps[id].flatMap { $0.isEmpty ? nil : $0 } }
    /// A task's steps for its details, also once it has left the list (the rollover).
    func allSteps(of id: UUID) -> [TaskSteps.Entry] {
        steps[id]?.entries ?? ((try? clew?.steps(taskId: id))?.entries ?? [])
    }

    /// Which tasks are unfolded: a setting of this Mac, not part of the task (SPEC).
    private(set) var unfolded: Set<UUID> = AppModel.loadUnfolded()
    private static let unfoldedKey = "unfoldedTasks"
    /// Where folds are kept; the debug harnesses use their own, never the app's.
    static var foldDefaults = UserDefaults.standard
    private static func loadUnfolded() -> Set<UUID> {
        Set((foldDefaults.stringArray(forKey: unfoldedKey) ?? []).compactMap(UUID.init(uuidString:)))
    }
    func isUnfolded(_ id: UUID) -> Bool { unfolded.contains(id) }
    /// The step being renamed in the list (right-click › Rename, SPEC 2026-11-22).
    var renamingStep: UUID?
    func setUnfolded(_ id: UUID, _ on: Bool) {
        guard on != unfolded.contains(id) else { return }
        if on { unfolded.insert(id) } else { unfolded.remove(id) }
        Self.foldDefaults.set(unfolded.map(\.uuidString).sorted(), forKey: Self.unfoldedKey)
    }

    /// Also on a task done today: adding a step reopens it (*changed* 2026-11-22, *user*).
    /// Never on a task done on an earlier day.
    func canAddStep(_ row: TodayRow) -> Bool {
        // Done today only: every tick is today's (review).
        Clew.canHaveSteps(row.item) && (row.progressAmount == 0 || (row.isDone && row.progressAmount == row.todayAmount))
    }

    @discardableResult
    func addStep(to taskId: UUID, title: String) -> Bool {
        // Reopening undoes the task's tick: its unsent memory events go too.
        let reopened = row(taskId).flatMap { $0.isDone ? $0.lastTickToday?.id : nil }
        guard run({ try $0.addStep(taskId: taskId, title: title) }) else { return false }
        ai?.untick(reopened)
        if reopened != nil, ratingPrompt?.itemId == taskId { ratingPrompt = nil }
        return true
    }

    /// + or Add all on a suggestion: added as typing it would, and remembered (SPEC "Memory").
    @discardableResult
    func addSuggestedStep(to taskId: UUID, title: String) -> Bool {
        let before = Set(allSteps(of: taskId).map(\.step.id))
        guard addStep(to: taskId, title: title) else { return false }
        if let added = allSteps(of: taskId).first(where: { !before.contains($0.step.id) }), let task = item(taskId) {
            ai?.suggested(added.step.id)
            remember(.suggestionAdded, task, step: added.step.title)
        }
        return true
    }

    // MARK: - Memory (SPEC "Memory")

    func item(_ id: UUID) -> Item? { row(id)?.item ?? ((try? clew?.item(id: id)) ?? nil) }

    /// What the person did, for Clew's notes: only while AI is ready, and text only for
    /// a task not from the web (docs/AGENT.md §7).
    func remember(_ kind: ActivityEvent.Kind, _ task: Item, step: String? = nil, value: Int? = nil, tick: UUID? = nil) {
        ai?.record(kind, task: task.title, typed: task.fromWeb == .no, step: step, value: value, tick: tick,
                   item: task.id)
    }
    @discardableResult
    func renameStep(_ id: UUID, _ title: String) -> Bool { run { try $0.renameStep(id: id, title: title) } }
    func moveStep(_ id: UUID, toOpenIndex index: Int) { run { try $0.moveStep(id: id, toOpenIndex: index) } }

    func deleteStep(_ step: Step) {
        guard run({ try $0.deleteStep(id: step.id) }) else { return }
        if ai?.memory.activity.isSuggested(step.id) == true, let task = item(step.taskId) {
            remember(.suggestedStepDeleted, task, step: step.title)
        }
        showDeleted(step.id, step.title, isStep: true)
    }

    /// A step's circle: tick it, or untick it (on a done task that unticks the task too).
    func tapStep(_ entry: TaskSteps.Entry) {
        if entry.isDone {
            let taskTick = row(entry.step.taskId).flatMap { $0.isDone ? $0.lastTickToday?.id : nil }
            if run({ try $0.untickStep(id: entry.step.id) }) {
                ai?.untick(entry.step.id)
                ai?.untick(taskTick)
            }
            if ratingPrompt?.itemId == entry.step.taskId { ratingPrompt = nil }
        } else {
            var finished: CheckIn?
            guard run({ finished = try $0.tickStep(id: entry.step.id) }) else { return }
            if let task = item(entry.step.taskId) {
                // The last step finishing the task shares the task's tick, so unticking the
                // task drops both (review).
                remember(.stepTicked, task, step: entry.step.title, tick: finished?.id ?? entry.step.id)
                if let finished { remember(.taskTicked, task, tick: finished.id) }
            }
            // The last step finished the task: as its own tick does.
            if finished != nil, let row = row(entry.step.taskId), Clew.hintsRatingAfterTick(row.item) {
                offerRating(itemId: row.id)
            }
        }
    }
    func nextRound(_ row: TodayRow) { run { try $0.startNextRound(itemId: row.id) } }
    func dismissCelebration(_ row: TodayRow) { dismissedCelebrations.insert(row.id) }

    // MARK: - The Daruma moment (SPEC "Daruma", "The moment")

    /// Earned today and not celebrated yet, read at each refresh.
    private(set) var darumaNews = DarumaNews(toCelebrate: [], earned: [])
    /// Shown now in the line above Today's rows, 4 s each.
    private(set) var darumaShowing: Daruma?
    /// Goals whose congratulation paints the right eye now.
    private(set) var darumaEyePainting: Set<UUID> = []
    /// Today's list is on screen (not a details page or another page of the menu).
    var listShown = false {
        // Gone, it has no rows in view; shown again, it reports them as it lays them out.
        didSet { if listShown { playDaruma() } else { rowsInView = []; stopDaruma() } }
    }
    @ObservationIgnored private var darumaPlayer: Task<Void, Never>?
    /// The rows wholly in view on the list, which reports them as it scrolls: a goal
    /// round waits, its right eye blank, until its row is in view, so the eye is painted
    /// in front of you (GPT Astra review of step 2).
    @ObservationIgnored var rowsInView: Set<UUID> = [] {
        didSet {
            guard rowsInView != oldValue, isMenuOpen, listShown, !darumaNews.toCelebrate.isEmpty, let clew else { return }
            dropOtherDays(clew)
            announceDaruma(paintRoundsInView(clew))
        }
    }

    /// The goal has a round reached today and not celebrated yet: its congratulation keeps
    /// the right eye blank for the moment to paint.
    func darumaRoundWaits(_ goal: UUID) -> Bool {
        darumaNews.toCelebrate.contains { if case .goalRound(goal, _) = $0.kind { true } else { false } }
    }
    /// How long each one shows; the checks shorten it.
    @ObservationIgnored var darumaSeconds: Double = 4

    /// Between a refresh and its news: a goal's Daruma that appears now waits for it.
    private(set) var darumaNewsPending = false
    @ObservationIgnored private var darumaReads = 0

    /// The shelf reads the whole history (about 60 ms for three years of a dozen ticks a
    /// day: GPT Astra review), so it is read off the main actor; only the latest read counts.
    private func readDarumaNews(_ clew: Clew) {
        darumaReads += 1
        let read = darumaReads
        darumaNewsPending = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let news = try? clew.darumaNews()
            await MainActor.run { self?.applyDarumaNews(news, read: read) }
        }
    }

    private func applyDarumaNews(_ news: DarumaNews?, read: Int) {
        guard read == darumaReads else { return }
        darumaNewsPending = false
        guard let news else { return }
        darumaNews = news
        // One no longer earned (undone while it shows) leaves the line.
        if let showing = darumaShowing, !news.earned.contains(showing.id) { darumaShowing = nil }
        playDaruma()
    }

    /// While the menu shows its list: the goal rounds' eyes at once, with the first of the
    /// others; then the others one after another. Each is added to the celebrated ones as
    /// it starts showing; what is not shown waits for the next opening that day.
    func playDaruma() {
        guard isMenuOpen, listShown, let clew else { return }
        guard !darumaNews.toCelebrate.isEmpty else { return }
        // While one shows in the line, a round in view is still painted at once (GPT Astra
        // review: it waited for the line's 4 s).
        guard darumaPlayer == nil else {
            dropOtherDays(clew)
            announceDaruma(paintRoundsInView(clew))
            return
        }
        startNextDaruma(clew)
        guard darumaShowing != nil else { return }
        darumaPlayer = Task { @MainActor [weak self] in
            while let self, let showing = self.darumaShowing {
                try? await Task.sleep(for: .seconds(self.darumaSeconds))
                guard !Task.isCancelled else { return }
                self.darumaNews.toCelebrate.removeAll { $0.id == showing.id }
                self.darumaShowing = nil
                self.startNextDaruma(clew)
            }
            self?.darumaPlayer = nil
        }
    }

    private func startNextDaruma(_ clew: Clew) {
        dropOtherDays(clew)
        var announced = paintRoundsInView(clew)
        // The others in the table's order; a round out of view stays queued meanwhile.
        while let next = darumaNews.toCelebrate.first(where: { !Self.isGoalRound($0) }) {
            guard (try? clew.markDarumaCelebrated(next.id)) != nil else {
                darumaNews.toCelebrate.removeAll { $0.id == next.id }
                continue
            }
            darumaShowing = next
            announced.append(next.name)
            break
        }
        announceDaruma(announced)
    }

    /// Only today's: one still queued at the rollover is added quietly by the next read
    /// (GPT Astra review).
    private func dropOtherDays(_ clew: Clew) {
        let today = clew.currentDay()
        // Changed only when there is one: the list redraws on any change (GPT Astra review).
        if darumaNews.toCelebrate.contains(where: { $0.day != today }) {
            darumaNews.toCelebrate.removeAll { $0.day != today }
        }
    }

    private static func isGoalRound(_ d: Daruma) -> Bool {
        if case .goalRound = d.kind { true } else { false }
    }

    /// Paints the right eye of each waiting round whose row is in view; returns their names.
    private func paintRoundsInView(_ clew: Clew) -> [String] {
        var painted: [String] = []
        for round in darumaNews.toCelebrate {
            guard case let .goalRound(goal, _) = round.kind, rowsInView.contains(goal) else { continue }
            darumaNews.toCelebrate.removeAll { $0.id == round.id }
            // Shown only once it is kept: if the setting cannot be written it is not shown,
            // and comes again (GPT Astra review).
            guard (try? clew.markDarumaCelebrated(round.id)) != nil else { continue }
            darumaEyePainting.insert(goal)
            painted.append(round.name)
            // Painted once: a row drawn again later shows it painted, not painting.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.darumaEyePainting.remove(goal)
            }
        }
        return painted
    }

    private func announceDaruma(_ names: [String]) {
        guard !names.isEmpty else { return }
        let list = names.formatted(.list(type: .and))
        AccessibilityNotification.Announcement(String(localized: "Daruma earned: \(list)")).post()
    }

    private func stopDaruma() {
        darumaPlayer?.cancel()
        darumaPlayer = nil
        if let showing = darumaShowing { darumaNews.toCelebrate.removeAll { $0.id == showing.id } }
        darumaShowing = nil
        darumaEyePainting = []
    }

    /// The page title for a pasted link, or nil.
    func fetchTitle(for url: URL) async -> String? {
        titleFetches += 1
        lastTitleFetch = url
        return await loadTitle(url)
    }

    /// How long typing must pause before a link in the box is loaded.
    static let typingPause: Duration = .milliseconds(400)
    /// Page loads started, for the new-task check.
    private(set) var titleFetches = 0
    private(set) var lastTitleFetch: URL?
    /// The page load itself; the new-task check swaps it for one that stays off the network.
    @ObservationIgnored var loadTitle: (URL) async -> String? = { await TitleFetcher.title(for: $0) }

    /// The title for a link in an entry box, loaded once typing pauses: a link typed key
    /// by key is a new link at every key, and only the one the user stops at is loaded.
    /// Nil if the box changed meanwhile (the caller cancels this task).
    func fetchTitleOnceTypingPauses(for url: URL) async -> String? {
        try? await Task.sleep(for: Self.typingPause)
        guard !Task.isCancelled else { return nil }
        return await fetchTitle(for: url)
    }

    @discardableResult
    func add(_ new: NewItem) -> Bool {
        if new.slot != nil, blockAlerts { askForNotifications() }      // asked when a slot is saved
        return run { try $0.addItem(new) }
    }

    @discardableResult
    func edit(_ id: UUID, _ edit: ItemEdit) -> Bool {
        if case .set(let slot) = edit.slot, slot != nil, blockAlerts { askForNotifications() }
        return run { try $0.editItem(id: id, edit) }
    }

    /// Replaced only by the debug click test, so it never opens a browser.
    @ObservationIgnored var urlOpener: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }

    func open(_ url: URL) {
        // Core only accepts http(s) URLs, so nothing but a web page can open here.
        urlOpener(url)
    }

    @discardableResult
    func run(_ command: (Clew) throws -> Any?) -> Bool {
        guard let clew else { return false }
        do {
            _ = try command(clew)
            notice = nil
            refresh()
            return true
        } catch let error as ClewError {
            notice = Self.message(for: error)
            return false
        } catch {
            notice = String(localized: "That didn't save. Try again.")
            return false
        }
    }

    static func message(for reason: StaysOnToday) -> String {
        switch reason {
        case .habit: String(localized: "Habits stay on Today. Change when it repeats in Edit.")
        case .doneToday: String(localized: "Done today. Undo the tick to move it.")
        }
    }

    static func message(for error: ClewError) -> String {
        switch error {
        case .emptyTitle: String(localized: "Give it a name.")
        case .shortcutTaken: String(localized: "The other shortcut already uses this one.")
        case .titleTooLong(let max): String(localized: "Keep the name under \(max) characters.")
        case .invalidURL: String(localized: "Links must start with http:// or https://.")
        case .invalidTarget: String(localized: "Pick a total between 1 and 100,000.")
        case .invalidSchedule: String(localized: "Pick at least one day.")
        case .reminderTimePassed: String(localized: "That time has passed today.")
        case .goalReached: String(localized: "Goal reached! Start a next round or raise the target.")
        case .itemNotFound, .checkInNotFound, .notAllowed, .tooManyEntries, .alreadyDone, .onlyLeft: String(localized: "That can't be done right now.")
        case .listTurnedOff: String(localized: "That list is turned off in Settings › General.")
        case .focusRunning: String(localized: "A focus timer is already running. Stop it first.")
        case .invalidMinutes(let max): String(localized: "Pick between 1 and \(max) minutes.")
        case .tooManyPriorities(let max): String(localized: "Up to \(max) priorities. Finish or unmark one first.")
        case .taskChanged: String(localized: "This task has changed.")
        }
    }

    // MARK: - Time

    /// Today's answer, the evening dot, and the timer that brings the dot at its hour.
    private func readFeeling(_ clew: Clew, list: TodayList) {
        feeling = try? clew.feelingToday(list: list)
        // Saved and read back: the box shows the stored text again (typed since: kept).
        if diaryDraft == feeling?.diary { diaryDraft = nil }
        // Off is nil: `try?` would turn it into the default (GPT 6.3 review).
        do { lookBackInviteHour = try clew.lookBackInviteHour() } catch { }
        // One instant for all of the dot: read apart, 9 PM could fall between two reads
        // (GPT 6.3 review).
        let now = self.now()
        // The panel is for the day it opened on: the rollover closes it.
        if feelingOpen, feelingDay != feeling?.day { closeFeeling() }
        if feelingOpen, let day = feelingDay, invitedNow(clew, day, at: now) { lookedBackOn = day }
        lookBackInvite = feeling.map { (try? clew.lookBackInviteShows($0, opened: lookedBackOn == $0.day, at: now)) ?? false } ?? false
        inviteTimer?.invalidate()
        inviteTimer = nil
        if let day = feeling?.day, let start = try? clew.lookBackInviteStart(of: day), start > now {
            let timer = Timer(fire: Date().addingTimeInterval(max(0, start.timeIntervalSince(self.now())) + 0.5), interval: 0,
                              repeats: false) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            timer.tolerance = 5
            RunLoop.main.add(timer, forMode: .common)
            inviteTimer = timer
        }
    }

    /// The evening of `day` has begun (the dot's hour passed).
    private func invitedNow(_ clew: Clew, _ day: LocalDay, at now: Date) -> Bool {
        guard let start = try? clew.lookBackInviteStart(of: day) else { return false }
        return now >= start
    }

    /// The Reflect button: opens the panel (closing What next?'s), or closes it.
    func toggleFeeling() {
        if feelingOpen { return closeFeeling() }
        guard let clew, let feeling else { return }
        // A closing the person did not choose there: nothing recorded (SPEC).
        whatNext.close()
        feelingDay = feeling.day
        feelingShowsAll = false
        feelingOpen = true
        // Opening it in the evening clears that evening's dot.
        if invitedNow(clew, feeling.day, at: now()) {
            lookedBackOn = feeling.day
            lookBackInvite = false
        }
    }

    /// Esc, the button, the menu closing, leaving the list, the rollover, What next?.
    func closeFeeling() {
        // What was typed is kept (no Save button); after the day ended it writes nothing.
        // No refresh from here: this can run inside one (the rollover).
        saveDiary(refresh: false)
        diaryDraft = nil
        feelingOpen = false
        feelingDay = nil
        feelingShowsAll = false
        feelingBounce = nil
    }

    /// A face: picks that level, or clears it when it is the one marked. After the day
    /// ended it changes nothing, and the refresh after it closes the panel (readFeeling).
    func pickFeeling(_ level: Int) {
        guard let day = feelingDay else { return }
        let clearing = feeling?.level == level
        var written = false
        _ = run { clew in written = try clew.setFeeling(clearing ? nil : level, on: day) }
        guard written else { return }
        feelingBounce = clearing ? nil : level
        if !clearing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                if self?.feelingBounce == level { self?.feelingBounce = nil }
            }
        }
    }

    /// An item under Today's best?: stars it, moves the star to it, or unstars it.
    func pickBest(_ itemId: UUID) {
        guard let day = feelingDay else { return }
        _ = run { clew in try clew.setBest(self.feeling?.best == itemId ? nil : itemId, on: day) }
    }

    /// Typing in the diary: saved half a second after the last change, and when the
    /// panel closes. Never more than the box takes (1,000, as it counts).
    func editDiary(_ text: String) {
        guard feelingDay != nil, DayDiary.fits(text), text != diaryText else { return }
        diaryDraft = text
        diarySave?.cancel()
        diarySave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveDiary(refresh: true)
        }
    }

    /// Writes what was typed. After the day ended nothing is written, and the refresh
    /// closes the panel (readFeeling), as a face clicked then.
    func saveDiary(refresh: Bool) {
        diarySave?.cancel()
        diarySave = nil
        guard let clew, let day = feelingDay, let text = diaryDraft else { return }
        do {
            // Read back at once: a panel reopened before the next refresh shows it
            // (Gemini review: it showed the older text, and typing then overwrote it).
            if try clew.setDiary(text, on: day), feeling?.day == day { feeling?.diary = text }
        } catch {
            notice = String(localized: "That didn't save. Try again.")
        }
        if refresh { self.refresh() }
    }

    func setLookBackInviteHour(_ hour: Int?) { run { try $0.setLookBackInviteHour(hour) } }

    /// Today's list changes at the rollover hour. Timers can be late after sleep or App
    /// Nap, so wake, clock and time-zone changes, and opening the list also refresh.
    private func scheduleRollover() {
        guard let clew else { return }
        rolloverTimer?.invalidate()
        // In so many seconds by Clew's clock, as the other timers. A refresh that read the
        // list just before the rollover and got here just after it refreshes again now
        // (GPT 6.3 review: the panel stayed open a day): the next rollover is read before
        // the day, so a rollover between the two reads shows as late. Once a day: a list
        // that keeps failing to load must not refresh in a loop.
        let next = clew.nextRolloverInstant().timeIntervalSince(now())
        let current = clew.currentDay()
        let late = today.map { $0.day != current } ?? false
        let soon = late && lateRefreshFor != current
        if soon { lateRefreshFor = current }
        let fireAt = Date().addingTimeInterval(soon ? 0.2 : max(1, next + 1))
        let timer = Timer(fire: fireAt, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        rolloverTimer = timer
    }

    /// Refreshes the moment focus or break time is up, so the row asks "Done?" and an
    /// over break ends even with the list closed.
    private func scheduleFocusEnd() {
        focusEndTimer?.invalidate()
        focusEndTimer = nil
        let now = now()
        guard let endsAt = focus?.endsAt, endsAt > now else { return }
        // In so many seconds, not at a wall-clock date: Clew's clock may differ from it.
        let timer = Timer(fire: Date().addingTimeInterval(endsAt.timeIntervalSince(now) + 0.5), interval: 0,
                          repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        focusEndTimer = timer
    }

    /// Refreshes at the next block start or end, so a block ticks the moment it ends
    /// (and the timeline shows it running) even with the list closed. One that passed
    /// `since` the refresh began may have been read too early: another refresh, at once.
    private func scheduleBlockEdge(since: Date) {
        blockEdgeTimer?.invalidate()
        blockEdgeTimer = nil
        let now = now()
        let edges = (timeline?.blocks ?? []).flatMap { [$0.block.start, $0.block.end] }.filter { $0 > since }
        guard let next = edges.min() else { return }
        let timer = Timer(fire: Date().addingTimeInterval(max(0, next.timeIntervalSince(now)) + 0.5), interval: 0,
                          repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        blockEdgeTimer = timer
    }

    private func tickWhileFocusing() {
        guard focus != nil else {
            focusTick?.invalidate()
            focusTick = nil
            return
        }
        clockTick = now()
        guard focusTick == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in if let self { self.clockTick = self.now() } }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        focusTick = timer
    }

    private func observeSystemTime() {
        let workspace = NSWorkspace.shared.notificationCenter
        systemObservers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        let center = NotificationCenter.default
        systemObservers.append(center.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            NSTimeZone.resetSystemTimeZone()
            Task { @MainActor in self?.refresh() }
        })
        systemObservers.append(center.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
    }
}

/// Why the data didn't open (SPEC 12): said plainly, never "your data is safe".
struct DataTrouble: Equatable {
    enum Reason: Equatable {
        /// Saved by a newer Clew; nothing was changed.
        case newerVersion
        /// The copy before an update failed, so the data wasn't changed.
        case updateCopyFailed(String)
        /// The file couldn't be opened or read.
        case cannotOpen(String)
        /// The file is gone or empty, though Clew has been used here (its backups are there).
        case missing
    }
    let reason: Reason
    /// The data file, if its place is known: its backups and Show in Finder.
    let databaseURL: URL?

    init(reason: Reason, databaseURL: URL?) {
        self.reason = reason
        self.databaseURL = databaseURL
    }

    init(_ error: any Error, databaseURL: URL?) {
        switch error {
        case StoreOpenError.newerVersion: reason = .newerVersion
        case StoreOpenError.updateCopyFailed(let detail): reason = .updateCopyFailed(detail)
        case StoreOpenError.missing: reason = .missing
        default: reason = .cannotOpen(error.localizedDescription)
        }
        self.databaseURL = databaseURL
    }
}
