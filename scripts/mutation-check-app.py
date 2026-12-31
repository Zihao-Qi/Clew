#!/usr/bin/env python3
"""Mutation check for the app's debug checks (AGENTS.md rule 1 for App/Clew).

Each entry breaks one rule in the app on purpose, rebuilds the Debug app, runs the
named debug check and expects a FAIL. "SURVIVED" means no check noticed: add or fix a
check. The source is always restored and the app rebuilt at the end. Each mutation
rebuilds the app (about a minute), so GitHub runs only the entries a pull request
touches (.github/workflows/broken-copies.yml); `--patterns` is fast and only checks
that every entry still matches its source once.

  python3 -I scripts/mutation-check-app.py .                 # all
  python3 -I scripts/mutation-check-app.py . --only Notes    # names containing "Notes"
  python3 -I scripts/mutation-check-app.py . --patterns
  python3 -I scripts/mutation-check-app.py . --changed       # only what this branch changed (--list: just name them)
  python3 -I scripts/mutation-check-app.py . --changed --part 1/3 --throwaway   # one of three parts, in a copy
      # nobody keeps (GitHub): the app isn't rebuilt at the end
"""
import pathlib
import signal
import subprocess
import sys

A = "App/Clew/"
AI, NOTES, STEPS, MAKEUP = "CLEW_AI_CHECK", "CLEW_NOTES_TEST", "CLEW_STEPS_TEST", "CLEW_MAKEUP_TEST"
EVENT = "CLEW_EVENT_TEST"
NEWTASK = "CLEW_NEWTASK_TEST"
ARTICLES = "CLEW_ARTICLES_TEST"
DAYS = "CLEW_DAYS_TEST"
TRASH = "CLEW_TRASH_TEST"
KEYS = "CLEW_KEYS_TEST"
LABELS = "CLEW_LABELS_TEST"
OTHERDAYS = "CLEW_OTHERDAYS_TEST"
DARUMA = "CLEW_DARUMA_TEST"
MOMENT = "CLEW_DARUMA_MOMENT_TEST"
FEELING = "CLEW_FEELING_TEST"
BOARD = "CLEW_BOARD_TEST"
DATA = "CLEW_DATA_TEST"
NOTIFY = "CLEW_NOTIFY_TEST"
HEIGHT = "CLEW_HEIGHT_TEST"

