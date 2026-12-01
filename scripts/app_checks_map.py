"""Which of the app's debug checks cover which files, for `run-app-checks.sh --changed`
(user, 2026-12-01). lint.py checks that every file in App/Clew is named here."""

AI, NOTES, STEPS, NEWTASK, EVENT = "CLEW_AI_CHECK", "CLEW_NOTES_TEST", "CLEW_STEPS_TEST", "CLEW_NEWTASK_TEST", "CLEW_EVENT_TEST"
ALL = {AI, NOTES, STEPS, NEWTASK, EVENT}
# --changed (user, 2026-12-01): which checks cover a file this branch changed. Most
# checks drive the whole menu (RootView), so what they all share runs them all. A file
# not named here runs them all too, and says so: add it. CI always runs them all.
COVERS = {
    # Shared by every check: the model, the menu's root, the switches, the strings.
    "App/Clew/AppModel.swift": ALL, "App/Clew/ClewApp.swift": ALL, "App/Clew/DebugSwitches.swift": ALL,
    "App/Clew/Localizable.xcstrings": ALL, "scripts/run-app-checks.sh": ALL, "scripts/app_checks_map.py": ALL, "project.yml": ALL,
    # The list, under every check's menu.
    "App/Clew/TodayListView.swift": ALL, "App/Clew/EntryViews.swift": ALL, "App/Clew/StepViews.swift": ALL,
    "App/Clew/ListScroller.swift": ALL, "App/Clew/CollectionPeek.swift": ALL,
    "App/Clew/DoneSoFarViews.swift": ALL, "App/Clew/LaterDayViews.swift": ALL,
    # AI.
    "App/Clew/AIHarness.swift": {AI}, "App/Clew/AIMemory.swift": {AI}, "App/Clew/AIModel.swift": {AI},
    "App/Clew/AIPlumbing.swift": {AI}, "App/Clew/AISettings.swift": {AI}, "App/Clew/StepSuggestions.swift": {AI},
    "App/Clew/WhatNextPanel.swift": {AI}, "App/Clew/WeekCardView.swift": {AI},
    "App/Clew/NoteTasks.swift": {AI, NOTES},
    # Notes.
    "App/Clew/NoteBox.swift": {NOTES}, "App/Clew/NotesHarness.swift": {NOTES}, "App/Clew/NotesModel.swift": {NOTES},
    "App/Clew/NotesView.swift": {NOTES},
    # Steps, details.
    "App/Clew/StepsHarness.swift": {STEPS}, "App/Clew/DetailView.swift": {STEPS},
    # The timeline.
    "App/Clew/DayTimelineView.swift": {STEPS, NEWTASK, EVENT}, "App/Clew/TimelineNewTask.swift": {NEWTASK, STEPS},
    "App/Clew/Snapshot.swift": {NEWTASK, EVENT},
    "App/Clew/EventEditView.swift": {EVENT}, "App/Clew/CalendarSource.swift": {EVENT},
    # No check covers these (Settings pages, the status item, the browser, system glue):
    # check them by hand.
    "App/Clew/BrowserConnection.swift": set(), "App/Clew/BrowserSettings.swift": set(),
    "App/Clew/CollectionView.swift": set(), "App/Clew/DarumaImage.swift": set(),
    "App/Clew/EventUndoCheck.swift": set(), "App/Clew/LoginItem.swift": set(),
    "App/Clew/MenuBarRingImage.swift": set(), "App/Clew/NotificationsAdapter.swift": set(),
    "App/Clew/OpenShortcutHotkey.swift": set(), "App/Clew/OpenShortcutRecorder.swift": set(),
    "App/Clew/SettingsView.swift": set(), "App/Clew/TimePicker.swift": set(),
    "App/Clew/TitleFetcher.swift": set(), "App/Clew/Updates.swift": set(),
    "App/Clew/Clew.entitlements": set(),
}
# Whole folders: the core runs under every check; the AI packages under the AI check;
# what is not part of the app (docs, the extension, its gateway, tests, other scripts)
# under none.
PREFIXES = [("Sources/ClewDomain/", ALL), ("Sources/ClewCore/", ALL), ("Sources/ClewStore/", ALL),
            ("Sources/ClewAI/", {AI}), ("Sources/ClewAgent/", {AI}), ("App/Clew/Assets.xcassets/", set()),
            ("Sources/ClewGateway/", set()), ("Extension/", set()), ("Tests/", set()), ("docs/", set()),
            ("scripts/", set()), ("Casks/", set()), (".github/", set()), (".claude/", set())]
NONE_FILES = {"SPEC.md", "AGENTS.md", "README.md", "CHANGELOG.md", ".gitignore", "Package.swift", "Package.resolved"}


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


