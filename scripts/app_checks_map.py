"""Which of the app's debug checks cover which files, for `run-app-checks.sh --changed`
(user, 2026-12-01). lint.py checks that every file in App/Clew is named here."""

AI, NOTES, STEPS, NEWTASK, EVENT = "CLEW_AI_CHECK", "CLEW_NOTES_TEST", "CLEW_STEPS_TEST", "CLEW_NEWTASK_TEST", "CLEW_EVENT_TEST"
MAKEUP, ARTICLES, DAYS, TRASH = "CLEW_MAKEUP_TEST", "CLEW_ARTICLES_TEST", "CLEW_DAYS_TEST", "CLEW_TRASH_TEST"
KEYS, LABELS, OTHERDAYS, DARUMA = "CLEW_KEYS_TEST", "CLEW_LABELS_TEST", "CLEW_OTHERDAYS_TEST", "CLEW_DARUMA_TEST"
MOMENT, FEELING, BOARD, DATA = "CLEW_DARUMA_MOMENT_TEST", "CLEW_FEELING_TEST", "CLEW_BOARD_TEST", "CLEW_DATA_TEST"
NOTIFY, HEIGHT = "CLEW_NOTIFY_TEST", "CLEW_HEIGHT_TEST"
ALL = {AI, NOTES, STEPS, NEWTASK, EVENT, MAKEUP, ARTICLES, DAYS, TRASH, KEYS, LABELS, OTHERDAYS, DARUMA, MOMENT, FEELING, BOARD, DATA, NOTIFY, HEIGHT}
# --changed (user, 2026-12-01): which checks cover a file this branch changed. Most
# checks drive the whole menu (RootView), so what they all share runs them all. A file
# not named here runs them all too, and says so: add it. CI always runs them all.
COVERS = {
    # Shared by every check: the model and what it builds or calls (Updates, the
    # shortcut hotkeys, title fetching, the browser's keychain, What next?'s state), the
    # menu's root and label, the switches, the strings, the build.
    "App/Clew/AppModel.swift": ALL, "App/Clew/ClewApp.swift": ALL, "App/Clew/DebugSwitches.swift": ALL,
    "App/Clew/Localizable.xcstrings": ALL, "scripts/run-app-checks.sh": ALL, "scripts/app_checks_map.py": ALL,
    "project.yml": ALL, "Package.swift": ALL, "Package.resolved": ALL,
    "App/Clew/Updates.swift": ALL, "App/Clew/OpenShortcutHotkey.swift": ALL,
    "App/Clew/NotificationsAdapter.swift": {NOTIFY}, "App/Clew/NotificationsHarness.swift": {NOTIFY},   # other checks run with notify: false
    "App/Clew/TitleFetcher.swift": ALL,
    "App/Clew/BrowserConnection.swift": ALL, "App/Clew/WhatNextPanel.swift": ALL,
    "App/Clew/MenuBarRingImage.swift": ALL, "App/Clew/DarumaImage.swift": ALL,
    "App/Clew/SettingsView.swift": ALL,          # its window helpers are used by the model and the list
    # The list, under every check's menu, and what it shows (the notes line, the ✨ step
    # suggestions, the collections).
    "App/Clew/TodayListView.swift": ALL, "App/Clew/EntryViews.swift": ALL, "App/Clew/StepViews.swift": ALL,
    "App/Clew/ListScroller.swift": ALL, "App/Clew/CollectionPeek.swift": ALL, "App/Clew/CollectionView.swift": ALL,
    "App/Clew/DoneSoFarViews.swift": ALL, "App/Clew/DaysViews.swift": {DAYS, FEELING, BOARD},
    "App/Clew/DaysHarness.swift": {DAYS}, "App/Clew/GoalsReachedViews.swift": {DAYS},
    "App/Clew/DayFeelingViews.swift": {FEELING, BOARD, HEIGHT}, "App/Clew/FeelingHarness.swift": {FEELING},
    "App/Clew/BoardView.swift": {BOARD}, "App/Clew/BoardHarness.swift": {BOARD}, "App/Clew/BoardMoving.swift": {BOARD},
    "App/Clew/TrashViews.swift": {TRASH}, "App/Clew/TrashHarness.swift": {TRASH}, "App/Clew/LaterDayViews.swift": ALL,
    "App/Clew/DataTroubleView.swift": {DATA}, "App/Clew/DataHarness.swift": {DATA},
    "App/Clew/KeysHarness.swift": {KEYS}, "App/Clew/LabelsHarness.swift": {LABELS},
    "App/Clew/MenuHeightHarness.swift": {HEIGHT},
    "App/Clew/OtherDaysHarness.swift": {OTHERDAYS},
    # The moment and the goal's Daruma are on the list and the details (SPEC "Daruma").
    "App/Clew/DarumaViews.swift": ALL, "App/Clew/DarumaHarness.swift": {DARUMA},
    "App/Clew/DarumaMomentHarness.swift": {MOMENT},
    "App/Clew/NotesView.swift": ALL, "App/Clew/StepSuggestions.swift": ALL,
    # AI.
    "App/Clew/AIHarness.swift": {AI}, "App/Clew/KeychainHarness.swift": {AI}, "App/Clew/AIMemory.swift": {AI}, "App/Clew/AIModel.swift": {AI},
    "App/Clew/AIPlumbing.swift": {AI}, "App/Clew/AISettings.swift": {AI}, "App/Clew/WeekCardView.swift": {AI},
    "App/Clew/NoteTasks.swift": {AI, NOTES},
    # Notes.
    "App/Clew/NoteBox.swift": {NOTES, FEELING, BOARD}, "App/Clew/NotesHarness.swift": {NOTES}, "App/Clew/NotesModel.swift": {NOTES, AI},
    # Steps, details.
    "App/Clew/StepsHarness.swift": {STEPS}, "App/Clew/DetailView.swift": {STEPS, MAKEUP}, "App/Clew/MakeUpViews.swift": {MAKEUP},
    "App/Clew/MakeUpHarness.swift": {MAKEUP}, "App/Clew/ArticlesHarness.swift": {ARTICLES},
    # The timeline and the event page.
    "App/Clew/DayTimelineView.swift": {STEPS, NEWTASK, EVENT, OTHERDAYS, HEIGHT},
    "App/Clew/TimelineNewTask.swift": {NEWTASK, STEPS, EVENT, OTHERDAYS},
    "App/Clew/Snapshot.swift": {NEWTASK, EVENT, STEPS, NOTES, OTHERDAYS},   # MiddayClock / FakeCalendar are shared
    "App/Clew/EventEditView.swift": {EVENT, OTHERDAYS}, "App/Clew/CalendarSource.swift": {EVENT},
    "App/Clew/TimePicker.swift": {EVENT, LABELS},
    # No check covers these (Settings panes, the live EventKit check): check by hand.
    "App/Clew/BrowserSettings.swift": set(), "App/Clew/LoginItem.swift": set(),
    "App/Clew/OpenShortcutRecorder.swift": set(), "App/Clew/EventUndoCheck.swift": set(),
    "App/Clew/Clew.entitlements": set(),
}
# Whole folders: the core runs under every check; the AI packages under the AI check;
# what is not part of the app (docs, the extension, its gateway, tests, other scripts)
# under none.
PREFIXES = [("Sources/ClewDomain/", ALL), ("Sources/ClewCore/", ALL), ("Sources/ClewStore/", ALL),
            ("Sources/ClewAI/", {AI}), ("Sources/ClewAgent/", {AI}), ("App/Clew/Assets.xcassets/Daruma/", {DARUMA, MOMENT}), ("App/Clew/Assets.xcassets/", set()),
            ("Sources/ClewGateway/", set()), ("design/daruma/", {DARUMA}), ("Extension/", set()), ("Contract/", set()), ("Tests/", set()), ("docs/", set()),
            ("scripts/", set()), ("Casks/", set()), (".github/", set()), (".claude/", set())]
NONE_FILES = {"SPEC.md", "AGENTS.md", "README.md", "CHANGELOG.md", ".gitignore"}


def covering(path: str) -> set[str] | None:
    """The checks that cover a changed file; None: not in the map (all run)."""
    if path in COVERS:
        return COVERS[path]
    if path in NONE_FILES:
        return set()
    for prefix, checks in PREFIXES:
        if path.startswith(prefix):
            return checks
    return None