M = [
    # The menu as tall as the screen (user, 2026-12-28).
    ("Height: the bar isn't counted", A + "TodayListView.swift", "                   - barHeight - Self.screenMargin)", "                   - Self.screenMargin)", HEIGHT),
    ("Height: what is above the list isn't measured", A + "TodayListView.swift", "action: { topHeight = $0 }", "action: { _ in }", HEIGHT),
    ("Height: a line under the list isn't measured", A + "TodayListView.swift", "action: { linesHeight = $0 }", "action: { _ in }", HEIGHT),
    ("Height: the panel's own line isn't counted", A + "TodayListView.swift", " - (showsPanel ? Self.panelGap : 0)\n", "\n", HEIGHT),
    ("Height: a drag scrolls on to the lists", A + "TodayListView.swift", "max(scroller.maxOffset - (showsLists ? listsHeight : 0), scroller.offset)", "scroller.maxOffset", HEIGHT),
    ("Height: a drag begun at the end jumps back up", A + "TodayListView.swift", "max(scroller.maxOffset - (showsLists ? listsHeight : 0), scroller.offset)", "scroller.maxOffset - (showsLists ? listsHeight : 0)", HEIGHT),
    ("Height: the list grows past its limit", A + "ListScroller.swift", "min(rows.height, limit)", "rows.height", HEIGHT),
    ("Height: a short list takes all the room", A + "ListScroller.swift", "fills ? limit : min(rows.height, limit)", "limit", HEIGHT),
    ("Height: the menu shrinks under a dragged task", A + "TodayListView.swift", "fills: scrolledAtDrag)", "fills: false)", HEIGHT),
    ("Height: the menu stays tall after a drop", A + "TodayListView.swift", "        scrolledAtDrag = false\n", "", HEIGHT),
    ("Height: a still drag lands where the rows were", A + "TodayListView.swift", "scroller.onScroll = { gapFollowsRows() }", "scroller.onScroll = { }", HEIGHT),
    ("Height: a closed menu keeps a task held", A + "TodayListView.swift", "{ endDrag(); scroller.offset = 0 }", "{ scroller.offset = 0 }", HEIGHT),
    ("Height: the list moves away from a held task's gap", A + "TodayListView.swift", "if new.minY != old.minY { gapFollowsRows() }", "", HEIGHT),
    ("Height: a line hides the arrow keys' row", A + "TodayListView.swift", "if new.height < old.height, let id = keyRow {", "if false, let id = keyRow {", HEIGHT),
    ("Height: a line takes the list back to the arrow keys' row", A + "TodayListView.swift", "guard let frame = ownFrame(id), frame.minY >= rowsViewport.minY - 1,\n", "guard let frame = ownFrame(id),\n", HEIGHT),
    ("Height: a line above the list moves the gap", A + "TodayListView.swift", " - (rowsViewport.minY - dragListTop) }", " }", HEIGHT),
    ("Height: the list reopens scrolled down", A + "TodayListView.swift", "{ endDrag(); scroller.offset = 0 }", "{ endDrag() }", HEIGHT),
    ("Height: the first layout forgets the timeline", A + "TodayListView.swift", "max(topHeight, showsTimeline ? TimelineMetrics.height : 0)", "topHeight", HEIGHT),
    ("Height: a list that starts to scroll is rebuilt", A + "TodayListView.swift", "                .scrollBounceBehavior(.basedOnSize)\n            }\n", "                .scrollBounceBehavior(.basedOnSize)\n            }\n            .id(listScrolls)\n", HEIGHT),
    ("Height: a row out of sight opens its peek", A + "CollectionPeek.swift", "            if let list = view.enclosingScrollView { shown", "            if false, let list = view.enclosingScrollView { shown", HEIGHT),
    ("Height: a row half out of sight counts whole", A + "CollectionPeek.swift", "{ shown = shown.intersection(list.convert(list.bounds, to: nil)) }", "{ if !shown.intersects(list.convert(list.bounds, to: nil)) { shown = .null } }", HEIGHT),
    ("Height: scrolling leaves the peek open", A + "ListScroller.swift", "            PeekController.shared.listScrolled()\n", "", HEIGHT),
    ("Height: a shorter list closes the peek", A + "TodayListView.swift", "                reportRowsInView()\n                // The whole list moved;", "                reportRowsInView(); PeekController.shared.listScrolled()\n                // The whole list moved;", HEIGHT),
    ("Height: a line takes the list down to the arrow keys' row", A + "TodayListView.swift", "frame.minY >= rowsViewport.minY - 1,\n              frame.maxY <= rowsViewport.maxY + lost + 1 else", "frame.minY >= rowsViewport.minY - 1 else", HEIGHT),
    # Data safety (SPEC 12)
    ("Notify trigger in local time", A + "NotificationsAdapter.swift", "var when = planned.triggerComponents\n", "var when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: planned.fireAt)\n", NOTIFY),
    ("Notify trigger pinned to the zone", A + "NotificationsAdapter.swift", "var when = planned.triggerComponents\n", "var when = Calendar.current.dateComponents([.timeZone, .year, .month, .day, .hour, .minute, .second], from: planned.fireAt)\n", NOTIFY),
    ("Notify shown set again", A + "NotificationsAdapter.swift", "NotificationPlanner.capped(plan.filter(memory.allows))", "NotificationPlanner.capped(plan)", NOTIFY),
    ("Notify showings not worked out", A + "NotificationsAdapter.swift", "        memory.markShown(pending: Set(pending.keys), inCenter: isOn ? inCenter : [], now: now(), zone: zone())\n", "", NOTIFY),
    ("Notify memory not kept", A + "NotificationsAdapter.swift", "        if memory != remembered { Self.save(memory) }\n    }", "    }", NOTIFY),
    ("Notify refused one remembered", A + "NotificationsAdapter.swift", "if (try? await center.add(request)) != nil { memory.set(planned) }", "try? await center.add(request); memory.set(planned)", NOTIFY),
    ("Notify taken back one remembered", A + "NotificationsAdapter.swift", "            remove.forEach { memory.takenBack($0) }\n", "", NOTIFY),
    ("Notify buttons not in the fingerprint", A + "NotificationsAdapter.swift", "body: content.body, category: category)", "body: content.body, category: \"\")", NOTIFY),
    ("Notify calendar not named", A + "NotificationsAdapter.swift", "        if macCalendar != .gregorian {\n", "        if macCalendar != .gregorian, false {\n", NOTIFY),
    ("Notify clock time pinned with its calendar", A + "NotificationsAdapter.swift", "when.timeZone ?? .autoupdatingCurrent\n", "when.timeZone ?? .current\n", NOTIFY),
    ("Notify off not noticed before the time", A + "NotificationsAdapter.swift", "            memory.notificationsAreOff()\n", "", NOTIFY),
    ("Notify off forgets what was due", A + "NotificationsAdapter.swift", "        memory.markShown(pending: Set(pending.keys), inCenter: isOn ? inCenter : [], now: now(), zone: zone())\n", "        if isOn { memory.markShown(pending: Set(pending.keys), inCenter: isOn ? inCenter : [], now: now(), zone: zone()) }\n", NOTIFY),
    ("Notify off counts a listing", A + "NotificationsAdapter.swift", "inCenter: isOn ? inCenter : []", "inCenter: inCenter", NOTIFY),
    ("Notify off not kept before the time", A + "NotificationsAdapter.swift", "            if memory != remembered { Self.save(memory) }\n            return\n", "            return\n", NOTIFY),
    ("Notify waiting one's instant not updated", A + "NotificationsAdapter.swift", "        for (id, planned) in wanted where !add.contains(id) { memory.set(planned) }\n", "", NOTIFY),
    ("Notify listed ignored", A + "NotificationsAdapter.swift", "let inCenter = Set(await center.deliveredIds())", "let inCenter = Set<String>()", NOTIFY),
    ("Notify body not in the fingerprint", A + "NotificationsAdapter.swift", "title: content.title, body: content.body, category: category)", "title: content.title, body: \"\", category: category)", NOTIFY),
    ("Notify shown ones take a place", A + "NotificationsAdapter.swift", "NotificationPlanner.capped(plan.filter(memory.allows))", "NotificationPlanner.capped(plan).filter(memory.allows)", NOTIFY),
    ("Notify no cap", A + "NotificationsAdapter.swift", "NotificationPlanner.capped(plan.filter(memory.allows))", "plan.filter(memory.allows)", NOTIFY),
    ("Data trouble not shown", A + "ClewApp.swift", "if let trouble = model.dataTrouble {", "if let trouble = model.dataTrouble, false {", DATA),
    ("Data recovery doesn't reopen", A + "AppModel.swift", "        tryAgain()\n        return nil\n", "        return nil\n", DATA),
    ("Data Try again does nothing", A + "AppModel.swift", "        guard clew == nil else { return }\n        reopen?(false)\n", "        guard clew == nil else { return }\n", DATA),
    ("Data Restore without asking", A + "DataTroubleView.swift", "Button(\"Restore\") { confirming = entry }", "Button(\"Restore\") { message = model.recover(entry); reload() }", DATA),
    ("Data missing said as can't be opened", A + "AppModel.swift", "        case StoreOpenError.missing: reason = .missing\n", "", DATA),
    ("Data put back isn't looked for", A + "AppModel.swift", "        lookForMissingData()\n", "", DATA),
    ("Data still missing opened all the same", A + "AppModel.swift", "let url = trouble.databaseURL,\n              !Backups.isMissingOrEmpty(url) else", "trouble.databaseURL != nil else", DATA),
    ("Data empty taken for put back", A + "AppModel.swift", "!Backups.isMissingOrEmpty(url) else", "FileManager.default.fileExists(atPath: url.path) else", DATA),
    ("Data empty said as missing", A + "DataTroubleView.swift", "if trouble.databaseURL.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {", "if false {", DATA),
    ("Data back by now replaced by the backup", A + "AppModel.swift", "        if lookForMissingData() { return nil }\n", "", DATA),
    ("Data missing: a failure stays under another backup", A + "DataTroubleView.swift", "        chosen = entry\n        message = nil\n", "        chosen = entry\n", DATA),
    ("Data Start fresh without asking", A + "DataTroubleView.swift", "Button { (asksFresh, message) = (true, nil) } label:", "Button { model.startFresh() } label:", DATA),
    ("Data Start fresh only tries again", A + "AppModel.swift", "notify: notify, fresh: $0)", "notify: notify, fresh: $0 && false)", DATA),
    ("Data missing offers the oldest backup", A + "DataTroubleView.swift", "{ chosen = backups.first }", "{ chosen = backups.last }", DATA),
    ("Data missing restores the newest whatever is chosen", A + "DataTroubleView.swift", "model.recover(chosen)", "model.recover(backups[0])", DATA),
    ("Data a failed Restore says Restored", A + "AppModel.swift", "            guard restored else { return String(localized: \"Restore failed. Your data is as it was. Try again.\") }\n", "", DATA),
    ("Data a Restore that worked says it failed", A + "AppModel.swift", "do { restored = try Backups.applyPendingRestore(", "do { _ = try Backups.applyPendingRestore(", DATA),
    ("Data a backup damaged at the swap closes the data", A + "AppModel.swift", "applyPendingRestore(databaseURL: backups.databaseURL) } catch BackupError.damaged {}", "applyPendingRestore(databaseURL: backups.databaseURL) }", DATA),
    ("Data a Restore that can't begin closes the data", A + "AppModel.swift", "            catch BackupError.cannotSwap(let why) { reason = why }\n", "", DATA),
    ("Data a Restore that can't begin doesn't say why", A + "AppModel.swift", "            if let reason { return String(localized: \"Restore failed. Your data is as it was. \\(reason)\") }\n", "", DATA),
    ("Data every failed Restore blames the backup", A + "AppModel.swift", "        } catch {   // a full disk, or a folder that can't be read or written\n            browser?.use(clew)\n            // Not \"nothing was changed\": the safety copy may be made by now, and old ones\n            // cleared for it (GPT review 2026-12-26).\n            return String(localized: \"Restore failed. Your data is as it was. \\(error.localizedDescription)\")\n", "        } catch {\n            browser?.use(clew)\n            return String(localized: \"That backup is damaged, so nothing was changed.\")\n", DATA),
    ("Data a damaged backup isn't called damaged", A + "AppModel.swift", "        } catch BackupError.damaged {\n            browser?.use(clew)\n            return String(localized: \"That backup is damaged, so nothing was changed.\")\n", "", DATA),
    ("Data backup failure not recorded", A + "AppModel.swift", "                self?.recordBackup(failure: failure, made: made, saved: saved, prunedAgain: prunedAgain, today: today)\n", "", DATA),
    ("Data backup notice every refresh", A + "AppModel.swift", "if Self.foldDefaults.string(forKey: key(Self.backupNoticeKey)).flatMap(LocalDay.init(string:)).map({ toldOn > $0 }) ?? true {", "if true {", DATA),
    ("Data backup failure never cleared", A + "AppModel.swift", "        } else if fixed {\n            backupFailedAt = nil", "        } else if false {\n            backupFailedAt = nil", DATA),
    ("Data retry not throttled", A + "AppModel.swift", "        if let backupFailedAt, Date().timeIntervalSince(backupFailedAt) < Self.backupRetryDelay { return }\n", "", DATA),
    ("Data retry time not kept", A + "AppModel.swift", "        backupFailedAt = Self.foldDefaults.object(forKey: key(Self.backupFailedAtKey)) as? Date\n", "", DATA),
    ("Data prune not retried", A + "AppModel.swift", "if failure == nil, !made, retryPrune {", "if false {", DATA),
    ("Data prune retried only after unreadable", A + "AppModel.swift", "let retryPrune = Self.foldDefaults.bool(forKey: key(Self.prunePendingKey))", "let retryPrune = backupFailure?.kind == .folderUnreadable", DATA),
    ("Data notice told only once ever", A + "AppModel.swift", ".map({ toldOn > $0 }) ?? true {", ".map({ _ in false }) ?? true {", DATA),
    ("Data save owed not kept", A + "AppModel.swift", "        if failure?.kind == .couldNotSave || failure?.kind == .damaged { d.set(true, forKey: key(Self.savePendingKey)) }\n", "", DATA),
    ("Data save owed ignored", A + "AppModel.swift", "let fixed = failure == nil && !d.bool(forKey: key(Self.savePendingKey)) &&", "let fixed = failure == nil &&", DATA),
    ("Data save never pays what is owed", A + "AppModel.swift", "        if saved { d.removeObject(forKey: key(Self.savePendingKey)) }\n", "", DATA),
    ("Data unreadable folder kept all day", A + "AppModel.swift", "let fixed = failure == nil && !d.bool", "let fixed = failure == nil && backupFailure?.kind != .folderUnreadable && !d.bool", DATA),
    ("Data retry at once", A + "AppModel.swift", "static var backupRetryDelay: TimeInterval = 600", "static var backupRetryDelay: TimeInterval = 0", DATA),
    ("Data notice kept after it works", A + "AppModel.swift", "            if notice == Self.backupNotice { notice = nil }", "", DATA),
    ("Data retry after a minute", A + "AppModel.swift", "static var backupRetryDelay: TimeInterval = 600", "static var backupRetryDelay: TimeInterval = 60", DATA),
    ("Data retry after an hour", A + "AppModel.swift", "static var backupRetryDelay: TimeInterval = 600", "static var backupRetryDelay: TimeInterval = 3600", DATA),
    ("Data notice again when the day goes back", A + "AppModel.swift", ".map({ toldOn > $0 }) ?? true {", ".map({ toldOn != $0 }) ?? true {", DATA),
    ("Data save owed kept after the copy saved", A + "AppModel.swift", "                saved = failure?.kind == .couldNotPrune   // pruning", "                saved = false   // pruning", DATA),
    ("Data save owed paid by a prune retry", A + "AppModel.swift", "        if saved { d.removeObject(forKey: key(Self.savePendingKey)) }", "        if saved || failure?.kind == .couldNotPrune { d.removeObject(forKey: key(Self.savePendingKey)) }", DATA),
    ("Data save owed overwritten by any failure", A + "AppModel.swift", "        if failure?.kind == .couldNotSave || failure?.kind == .damaged { d.set(true, forKey: key(Self.savePendingKey)) }", "        if let failure { d.set(failure.kind == .couldNotSave, forKey: key(Self.savePendingKey)) }", DATA),
    ("Data first failure's step kept", A + "AppModel.swift", "            backupFailure = failure\n", "            backupFailure = backupFailure ?? failure\n", DATA),
    ("Data prune owed kept after a new copy", A + "AppModel.swift", "        if made || prunedAgain { d.removeObject(forKey: key(Self.prunePendingKey)) }", "        if prunedAgain { d.removeObject(forKey: key(Self.prunePendingKey)) }", DATA),
    ("Data Settings names the wrong step", A + "SettingsView.swift", "let text = Self.backupFailureText(replaced ? .couldNotSave : failure.kind)", "let text = Self.backupFailureText(.couldNotSave)", DATA),
    ("Data damage isn't owed a save", A + "AppModel.swift", "if failure?.kind == .couldNotSave || failure?.kind == .damaged {", "if failure?.kind == .couldNotSave {", DATA),
    ("Data damage told as any failure in the menu", A + "AppModel.swift", "notice = failure.kind == .damaged ? Self.damageNotice : Self.backupNotice", "notice = Self.backupNotice", DATA),
    ("Data damage notice doesn't count", A + "AppModel.swift", "notice == Self.backupNotice || notice == Self.damageNotice", "notice == Self.backupNotice", DATA),
    ("Data damage notice lost to an unreadable list", A + "AppModel.swift", "if notice != Self.damageNotice { notice = String(localized: \"Couldn't load today's list.\") }", "notice = String(localized: \"Couldn't load today's list.\")", DATA),
    ("Data damage notice kept for sound data", A + "AppModel.swift", "        if !damaged, notice == Self.damageNotice { notice = nil }\n", "", DATA),
    ("Data restored data waits for its backup", A + "AppModel.swift", "            if restored { backUpWithoutWaiting() }\n", "", DATA),
    ("Data recovered data waits for its backup", A + "AppModel.swift", "        backUpWithoutWaiting()\n        tryAgain()\n", "        tryAgain()\n", DATA),
    ("Data damage: Restore still promises an undo", A + "SettingsView.swift", "        model.dataDamaged\n            ?", "        false\n            ?", DATA),
    ("Data brought back called damaged in Settings", A + "SettingsView.swift", "let replaced = failure.kind == .damaged && !model.dataDamaged", "let replaced = false", DATA),
    ("Data damage: Restore goes by the last failure", A + "SettingsView.swift", "        model.dataDamaged\n            ?", "        model.backupFailure?.kind == .damaged\n            ?", DATA),
    ("Data damage forgotten at another failure", A + "AppModel.swift", "        if failure?.kind == .damaged { setDamaged(true) }", "        if let failure { setDamaged(failure.kind == .damaged) }", DATA),
    ("Data damage remembered after a sound copy", A + "AppModel.swift", "        if saved { setDamaged(false) }\n", "", DATA),
    ("Data recovered data called damaged", A + "AppModel.swift", "        setDamaged(false)\n    }\n", "    }\n", DATA),
    ("Data damage forgotten at a relaunch", A + "AppModel.swift", "        dataDamaged = Self.foldDefaults.bool(forKey: key(Self.foundDamageKey))\n", "", DATA),
    ("Data damage not kept for a relaunch", A + "AppModel.swift", "        Self.foldDefaults.set(damaged, forKey: key(Self.foundDamageKey))\n", "", DATA),
    ("Data restore never promises an undo", A + "SettingsView.swift", "        model.dataDamaged\n            ?", "        true\n            ?", DATA),
    ("Data damage doesn't offer Restore", A + "SettingsView.swift", "} else if !replaced, !backupList.isEmpty {", "} else if false {", DATA),
    ("Data retry wait not started over", A + "AppModel.swift", "            backupFailedAt = Date()\n", "            backupFailedAt = backupFailedAt ?? Date()\n", DATA),
    ("Data warning shown counts for the day told", A + "AppModel.swift", "        if tellsOfABackup, let clew {", "        if false, tellsOfABackup, let clew {", DATA),
    ("Data any opening counts as the warning shown", A + "AppModel.swift", "        if tellsOfABackup, let clew {", "        if let clew {", DATA),
    ("Data warning counted for the backup's day", A + "AppModel.swift", "            let toldOn = clew?.currentDay() ?? today", "            let toldOn = today", DATA),
    ("Data no warning while the menu is open", A + "AppModel.swift", "                notice = failure.kind == .damaged ? Self.damageNotice : Self.backupNotice\n", "                if !menuSessionOpen { notice = Self.backupNotice }\n", DATA),
    ("Data any line counts as the warning shown", A + "AppModel.swift", "        if tellsOfABackup, let clew {", "        if notice != nil, let clew {", DATA),
    ("Data first failure kept for a relaunch", A + "AppModel.swift", "            Self.foldDefaults.set(try? JSONEncoder().encode(failure), forKey: key(Self.backupFailureKey))", "            if Self.foldDefaults.data(forKey: key(Self.backupFailureKey)) == nil { Self.foldDefaults.set(try? JSONEncoder().encode(failure), forKey: key(Self.backupFailureKey)) }", DATA),
    ("Data Settings text for unreadable", A + "SettingsView.swift", "        case .folderUnreadable: String(localized: \"The Backups folder couldn't be read.\")", "        case .folderUnreadable: String(localized: \"The last backup couldn't be saved.\")", DATA),
    ("Data Settings text for a failed save", A + "SettingsView.swift", "        case .couldNotSave: String(localized: \"The last backup couldn't be saved.\")", "        case .couldNotSave: String(localized: \"Today's backup was saved, but old backups couldn't be removed.\")", DATA),
    ("Data Settings text for a failed prune", A + "SettingsView.swift", "        case .couldNotPrune: String(localized: \"Today's backup was saved, but old backups couldn't be removed.\")", "        case .couldNotPrune: String(localized: \"The last backup couldn't be saved.\")", DATA),
    ("Data failure not in Settings", A + "SettingsView.swift", "                    if let failure = model.backupFailure {", "                    if let failure = model.backupFailure, false {", DATA),
    # Memory (SPEC "Memory")
    ("AI record while not ready", A + "AIModel.swift",
     "                tick: UUID? = nil, item: UUID? = nil) {\n        guard isReady else { return }\n", "                tick: UUID? = nil, item: UUID? = nil) {\n", AI),
    ("AI fetched title recorded", A + "AppModel.swift", "typed: task.titleOrigin == .typed,", "typed: true,", AI),
    ("AI off keeps record", A + "AIModel.swift", "        jobGeneration += 1\n        memory.clearActivity()\n",
     "        jobGeneration += 1\n", AI),
    ("AI note not kept", A + "AIModel.swift", "        case .success(let notes): memory.replace(notes)\n",
     "        case .success: break\n", AI),
    ("AI answer ignores changes", A + "AIModel.swift",
     "guard isReady, memory.notes.first(where: { $0.id == shown.id }) == shown else { return }",
     "guard isReady else { return }", AI),
    ("AI noticed without ready", A + "AppModel.swift",
     "var noticedShown: [Note] { ai?.isReady == true ? noticed : [] }", "var noticedShown: [Note] { noticed }", AI),
    ("AI suggest on a done task", A + "StepSuggestions.swift", "return canAddStep(row) && !row.isDone",
     "return canAddStep(row)", AI),
    # The timeline's scroll marker (user, 2026-12-06)
    ("Marker when the hours move by themselves", A + "DayTimelineView.swift", "if edgeScrolling || liftedBlock != nil || sweepScroll != nil || eventDrag != nil { showMarker() }", "showMarker()", NEWTASK),
    ("Marker never shows", A + "DayTimelineView.swift", "if !markerShown { withAnimation(.easeOut(duration: 0.1)) { markerShown = true } }", "if !markerShown { }", NEWTASK),
    ("Marker never goes", A + "DayTimelineView.swift", "if !Task.isCancelled { withAnimation(.easeOut(duration: 0.4)) { markerShown = false } }", "if Task.isCancelled { markerShown = false }", NEWTASK),
    ("Marker ignores the wheel", A + "DayTimelineView.swift", ".background(ScrollWatch { showMarker() })", ".background(ScrollWatch { })", NEWTASK),
    ("Marker not for a sweep at the edge", A + "DayTimelineView.swift", "edgeScrolling || liftedBlock != nil || sweepScroll != nil || eventDrag != nil", "edgeScrolling || liftedBlock != nil || eventDrag != nil", NEWTASK),
    ("Marker for a sideways swipe", A + "DayTimelineView.swift", "event.scrollingDeltaY != 0 else { return }", "event.scrollingDeltaY != 0 || event.scrollingDeltaX != 0 else { return }", NEWTASK),
    ("Marker left on as the menu closes", A + "DayTimelineView.swift", "            // has none (Gemini reviews 2 and 3).\n            hideMarker()\n", "            // has none (Gemini reviews 2 and 3).\n", NEWTASK),
    ("Marker from any window", A + "DayTimelineView.swift", "(windowless && mine.isKeyWindow)", "windowless", NEWTASK),
    ("Marker not for the list's edge scroll", A + "DayTimelineView.swift", "if edgeScrolling || liftedBlock", "if liftedBlock", NEWTASK),
    # Calendar events on the timeline (SPEC "Editing an event")
    ("Event no top grip", A + "DayTimelineView.swift",
     "                .overlay(alignment: .top) {\n                    grip(.top).alignmentGuide(.top) { $0[.top] + below }\n                }\n", "", EVENT),
    ("Event top edge moves it", A + "DayTimelineView.swift",
     "case .top: return (Clew.resizedStart(event, by: minutes, day: day), event.end)",
     "case .top: return Clew.movedEvent(event, by: minutes, day: day)", EVENT),
    ("Event no lift shadow", A + "DayTimelineView.swift",
     ".shadow(color: .black.opacity(isLifted ? 0.18 : 0), radius: 6, y: 2)", ".shadow(color: .black.opacity(0), radius: 6, y: 2)", EVENT),
    # A double-click opens a block's details or an event's page (user, 2026-12-01)
    ("Steps block opens on one click", A + "DayTimelineView.swift",
     "            .onTapGesture(count: 2, perform: onOpen)\n            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)",
     "            .onTapGesture(perform: onOpen)\n            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)", STEPS),
    ("Steps block never opens", A + "DayTimelineView.swift",
     "            .onTapGesture(count: 2, perform: onOpen)\n            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)",
     "            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)", STEPS),
    ("Feeling: the button opens nothing", A + "AppModel.swift",
     "        feelingShowsAll = false\n        feelingOpen = true\n",
     "        feelingShowsAll = false\n", FEELING),
    ("Feeling: What next? stays open", A + "AppModel.swift",
     "        whatNext.close()\n        feelingDay = feeling.day\n",
     "        feelingDay = feeling.day\n", FEELING),
    ("Feeling: What next? leaves it open", A + "WhatNextPanel.swift",
     "        model.closeFeeling()\n        let chosen",
     "        let chosen", FEELING),
    ("Feeling: the keys stay on", A + "TodayListView.swift",
     "!whatNext.shown(model).isEmpty || model.feelingOpen\n",
     "!whatNext.shown(model).isEmpty\n", FEELING),
    ("Feeling: the marked face is not cleared", A + "AppModel.swift",
     "written = try clew.setFeeling(clearing ? nil : level, on: day)",
     "written = try clew.setFeeling(level, on: day)", FEELING),
    ("Feeling: the star cannot be taken off", A + "AppModel.swift",
     "try clew.setBest(self.feeling?.best == itemId ? nil : itemId, on: day)",
     "try clew.setBest(itemId, on: day)", FEELING),
    ("Feeling: the rollover leaves it open", A + "AppModel.swift",
     "        if feelingOpen, feelingDay != feeling?.day { closeFeeling() }\n",
     "", FEELING),
    ("Feeling: the menu closing leaves it open", A + "AppModel.swift",
     "        whatNext.close()\n        closeFeeling()\n        renamingStep = nil",
     "        whatNext.close()\n        renamingStep = nil", FEELING),
    ("Feeling: Esc does nothing", A + "DayFeelingViews.swift",
     "            Button { model.closeFeeling() } label: { EmptyView() }\n                .keyboardShortcut(.cancelAction)\n",
     "            Button { model.closeFeeling() } label: { EmptyView() }\n", FEELING),
    ("Feeling: opening keeps the dot", A + "AppModel.swift",
     "            lookedBackOn = feeling.day\n            lookBackInvite = false\n",
     "            lookBackInvite = false\n", FEELING),
    ("Feeling: opening hides the dot until a refresh", A + "AppModel.swift",
     "        if feelingOpen, let day = feelingDay, invitedNow(clew, day, at: now) { lookedBackOn = day }\n",
     "", FEELING),
    ("Feeling: the dot waits for a refresh", A + "AppModel.swift",
     "if let day = feeling?.day, let start = try? clew.lookBackInviteStart(of: day), start > now {",
     "if false, let day = feeling?.day, let start = try? clew.lookBackInviteStart(of: day), start > now {", FEELING),
    ("Feeling: Reflect beside the gear", A + "TodayListView.swift",
     "                    FeelingButton(model: model)\n                }\n                Spacer(minLength: 12)\n                HStack(spacing: 12) {\n",
     "                }\n                Spacer(minLength: 12)\n                HStack(spacing: 12) {\n                    FeelingButton(model: model)\n", FEELING),
    ("Feeling: caption names the picked face", A + "DayFeelingViews.swift",
     'let caption = String(localized: "How did today feel?")',
     'let caption = feeling?.level.map(Feeling.name) ?? String(localized: "How did today feel?")', FEELING),
    # The diary (SPEC "A few words", user 2026-12-15)
    ("Diary: box left out", A + "DayFeelingViews.swift", "(user, 2026-12-15).\n            diary\n", "(user, 2026-12-15).\n", FEELING),
    ("Diary: one line, a click below misses", A + "DayFeelingViews.swift", "takesFocus: false, minLines: 3,", "takesFocus: false,", FEELING),
    ("Diary: Return submits", A + "NoteBox.swift", "if parent.returnMakesNewLine || (textView as? NoteTextView)?.shiftHeld == true {", "if (textView as? NoteTextView)?.shiftHeld == true {", FEELING),
    ("Diary: never saved by itself", A + "AppModel.swift", "            self?.saveDiary(refresh: true)\n", "", FEELING),
    ("Diary: closing drops what was typed", A + "AppModel.swift", "        saveDiary(refresh: false)\n        diaryDraft = nil\n", "        diaryDraft = nil\n", FEELING),
    ("Diary: not read back on close", A + "AppModel.swift", "if try clew.setDiary(text, on: day), feeling?.day == day { feeling?.diary = text }", "_ = try clew.setDiary(text, on: day)", FEELING),
    ("Diary: no count near the end", A + "DayFeelingViews.swift", ">= DayDiary.maxLength - 100", ">= DayDiary.maxLength + 1", FEELING),
    ("Diary: more than 1,000 taken", A + "AppModel.swift", "guard feelingDay != nil, DayDiary.fits(text), text != diaryText", "guard feelingDay != nil, text != diaryText", FEELING),
    ("Diary: not in History", A + "DaysViews.swift", "if let diary = detail.diary {", "if let diary = detail.diary, false {", FEELING),
    ("Feeling: no dot drawn", A + "DayFeelingViews.swift",
     "                    if model.lookBackInvite {",
     "                    if false {", FEELING),
    ("Feeling: best shown without a level", A + "DayFeelingViews.swift",
     "if let feeling, feeling.level != nil, !feeling.candidates.isEmpty {",
     "if let feeling, !feeling.candidates.isEmpty {", FEELING),
    ("Feeling: History's all-done face is the plain ring", A + "DaysViews.swift",
     "if let counts, let level, counts.allDone {",
     "if let counts, let level, counts.allDone, false {", FEELING),
    ("Feeling: History hides a face without a ring", A + "DaysViews.swift",
     "            } else if let level {\n                // A face and no ring",
     "            } else if let level, false {\n                // A face and no ring", FEELING),
    ("Feeling: History's ring has no face", A + "DaysViews.swift",
     "                    if let level {\n                        FeelingFace(level: level, size: 20 * 0.78, circle: false).debugFrame",
     "                    if let level, false {\n                        FeelingFace(level: level, size: 20 * 0.78, circle: false).debugFrame", FEELING),
    ("Feeling: Off read as 9 PM", A + "AppModel.swift",
     "        do { lookBackInviteHour = try clew.lookBackInviteHour() } catch { }\n",
     "        lookBackInviteHour = (try? clew.lookBackInviteHour()) ?? Clew.defaultLookBackInviteHour\n", FEELING),
    ("Feeling: History deaf to a face", A + "DaysViews.swift",
     "        .onChange(of: model.feeling) { _, _ in read(keeping: true) }\n",
     "", FEELING),
    ("Feeling: all of them never scroll", A + "DayFeelingViews.swift",
     "if model.feelingShowsAll && chipsHeight > Self.allHeight {",
     "if false {", FEELING),
    # The other-days check waits for the details; a block that never opens still fails it.
    ("Other days: a block never opens", A + "DayTimelineView.swift",
     "            .onTapGesture(count: 2, perform: onOpen)\n            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)",
     "            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)", OTHERDAYS),
    ("Event opens on one click", A + "DayTimelineView.swift",
     "                .onTapGesture(count: 2, perform: onOpen)\n                .gesture(moveGesture)",
     "                .onTapGesture(perform: onOpen)\n                .gesture(moveGesture)", EVENT),
    ("Event never opens", A + "DayTimelineView.swift",
     "                .onTapGesture(count: 2, perform: onOpen)\n                .gesture(moveGesture)",
     "                .gesture(moveGesture)", EVENT),
    # Back on the list, the timeline keeps its hours (user, 2026-12-01)
    ("Steps timeline recentres on return", A + "DayTimelineView.swift",
     "if let saved = model.timelineTopOnReturn, saved.day == day.day {", "if false, let saved = model.timelineTopOnReturn {", STEPS),
    ("Steps timeline restores another day", A + "DayTimelineView.swift",
     "if let saved = model.timelineTopOnReturn, saved.day == day.day {", "if let saved = model.timelineTopOnReturn {", STEPS),
    ("Steps timeline saved after the menu closed", A + "DayTimelineView.swift",
     "model.isMenuOpen ? topQuarter.map { (day.day, $0) } : nil", "topQuarter.map { (day.day, $0) }", STEPS),
    ("Steps timeline top never saved", A + "DayTimelineView.swift",
     "            model.timelineTopOnReturn = model.isMenuOpen ? topQuarter.map { (day.day, $0) } : nil\n", "", STEPS),
    ("Steps closed menu keeps the hours", A + "AppModel.swift",
     "        menuCloses += 1\n        timelineTopOnReturn = nil\n", "        menuCloses += 1\n", STEPS),
    # The new-task check, in CI since 2026-12-01: a block's own drag still moves it
    ("NewTask block takes no drags", A + "DayTimelineView.swift",
     "            .onTapGesture(count: 2, perform: onOpen)\n            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)\n",
     "            .onTapGesture(count: 2, perform: onOpen)\n", NEWTASK),
    # What next?'s highlight: about a second (waited for since 2026-12-01)
    ("AI highlight stays", A + "AppModel.swift", "if revealRequests == mine { highlightedRow = nil; highlightedBlock = nil }",
     "if revealRequests == mine && false { highlightedRow = nil; highlightedBlock = nil }", AI),
    ("AI highlight gone at once", A + "AppModel.swift",
     "            try? await Task.sleep(for: .seconds(1))\n            if revealRequests == mine",
     "            try? await Task.sleep(for: .seconds(0.1))\n            if revealRequests == mine", AI),
    # Steps and the timeline
    ("Steps shown while dragged", A + "TodayListView.swift",
     "if ((steps != nil && model.isUnfolded(row.id)) || adding) && dragging != row.id {",
     "if (steps != nil && model.isUnfolded(row.id)) || adding {", STEPS),
    ("Steps full height while folded", A + "TodayListView.swift",
     "                    if showsSteps, let from = ids.firstIndex(of: row.id), let own = ownHeights[row.id],",
     "                    if false, let from = ids.firstIndex(of: row.id), let own = ownHeights[row.id],", STEPS),
    # A block's top edge (user, 2026-12-01): it moves the start and keeps the end.
    ("Steps no top grip", A + "DayTimelineView.swift",
     "if block.canChange, !readOnly { resizeHandle(.top)", "if false { resizeHandle(.top)", STEPS),
    ("Steps top edge moves the end too", A + "DayTimelineView.swift",
     "                                                minutes: b.minutes - top)",
     "                                                minutes: b.minutes)", STEPS),
    ("Steps top edge with no 15-minute floor", A + "DayTimelineView.swift",
     "let latest = max(0, b.minutes - Clew.blockStepMinutes)", "let latest = b.minutes", STEPS),
    ("Steps old grip on short blocks", A + "DayTimelineView.swift",
     "height < 29 ? (max(3, height / 4), 0) : (8, 4)", "(8, 4)", STEPS),
    ("Steps placed steps hidden", A + "StepViews.swift",
     "        let entries = steps.entries\n        guard let held",
     "        let placed = model.timeline?.placedSteps ?? []\n        let entries = steps.entries.filter { !placed.contains($0.id) }\n        guard let held",
     STEPS),
    ("Steps task never leaves", A + "AppModel.swift",
     "let placed = day.placedItems.union(day.tasksWithAllStepsPlaced(steps))", "let placed = day.placedItems", STEPS),
    ("Steps done task refuses steps", A + "AppModel.swift",
     "(row.progressAmount == 0 || (row.isDone && row.progressAmount == row.todayAmount))",
     "!row.isDone && row.progressAmount == 0", STEPS),
    ("Steps rename ignores outside clicks", A + "StepViews.swift",
     "            .background(OutsideClickWatcher(onOutside: save))\n            // The step left the list",
     "            // The step left the list", STEPS),
    ("Steps empty title sent", A + "StepViews.swift", "if !trimmed.isEmpty, trimmed != step.title",
     "if trimmed != step.title", STEPS),
    # The Board (SPEC "Board", 2026-12-15)
    ("Board opens on no week", A + "BoardView.swift", "if model.boardWeek == nil { model.boardWeek = today?.weekStart }", "", BOARD),
    ("Board weeks lose Sunday", A + "BoardView.swift", "through: start.adding(days: 6)) ?? []", "through: start.adding(days: 5)) ?? []", BOARD),
    ("Board ‹ has no stop", A + "BoardView.swift", "return isMonth ? aim > firstMonth : aim > firstMonth.weekStart", "return isMonth ? aim > firstMonth : true", BOARD),
    ("Board › goes back", A + "BoardView.swift", "turn(to: isMonth ? MonthGrid.adding(n, to: aim) : aim.adding(days: 7 * n),", "turn(to: isMonth ? MonthGrid.adding(n, to: aim) : aim.adding(days: -7),", BOARD),
    ("Board Today stays", A + "BoardView.swift", "let target = isMonth ? MonthGrid.month(of: today) : today.weekStart", "let target = isMonth ? MonthGrid.month(of: today) : aim", BOARD),
    ("Board not fresh", A + "BoardView.swift", ".onChange(of: model.refreshGeneration) { _, _ in read() }", "", BOARD),
    ("Board no refresh generation", A + "AppModel.swift", "        refreshGeneration &+= 1\n", "", BOARD),
    ("Board Diary shows tasks", A + "BoardView.swift", "    var showsTasks: Bool { self == .tasks || self == .all }", "    var showsTasks: Bool { self != .notes }", BOARD),
    ("Board Notes shows words", A + "BoardView.swift", "    var showsDiary: Bool { self == .diary || self == .all }", "    var showsDiary: Bool { self != .tasks }", BOARD),
    ("Board Tasks shows notes", A + "BoardView.swift", "    var showsNotes: Bool { self == .notes || self == .all }", "    var showsNotes: Bool { self != .diary }", BOARD),
    ("Board Notes shows the face", A + "BoardView.swift", "} else if part == .diary, let level = day.level {", "} else if let level = day.level {", BOARD),
    ("Board Tasks shows the face", A + "BoardView.swift", "level: part == .all ? day.level : nil,", "level: day.level,", BOARD),
    ("Board first month read once", A + "BoardView.swift", "        firstMonth = model.boardFirstMonth()\n", "        if firstMonth == nil { firstMonth = model.boardFirstMonth() }\n", BOARD),
    ("Board no focus line", A + "BoardView.swift", "if part.showsTasks, day.focusMinutes > 0 {", "if false, day.focusMinutes > 0 {", BOARD),
    ("Board no notes", A + "BoardView.swift", "            if !day.notes.isEmpty {", "            if false {", BOARD),
    ("Board menu button left out", A + "TodayListView.swift", "                    .debugFrame(\"boardButton\")\n", "                    .frame(width: 0).hidden()\n", BOARD),
    ("Board bar wraps", A + "TodayListView.swift", "                Spacer(minLength: 12)\n                HStack(spacing: 12) {", "                Spacer(minLength: 12)\n                HStack(spacing: 40) {", BOARD),
    # The Board's Month (SPEC "Board": Month, 2026-12-16)
    ("Board Month shows the week", A + "BoardView.swift", "            case .month: month\n", "            case .month: week\n", BOARD),
    ("Board month cut short", A + "BoardView.swift", "days = model.board(from: first, through: last) ?? []", "days = model.board(from: first, through: first.adding(days: 27)) ?? []", BOARD),
    ("Board month line in Diary", A + "BoardView.swift", "if isMonth, model.boardPart.showsTasks, let monthLine {", "if isMonth, let monthLine {", BOARD),
    ("Board month ‹ has no stop", A + "BoardView.swift", "return isMonth ? aim > firstMonth : aim > firstMonth.weekStart", "return isMonth ? true : aim > firstMonth.weekStart", BOARD),
    ("Board month Today stays", A + "BoardView.swift", "let target = isMonth ? MonthGrid.month(of: today) : today.weekStart", "let target = isMonth ? aim : today.weekStart", BOARD),
    ("Board month › goes back", A + "BoardView.swift", "turn(to: isMonth ? MonthGrid.adding(n, to: aim) : aim.adding(days: 7 * n),", "turn(to: isMonth ? MonthGrid.adding(-1, to: aim) : aim.adding(days: 7 * n),", BOARD),
    ("Board cell no +N more", A + "BoardView.swift", "let allotted = Self.allot(heights, fit: fit)", "let allotted = heights", BOARD),
    ("Board +N more overflows", A + "BoardView.swift", "            let room = fit - used - (i == heights.count - 1 ? 0 : 1)", "            let room = fit - used", BOARD),
    ("Board slide does not move", A + "BoardView.swift", "            shift = calm ? 0 : drag - way * 28\n", "            shift = 0\n", BOARD),
    ("Board slide comes in from the side it left", A + "BoardView.swift", "withTransaction(Transaction(animation: nil)) { shift = calm ? 0 : way * 28 }", "withTransaction(Transaction(animation: nil)) { shift = calm ? 0 : -way * 28 }", BOARD),
    ("Board quick clicks queue", A + "BoardView.swift", "private var aim: LocalDay? { turning ?? (isMonth ? model.boardMonth : shown) }", "private var aim: LocalDay? { isMonth ? model.boardMonth : shown }", BOARD),
    ("Board zoom off", A + "BoardView.swift", "if let space { content.matchedGeometryEffect(id: day, in: space) } else { content }", "content", BOARD),
    ("Board swipe does not follow", A + "BoardView.swift", "withTransaction(Transaction(animation: nil)) { shift = wall ? give : fingers }", "_ = give", BOARD),
    ("Board swipe no rubber band", A + "BoardView.swift", "shift = wall ? give : fingers }", "shift = wall ? 0 : fingers }", BOARD),
    ("Board swipe never springs back", A + "BoardView.swift", "withAnimation(.smooth(duration: 0.34 * Self.motionScale)) { shift = 0 }", "_ = 0", BOARD),
    ("Board swipe never turns", A + "BoardView.swift", "if !wall, abs(fingers) >= Self.swipeTurn {", "if false {", BOARD),
    ("Board Today ignores the slide", A + "BoardView.swift", ".disabled(aimsAtToday)", ".disabled(isMonth ? isTodaysMonth : isTodaysWeek)", BOARD),
    ("Board reversed clicks come in backwards", A + "BoardView.swift", "let forward = showing.map { target == $0 ? click : target > $0 } ?? click", "let forward = click", BOARD),
    ("Board swipe acts while a slide comes in", A + "BoardView.swift", "guard !sliding, turning == nil, dragger.drag == nil else {", "guard turning == nil, dragger.drag == nil else {", BOARD),
    ("Board swipe begun in a slide acts later", A + "BoardView.swift", "            swipeIgnored = true\n            return\n", "            return\n", BOARD),
    ("Board lost swipe end stays", A + "BoardView.swift", "                // The last swipe's end never came (review): it ends now.\n                if following { onEnd?() }\n", "", BOARD),
    ("Board parts jump", A + "BoardView.swift", "withAnimation(reduceMotion ? .easeInOut(duration: 0.18 * Self.motionScale) : .smooth(duration: 0.32 * Self.motionScale)) {\n                model.boardPart = part\n            }", "model.boardPart = part", BOARD),
    ("Board parts only fade", A + "BoardView.swift", ": .opacity.combined(with: .offset(y: 6))", ": .opacity.combined(with: .offset(y: 0))", BOARD),
    ("Board ink missing", A + "BoardView.swift", "            BoardInk(done: row.done, key:", "            EmptyView(); let _ = BoardInk(done: row.done, key:", BOARD),
    ("Board ink on undone cards", A + "BoardView.swift", "BoardInk(done: row.done, key:", "BoardInk(done: true, key:", BOARD),
    ("Board ink appears at once", A + "BoardView.swift", ".animation(done ? .smooth(duration: 0.56 * k) :", ".animation(done ? nil :", BOARD),
    ("Board ink remade on each tick", A + "BoardView.swift", "with: \"boardInk:\") } ?? \"\")\n", "with: \"boardInk:\") } ?? \"\").id(row.done)\n", BOARD),
    ("Board card remade when it stops moving", A + "BoardMoving.swift", "        return content()\n            .opacity(isLifted", "        return content().id(canMove)\n            .opacity(isLifted", BOARD),
    ("Board ink shrinks on untick", A + "BoardView.swift", ".timingCurve(1, 0, 1, 0, duration: 0.27 * k)", ".linear(duration: 0.27 * k)", BOARD),
    ("Board ink falls short", A + "BoardView.swift", "let reach = 2 * hypot(", "let reach = 1 * hypot(", BOARD),
    ("Board diary box fades out", A + "BoardView.swift", "        .id(part == .diary)\n        // Swapped at once even as the parts glide: the old box fading out would end\n        // later and let go of the keyboard in the new one (review).\n        .transition(.identity)\n", "        .id(part == .diary)\n", BOARD),
    ("Note field re-wraps itself to measure", A + "NoteBox.swift", "        let string = (nsView.documentView as? NSTextView)?.string ?? text\n", "        if let view = nsView.documentView as? NSTextView { view.setFrameSize(NSSize(width: width, height: view.frame.height)); context.coordinator.height = -1; context.coordinator.measure(view) }\n        let string = (nsView.documentView as? NSTextView)?.string ?? text\n", BOARD),
    ("Board diary Esc does nothing", A + "BoardView.swift", "onCancel: { NSApp.keyWindow?.makeFirstResponder(nil) },", "onCancel: {},", BOARD),
    ("Board diary click away keeps typing", A + "NoteBox.swift", "if !inside { window.makeFirstResponder(nil) }", "if false { window.makeFirstResponder(nil) }", BOARD),
    ("Board diary finishing does not save", A + "BoardView.swift", "if !focused { saveDiary() }", "if false { saveDiary() }", BOARD),
    ("Board diary Saved before a save", A + "BoardView.swift", "let saved = diarySaved && diaryDraft == nil\n", "let saved = diaryDraft == nil\n", BOARD),
    ("Board diary no hint", A + "BoardView.swift", "                if diaryFocused {", "                if false {", BOARD),
    ("Board Undo refusal goes to the menu", A + "BoardView.swift", "{ model.boardUndoDelete() }", "{ model.undoDelete() }", BOARD),
    ("Board short cell hides a long note", A + "BoardView.swift", "            if room < 1 { break }\n            let n = min(h, room)", "            if room < h { break }\n            let n = min(h, room)", BOARD),
    ("Board diary clips its last line", A + "BoardView.swift", "    static let fontLine = (font.ascender - font.descender + font.leading).rounded(.up)", "    static let fontLine = NSLayoutManager().defaultLineHeight(for: font)", BOARD),
    ("Board deleted task offers Delete", A + "BoardMoving.swift", "        if row.item.deletedAt == nil {", "        if true {", BOARD),
    ("Board Delete not below a line", A + "BoardMoving.swift", "divided: !items.isEmpty) { model.boardDelete(row.item.id) })", "divided: false) { model.boardDelete(row.item.id) })", BOARD),
    ("Board note Add to Later does nothing", A + "BoardView.swift", "{ model.boardMakeTask(fromNote: note.id, in: .later) }", "{ }", BOARD),
    ("Board Month note lines no menu", A + "BoardView.swift", "        if let note = line.note {", "        if false, let note = line.note {", BOARD),
    ("Board Month lines one line", A + "BoardView.swift", "            .lineLimit(lines)\n", "            .lineLimit(1)\n", BOARD),
    ("Board cell click stays", A + "BoardView.swift", "                model.boardWeek = day.weekStart\n                model.boardScope = .week\n", "                model.boardWeek = day.weekStart\n", BOARD),
    ("Board cell opens today's week", A + "BoardView.swift", "            model.boardWeek = day.weekStart\n", "            model.boardWeek = today?.weekStart\n", BOARD),
    ("Board month All lists tasks", A + "BoardView.swift", "if part == .tasks || (part == .all && day.when == .later) {", "if part.showsTasks {", BOARD),
    ("Board month Tasks shows words", A + "BoardView.swift", "if part == .all, let words = day.diary {", "if let words = day.diary {", BOARD),
    ("Board month counts in Tasks", A + "BoardView.swift", "        guard part == .all else { return nil }\n", "        guard part.showsTasks else { return nil }\n", BOARD),
    ("Board month tasks in day order", A + "BoardView.swift", "for row in day.when == .later ? day.rows : day.cards {", "for row in day.rows {", BOARD),
    ("Board month no notes", A + "BoardView.swift", "        if part == .notes {\n            for note in day.notes {", "        if false {\n            for note in day.notes {", BOARD),
    ("Board to Month ignores the week", A + "BoardView.swift", "model.boardMonth = MonthGrid.month(of: isTodaysWeek ? today : (shown ?? today))", "model.boardMonth = MonthGrid.month(of: today)", BOARD),
    ("Board to Week ignores the month", A + "BoardView.swift", "model.boardWeek = isTodaysMonth ? today.weekStart : (model.boardMonth ?? today).weekStart", "model.boardWeek = today.weekStart", BOARD),
    ("Board weekday names misaligned", A + "BoardView.swift", "            // As the grid below, so each name sits over its column's dates.\n            .padding(.horizontal, 12)\n", "", BOARD),
    # The Board's editing (SPEC "Board": Working on it, step 4, 2026-12-16)
    ("Board today's circle does nothing", A + "BoardView.swift", "            return .init(label: row.done ? String(localized: \"Mark \\(title) not done\") : String(localized: \"Mark \\(title) done\")) {\n                model.boardTap(id)\n            }", "            return .init(label: row.done ? String(localized: \"Mark \\(title) not done\") : String(localized: \"Mark \\(title) done\")) {\n            }", BOARD),
    ("Board goal's circle does nothing", A + "BoardView.swift", "{ model.boardTap(id) }", "{ }", BOARD),
    ("Board a done goal is undone", A + "AppModel.swift", "        if row.item.kind == .goal || !row.isDone {\n            guard !row.isGoalReached", "        if !row.isDone {\n            guard !row.isGoalReached", BOARD),
    ("Board face never clears", A + "AppModel.swift", "        let clearing = feeling?.day == day && feeling?.level == level", "        let clearing = false", BOARD),
    ("Board words not saved", A + "AppModel.swift", "            if try clew.setDiary(text, on: day) {\n                if feeling?.day == day { feeling?.diary = text }\n                refresh()", "            if try clew.setDiary(text, on: day.adding(days: 1)) {\n                if feeling?.day == day { feeling?.diary = text }\n                refresh()", BOARD),
    ("Board two add boxes", A + "BoardView.swift", "        if model.boardAdding == day.day {\n            TextField", "        if model.boardAdding != nil {\n            TextField", BOARD),
    ("Board later add goes to Today", A + "AppModel.swift", "        let new = day == today\n", "        let new = day != today\n", BOARD),
    ("Board refusal stays", A + "AppModel.swift", "            self?.boardRefusal = nil\n", "", BOARD),
    ("Board refusal not shown", A + "AppModel.swift", "        boardRefusal = text\n        AccessibilityNotification", "        AccessibilityNotification", BOARD),
    ("Board saved draft kept", A + "BoardView.swift", "            diaryDraft = nil\n            diarySaved = saved\n", "            diarySaved = saved\n", BOARD),
    ("Board words on the clock's day", A + "BoardView.swift", "model.boardSaveDiary(text, on: day.day)", "model.boardSaveDiary(text, on: model.currentDay ?? day.day)", BOARD),
    ("Board add box stays at rollover", A + "BoardView.swift", ".onChange(of: model.today?.day) { _, _ in model.boardAdding = nil }", ".onChange(of: model.today?.day) { _, _ in }", BOARD),
    ("Board changed note not read again", A + "AppModel.swift", "        if !made { refresh() }\n", "", BOARD),
    # Moving (SPEC "Board", step 5, 2026-12-16)
    ("Board cards never lift", A + "BoardMoving.swift", "DragGesture(minimumDistance: 4,", "DragGesture(minimumDistance: 4000,", BOARD),
    ("Board past days light up", A + "BoardMoving.swift", "        guard let seen, day >= seen else { return nil }", "        guard let seen else { return nil }", BOARD),
    ("Board own day lights up", A + "BoardMoving.swift", "              let to = place(for: day), to != drag.from else { return nil }", "              let to = place(for: day) else { return nil }", BOARD),
    ("Board no landing slot", A + "BoardView.swift", "                if dragger.landing == day.day, let drag = dragger.drag {", "                if false, let drag = dragger.drag {", BOARD),
    ("Board lifted card names no day", A + "BoardView.swift", "landing: dragger.landing.flatMap(dragger.place(for:))", "landing: nil", BOARD),
    ("Board drop does nothing", A + "BoardMoving.swift", "            guard let day, let to = self.place(for: day) else { return }", "            guard let day, let to = self.place(for: day), day.year < 0 else { return }", BOARD),
    ("Board drop ignores the rollover", A + "BoardMoving.swift", "to: to, seen: seen)\n        }\n        drag?.settling", "to: to, seen: model.currentDay ?? seen)\n        }\n        drag?.settling", BOARD),
    ("Board past card names nothing", A + "BoardView.swift", "place != .later,\n              let seen = dragger.seen", "place == .later,\n              let seen = dragger.seen", BOARD),
    ("Board changed while held stays lifted", A + "BoardMoving.swift", "        guard let d = drag, !d.settling, places[d.row.item.id] != d.from else { return }", "        guard let d = drag, !d.settling, places[d.row.item.id] == nil else { return }", BOARD),
    ("Board Month drop flies back", A + "BoardMoving.swift", "        var end = day == nil ? d.start : d.location", "        var end = d.start", BOARD),
    ("Board settling loses its day", A + "BoardMoving.swift", "        if drag.settling { return drag.landed }", "        if drag.settling { return nil }", BOARD),
    ("Board picker marks tomorrow", A + "BoardMoving.swift", "first: first, marksSelection: hasDay)", "first: first, marksSelection: true)", BOARD),
    ("Board picker own day moves", A + "BoardMoving.swift", "            guard TaskPlace.day(picked) != from else { return }\n", "", BOARD),
    ("Board menu offers where it is", A + "BoardMoving.swift", "        if from != .today { items.append(.today) }", "        items.append(.today)", BOARD),
    ("Board month lines never move", A + "BoardView.swift", "        } else if let row = line.row {", "        } else if false, let row = line.row {", BOARD),
    ("Board Diary box not taller", A + "BoardView.swift", "minLines: part == .diary ? 8 : 3", "minLines: 3", BOARD),
    ("Board note task to Later", A + "BoardView.swift", "{ model.boardMakeTask(fromNote: note.id, in: .today) }", "{ model.boardMakeTask(fromNote: note.id, in: .later) }", BOARD),
    ("Board made note offers Add", A + "BoardView.swift", "        if note.isOpen {\n            items.append(BoardMenuItem(id: \"Add to Today\"", "        if true {\n            items.append(BoardMenuItem(id: \"Add to Today\"", BOARD),
    ("Board task card has no Delete", A + "BoardMoving.swift", "            items.append(BoardMenuItem(id: \"Delete\", title: \"Delete\", destructive: true, divided: !items.isEmpty) { model.boardDelete(row.item.id) })\n", "", BOARD),
    ("Board note has no Delete", A + "BoardView.swift", "        items.append(BoardMenuItem(id: \"Delete\", title: \"Delete\", destructive: true, divided: !items.isEmpty) { model.boardDeleteNote(note.id) })\n", "", BOARD),
    ("Board no Undo after a delete", A + "BoardView.swift", "                if let deleted = model.lastDeleted, !deleted.isStep {", "                if false, let deleted = model.lastDeleted, !deleted.isStep {", BOARD),
    ("Board no Undo after a note delete", A + "BoardView.swift", "                if model.lastDeletedNote != nil {", "                if false {", BOARD),
    ("Board month diary four lines", A + "BoardView.swift", ".lineLimit(max(1, Int(g.size.height / Self.fontLine)))", ".lineLimit(4)", BOARD),
    ("Board month notes one line", A + "BoardView.swift", "        return Swift.max(1, Swift.min(max, Int((h / fontLine).rounded(.up))))", "        return 1", BOARD),
    ("Board month line over the grid", A + "BoardView.swift", "                    .layoutPriority(-1)\n                    .debugFrame(\"boardMonthLine\")", "                    .layoutPriority(-1)\n                    .frame(height: 60)\n                    .debugFrame(\"boardMonthLine\")", BOARD),
    ("Board make up does nothing", A + "BoardView.swift", "{ model.boardMakeUp(id, day: day.day) }", "{ }", BOARD),
    ("Board take back does nothing", A + "BoardView.swift", "{ model.boardTakeBack(id, day: day.day) }", "{ }", BOARD),
    ("Board past tasks clickable", A + "BoardView.swift", "            guard row.item.kind == .habit, model.makeUpDays(row.item)?.contains(day.day) == true else { return nil }\n", "", BOARD),
    # Days: a month of rings (SPEC 2026-12-07)
    ("Days a click selects nothing", A + "DaysViews.swift", "Button { select(day) } label: { content }", "Button { } label: { content }", DAYS),
    ("Days a second click deselects", A + "DaysViews.swift", "    private func select(_ day: LocalDay) {\n        selected = day\n",
     "    private func select(_ day: LocalDay) {\n        selected = selected == day ? nil : day\n", DAYS),
    ("Days opening selects nothing", A + "DaysViews.swift", "selected = data?.openingSelection", "selected = nil", DAYS),
    ("Days a month change keeps the selection", A + "DaysViews.swift",
     "load(MonthGrid.adding(n, to: shown))\n        selected = data?.keeping(selected)", "load(MonthGrid.adding(n, to: shown))", DAYS),
    ("Days a change on Today resets", A + "DaysViews.swift", ".onChange(of: model.today) { _, _ in read(keeping: true) }",
     ".onChange(of: model.today) { _, _ in open() }", DAYS),
    ("Days not recorded on refresh", A + "AppModel.swift", "            try? clew.recordDay(list)\n", "", DAYS),
    # Making up a missed day (SPEC 2026-12-02)
    ("MakeUp today's square opens", A + "DetailView.swift",
     ".onTapGesture { if let pick, pickable?.contains(day) == true { pick(day) } }",
     ".onTapGesture { if let pick { pick(day) } }", MAKEUP),
    ("MakeUp Esc goes back at once", A + "DetailView.swift",
     ".keyboardShortcut(picked == nil ? .cancelAction : nil)", ".keyboardShortcut(.cancelAction)", MAKEUP),
    ("MakeUp outside clicks ignored", A + "DetailView.swift",
     "            .background { if picked != nil { OutsideClickWatcher { picked = nil } } }\n", "", MAKEUP),
    # The grid as it was until 2026-12-31.
    ("MakeUp the calendar is a lazy grid", A + "LaterDayViews.swift",
     "            VStack(spacing: 2) {\n"
     "                HStack(spacing: 0) {\n"
     "                    ForEach(Array(weekdaySymbols.enumerated()), id: \\.offset) { _, symbol in\n"
     "                        Text(verbatim: symbol)\n"
     "                            .font(.caption.weight(.semibold))\n"
     "                            .foregroundStyle(.secondary)\n"
     "                            .frame(maxWidth: .infinity)\n"
     "                            .accessibilityHidden(true)\n"
     "                    }\n"
     "                }\n"
     "                ForEach(Array(stride(from: 0, to: cells.count, by: 7)), id: \\.self) { start in\n"
     "                    HStack(spacing: 0) {\n"
     "                        ForEach(start..<(start + 7), id: \\.self) { i in\n"
     "                            if i < cells.count, let day = cells[i] { dayButton(day) } else { Color.clear.frame(height: 32) }\n"
     "                        }\n"
     "                    }\n"
     "                }\n"
     "            }\n",
     "            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {\n"
     "                ForEach(Array(weekdaySymbols.enumerated()), id: \\.offset) { _, symbol in\n"
     "                    Text(verbatim: symbol)\n"
     "                        .font(.caption.weight(.semibold))\n"
     "                        .foregroundStyle(.secondary)\n"
     "                        .frame(maxWidth: .infinity)\n"
     "                        .accessibilityHidden(true)\n"
     "                }\n"
     "                ForEach(Array(cells.enumerated()), id: \\.offset) { _, day in\n"
     "                    if let day { dayButton(day) } else { Color.clear.frame(height: 32) }\n"
     "                }\n"
     "            }\n", MAKEUP),
    ("MakeUp Edit shows the old day", A + "MakeUpViews.swift",
     "                .id(day)                                     // the chosen day's entries\n", "", MAKEUP),
    ("MakeUp a square's click reopens", A + "DetailView.swift",
     "    private func toggle(_ day: LocalDay) { picked = picked == day ? nil : day }",
     "    private func toggle(_ day: LocalDay) { picked = day }", MAKEUP),
    ("MakeUp menu close keeps the panel", A + "DetailView.swift",
     "        .onChange(of: model.menuCloses) { picked = nil }\n", "", MAKEUP),
    ("MakeUp empty amount adds", A + "MakeUpViews.swift",
     "        let wanted = isGoal ? amount : 1\n", "        let wanted: Int? = isGoal ? (amount ?? 1) : 1\n", MAKEUP),
    ("MakeUp stale amount", A + "MakeUpViews.swift",
     "TextField(text: $text) { Text(\"Amount\") }",
     "TextField(text: Binding(get: { text }, set: { _ in })) { Text(\"Amount\") }", MAKEUP),
    ("MakeUp Remove not reloaded", A + "MakeUpViews.swift",
     "        refusal = model.removeMadeUp(id)\n        load()", "        refusal = model.removeMadeUp(id)", MAKEUP),
    ("Sweep held at the edge does not scroll", A + "DayTimelineView.swift",
     "                let top = (topQuarter ?? 0) + step", "                let top = (topQuarter ?? 0)", NEWTASK),
    ("Edit timeline by the saved Total", A + "EntryViews.swift",
     "        return item.kind == .goal ? row.progressAmount < target : !row.isGoalReached",
     "        return !row.isGoalReached", MAKEUP),
    ("Edit hidden choice keeps the block", A + "EntryViews.swift",
     "        if canPlace, !(canHaveDay && onADay), let timeline = model.timeline {",
     "        if canPlaceNow, !(canHaveDay && onADay), let timeline = model.timeline {", MAKEUP),
    ("Edit places while hidden", A + "EntryViews.swift",
     "                if canPlaceNow { guard model.place(", "                if true { guard model.place(", MAKEUP),
    ("Event Undo overwrites a new title", A + "AppModel.swift",
     "        if now?.title != left.title || now?.end != left.end {", "        if now?.end != left.end {", EVENT),
    ("Keys: Space ticks a reached goal", A + "TodayListView.swift",
     "let row = keyRow.flatMap(model.row), !row.isGoalReached { model.tap(row)", "let row = keyRow.flatMap(model.row) { model.tap(row)", KEYS),
    ("Keys: → unfolds a row without steps", A + "TodayListView.swift",
     "let id = keyRow, model.steps(of: id) != nil { model.setUnfolded(id, true)", "let id = keyRow { model.setUnfolded(id, true)", KEYS),
    ("Keys: the highlight outlives its row", A + "TodayListView.swift",
     "        .onChange(of: keyRows) { _, rows in if let id = keyRow, !rows.contains(id) { keyRow = nil } }\n", "", KEYS),
    ("Keys: no stop at the ends", A + "TodayListView.swift",
     "            next = min(max(at + step, 0), rows.count - 1)\n", "            next = (at + step + rows.count) % rows.count\n", KEYS),
    ("Keys: ↑ starts at the first row", A + "TodayListView.swift",
     "            next = step > 0 ? 0 : rows.count - 1\n", "            next = 0\n", KEYS),
    ("Keys: Space ticks nothing", A + "TodayListView.swift",
     "                if !mouseIsDown, let row = keyRow.flatMap(model.row), !row.isGoalReached { model.tap(row); keyPointer = NSEvent.mouseLocation }\n",
     "                if false { }\n", KEYS),
    ("Keys: → shows no steps", A + "TodayListView.swift",
     "model.steps(of: id) != nil { model.setUnfolded(id, true); keyPointer", "model.steps(of: id) != nil { keyPointer", KEYS),
    ("Keys: Return opens nothing", A + "TodayListView.swift",
     "            Button(\"Details\") { if !mouseIsDown, let id = keyRow { screen = .detail(id) } }\n", "            Button(\"Details\") { }\n", KEYS),
    ("Keys: Esc keeps the highlight", A + "TodayListView.swift",
     "            Button(\"Clear\") { keyRow = nil }\n", "            Button(\"Clear\") { }\n", KEYS),
    ("Keys: Delete ignores the highlight", A + "TodayListView.swift",
     "                if let id = keyRow {\n                    guard !mouseIsDown else { return }\n", "                if let id = keyRow, false {\n                    guard !mouseIsDown else { return }\n", KEYS),
    ('Other days: a block there takes the Delete key', A + "DayTimelineView.swift",
     'if inside, !readOnly { hovered = hoverId }', 'if inside { hovered = hoverId }', OTHERDAYS),
    ('Other days: a block there drags', A + "DayTimelineView.swift",
     '.gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)', '.gesture(moveGesture)', OTHERDAYS),
    ('Earlier day: a double-click there makes no task', A + "DayTimelineView.swift",
     '        guard !isOnBlockOrBox(point, width: width, labelWidth: labelWidth) else { return }\n        newTask =', '        guard !isEarlierDay, !isOnBlockOrBox(point, width: width, labelWidth: labelWidth) else { return }\n        newTask =', OTHERDAYS),
    ('Earlier day: a row let go there is not recorded', A + "TodayListView.swift",
     'model.record(landing.itemId, at: start, minutes: landing.minutes)     // step 3', '_ = start', OTHERDAYS),
    ("Timeline: an end during a refresh is missed", A + "AppModel.swift",
     "[$0.block.start, $0.block.end] }.filter { $0 > since }", "[$0.block.start, $0.block.end] }.filter { $0 > now }", OTHERDAYS),
    ('Earlier day: a row let go there is placed on today', A + "TodayListView.swift",
     'let start = landing.start, model.showsEarlierDay {', 'let start = landing.start, false {', OTHERDAYS),
    ('Earlier day: its name box makes a today task', A + "TimelineNewTask.swift",
     '            : model.showsEarlierDay\n', '            : false\n', OTHERDAYS),
    ('Earlier day: no refusal there', A + "TodayListView.swift",
     'model.showsEarlierDay ? model.recordRefusal(row) : nil', 'nil', OTHERDAYS),
    ('Other days: no swipe', A + "DayTimelineView.swift",
     'onSwipe?(sideways < 0 ? 1 : -1)', '_ = sideways', OTHERDAYS),
    ('Other days: the swipe goes the wrong way', A + "DayTimelineView.swift",
     'onSwipe?(sideways < 0 ? 1 : -1)', 'onSwipe?(sideways < 0 ? -1 : 1)', OTHERDAYS),
    ('Other days: ‹ › do nothing', A + "AppModel.swift",
     'shownDay = from.adding(days: days)', 'shownDay = from', OTHERDAYS),
    ('Other days: Today does nothing', A + "AppModel.swift",
     '        guard let clew, shownDay != nil else { return }\n        shownDay = nil\n', '        guard let clew, shownDay != nil else { return }\n', OTHERDAYS),
    ('Other days: the menu closing keeps the day', A + "AppModel.swift",
     'if shownDay != nil, let clew {', 'if false, let clew {', OTHERDAYS),
    ('Other days: the rollover keeps the day', A + "AppModel.swift",
     'if let before, before != timeline?.day { shownDay = nil }', '_ = before', OTHERDAYS),
    ("Other days: events stay today's", A + "AppModel.swift",
     'calendarAccess == .granted, let day = shownTimeline else', 'calendarAccess == .granted, let day = timeline else', OTHERDAYS),
    ('Other days: a step let go there reorders', A + "TodayListView.swift",
     'refused: true)\n            scrollAtEdge(nil)\n            return true', 'refused: true)\n            scrollAtEdge(nil)\n            return false', OTHERDAYS),
    ("Other days: the event page edits on the card's day", A + "EventEditView.swift",
     'model.timelineDay(of: event.start)', 'model.shownTimeline', OTHERDAYS),
    ('Other days: its edge grips show there', A + "DayTimelineView.swift",
     'if block.canChange, !readOnly { resizeHandle(.bottom)', 'if block.canChange { resizeHandle(.bottom)', OTHERDAYS),
    ('Earlier day: a sweep there makes no task', A + "DayTimelineView.swift",
     '                guard !sweepIgnored else { return }\n                if sweepPress', '                guard !sweepIgnored, !isEarlierDay else { return }\n                if sweepPress', OTHERDAYS),
    ('Other days: a visit eats the next sweep', A + "DayTimelineView.swift",
     'endSweep(rest: sweeping)', 'endSweep(rest: true)', OTHERDAYS),
    ('Plan ahead: a row there is placed on today', A + "TodayListView.swift",
     'if let landing, landing.overTimeline, let start = landing.start, model.showsLaterDay {', 'if let landing, landing.overTimeline, let start = landing.start, false {', OTHERDAYS),
    ('Other days: a refused row becomes a block', A + "TodayListView.swift",
     'if isOverTimeline(value.location.y), refusal(row) != nil {', 'if false, refusal(row) != nil {', OTHERDAYS),
    ('Plan ahead: a refused row says nothing', A + "TodayListView.swift",
     '                        model.notice = why\n', '                        _ = why\n', OTHERDAYS),
    ('Other days: a step there says nothing', A + "TodayListView.swift",
     '            model.notice = model.showsLaterDay\n', '            _ = model.showsLaterDay\n', OTHERDAYS),
    ('Earlier day: a step there gets the planning notice', A + "TodayListView.swift",
     '            model.notice = model.showsLaterDay\n', '            model.notice = model.showsOtherDay\n', OTHERDAYS),
    ('Other days: a double-click on a block opens nothing', A + "TodayListView.swift",
     'onOpen: { screen = .detail($0) },', 'onOpen: { _ in },', OTHERDAYS),
    ('Plan ahead: its block is read only', A + "DayTimelineView.swift",
     'readOnly: fixed, planned: isOtherDay && !fixed,', 'readOnly: isOtherDay, planned: false,', OTHERDAYS),
    ("Earlier day: the day's own blocks can be changed", A + "DayTimelineView.swift",
     'let fixed = isEarlierDay && !block.recorded', 'let fixed = false', OTHERDAYS),
    ('Earlier day: a recorded block is read only', A + "DayTimelineView.swift",
     'let fixed = isEarlierDay && !block.recorded', 'let fixed = isEarlierDay', OTHERDAYS),
    ("Earlier day: a recorded goal shows the current round's count", A + "DayTimelineView.swift",
     'planned && !block.recorded ? model.waitingRow(b.itemId) : nil', 'planned ? model.waitingRow(b.itemId) : nil', OTHERDAYS),
    ("Earlier day: today's timer shows on its block", A + "DayTimelineView.swift",
     '!readOnly && !planned && model.focus', '!readOnly && model.focus', OTHERDAYS),
    ("Earlier day: a closed round's block lifts", A + "DayTimelineView.swift",
     '            .gesture(moveGesture, including: readOnly || (planned && !block.canChange) ? .none : .all)', '            .gesture(moveGesture, including: readOnly ? .none : .all)', OTHERDAYS),
    ("Earlier day: a closed round's block takes no Delete key", A + "DayTimelineView.swift",
     'let fixed = isEarlierDay && !block.recorded', 'let fixed = isEarlierDay && !(block.recorded && block.canChange)', OTHERDAYS),
    ('Earlier day: a done task\'s block card vanishes', A + "TodayListView.swift",
     'if lifted.stepId != nil || model.row(lifted.itemId) == nil {', 'if lifted.stepId != nil {', OTHERDAYS),
    ('Earlier day: a recorded block dragged to the list ignores where', A + "TodayListView.swift",
     'model.putRecordedBack(block.block.id, itemId: block.block.itemId, at: slot, below: false)', 'model.putRecordedBack(block.block.id, itemId: block.block.itemId, at: 99, below: false)', OTHERDAYS),
    ('Earlier day: Undo does nothing', A + "TodayListView.swift",
     'Button("Undo") { model.undoRecording() }', 'Button("Undo") { }', OTHERDAYS),
    ('Earlier day: Undo keeps a task made there', A + "AppModel.swift",
     'try $0.undoRecording(blockId: last.blockId, deleting: last.made)', 'try $0.undoRecording(blockId: last.blockId, deleting: false)', OTHERDAYS),
    ('Earlier day: no Undo bar', A + "TodayListView.swift",
     'if let recorded = model.lastRecorded {', 'if false, let recorded = model.lastRecorded {', OTHERDAYS),
    ('Earlier day: a recorded block dragged to the list stays', A + "TodayListView.swift",
     '            } else if let landing, !landing.overTimeline, model.showsEarlierDay {\n', '            } else if let landing, !landing.overTimeline, false {\n', OTHERDAYS),
    ('Plan ahead: the name box makes a today task', A + "TimelineNewTask.swift",
     'let made = model.showsLaterDay\n', 'let made = false\n', OTHERDAYS),
    ('Plan ahead: dragged back keeps its day', A + "TodayListView.swift",
     '} else if let landing, !landing.overTimeline, model.showsLaterDay {', '} else if let landing, !landing.overTimeline, false {', OTHERDAYS),
    ("Plan ahead: a row's drop measured on today", A + "TodayListView.swift",
     'if isOverTimeline(value.location.y), let day = model.shownTimeline {\n                    let start', 'if isOverTimeline(value.location.y), let day = model.timeline {\n                    let start', OTHERDAYS),
    ("Plan ahead: a block's drag measured on today", A + "TodayListView.swift",
     'if isOverTimeline(value.location.y), let day = model.shownTimeline {\n            // Measured', 'if isOverTimeline(value.location.y), let day = model.timeline {\n            // Measured', OTHERDAYS),
    ('Plan ahead: a step there vanishes', A + "TodayListView.swift",
     'lifted = Lifted(itemId: row.id, blockId: nil, title: "\\(row.item.title) - \\(entry.step.title)",\n                            overTimeline: false, frame: rowFrame(centeredAt: point.y), stepId: entry.id,\n                            refused: true)', 'lifted = nil', OTHERDAYS),
    ('Plan ahead: a refused card goes over the hours', A + "TodayListView.swift",
     'if lifted.refused { lifted.frame = belowTimeline(lifted.frame) }', 'if lifted.refused { }', OTHERDAYS),
    ('Plan ahead: a refused row is not marked', A + "TodayListView.swift",
     'frame: own.offsetBy(dx: 0, dy: dragTranslation), refused: true)', 'frame: own.offsetBy(dx: 0, dy: dragTranslation), refused: false)', OTHERDAYS),
    ('Plan ahead: a refused step is not marked', A + "TodayListView.swift",
     'stepId: entry.id,\n                            refused: true)', 'stepId: entry.id,\n                            refused: false)', OTHERDAYS),
    ('Plan ahead: the bottom line is measured with its padding', A + "DayTimelineView.swift",
     '.frame(in: .named(space)).maxY } action: { geometry.cardBottom = $0 }', '.frame(in: .named(space)).maxY } action: { geometry.cardBottom = $0 + 4 }', OTHERDAYS),
    ('Plan ahead: the gap skips its own row', A + "AppModel.swift",
     '            let rows = goalsAndLater.map(\\.id)\n            var after', '            let rows = goalsAndLater.map(\\.id).filter { $0 != itemId }\n            var after', OTHERDAYS),
    ('Plan ahead: the preview forgets its length', A + "TodayListView.swift",
     'let open = model.showsLaterDay ? model.blockAhead(row.id)?.minutes', 'let open = model.showsLaterDay ? nil', OTHERDAYS),
    ("Labels: the time picker drops its label", A + "TimePicker.swift",
     "        if let label, picker.accessibilityLabel() != label { picker.setAccessibilityLabel(label) }\n", "", LABELS),
    ("Labels: both summary times read Time", A + "SettingsView.swift",
     'timeLabel: String(localized: "Evening summary time"),', 'timeLabel: String(localized: "Morning summary time"),', LABELS),
    ("Keys: the highlight outlives the menu", A + "TodayListView.swift",
     "        .onChange(of: model.menuCloses) { keyRow = nil }\n", "", KEYS),
    ("Keys: arrows while a step is typed", A + "TodayListView.swift",
     "            Button(\"Next row\") { moveKey(by: 1) }\n                .keyboardShortcut(.downArrow, modifiers: [])\n                .disabled(keysOff || keyRows.isEmpty)\n",
     "            Button(\"Next row\") { moveKey(by: 1) }\n                .keyboardShortcut(.downArrow, modifiers: [])\n                .disabled(keyRows.isEmpty)\n", KEYS),
    ("Goals reached Next round does nothing", A + "GoalsReachedViews.swift",
     "        let failed = model.startNextRound(goalId: goal.id)\n", "        let failed: String? = nil\n", DAYS),
    ("Goals reached stale while open", A + "GoalsReachedViews.swift",
     "        .onChange(of: model.today) { _, _ in read() }\n", "", DAYS),
    ("A burst never refreshes", A + "AppModel.swift",
     "            Task { @MainActor in self?.refreshSoon() }\n", "            Task { }\n", ARTICLES),
    ("Every write refreshes", A + "AppModel.swift",
     "            Task { @MainActor in self?.refreshSoon() }\n", "            Task { @MainActor in self?.refresh() }\n", ARTICLES),
    # Daruma (SPEC 2026-12-10): Settings › History's shelf and About's credits.
    ("Daruma: active days art swapped", A + "DarumaViews.swift", "case .activeDays(1000): yong", "case .activeDays(1000): qian", DARUMA),
    ("Daruma: purple left off the shelf", A + "DarumaViews.swift", "case .activeDays(1000): yong", "case .activeDays(1000): nil", DARUMA),
    ("Daruma: the line without its doll", A + "DarumaViews.swift", "            if let art = DarumaArt.of(daruma.kind) {\n                Image(art.asset)\n                    .resizable()\n                    .interpolation(.high)\n                    .aspectRatio(contentMode: .fit)\n                    .frame(width: 30", "            if let art = DarumaArt.of(.done(2)) {\n                Image(art.asset)\n                    .resizable()\n                    .interpolation(.high)\n                    .aspectRatio(contentMode: .fit)\n                    .frame(width: 30", DARUMA),
    ("Daruma: the line without its name", A + "DarumaViews.swift", "            Text(verbatim: daruma.name)\n                .font(.callout.weight(.semibold))", "            Text(verbatim: \"\")\n                .font(.callout.weight(.semibold))", DARUMA),
    ("Daruma: active days caption wrong", A + "DarumaViews.swift", '"\\(n.formatted()) active days"', '"\\(n.formatted()) days all done"', DARUMA),
    ("Daruma: active days wrong scan", A + "DarumaViews.swift", '元趙雍草書千文 冊.pdf", page: 7', '元趙雍草書千文 冊.pdf", page: 8', DARUMA),
    ("Daruma: goalRounds art swapped", A + "DarumaViews.swift", "50: da", "50: gong", DARUMA),
    ("Daruma: daysAllDone art swapped", A + "DarumaViews.swift", "100: he", "100: sui", DARUMA),
    ("Daruma: habitDays art swapped", A + "DarumaViews.swift", "7: qi", "7: chang", DARUMA),
    ("Daruma: done art swapped", A + "DarumaViews.swift", "500: deng", "500: yuan", DARUMA),
    ("Daruma card: button does nothing", A + "DarumaViews.swift", "selected = daruma", "selected = nil", DARUMA),
    ("Daruma card: no year", A + "DarumaViews.swift", "DarumaCell.date(daruma.day, thisYear: nil)", "DarumaCell.date(daruma.day, thisYear: daruma.day.year)", DARUMA),
    ("Daruma card: wrong meaning", A + "DarumaViews.swift", 'meaning: "Ten",', 'meaning: "Year",', DARUMA),
    ("Daruma card: frozen on the old day", A + "DarumaViews.swift", "self.selected = shelf.first { $0.id == selected.id }", "if !shelf.contains(where: { $0.id == selected.id }) { self.selected = nil }", DARUMA),
    ("Daruma card: keeps a withdrawn doll", A + "DarumaViews.swift", "self.selected = shelf.first { $0.id == selected.id }", "self.selected = shelf.first { $0.id == selected.id } ?? selected", DARUMA),
    ("Daruma: nothing earned says nothing", A + "DarumaViews.swift", "            if years.isEmpty && failure == nil {", "            if false {", DARUMA),
    ("Daruma: the oldest first", A + "DarumaViews.swift", "ForEach(years[year] ?? [])", "ForEach((years[year] ?? []).reversed())", DARUMA),
    ("Daruma years: heading for a single year", A + "DarumaViews.swift", "if years.count > 1 {", "if !years.isEmpty {", DARUMA),
    ("Daruma years: oldest year first", A + "DarumaViews.swift", "years.keys.sorted(by: >)", "years.keys.sorted()", DARUMA),
    ("Daruma years: all under one year", A + "DarumaViews.swift", "Dictionary(grouping: shelf, by: \\.day.year)", "Dictionary(grouping: shelf, by: { _ in shelf.first!.day.year })", DARUMA),
    ("Daruma years: calendar differs from heading", A + "DarumaViews.swift", "style.calendar = Calendar(identifier: .gregorian)", "style.calendar = Calendar(identifier: .buddhist)", DARUMA),
    ("Daruma years: wrong heading", A + "DarumaViews.swift", "year.formatted(.number.grouping(.never))", "(year + 1).formatted(.number.grouping(.never))", DARUMA),
    ("Daruma years: stale empty heading", A + "DarumaViews.swift", "years = Dictionary(grouping: shelf, by: \\.day.year)", "years = years.mapValues { _ in [] }.merging(Dictionary(grouping: shelf, by: \\.day.year)) { _, new in new }", DARUMA),
    ("Daruma: never read again", A + "DarumaViews.swift", "        .onChange(of: reads) { _, _ in read() }\n        // Earned or taken back while History stays open, as the month.\n        .onChange(of: model.today) { _, _ in read() }\n", "", DARUMA),
    ("Daruma: an image missing", A + "DarumaViews.swift", 'asset: "Daruma/done-1", word: "初"', 'asset: "Daruma/done-one", word: "初"', DARUMA),
    ("Daruma: a credit missing", A + "DarumaViews.swift", "ForEach(DarumaArt.all, id: \\.asset) { art in", "ForEach(DarumaArt.all.dropLast(), id: \\.asset) { art in", DARUMA),
    ("Daruma: the shelf misses a face", A + "DarumaViews.swift", "        .onChange(of: model.feeling) { _, _ in read() }\n", "", DARUMA),
    ("Daruma: the white dolls swapped", A + "DarumaViews.swift", "case let .lookedBack(n): [30: xing30, 100: xing100][n]", "case let .lookedBack(n): [30: xing100, 100: xing30][n]", DARUMA),
    ("Daruma: the white dolls left off", A + "DarumaViews.swift", "case let .lookedBack(n): [30: xing30, 100: xing100][n]", "case .lookedBack: nil", DARUMA),
    ("Daruma: looked back misnamed", A + "DarumaViews.swift", 'case let .lookedBack(n): return String(localized: "\\(n) days looked back")', 'case let .lookedBack(n): return String(localized: "\\(n) active days")', DARUMA),
    ("Daruma: 宋高宗's page wrong", A + "DarumaViews.swift", 'source: commons("NPM-故書000149 宋高宗千文 冊.pdf", page: 8))', 'source: commons("NPM-故書000149 宋高宗千文 冊.pdf", page: 9))', DARUMA),
    ("Daruma moment: never in the top line", A + "TodayListView.swift", "            if let daruma = model.darumaShowing {", "            if let daruma = model.darumaShowing, false {", MOMENT),
    ("Daruma moment: never leaves the line", A + "AppModel.swift", "                self.darumaShowing = nil\n                self.startNextDaruma(clew)", "                self.startNextDaruma(clew)", MOMENT),
    ("Daruma moment: played on the details too", A + "AppModel.swift", "        guard isMenuOpen, listShown, let clew else { return }\n        guard !darumaNews", "        guard isMenuOpen, let clew else { return }\n        guard !darumaNews", MOMENT),
    ("Daruma moment: a round in view waits for the line", A + "AppModel.swift", "            dropOtherDays(clew)\n            announceDaruma(paintRoundsInView(clew))\n            return", "            return", MOMENT),
    ("Daruma moment: played with the menu closed", A + "AppModel.swift", "        guard isMenuOpen, listShown, let clew else { return }\n        guard !darumaNews", "        guard listShown, let clew else { return }\n        guard !darumaNews", MOMENT),
    ("Daruma moment: the shown one not kept", A + "AppModel.swift", "            guard (try? clew.markDarumaCelebrated(next.id)) != nil else {", "            guard true else {", MOMENT),
    ("Daruma moment: a goal's Daruma shown before its news", A + "DarumaViews.swift", "        _settled = State(initialValue: !newsPending)", "        _settled = State(initialValue: true)", MOMENT),
    ("Daruma moment: a round's eye painted again", A + "AppModel.swift", "                self?.darumaEyePainting.remove(goal)\n", "", MOMENT),
    ("Daruma moment: the right eye never painted", A + "AppModel.swift", "            darumaEyePainting.insert(goal)\n", "", MOMENT),
    ("Daruma moment: a waiting round shows both eyes", A + "DarumaViews.swift", "        _painted = State(initialValue: !(waits || paintsEye))", "        _painted = State(initialValue: !paintsEye)", MOMENT),
    ("Daruma moment: a round painted out of view", A + "AppModel.swift", "guard case let .goalRound(goal, _) = round.kind, rowsInView.contains(goal) else { continue }", "guard case let .goalRound(goal, _) = round.kind else { continue }", MOMENT),
    ("Daruma moment: rows out of the list's view count as in view", A + "TodayListView.swift", "            !listScrolls || (f.minY >= v.minY - 1", "            true || (f.minY >= v.minY - 1", MOMENT),
    ("Daruma moment: a round painted only at the next opening", A + "AppModel.swift", "            guard rowsInView != oldValue, isMenuOpen, listShown, !darumaNews.toCelebrate.isEmpty, let clew else { return }", "            guard false, let clew else { return }", MOMENT),
    ("Daruma moment: one queued at the rollover still plays", A + "AppModel.swift", "            darumaNews.toCelebrate.removeAll { $0.day != today }\n", "", MOMENT),
    ("Daruma moment: details show both eyes before it is reached", A + "DetailView.swift", "GoalDaruma(reached: d.progressAmount >= target, size: 52)", "GoalDaruma(reached: true, size: 52)", MOMENT),
    ("Trash Restore does nothing", A + "TrashViews.swift",
     "        refused = model.restore(entry).map { ($0, Date()) }\n", "", TRASH),
    ("Trash keeps a restored row", A + "TrashViews.swift",
     "        refused = model.restore(entry).map { ($0, Date()) }\n        read()\n",
     "        refused = model.restore(entry).map { ($0, Date()) }\n", TRASH),
    ("Trash never reads again", A + "TrashViews.swift", "> 5 { refused = nil }\n            read()\n", "> 5 { refused = nil }\n", TRASH),
    ("Trash: Delete for good does nothing", A + "TrashViews.swift",
     "        refused = model.deleteForGood(entries).map { ($0, Date()) }\n", "", TRASH),
    ("Trash: Delete for good doesn't ask", A + "TrashViews.swift",
     "                    Button { ask(.one(entry)) } label:", "                    Button { deleteForGood([entry]) } label:", TRASH),
    ("Trash keeps a row deleted for good", A + "TrashViews.swift",
     "        refused = model.deleteForGood(entries).map { ($0, Date()) }\n        read()\n", "        refused = model.deleteForGood(entries).map { ($0, Date()) }\n", TRASH),
    ("Trash: the question forgets the days done", A + "TrashViews.swift", "            return switch entry.daysDone {\n", "            return switch 0 {\n", TRASH),
    ("Trash: Empty Trash doesn't ask", A + "TrashViews.swift", "Button(\"Empty Trash…\") { ask(.empty(trash)) }", "Button(\"Empty Trash…\") { deleteForGood(trash.all) }", TRASH),
    ("Trash: Empty Trash takes only what is listed", A + "TrashViews.swift", "        case .all(let trash): trash.all\n", "        case .all(let trash): trash.listed\n", TRASH),
    ("Trash: Empty Trash doesn't name the only one left", A + "TrashViews.swift", "        trash.all.count == 1 ? .one(trash.all[0]) : .all(trash)\n", "        .all(trash)\n", TRASH),
    ("Trash: the question hides that older ones go", A + "TrashViews.swift", "            let goes = switch older {\n", "            let goes = switch 0 {\n", TRASH),
    ("Trash: the question hides what stays", A + "TrashViews.swift", "trash.all.contains { $0.daysDone > 0 }", "trash.all.contains { _ in false }", TRASH),
    ("Trash: Empty Trash takes what was deleted since", A + "TrashViews.swift", "        refused = model.deleteForGood(entries).map { ($0, Date()) }\n", "        refused = model.deleteForGood(entries.count > 1 ? model.wholeTrash()?.all ?? [] : entries).map { ($0, Date()) }\n", TRASH),
    ("Trash: Empty Trash stays when there is nothing", A + "TrashViews.swift", "        if !trash.all.isEmpty {\n", "        if trash.all.count >= 0 {\n", TRASH),
    ("Trash: the row hides the older ones", A + "TrashViews.swift", "if older + steps == 0 { return", "if steps == 0 { return", TRASH),
    ("Trash: a note's Undo stays after Delete for good", A + "AppModel.swift", "        if let id = lastDeletedNote, notes.contains(id) { lastDeletedNote = nil }\n", "", TRASH),
    ("Trash: why it failed goes as the question closes", A + "TrashViews.swift", "timeIntervalSince(last.at) > 5 {", "timeIntervalSince(last.at) >= 0 {", TRASH),
    ("Trash: why it failed greets the next visit", A + "TrashViews.swift", "            if let last = refused, Date().timeIntervalSince(last.at) > 5 { refused = nil }\n", "", TRASH),
    ("Trash: why it failed stays for ever", A + "TrashViews.swift", "        refused = nil\n        asking = question\n", "        asking = question\n", TRASH),
    ("Trash: one restored, and the AI's record goes all the same", A + "AppModel.swift", "guard try Set(entries).isSubset(of: clew.wholeTrash().all) else", "guard try !Set(entries).isDisjoint(with: clew.wholeTrash().all) else", TRASH),
    ("Trash: the question forgets the days of what is listed", A + "TrashViews.swift", "trash.all.contains { $0.daysDone > 0 }", "trash.older.contains { $0.daysDone > 0 }", TRASH),
    ("Trash: only the newest one's Undo goes", A + "AppModel.swift", "items.contains(id) || steps.contains(id) { lastDeleted = nil }", "items.first == id || steps.contains(id) { lastDeleted = nil }", TRASH),
    ("Trash: the row doesn't say which ones", A + "TrashViews.swift", "                        Text(verbatim: Self.summary(trash)).font(.caption).foregroundStyle(.secondary)\n                            .debugFrame(\"trashWhich:\\(Self.summary(trash))\")\n", "", TRASH),
    ("Trash: a copy that failed isn't said", A + "TrashViews.swift", "        case .left(let files):\n            Text(\"Some deleted words may still be in \\(files) of Clew's files. Clew will try again.\").debugFrame(\"eraseLeft\")\n", "        case .left: EmptyView()\n", TRASH),
    ("Trash: no words for a nameless row", A + "TrashViews.swift", "        guard isErased else { return title }\n", "        guard isErased, title != \"\" else { return title }\n", TRASH),
    ("Trash: the AI's record keeps the name", A + "AppModel.swift", "            ai?.memory.forget(entries)\n", "", TRASH),
    ("Trash: a refused delete clears the AI's record", A + "AppModel.swift", "            guard try Set(entries).isSubset(of: clew.wholeTrash().all) else { throw ClewError.notAllowed }\n", "", TRASH),
    ("Trash: Undo stays after Delete for good", A + "AppModel.swift", "        if let id = lastDeleted?.id, items.contains(id) || steps.contains(id) { lastDeleted = nil }\n", "", TRASH),
    ("Trash: the backups are never cleared", A + "AppModel.swift", "        defer { if backups?.owesErasing == true { finishErasing() } }\n", "", TRASH),
    ("Trash: what is owed isn't written down", A + "AppModel.swift", "            if let backups {\n                try backups.erase", "            if let backups, items.isEmpty {\n                try backups.erase", TRASH),
    ("Trash: doesn't say it is clearing the backups", A + "AppModel.swift", "        erasing = .running\n", "", TRASH),
    ("Trash: a copy that failed called done", A + "AppModel.swift", "left.map { $0 == 0 ? .done : .left($0) }", "left.map { _ in .done }", TRASH),
    ("Trash: not tried again at launch", A + "AppModel.swift", "        if backups.owesErasing { finishErasing() } else { erasing = .done }\n", "", TRASH),
    ("Trash: alerts that name it stay on screen", A + "NotificationsAdapter.swift", "        if !ids.isEmpty { center.removeDelivered(ids) }\n", "", NOTIFY),
    ("Trash: another task's alerts go too", A + "NotificationsAdapter.swift", "isErased($0, NotificationPlanner.block(id))", "isErased($0, NotificationPlanner.block(id)) || true", NOTIFY),
    ("Trash: Delete for good leaves the alerts", A + "AppModel.swift", "            await notifications.withdraw { id, block in (try? clew.isDeletedForGood(id, block: block)) == true }\n", "", NOTIFY),
    ("Trash: a step's alert stays", A + "NotificationsAdapter.swift", "isErased($0, NotificationPlanner.block(id))", "isErased($0, nil)", NOTIFY),
    ("Trash: a step's Undo stays", A + "AppModel.swift", "items.contains(id) || steps.contains(id) { lastDeleted = nil }", "items.contains(id) { lastDeleted = nil }", TRASH),
    ("Trash: the backups keep the steps", A + "AppModel.swift", "notes: notes, steps: steps, delete)", "notes: notes, delete)", TRASH),
    ("Trash: the AI's record keeps a step's name", A + "AIMemory.swift", "            case .step(let task): activity.forget(stepOf: task, title: entry.title)\n", "            case .step: break\n", TRASH),
    ("Trash: one step said as several", A + "TrashViews.swift", "steps == 1 ? String(localized: \"1 step\") : String(localized: \"\\(steps) steps\")", "String(localized: \"\\(steps) steps\")", TRASH),
    ("Trash: the question forgets the steps", A + "TrashViews.swift", "return ([goes] + too + stays +", "return ([goes] + stays +", TRASH),
    ("Trash: steps counted as older things", A + "TrashViews.swift", "let count = trash.listed.count + trash.older.count, older", "let count = trash.all.count, older", TRASH),
    ("Trash: a break's alert doesn't say whose", A + "NotificationsAdapter.swift", "when you're ready.\")\n            content.sound = .default\n            content.userInfo[\"itemId\"] = itemId.uuidString\n", "when you're ready.\")\n            content.sound = .default\n", NOTIFY),
    ("Trash: nothing said while it works", A + "TrashViews.swift", "case .running: Text(\"Removing deleted words from your backups…\").debugFrame(\"erasing\")", "case .running: EmptyView()", TRASH),
    ("Board: a nameless card for one deleted for good", A + "TrashViews.swift", "        guard isErased else { return title }\n", "        guard isErased, title != \"\" else { return title }\n", BOARD),
    ("Suggestions keep the empty line", A + "StepViews.swift",
     "    private var lineHidden: Bool { ask.isShown && !typed }\n", "    private var lineHidden: Bool { false }\n", STEPS),
    ("Dismiss leaves an empty line open", A + "StepViews.swift",
     "        .onChange(of: ask.isShown) { was, now in if was, !now, !ask.isThinking, !typed { close() } }\n", "", STEPS),
    ("Esc leaves suggestions open", A + "StepSuggestions.swift",
     "                        .keyboardShortcut(escDismisses ? .cancelAction : nil)\n", "", STEPS),
    ("Notification click leaves the screen", A + "ClewApp.swift",
     "            case .item(let id): screen = .detail(id)\n", "            case .item: break\n", STEPS),
    ("Notification click opens another page", A + "ClewApp.swift",
     "            case .item(let id): screen = .detail(id)\n", "            case .item: screen = .add\n", STEPS),
    ("Notification click not back to the list", A + "ClewApp.swift",
     "            case .list: screen = .list\n", "            case .list: break\n", STEPS),
    ("Typed link loaded at every key", A + "AppModel.swift",
     "        try? await Task.sleep(for: Self.typingPause)\n", "", NEWTASK),
    ("Link left for words still loaded", A + "TimelineNewTask.swift",
     "        guard parsed.isBareLink, let url = parsed.url else {\n            // No longer a bare link: a load still waiting for the pause is not wanted.\n            fetchTask?.cancel()\n",
     "        guard parsed.isBareLink, let url = parsed.url else {\n            // No longer a bare link: a load still waiting for the pause is not wanted.\n", NEWTASK),
    ("Event Undo overwrites a new end", A + "AppModel.swift",
     "        if now?.title != left.title || now?.end != left.end {", "        if now?.title != left.title {", EVENT),
    # Notes (SPEC "Notes")
    ("Notes shift-return submits", A + "NoteBox.swift", "if parent.returnMakesNewLine || (textView as? NoteTextView)?.shiftHeld == true {",
     "if parent.returnMakesNewLine {", NOTES),
    ("Notes draft dropped on Esc", A + "NoteBox.swift", "    func close() {\n        keepDraft()\n",
     "    func close() {\n", NOTES),
    ("Notes draft not restored", A + "NoteBox.swift",
     "state.text = Self.defaults.string(forKey: Self.draftKey) ?? \"\"", "state.text = \"\"", NOTES),
    ("Notes focus ignored", A + "NotesModel.swift", "timer.phase == .focus, !timer.isOver(at: now)",
     "timer.phase == .focus, false", NOTES),
    ("Notes done block chosen", A + "NotesModel.swift", "            guard taskNeeds else { return false }\n", "", NOTES),
    ("Notes half goal skipped", A + "NotesModel.swift",
     "row.item.progress.target != nil ? !row.isGoalReached : !row.isDone", "!row.isDone", NOTES),
    ("Notes earliest start wins", A + "NotesModel.swift", "return (-b.block.start.timeIntervalSinceReferenceDate,",
     "return (b.block.start.timeIntervalSinceReferenceDate,", NOTES),
    ("Notes step before task", A + "NotesModel.swift", "b.block.stepId == nil ? 0 : 1", "b.block.stepId == nil ? 1 : 0",
     NOTES),
    ("Notes: the box forgets which step", A + "NotesModel.swift", "title: pick.title, detail: \"\", stepId: pick.block.stepId)", "title: pick.title, detail: \"\")", NOTES),
    ("Notes: a note is saved without its step", A + "NotesModel.swift", "{ ($0.itemId, $0.title) }, step: context?.stepId)", "{ ($0.itemId, $0.title) })", NOTES),
    ("Notes hover narrows the text", A + "NotesView.swift", "        opacity(shown ? 1 : 0)\n",
     "        frame(width: shown ? nil : 0).opacity(shown ? 1 : 0)\n", NOTES),
    ("Notes hover actions always shown", A + "NotesView.swift", "let showsActions = hovered == note.id && editing == nil",
     "let showsActions = editing == nil", NOTES),
    ("Notes weekday a day too far", A + "NotesView.swift", "if days > 0, days <= 6 {", "if days > 0, days <= 7 {", NOTES),
    ("Notes box under the menu bar", A + "NoteBox.swift", "let top = visible.maxY - visible.height / 4",
     "let top = visible.maxY - 8", NOTES),
    ("Notes banner gone at once", A + "NoteBox.swift", "try? await Task.sleep(for: .seconds(2.0))",
     "try? await Task.sleep(for: .seconds(0.6))", NOTES),
    ("Notes banner stays long", A + "NoteBox.swift", "try? await Task.sleep(for: .seconds(2.0))",
     "try? await Task.sleep(for: .seconds(3.6))", NOTES),
    ("Notes sweep never settles", A + "NoteBox.swift",
     "withAnimation(.easeOut(duration: 0.25)) { state.settled = true }", "_ = 0", NOTES),
    ("Notes title bar safe area", A + "NoteBox.swift", "        host.safeAreaRegions = []\n", "", NOTES),
    ("Notes title bar separator", A + "NoteBox.swift", "        panel.titlebarSeparatorStyle = .none\n", "", NOTES),
    ("Notes banner not the box's size", A + "NoteBox.swift", "            banner.setFrame(frame, display: false)",
     "            banner.setFrame(NSRect(x: frame.minX, y: frame.maxY - max(frame.height, 64), width: frame.width, height: max(frame.height, 64)), display: false)",
     NOTES),
    ("Notes Saved at the banner's top", A + "NoteBox.swift",
     "alignment: settled ? .leading : .topLeading)", "alignment: .topLeading)", NOTES),
    ("Notes Saved a little off-centre", A + "NoteBox.swift",
     "        .padding(.horizontal, 16)\n        .transition(.opacity)",
     "        .padding(.horizontal, 16)\n        .padding(.bottom, 3)\n        .transition(.opacity)", NOTES),
    # What the user saw (2026-11-30): a taller banner drawn at a one-line banner's height (69), at its top.
    ("Notes banner content stuck at a shorter height", A + "NoteBox.swift",
     "        .frame(width: Self.width)\n        .frame(maxHeight: .infinity)\n",
     "        .frame(width: Self.width)\n        .frame(height: settled ? 69 : nil)\n        .frame(maxHeight: .infinity, alignment: .top)\n",
     NOTES),
    # Gemini review of #131: the banner WINDOW capped at a two-line height, wherever its
    # frame comes from (showBanner, or its content a turn later).
    ("Notes banner window capped", A + "NoteBox.swift",
     "    override var canBecomeMain: Bool { false }\n}\n\n/// A click on the banner",
     "    override var canBecomeMain: Bool { false }\n"
     "    override func setFrame(_ rect: NSRect, display: Bool) {\n"
     "        var r = rect\n"
     "        if r.height > 85 { r.origin.y += r.height - 85; r.size.height = 85 }\n"
     "        super.setFrame(r, display: display)\n"
     "    }\n}\n\n/// A click on the banner",
     NOTES),
    ("Notes three lines", A + "NoteBox.swift", "focusRequest: state.focusRequest, maxLines: 4,",
     "focusRequest: state.focusRequest, maxLines: 3,", NOTES),
    ("Notes draft opens short", A + "NoteBox.swift", "        place(panel, height: 50)\n        fitNow(panel)\n",
     "        place(panel, height: 50)\n", NOTES),
    ("Notes text under the title bar", A + "NoteBox.swift", "almost hidden).\n        scroll.automaticallyAdjustsContentInsets = false\n",
     "almost hidden).\n", NOTES),
    ("Notes swept text a SwiftUI label", A + "NoteBox.swift", "NoteTextShown(text: state.savedText, scrolledBy: state.savedScroll, maxLines: 4)",
     "Text(verbatim: state.savedText).lineLimit(4)", NOTES),
    # No "swept text centred" entry: save() hands showBanner the fitted box's frame, whose
    # height is exactly the swept text's (same text, During and padding), so the swept text
    # fills the banner and top-aligned and centred are the same place. That mutation could
    # not be killed: it changed nothing (Gemini review of #132, 2026-12-01).
    ("Notes swept text shows the start", A + "NoteBox.swift",
     "state.savedScroll = Self.scrollView(in: panel?.contentView)?.contentView.bounds.minY ?? 0", "state.savedScroll = 0", NOTES),
    ("Notes swept text always at the end", A + "NoteBox.swift", "y: min(max(0, scrolledBy), most)", "y: most", NOTES),
    ("Notes swept one line shorter", A + "NoteBox.swift",
     "let height = max(min(used, line * CGFloat(maxLines)).rounded(.up), 22)",
     "let height = min(used, line * CGFloat(maxLines)).rounded(.up)", NOTES),
    ("Notes saved in another size", A + "NoteBox.swift", "        .font(Font(NoteBox.textFont))\n        .padding(.horizontal, 16)",
     "        .font(.body)\n        .padding(.horizontal, 16)", NOTES),
    ("Notes focus runs while writing", A + "NoteBox.swift", "        pauseFocusForNote()\n", "", NOTES),
    ("Notes focus stays paused after", A + "NoteBox.swift", "        resumeFocusAfterNote()\n    }\n", "    }\n", NOTES),
    ("Notes paused focus resumed", A + "NoteBox.swift", "timer.phase == .focus,\n              !timer.isPaused, ",
     "timer.phase == .focus,\n              ", NOTES),
    ("Notes During gone in the sweep", A + "NoteBox.swift",
     "                            NoteDuringLine(title: context.title)\n                                .debugFrame(\"sweptDuring\\(state.bannerShown)\")\n",
     "                            EmptyView()\n", NOTES),
    ("Notes band shrinks back", A + "NoteBox.swift", "                .frame(width: Self.width * sweep)\n                .opacity(settled ? 0 : 1)\n",
     "                .frame(width: settled ? 3 : Self.width * sweep)\n", NOTES),
    ("Notes Saved bold", A + "NoteBox.swift", "Text(\"Saved\")   // not bold", "Text(\"Saved\").fontWeight(.semibold)   // not bold", NOTES),
    ("Notes break paused", A + "NoteBox.swift", "let timer = model.focus, timer.phase == .focus,", "let timer = model.focus,", NOTES),
    ("Notes expired focus paused", A + "NoteBox.swift", "!timer.isPaused, !timer.isOver(at: model.now()) else", "!timer.isPaused else", NOTES),
    ("Notes another focus resumed", A + "NoteBox.swift",
     "guard let model, let timer = model.focus, timer.itemId == paused.item, timer.startedAt == paused.started,",
     "guard let model, let timer = model.focus,", NOTES),
    ("Notes band stays", A + "NoteBox.swift", "                .frame(width: Self.width * sweep)\n                .opacity(settled ? 0 : 1)\n",
     "                .frame(width: Self.width * sweep)\n", NOTES),
    ("Notes no left bar", A + "NoteBox.swift", "                .frame(width: 3)\n                .opacity(settled ? 1 : 0)\n",
     "                .frame(width: 3)\n                .opacity(0)\n", NOTES),
    ("Notes quit leaves it paused", A + "NoteBox.swift", "        watchQuit()\n", "", NOTES),
    ("NoteTask Off still asks", A + "AIModel.swift", "    var canSuggestFromNotes: Bool { canSuggestSteps && notesAccess != .off }",
     "    var canSuggestFromNotes: Bool { canSuggestSteps }", AI),
    ("NoteTask two at once", A + "NoteTasks.swift", "        guard let ai = model.ai, ai.canSuggestFromNotes, asking == nil, note.isOpen else { return }",
     "        guard let ai = model.ai, ai.canSuggestFromNotes, note.isOpen else { return }", AI),
    ("NoteTask changed note shown", A + "NoteTasks.swift", "        return sent[id] == note.text\n",
     "        return true\n", AI),
    ("NoteTask steps lost", A + "NoteTasks.swift", "        model.makeTask(fromNote: id, in: today ? .today : .later, title: title, steps: steps)",
     "        model.makeTask(fromNote: id, in: today ? .today : .later, title: title, steps: [])", AI),
    ("NoteTask sort without all", A + "NoteTasks.swift", "        guard let ai = model.ai, ai.canSuggestFromNotes, ai.notesAccess == .all, asking == nil,",
     "        guard let ai = model.ai, ai.canSuggestFromNotes, asking == nil,", AI),
    ("NoteTask edit keeps request", A + "NoteTasks.swift", "        if asking == .one(id) { cancel() }\n        shown[id] = nil",
     "        shown[id] = nil", AI),
    ("NoteTask esc drops first", A + "NoteTasks.swift", "        if asking != nil { cancel(); return true }\n",
     "", AI),
    ("NoteTask done keeps suggestion", A + "NoteTasks.swift", "        for id in shown.keys where open[id] == nil || (sent[id] != nil && open[id] != sent[id]) { shown[id] = nil }\n",
     "", AI),
    ("NoteTask lowering keeps sort", A + "NoteTasks.swift", "        if asking == .sort, model.ai?.notesAccess != .all { cancel() }\n",
     "", AI),
    ("NoteTask off keeps shown", A + "NoteTasks.swift", "        guard model.ai?.canSuggestFromNotes == true else { return dropAll() }\n",
     "", AI),
    ("NoteTask usage as failure", A + "NoteTasks.swift", "            case .failure(let failure) where failure.provider == .usageLimit:\n                shown[note.id] = .usageLimit",
     "            case .failure(let failure) where failure.provider == .usageLimit:\n                shown[note.id] = .failed", AI),
    ("NoteTask ended keeps", A + "NoteTasks.swift", "            case .failure(let failure) where failure.provider == .signInEnded:\n                dropAll()   // ready is gone: ✨ and everything go",
     "            case .failure(let failure) where failure.provider == .signInEnded:\n                break", AI),
    ("NoteTask failure never clears", A + "NoteTasks.swift", "            try? await Task.sleep(for: .seconds(5))\n            clear(self)",
     "            try? await Task.sleep(for: .seconds(5))\n            if false { clear(self) }", AI),
    ("NoteTask sent replaced", A + "NoteTasks.swift", "        sent[note.id] = note.text   // the others' stay, for what shows under them (review)",
     "        sent = [note.id: note.text]", AI),
    ("NoteTask sort under editing", A + "NoteTasks.swift", " where stillAsSent(id, model) && id != editingNote {",
     " where stillAsSent(id, model) {", AI),
    ("NoteTask sort failure lost", A + "NoteTasks.swift", "                sortFailure = .failed\n",
     "", AI),
    ("Notes box grows a turn late", A + "NoteBox.swift", "            measure(view, now: true)", "            measure(view)", NOTES),
    ("Notes box grows by the raw height", A + "NoteBox.swift", "parent.onGrow(max(next, 22) - max(old, 22))",
     "parent.onGrow(next - old)", NOTES),
    ("Notes caret scroll kept", A + "NoteBox.swift", "        super.scrollRangeToVisible(range)\n        if let scroll = enclosingScrollView { NoteEditorField.unscrollIfAllShows(scroll) }",
     "        super.scrollRangeToVisible(range)", NOTES),
    ("Notes emptied field left scrolled", A + "NoteBox.swift", "        guard clip.bounds.minY != 0 else { return }\n        clip.scroll(to: .zero)",
     "        guard false else { return }\n        clip.scroll(to: .zero)", NOTES),
    ("Notes box laid out a turn late", A + "NoteBox.swift", "        panel.contentView?.layoutSubtreeIfNeeded()\n        unscrollIfAllShows()\n    }",
     "        unscrollIfAllShows()\n    }", NOTES),
    ("Notes reopened draft drawn before layout", A + "NoteBox.swift",
     "        panel.setFrame(frame, display: false)\n        panel.contentView?.layoutSubtreeIfNeeded()\n    }",
     "        panel.setFrame(frame, display: true)\n    }", NOTES),
    ("Notes box shrinks a turn late", A + "NoteBox.swift", "guard let panel, panel.isVisible, abs(delta) > 0.5 else { return }",
     "guard let panel, panel.isVisible, delta > 0.5 else { return }", NOTES),
    ("Notes banner without task", A + "NoteBox.swift",
     "text = String(localized: \"Saved. Back to: \\(context.title)\\(context.detail)\")",
     "text = String(localized: \"Saved.\"); _ = context", NOTES),
    # What next? by rules (SPEC "What next?", changed 2026-11-26)
    ("Next with one open task", A + "WhatNextPanel.swift", "        focus == nil && whatNextOpenRows.count >= 2\n",
     "        focus == nil && whatNextOpenRows.count >= 1\n", AI),
    ("Next during a focus", A + "WhatNextPanel.swift", "        focus == nil && whatNextOpenRows.count >= 2\n",
     "        whatNextOpenRows.count >= 2\n", AI),
    ("Next only with AI", A + "WhatNextPanel.swift", "        focus == nil && whatNextOpenRows.count >= 2\n",
     "        ai?.isReady == true && focus == nil && whatNextOpenRows.count >= 2\n", AI),
    ("Next focus keeps it open", A + "WhatNextPanel.swift", "        guard model.focus == nil else { return close() }",
     "        guard true else { return close() }", AI),
    ("Next closes without AI", A + "WhatNextPanel.swift", "        guard model.focus == nil else { return close() }",
     "        guard model.focus == nil, model.ai?.isReady == true else { return close() }", AI),
    ("Next shows two", A + "WhatNextPanel.swift", "        picks = Array(chosen.prefix(3))\n",
     "        picks = Array(chosen.prefix(2))\n", AI),
    ("Next not by rules", A + "WhatNextPanel.swift", "        let chosen = WhatNext.choose(model.whatNextCandidates(), now: now, calendar: .current)\n",
     "        let chosen = model.whatNextCandidates().map { WhatNext.Choice(itemId: $0.itemId, reason: .onList) }\n", AI),
    ("Next choose does nothing", A + "WhatNextPanel.swift", "        picks.swapAt(0, i)\n",
     "", AI),
    ("Next focus 10 min", A + "WhatNextPanel.swift", "model.startFocus(row, minutes: 25)",
     "model.startFocus(row, minutes: 10)", AI),
    ("Next other never", A + "WhatNextPanel.swift", "focus: true,\n                             other: pick.itemId != first,",
     "focus: true,\n                             other: false,", AI),
    ("Next title goes nowhere", A + "WhatNextPanel.swift", "        model.requestReveal(pick.itemId)\n",
     "", AI),
    ("Next dismissal forgotten", A + "WhatNextPanel.swift", "        if isOpen { model.ai?.recordNextDismissed() }\n",
     "", AI),
    ("Next ticked pick stays", A + "WhatNextPanel.swift", "        let left = picks.filter { open.contains($0.itemId) }\n",
     "        let left = picks\n", AI),
    ("Next fetched as typed", A + "WhatNextPanel.swift", "return WhatNext.Candidate(itemId: row.id, title: row.item.title, typed: row.item.titleOrigin == .typed,",
     "return WhatNext.Candidate(itemId: row.id, title: row.item.title, typed: true,", AI),
    ("Next focus keeps a fetched title", A + "WhatNextPanel.swift", "typed: row.item.titleOrigin == .typed, focus: true,",
     "typed: true, focus: true,", AI),
    ("Next open keeps a fetched title", A + "WhatNextPanel.swift", "typed: row.item.titleOrigin == .typed, focus: false,",
     "typed: true, focus: false,", AI),
    ("Next blocks with the timeline off", A + "WhatNextPanel.swift", "        let blocks = timelineShown ? (timeline?.blocks ?? []) : []\n        return whatNextOpenRows",
     "        let blocks = timeline?.blocks ?? []\n        return whatNextOpenRows", AI),
    ("Next done step's block counts", A + "WhatNextPanel.swift", "b.block.itemId == row.id && (b.block.stepId.map(openSteps.contains) ?? true)",
     "b.block.itemId == row.id", AI),
    ("Next step blocks ignored", A + "WhatNextPanel.swift", "b.block.itemId == row.id && (b.block.stepId.map(openSteps.contains) ?? true)",
     "b.block.itemId == row.id && b.block.stepId == nil", AI),
    ("Next no priority", A + "WhatNextPanel.swift", "isGoal: row.item.progress.target != nil, priority: row.item.priority,",
     "isGoal: row.item.progress.target != nil, priority: false,", AI),
    ("Next reason not worked out again", A + "WhatNextPanel.swift", "        return whatNextText(reason ?? choice.reason)",
     "        return whatNextText(choice.reason)", AI),
    ("Next goal not a goal", A + "WhatNextPanel.swift", "isGoal: row.item.progress.target != nil, priority: row.item.priority,",
     "isGoal: false, priority: row.item.priority,", AI),
    ("Next reached goal open", A + "WhatNextPanel.swift", "$0.item.progress.target != nil ? !$0.isGoalReached : !$0.isDone",
     "!$0.isDone", AI),
    ("Next opens anyway", A + "WhatNextPanel.swift", "        guard model.canShowNext else { return }\n", "", AI),
    ("Next closing nothing recorded", A + "WhatNextPanel.swift", "        if isOpen { model.ai?.recordNextDismissed() }", "        model.ai?.recordNextDismissed()", AI),
    ("Next focus through steps", A + "WhatNextPanel.swift", "$0.block.itemId == itemId && $0.block.stepId == nil }",
     "$0.block.itemId == itemId }", AI),
    ("Next menu close leaves the panel", A + "AppModel.swift", "        whatNext.close()\n        closeFeeling()\n        renamingStep = nil",
     "        closeFeeling()\n        renamingStep = nil", AI),
    ("Next rollover keeps it", A + "AppModel.swift", "didSet { if oldValue?.day != today?.day, oldValue != nil { whatNext.close() } }",
     "didSet { }", AI),
 # Articles (SPEC 2026-12-02): read, not watched; named; a page icon.
 ("Articles watched", A+"CollectionView.swift", "static func reads(_ source: Source) -> Bool { source != .extensionYouTube }",
     "static func reads(_ source: Source) -> Bool { source == .extensionX }", ARTICLES),
 ("Articles unnamed", A+"CollectionView.swift", "        case .extensionArticles: String(localized: \"Articles\")\n", "", ARTICLES),
 ("Articles icon", A+"CollectionView.swift", "        case .extensionArticles: \"doc.text\"\n", "", ARTICLES),
 ("Article circle shown", A+"CollectionView.swift", "if !isArticle { circle.debugFrame", "if true { circle.debugFrame", ARTICLES),
 ("Post circle hidden", A+"CollectionView.swift", "if !isArticle { circle.debugFrame", "if isArticle { circle.debugFrame", ARTICLES),
 ("Article no Mark as read", A+"CollectionView.swift", "return [entry.doneAt != nil ? .notRead : .markRead, .delete]", "return [.delete]", ARTICLES),
 ("Mark as read does nothing", A+"CollectionView.swift", "        case .markRead: model.toggleFinished(entry)\n", "        case .markRead: break\n", ARTICLES),
 ("Article Not read gone", A+"CollectionView.swift", "return [entry.doneAt != nil ? .notRead : .markRead, .delete]", "return [.markRead, .delete]", ARTICLES),
 ("Not read only undoes today", A+"CollectionView.swift", "        case .notRead, .notFinished: model.markNotFinished(entry.id)\n", "        case .notRead: model.toggleFinished(entry)\n        case .notFinished: model.markNotFinished(entry.id)\n", ARTICLES),
 ("Delete does nothing", A+"CollectionView.swift", "        case .delete: model.delete(entry.id)\n", "        case .delete: break\n", ARTICLES),
 ("Read article circle shown", A+"CollectionView.swift", "if !isArticle { circle.debugFrame", "if !isArticle || isDone { circle.debugFrame", ARTICLES),
 ("Video circle hidden", A+"CollectionView.swift", "if !isArticle { circle.debugFrame", "if item.source == .extensionX { circle.debugFrame", ARTICLES),
 ("Article progress line indented", A+"CollectionView.swift", ".padding(.leading, isArticle ? 0 : 22)", ".padding(.leading, 22)", ARTICLES),
 ("Articles said as watched", A+"CollectionView.swift", "source == .extensionArticles ? String(localized:", "source == .extensionX ? String(localized:", ARTICLES),
]

