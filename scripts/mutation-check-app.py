#!/usr/bin/env python3
"""Mutation check for the app's debug checks (AGENTS.md rule 1 for App/Clew).

Each entry breaks one rule in the app on purpose, rebuilds the Debug app, runs the
named debug check and expects a FAIL. "SURVIVED" means no check noticed: add or fix a
check. The source is always restored and the app rebuilt at the end. Each mutation
rebuilds the app (about a minute), so this runs locally, not in CI; `--patterns` is
fast and only checks that every entry still matches its source once.

  python3 -I scripts/mutation-check-app.py .                 # all
  python3 -I scripts/mutation-check-app.py . --only Notes    # names containing "Notes"
  python3 -I scripts/mutation-check-app.py . --patterns
  python3 -I scripts/mutation-check-app.py . --changed       # only what this branch changed (--list: just name them)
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

M = [
    # Memory (SPEC "Memory")
    ("AI record while not ready", A + "AIModel.swift",
     "                tick: UUID? = nil) {\n        guard isReady else { return }\n", "                tick: UUID? = nil) {\n", AI),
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
     "                FeelingButton(model: model)\n                Spacer()\n",
     "                Spacer()\n                FeelingButton(model: model)\n", FEELING),
    ("Feeling: caption names the picked face", A + "DayFeelingViews.swift",
     'let caption = String(localized: "How did today feel?")',
     'let caption = feeling?.level.map(Feeling.name) ?? String(localized: "How did today feel?")', FEELING),
    # The diary (SPEC "A few words", user 2026-12-15)
    ("Diary: box left out", A + "DayFeelingViews.swift", "            Divider()\n            diary\n", "            Divider()\n", FEELING),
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
     "                } else if let level {\n                    // A face and no ring",
     "                } else if let level, false {\n                    // A face and no ring", FEELING),
    ("Feeling: History's ring has no face", A + "DaysViews.swift",
     "                        if let level {\n                            FeelingFace(level: level, size: 20 * 0.78, circle: false).debugFrame",
     "                        if let level, false {\n                            FeelingFace(level: level, size: 20 * 0.78, circle: false).debugFrame", FEELING),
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
     "        let failed = model.restore(entry)\n", "        let failed: String? = nil\n", TRASH),
    ("Trash keeps a restored row", A + "TrashViews.swift",
     "        let failed = model.restore(entry)\n        read()\n",
     "        let failed = model.restore(entry)\n", TRASH),
    ("Trash never reads again", A + "TrashViews.swift", "        .onChange(of: reads) { _, _ in read() }\n", "", TRASH),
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
    ("Next other never", A + "WhatNextPanel.swift", "focus: true,\n                             other: pick.itemId != first)",
     "focus: true,\n                             other: false)", AI),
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
    return "BUILD SUCCEEDED" in result.stdout


def run(check: str) -> list[str]:
    """What noticed the mutation: FAIL lines, a crash or a hang. Empty: nothing did."""
    try:
        result = subprocess.run([str(binary)], env={"HOME": str(pathlib.Path.home()), check: "1"},
                                capture_output=True, text=True, timeout=150)
    except subprocess.TimeoutExpired:
        return ["TIMEOUT"]
    fails = [l for l in result.stdout.splitlines() if l.startswith("FAIL")]
    if result.returncode != 0 and not fails:
        fails = [f"exit {result.returncode} (crashed or stopped)"]
    return fails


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
if "--changed" in sys.argv:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    sys.dont_write_bytecode = True   # no __pycache__ left in the tree
    from mutation_changed import changed_lines, touches
    lines = changed_lines(repo)
    M = [m for m in M if touches(repo, m[1], m[2], lines)]
    print(f"--changed: {len(M)} entries touch this branch's changes", flush=True)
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
        baseline[check] = set(run(check))
        if baseline[check]:
            print(f"baseline {check}: {sorted(baseline[check])}", flush=True)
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
            fails = [f for f in run(check) if f not in baseline.get(check, set())]
            print(f"{name:40} {'KILLED' if fails else 'SURVIVED'}  {fails[:1]}", flush=True)
            survived += 0 if fails else 1
        finally:
            f.write_text(orig)
finally:
    print("rebuilding the unmutated app…", flush=True)
    if not build():
        print("FAIL: the unmutated app did not build", flush=True)
        survived += 1
sys.exit(1 if survived else 0)