repo = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 and not sys.argv[1].startswith("--") else ".")
binary = repo / "DerivedData/Build/Products/Debug/Clew.app/Contents/MacOS/Clew"


def build() -> bool:
    result = subprocess.run(["xcodebuild", "-project", "Clew.xcodeproj", "-scheme", "Clew", "-configuration", "Debug",
                             "-derivedDataPath", "DerivedData", "build"], cwd=repo, capture_output=True, text=True)
    return result.returncode == 0 and "BUILD SUCCEEDED" in result.stdout


def run(check: str) -> list[str]:
    """What noticed the mutation: FAIL lines, a crash or a hang. Empty: nothing did."""
    try:
        result = subprocess.run([str(binary)], env={"HOME": str(pathlib.Path.home()), check: "1"},
                                capture_output=True, text=True, timeout=450)  # as run-app-checks.sh's longest (CLEW_BOARD_TEST)
    except subprocess.TimeoutExpired:
        return ["TIMEOUT"]
    fails = [l for l in result.stdout.splitlines() if l.startswith("FAIL")]
    if result.returncode != 0 and not fails:
        fails = [f"exit {result.returncode} (crashed or stopped)"]
    return fails


def label(fail: str) -> str:
    """A FAIL line without what it found, which can differ from run to run."""
    return fail.split(" (")[0].strip()


def noticed(check: str, known: set[str]) -> list[str]:
    """What fails in two runs in a row and did not before: a click that a slow machine
    missed is not a kill, nor are two different ones."""
    first = [f for f in run(check) if label(f) not in known]
    again = {label(f) for f in run(check)} if first else set()
    return [f for f in first if label(f) in again]


def before(check: str) -> set[str]:
    """What fails on the unbroken app: nothing if either of two runs passes, else all that
    failed in one or the other, so none of it counts as a kill later."""
    first = run(check)
    second = run(check) if first else []
    return {label(f) for f in [*first, *second]} if second else set()


if "--patterns" in sys.argv:
    stale = [(name, (repo / path).read_text().count(old)) for name, path, old, _, _ in M
             if (repo / path).read_text().count(old) != 1]
    for name, count in stale:
        print(f"{name:40} PATTERN NOT UNIQUE ({count})")
    print(f"{len(M) - len(stale)} of {len(M)} patterns match once")
    sys.exit(1 if stale else 0)

# A SIGTERM restores the sources and rebuilds too, as Ctrl-C does.
signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))

_i = sys.argv.index("--only") if "--only" in sys.argv else -1
only = sys.argv[_i + 1] if 0 <= _i < len(sys.argv) - 1 and not sys.argv[_i + 1].startswith("--") else ""
if _i >= 0 and not only:
    sys.exit("FAIL: --only needs a name")
M = [m for m in M if not only or only in m[0]]
# --changed: only the entries whose pattern overlaps a line this branch changed.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.dont_write_bytecode = True   # no __pycache__ left in the tree
from mutation_changed import part, picked
if "--changed" in sys.argv:
    M = picked(repo, __file__, M)
    print(f"--changed: {len(M)} entries touch this branch's changes", flush=True)
if "--part" in sys.argv:
    _i = sys.argv.index("--part")
    which = sys.argv[_i + 1] if _i + 1 < len(sys.argv) else ""
    M = part(M, which)
    print(f"--part {which}: {len(M)} of them", flush=True)
if "--list" in sys.argv:   # what would run, without building or testing anything
    for m in M:
        print(" ", m[0])
    sys.exit(0)
if not M:
    sys.exit(0)   # nothing to break: no builds
survived = 0
# What fails before anything is broken (a check this Mac cannot pass today) is not a
# kill: only a failure the mutation adds counts.
baseline: dict[str, set[str]] = {}
try:
    if not build():
        sys.exit("FAIL: the unmutated app did not build")
    for check in sorted({m[4] for m in M if not only or only in m[0]}):
        baseline[check] = before(check)
        if baseline[check]:
            print(f"baseline {check}: {sorted(baseline[check])}", flush=True)
            if "--throwaway" in sys.argv:
                sys.exit(f"FAIL: {check} doesn't pass on the unbroken app")
    for name, path, old, new, check in M:
        if only and only not in name:
            continue
        f = repo / path
        orig = f.read_text()
        if orig.count(old) != 1:
            print(f"{name:40} PATTERN NOT UNIQUE ({orig.count(old)})", flush=True)
            survived += 1
            continue
        try:
            f.write_text(orig.replace(old, new))
            if not build():
                print(f"{name:40} BUILD FAILED", flush=True)
                survived += 1
                continue
            fails = noticed(check, baseline.get(check, set()))
            print(f"{name:40} {'KILLED' if fails else 'SURVIVED'}  {fails[:1]}", flush=True)
            survived += 0 if fails else 1
        finally:
            f.write_text(orig)
finally:
    if "--throwaway" not in sys.argv:
        print("rebuilding the unmutated app…", flush=True)
        if not build():
            print("FAIL: the unmutated app did not build", flush=True)
            survived += 1
print(f"{len(M) - survived} of {len(M)} killed", flush=True)
sys.exit(1 if survived else 0)
