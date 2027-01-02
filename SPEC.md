# Clew v1 — Spec

*A clew is the ball of thread Ariadne gave Theseus to find his way through the
labyrinth. Clew is a thread through your day: what's left, what's done.*

Status: draft, 2026-11-08. Not started.

## The problem

Many goals (courses, videos and articles, job applications, exercise), but plans
don't hold. Reminders failed before because they were **inconvenient and not
interesting**. Long backlogs feel overwhelming, so nothing gets finished.

What works: **seeing the list**. Something left to do is the warning. Everything
done means a good day. Visible progress ("10 of 30") makes finishing satisfying.

## v1 in one picture

```
 ☑︎  3/4                        ← menu bar title (icon + done/total: Today, plus anything ticked below)
 ─────────────────────────────────────
 (day timeline)
 ✓ Exercise
 ✓ Apply to 1 job
 ✓ Read 1 article
 ○ Stretch
   Goals & Later
 ○ ML course 🔗   ███████░░░░░░  10/30
 ○ Book pages     ███░░░░░░░░░ 120/500
 ○ An article to read 🔗
 ─────────────────────────────────────
 YouTube Watch Later       9 to watch ›
 ─────────────────────────────────────
 + add                              ⚙︎
```

## In scope

1. **Menu bar list.** A SwiftUI `MenuBarExtra`. The title shows `done/total` for today
   (*changed* 2026-11-18, *user*: or a ring; see "The menu bar ring").
   Click it to open today's list. No main window is required. A global shortcut also
   opens the list (default **⌘.**, changeable in Settings › General), and a second one
   writes a note (default **⌥⌘.**; see "Notes", 2026-11-22). They use a
   Carbon hotkey, so the sandbox stays on and Clew needs no Accessibility permission
   (2026-11-11). It opens the list through Clew's own menu bar item, in-process: by
   clicking it on macOS 14–26; on macOS 27, where that click does nothing (user,
   2026-11-20), through the item's expanded interface session, which also closes the menu
   when Settings opens. Each step is logged (subsystem `io.github.zihao-qi.clew`,
   category `menu-bar`).
2. **Item kinds.**
   - *Once*: done on a chosen day; if not done, it quietly moves to tomorrow.
     Saved links in the Later pile behave the same once picked for a day
     (*changed* 2026-11-15: a Later item moved to Today is there for that day only).
   - *Repeating*: daily, chosen weekdays, or N times per week. Once a weekly
     target is met, the item leaves Today's list until next Monday, unless you
     ticked it today.
   - *Counted goal*: a total (e.g. 30 videos). One click is `+1`; click again
     to log more. The bar shows progress in the current round; the item counts as
     done today once you've added at least one. It lives in **Goals & Later**, not
     on Today, and has no schedule (*changed* 2026-11-15; see "Today and Goals &
     Later"). **Reaching the total means the goal
     is reached:** Clew congratulates you and counting stops until you choose
     *Next round* (same total, from zero), *Raise target*, or *Done* (it leaves the
     list after the day). Every round stays in the history; each reached round
     earns a Daruma (see "Daruma", 2026-12-10).
3. **Links.** Any item can have a URL. The small link mark after its title opens
   it in the default browser. Pasting a link into `+ add` fills in the page's title,
   which you can edit before saving.
4. **Done in one click.** Click `○` to mark it done (counted goals: +1). If rating
   dots are switched on (Settings, off by default), five small dots (how it felt:
   rough, meh, okay, good, great) then appear at the right end **of the same row**
   as a hint, fading if unused; hovering there later shows them again to rate or
   change today's rating. Counted goals show no hint (it would hide the count while
   ticking): hover their bar to rate; the dots take the bar's place and `−` stays. The row never changes
   height and the dots never cover the `+1` target, so rapid ticks can't mis-click.
   Optional; they fade after a few seconds. Ticked items stay visible until the day
   rolls over, so undo is always one click away.
5. **Later.** Choosing "Later" in `+ add` puts an item (a link or not) in **Goals &
   Later**, the second list in the menu (*changed* 2026-11-15: it was a hidden pile
   with a count and a "Pick 1–3 for today" screen; see "Today and Goals & Later"). A
   pasted link goes to Today like anything else unless Later is chosen. The old
   "Still want this?" (Keep / Let go after 6 weeks untouched) is gone (*user*,
   2026-11-15). Any item can be deleted (right-click › Delete, or the Delete key).
   Delete hides it for good; its history is kept.
6. **Gentle reminders** (optional, per item, off by default). One notification at
   a chosen time on each day the item is on Today (*changed* 2026-11-15: or in Goals
   & Later) and not done yet, with **Done**,
   **Later** (once-items and links only; *changed* 2026-11-15: removed) and **Open**
   (only when it has a link). No repeats within a day, no escalation. A reminder is
   for its own day (*changed* 2026-12-08): its Done ticks only on that day; after the
   rollover it ticks nothing, and Clew withdraws the reminder from Notification Center
   when it next refreshes (at once if it is running). **Clicking a notification**
   itself, not a button (2026-12-08), opens the menu: today's reminder on its item's
   details; every other notification (summaries, block alerts, "Done?", focus and
   break, a reminder whose day is over or whose item is deleted) on the list. A click
   while the menu is open changes its page and keeps it open.
7. **Day summaries** (each optional): morning "6 today" at 9:00, evening "5/6 done"
   at 21:00, both changeable. Short, friendly, never a list of failures. A day
   with no ticks gets an encouraging line instead of "0/6". Summaries and reminders
   follow the clock where you are: 9:00 stays 9:00 after travel, once a day. Timers and
   blocks end and start at their own moment, wherever you are (2026-12-21).
8. **Local data.** A SQLite database (GRDB) in Application Support. One-click JSON
   export. No account. **One Clew at a time** (2026-12-08, Opus review): another copy
   started while one runs (a Homebrew one beside a local build) opens the running
   Clew's menu and quits before touching the data. Opening the running Clew again
   (Finder, Spotlight) opens its menu too. The only internet use (besides the opt-in update check below) is fetching the title of a link
   pasted or typed alone into an entry box, once typing pauses: one load of that page (and its redirects), no cookies, nothing else sent. While a
   browser is paired (v1.1), Clew also listens on this Mac only (`127.0.0.1`) for
   its extension. With calendar access (v1.2), Clew reads the events of the day its timeline shows from macOS
   Calendar on this Mac; it never stores them, and changes one only when you edit it
   on the timeline (2026-11-19). Only if turned on in
   Settings › About (off by default, 2026-11-13), Clew also asks GitHub once a day
   whether a newer release exists (see "About and updates"). Only while signed in to
   ChatGPT in Settings › AI with **Use AI** on (2026-11-22), Clew sends what "Suggest
   steps", "Notes to tasks" and "Memory" list to OpenAI, when the person asks for
   suggestions; notes only as Settings › AI › Notes allows. (What next? sends nothing
   since 2026-11-26: it chooses by rules on this Mac.)
9. **Launch at login** (`SMAppService`), toggled in a small Settings window.
10. **Task details.** Double-clicking a row opens its details (*changed* 2026-11-21,
    *user*: a click unfolds a task with steps; see "Steps in a task"); so does
    right-click › Details. Habits and goals: a 16-week heatmap
    (*changed* 2026-11-18: goals choose Bars or Heatmap, see "A goal's days") (done days
    filled, other days a quiet gray, never red), days done this week / in the last
    30 days / all time (goals: this round, rounds done, all-time total), and Edit /
    Delete (*changed* 2026-12-02: a missed day can be added later, see "Making up a
    missed day"). Once-tasks, links and videos: where it is, watch progress, a short
    history, and Open (see Decisions, 2026-11-09). No streak counts.
11. **Your order.** Drag rows to reorder them (or, with VoiceOver, Move Up / Move Down;
    *changed* 2026-11-18: no longer in the right-click menu), in Today and
    in Goals & Later alike. Ticking never moves a row. Sorting rules wait until
    manual order isn't enough.
12. **Backups.** A compressed copy every day on this Mac (the last 14 days, plus 8
    weeks before that). Settings › Restore… brings one back; the current data is
    saved first, so a restore can be undone, unless that data is damaged: Restore refuses
    a damaged copy, and says so before (*added* 2026-12-28). A restore clears old saved copies, never the one
    being restored (*added* 2026-12-26). If it can't be done, Settings says so, the
    data stays as it was, and it isn't done later by itself (*changed* 2026-12-27),
    unless the data couldn't be opened meanwhile. One that a quit stops halfway is
    finished at the next launch, or, if it can't be or its backup is damaged by then, the
    data from before is back; Clew never starts empty instead. Before an update changes
    the data, Clew saves a separate backup; if it can't, the data is not changed. Data
    saved by a newer Clew is not opened or changed: Clew says to update. If the data can't be
    opened, Clew says what failed and offers the backups; recovery keeps the original
    files. If the data file is gone or empty (0 bytes) but backups are there, Clew doesn't
    start empty (*added* 2026-12-27, *user*): "Clew can't find your data" offers the newest backup or
    another, with one Restore button that doesn't ask (there is nothing to replace), or
    "Start fresh instead", which asks once; the backups stay, for as long as always. A file put back by hand
    opens the next time the menu does. With no backups it is a first launch. Settings
    shows a failed backup until one succeeds, and the menu says so once a day. The daily
    copy is checked as Restore checks a backup (*added* 2026-12-28): if the data is damaged,
    that copy isn't saved, no older backup is removed, and both say that the data is
    damaged. Restore still works then. (Restore, never downgrade.)

## Design rules (from ADHD/CBT practice)

- **Point of performance** (Barkley): the list is always one glance away, in the menu bar.
- **Chunk big goals** (Safren, CBT for adult ADHD): every long goal becomes
  a visible count of small steps.
- **Distractibility delay** (Safren): a new idea goes to Later in one action,
  so it doesn't derail the current task.
- **No shame.** No red, no streaks, no "missed" counters. Unfinished items roll
  forward silently. Celebrate what got done.
- **Minimal text.** Labels and numbers. No paragraphs, no chatty coaching.
- **Tone:** a friend. Encouraging, never pushy.

## Out of scope for v1 (planned later)

- Further Daruma milestones and an item's own Daruma in its details (a
  goal's current round aside)
  (*changed* 2026-12-10: Daruma themselves are in scope, see "Daruma").
- Opt-in AI help beyond Suggest steps, Memory and Notes to tasks: an evening line, "fits today" from Goals & Later,
  a reader (see docs/AGENT.md, v2 2026-11-22).
- Sync with Dayflow (its local JSON API: `GET /api/day`, `PATCH /api/tasks/:id`).
- iPhone, iCloud sync, Obsidian export.

## Done means used

v1 is done when it has been **used on 5 of 7 days for two weeks**, not when its
tests pass. Clew records active days locally (a day with at least one tick) and
shows them only in Settings (last week's card, 2026-11-15, shows what got done that
week, each item once a day since 2026-11-18, not active days). Until that bar is met, the next work is fixing whatever
stopped daily use, not adding features.

## Decisions (2026-11-08)

- **Today and Goals & Later (user, 2026-11-15; Fable review).** Long-term goals on
  Today made a finished day read "3/5": they are worked on now and then, never all
  done in a day. The menu now has **two visible lists**, one under the other, and only
  the first counts. A folded row or submenu was rejected (it adds steps and hides the
  tasks).
  - **Today** (under the day timeline): once tasks and links planned for today or
    earlier (unfinished ones still carry over, as before), habits on their days, and
    anything from Goals & Later **moved to Today** for today. The menu bar's
    `done/total`, the morning and evening summaries and the "all done" line count
    Today, plus any Goals & Later item ticked today (it counts without moving: a
    finished day with one goal +1 reads "4/4", never "3/3 +1").
  - **Goals & Later** (a divider line, then a quiet section label lined up with the
    circles, then its rows; *changed* 2026-11-16 after use: the line was missing and the
    label sat at the titles; Today has no label, the timeline above says it is today): every counted goal
    that is not reached (see below), and every Later item (once tasks and links saved
    for no day) that is not done. Its rows look and work like Today's (circle, `+1`,
    bars, link mark, a link's site as Pick showed it, details, rating, right-click,
    the Delete key) and have their own order, dragged as on Today; Move Up / Move
    Down stop at each list's ends. New items go to its end. It is always shown in
    full; when the menu reaches the bottom of the screen, Today, Goals & Later and the
    rows under them (YouTube, X, Articles, Notes) scroll together (*changed* 2026-12-28,
    *user*: those rows used to stay above the bottom bar, also with Reflect open). The
    timeline above stays put, and so do the bottom bar and what shows just above it
    (Reflect, What next?, a line with Undo). The bottom bar is always wholly on the screen
    (*user*, the same day), unless what stays put leaves the list less than about
    three rows. While a row or a block is dragged near the list's top or
    bottom edge, the list scrolls by itself, faster nearer the edge (*user*, 2026-11-18),
    as far as the last task. It opens scrolled to the top. With nothing in it, its label is hidden too.
  - **Empty Today:** "Nothing for today." (or "Everything is on the timeline.") stays
    above the Goals & Later label, as now.
  - **Add** keeps its four kinds: Today and Habit go to Today; **Goal** and
    **Later** go to Goals & Later. A goal has a total, no "Repeats" and no time slot
    (both removed). Adding returns to the list, where the new row can be seen
    ("Saved to Later (13)" is gone).
  - **Moving to Today** (for today only): drag a Goals & Later row into Today (it
    lands in the gap where it is dropped), or onto an hour of the day timeline (it is
    placed there and goes to Today's end), or right-click › **Move to Today** (Today's
    end). It then shows in Today until the rollover; the next day it is back in Goals
    & Later at its old place, unless it was done (a ticked once task or link leaves
    for good, as on Today; a goal stays). Dragging it back down or right-click › **Move
    to Goals & Later** undoes the move for today:
    its blocks are removed as when any task leaves Today (ended blocks keep their
    ticks; ticks stay).
  - **Moving to Later:** a once task or link on Today that has no tick can be
    dragged down into Goals & Later (into the gap), or right-click › **Move to
    Later** (its end). Habits stay on Today on
    their days (they cannot be dragged down).
  - **Ticking in Goals & Later** counts today and never moves the row; the row shows
    ticked until the rollover, as on Today, and can be undone. A ticked once task or
    link is done (it leaves the next day). A block of an item moved to Today ticks it
    at its end, as any block; a late tick after the rollover goes to the block's day.
  - **A reached goal** shows its congratulation and choices (Next round, Raise
    target, Done) on its row, wherever it is, on the day it was reached; from the next
    day it is hidden, unless Next round or Raise target was chosen (as before). A goal
    reached by a late tick shows them on its row in Goals & Later; that tick is the
    earlier day's, so it does not count in today's `done/total`. A total lowered
    in Edit to what is done reaches the goal too: that day its row stands in Goals & Later
    (taken off Today if it was moved there) with its congratulation and choices, then
    hides as any reached goal (*user*, 2026-12-07; it used to hide at once, Next round out
    of reach for good).
  - **All done:** when Today's count is complete (done equals total and the total is
    at least 1, including a Goals & Later item ticked today), one quiet line, "All done
    for today", shows above Today's rows (in place of "Nothing for today." or
    "Everything is on the timeline."); otherwise nothing shows (never "2 left").
  - **Focus** on a Goals & Later row moves it to Today first (*user*: focusing on it
    makes it part of today); moving it back, deleting it or the rollover ends a
    running timer as when any task leaves Today.
  - **"Still want this?" is gone** (*user*, 2026-11-15: rather than asking on rows,
    the user deletes what they no longer want). Keep and Let go go with it; Settings ›
    Progress shows no "Let go from Later" any more, and earlier answers stay in the
    history only.
  - **Gone too:** the footer's "Later (N)" button, the "Pick 1–3 for today" screen and
    its ⌘L shortcut, and the "Saved to Later (N)" line.
  - **Goals lose their schedule and time slot.** A goal's "Repeats" and its
    repeating time slot are removed: it is placed on the timeline only by moving it,
    for today.
  - **Reminders work the same in both lists** (*user*, 2026-11-15: a goal may want
    its nudge without being moved, and two behaviours would be odd). A reminder fires
    once a day at its time while the item is in **either list** and still needs
    something today: not done today, and for a goal not reached. So a goal in Goals &
    Later with a reminder nudges every day it has no +1 yet; a habit still only on its
    days. The notification's **Later** button is removed (*user*, 2026-11-15: a
    reminder is a nudge the user asked for; moving tasks is done in the menu); it
    keeps **Done** and **Open**. A reminder set earlier on a Later item now fires
    daily too (accepted: it was set on purpose; Edit turns it off).
  - **Today or every day** (*user*, 2026-11-15). When "Remind me" is switched on, a
    choice beside the time picks **Today** or **Every day** (default Every day, as
    reminders worked so far; existing reminders are Every day).
    - **Every day:** as above, each day the item is in a list and still needs
      something.
    - **Today:** once, at that time on the Clew day it was set (the rollover rule),
      if the item still needs something then; after that day it is spent and Edit
      shows "Remind me" off again. A time already past today cannot be chosen with
      Today: the row says "That time has passed today" and Save is refused until the
      time or the choice changes (nothing is saved; an existing reminder is
      untouched; no notification fires at once). Between midnight and 4 a.m. the
      Clew day is still yesterday, so "Today 9:00" set then is refused as passed (the
      rollover rule; not a bug). Changing the time or the choice later the same day
      sets it again for today.
    - Either way it fires at most once a day, even when a flight west brings its time
      round again (2026-12-21), unless its time or choice is changed that day; and never for an item done today, a reached goal, or a habit not due
      that day. Details show "Reminder 18:00" or "Reminder 18:00 today"; a spent
      one-day reminder shows nothing.
  - **Existing data just moves**, nothing is asked: on the first launch of this
    version every goal's schedule becomes none and its time slot is removed (past
    blocks and ticks stay); a goal with a live block today is moved to Today for
    today, so its block stays. Later items show in Goals & Later; Today's once tasks
    and habits stay on Today; items picked from Later before the update are on Today
    already and carry over as once tasks.
  - The collection rows (YouTube, X, Articles) sit below both lists, as before, and scroll
    with them in a long menu (*changed* 2026-12-28).
  - Details say where an item is: "On Today", "In Goals & Later", "Done Nov 9".
  - VoiceOver: the label "Goals & Later" is a heading; every row has "Move to Today",
    "Move to Goals & Later" or "Move to Later" as actions, so nothing needs a drag.
  - **Moves slide** (user, 2026-11-18): a row moved from a menu or an action (Move to
    Today, Move to Goals & Later, Move to Later, Move Up / Move Down) slides to its new
    place, across the label too, instead of jumping there (about 0.3 s). A drag lands
    where it is dropped, with no slide.

- **Add explains each type (user, 2026-11-17).** A task's type cannot be changed
  after it is added (*user*: changing it was weighed and not allowed, since a goal's
  several +1s a day, its rounds and a habit's slot do not carry over cleanly; to
  change it, add it again). So Add says what each type is: one quiet line under the
  Today · Habit · Goal · Later choice, changing with it:
  - **Today:** "Done once. Stays on Today until you tick it."
  - **Habit:** "Comes back to Today when it repeats." (Not "on its days": a habit done
    N times a week has none; it shows each day until the week's count is met.)
  - **Goal:** "A total to reach, one +1 at a time. Lives in Goals & Later."
  - **Later:** "For another day. Waits in Goals & Later until you get to it." (It can be
    ticked there or moved to Today.)
  The line is secondary text, no icon, placed right after the choice (VoiceOver reaches
  it next; nothing is announced when the choice changes). Edit
  shows no type choice and no line. (A Today task can still go to Later by dragging
  it down or with Move to Later, as before.)

- **A habit cannot leave Today (user, 2026-11-17).** Dragging a habit (its row, or
  its block from the timeline) down into Goals & Later is refused (it would come back
  on its next day; a dropped block still leaves the timeline and its row stays on
  Today, as now). Instead of "That can't be done right now." (or, for a block, no
  word at all), the line that shows refused actions says **"Habits stay on Today. Change
  when it repeats in Edit."** (ticked today or not). A once task or link of Today's own
  (not one moved from Goals & Later, which can always go back) whose row is ticked today
  and dragged down says **"Done today. Undo the tick to move it."** Its block dragged
  down behaves as now (the block leaves the timeline, a block-made tick with it), so
  no hint. Nothing else changes (no new menu item; the hint shows only when it is
  tried).
  - **Refusal lines clear when the menu closes** (all of them, not only these), so a
    line never greets the next opening or the next day. They still clear at the next
    action that succeeds, as before.

- **A day for Later (user, 2026-11-17; Gemini Carbon review).** "Not today, Thursday" in
  one step: a task can wait in Goals & Later for a day, then come to Today **for that
  day** by itself, as if moved there by hand that morning (Distractibility delay:
  park it with a day, so it is not forgotten).
  - **What can have a day:** once tasks and links (not habits, goals, YouTube, X or
    Articles items). The day is a Clew day (it starts at the rollover, 4 a.m.), from tomorrow
    on; today or an earlier day cannot be chosen. One day at a time: choosing another
    replaces it.
  - **Where it is set:**
    - **Add:** with **Later** chosen, one optional row under the line: a checkbox **"On a
      day"** and the day as a button ("Thu, Nov 19"; default tomorrow) that opens the
      app's own month calendar right below it, on a light card; picking a day closes
      it, and checking the box opens it (*changed* after use, 2026-11-18: a switch and the
      system date field, whose calendar was small and looked foreign). While it is on, the line reads "Comes to
      Today on that day." Off adds a plain Later task, as now.
    - **Edit** of a once task or link with no tick (on Today or in Goals & Later): the
      same row. Turning it on for a task of Today's own makes it a Later task with a
      day; turning it off leaves a plain Later task; changing the date moves its day.
    - **Not in the right-click menu** (*changed* after use, 2026-11-18: *user*, the menu
      was getting complicated; "Later until › Tomorrow / Next Monday / Pick a day… / No
      day" and its Pick a day screen are gone). In this list, Edit is the one place, for VoiceOver
      too (the Board has its own Move items, step 5).
      The calendar is as wide as the menu; its outer days line up with the title and
      Save, and today keeps a thin ring.
  - **Giving a day** to a task of Today's own moves it to Later (as Move to Later: off
    Today, at Goals & Later's end, today's blocks removed). A Later task moved to Today
    for today goes back down first (as Move to Goals & Later). A task already in Goals
    & Later keeps its place.
  - **While it waits:** its row in Goals & Later shows its day in quiet secondary text
    at the row's end, lined up with the goals' counts (*changed* after use, 2026-11-18:
    after the title it looked crowded; a link's site stays after the title): "Tomorrow" for the next
    day, a weekday ("Thu") for two to six days on, otherwise the date ("Nov 27"). It can
    be ticked there (done; it leaves the next day, as any Later task), dragged within
    Goals & Later (its day stays), deleted or edited.
  - **Moving it to Today early** (drag up, Move to Today, an hour on the timeline,
    Focus) moves it for today as any Later task, and its day is dropped.
  - **On its day** it is on Today at the end, when Clew first refreshes that day (at
    the rollover, or on waking or opening; several arriving the same day keep the
    order their days were set in), and counts
    in Today's `done/total`. Nothing is announced. It can be dragged, placed on the
    timeline, focused on and moved back down, as any row moved to Today. **If it is not
    ticked that day** (*user*), the next day it is back in Goals & Later at its place,
    a plain Later task with no day, as any row moved to Today for a day. The same if
    the Mac was off or asleep all that day.
  - **Reminders:** while it waits, its every-day reminder does not fire (*user*: a task
    parked until Monday does not nudge before Monday). On its day it fires as on any
    Today row; afterwards, back in Later with no day, as for any Later task. A
    **Today** reminder set on a waiting task does fire that day (it was asked for that
    day). Clew's scheduled notifications for the coming days count it on Today on its
    day, and leave its reminder out on the days before.
  - **Details** show "Comes to Today Thu, Nov 20" while it waits. The history lists a
    day it was on Today only once that day has come, dated by that day; a day that was
    changed or removed before it came is not listed.
  - **Data:** no new field. A day is a `Plan` (the "moved to Today" fact) recorded now
    for that future day, with no Today place (`todaySortKey` nil). Changing or
    removing the day, or moving it early, voids that plan. On its day, Clew's first
    refresh gives it a Today place at the end: the plan is voided and a new one for the
    day inserted with a key (as a reorder does), in the order the plans were recorded.
    Only a Later task's nil-key plan is settled this way (moving a task by hand always
    gives it a place; a goal's nil-key plan, as from the v11 migration, keeps using the
    item's own `sortKey`, as now).

- **Last week's card (user, 2026-11-15; Fable review).** A reminder of how the last
  week went, because looking back at what got done helps the next start (Design
  rules: celebrate what got done). Weekly only: like a game's weekly reset, a missed
  day costs nothing (the user chose this over a daily card and a "welcome back" card;
  no easy-step suggestion; never a notification).
  - **Where:** a small card at the **very top of the menu**, above the day timeline
    (and above the calendar prompt and every timeline line), on the list screen only.
    The menu grows by the card's height, never past the screen (the rows give way, as
    for the timeline, down to about three rows).
  - **When:** last week is the Monday-to-Sunday just before the week that holds
    today (Clew days: a week starts on Monday at Clew's rollover hour, 4 a.m.), even
    when Clew was not opened for weeks. The card shows **once**: the first time the
    menu opens on the list screen in a new week (by click or ⌘.), for that opening
    only. The menu closing (its window losing the keyboard, also to a system alert;
    a right-click menu or the hover peek do not), leaving the list (Add,
    Settings, details, a page) or × ends it, and it does not come back that week
    (*user*, 2026-11-15: it should not sit above the list). It never appears while
    the menu is open (a new week at the rollover, or a late tick, shows it the next
    time the menu opens), nor when going back to the list inside one opening (Esc
    from a page). An opening that is not on the list shows no card and does not use
    it up; neither does an opening with no card to show (switch off, no tick yet).
    Within the opening it was shown in, the card is fixed: it does not change if a
    tick is undone meanwhile. "Shown" is stored as that week's Monday, compared for
    equality, so setting the clock back never hides another week's card. Turning
    the switch off and on again in the same week shows it again if it was not shown
    yet. First launch ever: no card.
  - **In Settings too:** Settings › Progress has a "Last week" section with the same
    lines (no ×), so a card that went by too fast can be read later. It follows the
    same numbers and the same "only when something shows" rule (absent otherwise),
    ignores the switch and whether the card was shown, and is as fresh as the pane's
    other numbers (read when the pane opens or Settings comes forward). VoiceOver
    reads it as ordinary rows.
  - **Only when something shows:** the card (and the Settings section) exist only
    when done, watched or read is above 0 after the rules below; otherwise there is
    no card at all, not an empty one (focus time alone does not bring it). The menu's
    card also comes for Clew's unanswered notes (*added* 2026-11-22, see "What Clew
    noticed"); the Settings section does not.
  - **What** (minimal text, numbers, never a comparison, a drop or anything missed):
    - "Last week" and ×;
    - one line: "23 done" and, when focus time was recorded, "· 3 h 20 min focus"
      (the details page's format: "25 min", "1 h", "2 h 5 min"). **Done** counts each
      item that is not from a collection once on each day of the week it has a tick
      (once tasks, links, habits, goals; *changed* 2026-11-18, *user*: a goal counts
      once on a day however many +1s it got, so 40 pages read is 1, not 40; it was the
      sum of tick amounts). It equals the rise of "Done so far" over that week. "N
      done" is left out when 0;
    - when the week had any, one line for the collections: "4 watched · 2 read"
      (YouTube, X and Articles items, by the item's own source, articles with X posts as
      "read"; ticked or counted finished that week; as on the collection page, items the user deleted are left out, items that
      left the site's list are kept). A list turned off in Settings has no number;
    - up to two highlights: the habits and goals done on the most days that week, at
      least two days each ("Exercise 4× · Read papers 3×"; *changed* 2026-11-18: a goal
      counts its days, not its +1s, as Done does; ties keep the list's order). Titles
      truncate; the count never does.
    - **Deleted items:** done and focus count every tick and session not undone, even
      of items deleted since (history is kept); only highlights and the collection
      numbers leave deleted items out.
    Ticks undone (voided) never count; ticks are counted on the Clew day they belong
    to (a tick at 1 a.m. on Monday belongs to Sunday's week). **The numbers are live**,
    not a snapshot: a Sunday block that settles on Monday, time added by hand to a past
    day, or a "Not finished" changes them, and can bring or remove the card.
  - **Off switch:** Settings › General › "Last week's card" (default on); it turns
    off the menu's card only.
  - VoiceOver reads the card's lines as one element ("Last week: 23 done, 3 hours 20
    minutes of focus, …"); × is "Close last week's card". "What Clew noticed" adds its
    own elements after these (see there). Every number has its singular form.

- **Done so far (user, 2026-11-18; design: the "Clew progress line" canvas).** A line
  that only rises: everything got done, from the first tick (Design rules: celebrate
  what got done; it never dips, so a quiet week costs nothing).
  - **Counting** (*user*): each item counts **once on each day it has a tick**: a once
    task or link the day it is ticked, a habit each day it is done, a goal on each day
    it got any +1 (1 page or 40 pages: 1). YouTube, X and Articles items are left out (they have
    their own pages), as in last week's card. Undone (voided) ticks never count; ticks
    of items deleted since still count (history is kept). Days are Clew days (the
    rollover rule). Last week's card counts the same way.
  - **Where:** Settings › Progress, its first section, "Done so far", above Active days
    and Last week. Not in the menu.
  - **What:** the total ("1,284 done", large) and under it "since Sep 2" (the first
    tick's day) for All, "+N in the last year" for Year, "+N in the last 30 days" for
    30 days; a **range** choice **30 days · Year · All** (default All; Year is the last
    365 days, 30 days the last 30, both ending today; remembered in Clew's settings, so
    it goes with exports and backups); the
    chart: a line of the running total per day (a soft fill under it, 3 or 4 light
    gridlines labelled at the right, a few date labels under it), from the range's
    first day (All: the first tick's day) to today, its bottom the total before the
    range, so a 30-day slope fills the chart. A small ring dot marks each day a goal
    reached its total (a goal deleted since keeps its dots, as its ticks keep counting):
    each round's total is the total recorded when the next round began (Next round
    keeps it), and the current round's is the goal's own (so Raise target moves its
    dot to the day the raised total is reached). Only live ticks and rounds count; an
    undone tick that took a round below its total takes its dot away. One dot a day. The caption under the section:
    "Each task once a day it was done. Dots: a goal reached."
  - **Hover:** a dashed guide at the day under the pointer and a small tip: "Nov 12 ·
    642 done · +9 that day" ("+0 that day" is left out on a quiet day). The line has no
    other interaction.
  - **Before the first tick:** no total; the chart area says "Your first tick starts
    the line." over a dashed baseline.
  - **Fresh** as the pane's other numbers (read when the pane opens or Settings comes
    forward). Light and dark follow the system; the line is the accent colour.
  - **VoiceOver:** the chart is one element: "Done so far: 1,284. 232 in the last 30
    days." (the range's rise; All says only the total), plus the system's chart
    description, so its audio graph can play the line. Last week's card reads its
    highlights as days: "Exercise on 4 days".
  - **A goal's exact numbers** go in its Details (below), not on the line.

- **A goal's days: Bars or Heatmap (user, 2026-11-18).** A goal's Details show its
  counts per day one of two ways, chosen with a small **Bars · Heatmap** switch on the
  chart; the choice is remembered for all goals (default Bars; in Clew's settings, as
  the range is).
  - **Bars:** the last 30 days, one bar a day, its height that day's +1s (all rounds;
    a day with none has no bar), a dashed line at the highest day with its number; the
    first day's date at the left, "Today" at the right. Hover a bar: "Nov 15 · +38".
    Title "Last 30 days".
  - **Heatmap:** the existing heatmap (16 weeks), unchanged. Title "Last 16 weeks".
  - Under either: "+364 on 22 days" ("on 1 day") for what is shown: the 30 days, or
    the heatmap's 16 weeks (left out when 0).
  - Habits keep the heatmap alone, with no switch (a habit counts once a day).
  - VoiceOver: the switch is a two-choice picker "Show as"; the bars read as one
    element ("Last 30 days: +364 on 22 days, most 38 on Nov 15") with the system's
    chart description.

- **Making up a missed day (user, 2026-12-02; Gemini Neon review).** A habit or goal
  done on an earlier day but not ticked then (read 10 pages Tuesday, forgot to tick)
  can be added later, for that day. Once tasks, links and videos have no such choice
  here (they are done or not; a task or link can be marked on the Board or an earlier
  day's timeline); nor have paused, archived or deleted items.
  - **Which days:** from the day the item was created (its Clew day where the Mac is
    now) to yesterday, by the rollover (at 1 a.m. Wednesday, yesterday is Monday).
    Today is ticked as usual. An item created today has no such days, so neither
    choice shows. Any day in that range, on its schedule or not.
  - **What it adds:** a habit is done that day; a goal gets an amount that day (1 up to
    what is left in the round under way, default 1). It counts on its day in the
    heatmap, the bars, "+364 on 22 days", days done this week / 30 days / all time
    and Done so far's line. A goal's amount counts in the round under way (it was added
    now), as a tick now would: a round reached this way shows its choices on its row
    today, and its Done so far dot sits on the made-up day, or on the round's first day
    if that is later (a round is never reached before it began). A habit made up this week counts for
    this week: a 3×/week habit done Mon and Tue, made up for Wed, is done for the week
    and leaves Today (as if Wed had been ticked then). It does not count in today's
    `done/total` otherwise, asks no rating, is not an active day (active days are days
    Clew was used) and is not what Memory learns from. A last week's card not yet shown
    may then show, once, as usual.
  - **Refused** (a quiet line, never red): a habit already done that day ("Already done
    on Tue, Dec 1"); a goal whose round is reached ("This round is reached"; Next round
    first); more than is left ("Only 2 left in this round").
  - **In Edit** (habits and goals; *user*: in Edit, not a button beside it): a section
    **Add for an earlier day**: a day picker (the days above, default yesterday), for a
    goal an amount, and **Add** (Return in the amount adds, never Save; Add is off while
    the amount is empty or 0). The day picker is a date field limited to those days.
    Under it, what was added later for the chosen day, each with **Remove**. Add and
    Remove act at once, as on the heatmap (*user*, review: not with Save), and use the
    item as saved (a Total being edited counts only after Save); Save and Cancel cover
    the other fields. A round reached by Add hides "On today's timeline" at once, as a
    reached goal has none. Edit scrolls when taller than the menu.
  - **On the heatmap** (a habit's, or a goal's in Heatmap): clicking a past square in
    the days above opens a small panel under the heatmap (in the menu, not a popover):
    "Tue, Dec 1", for a habit **Mark done**, for a goal an amount and **Add**; what was
    added later for that day, each with **Remove**. A habit done on the day itself
    shows "Done on Tue, Dec 1" and nothing to add. The panel stays open after Add or
    Remove (showing the result); clicking another past square shows that day; clicking
    the same square, Escape (before Back) or a click elsewhere closes it, and so do
    closing the menu, the rollover and switching to Bars. Today's square, squares
    before the item was created and Bars do nothing (Edit covers every day). A
    collection's heatmap does nothing.
  - **Remove is the way back** (*user*: no Undo banner): it voids the tick (facts are
    never deleted, a void is never undone). Only ticks added later can be removed this
    way, and a goal's only while their round is under way (not after Next round; a
    raised target does not end a round); removing may un-reach the round, as Undo does
    today.
  - **Kept apart:** stored as a tick dated that day with the time it was added and the
    source *added later*, so history and active days can tell it from a tick on the
    day; such a tick never counts as a time block's tick (a block recorded on an earlier
    day holds one, "Other days" step 3, but never decides). A build older than this one
    cannot read a database with such ticks (restore a backup, not downgrade).
  - **VoiceOver:** the heatmap stays one element; Edit's section is the way in, every
    control labelled ("Day to add", "Amount", "Add for Tue, Dec 1", "Remove 10 added
    later", for a habit "Remove done added later").

- **Days: a month of rings (user, 2026-12-07; mock reviewed by the user; Gemini Neon
  review).** A calendar of how each day went, each day drawn as the menu bar ring, so a
  month reads at a glance (Design rules: celebrate what got done).
  - **Where:** Settings › **History**, a pane of its own right under Progress in the
    sidebar (*changed* the same day, *user*: first a section of Progress, under Done so far
    it began at the window's bottom edge and a picked day's tasks needed scrolling;
    "History", as Calendar is taken). Not in the menu (the menu's timeline moves through
    days since 2026-12-09, "Other days", but the month of rings stays here).
  - **The month:** a regular month grid, weeks starting on Monday, the short weekday
    names over it ("Mon"), as many rows as the month needs; the month's name
    ("December 2026") with ‹ › to change month, kept between today's month and the first
    month with a ring or a level of "How did today feel?" (before any, today's month
    only). At either end its arrow is
    dimmed and does nothing. Opening the History pane shows today's month; when the
    section is read again otherwise (Settings comes forward, Today changes) it stays on
    the month shown, moved inside those ends if needed.
  - **Each day:** its date, and under it the **ring**, as in the menu bar (one part per
    task, the smooth ring above 8, done priorities gold and first, all done the filled
    ✓, or the closed ring with the day's face when it has a level ("How did today
    feel?"), drawn at 20 pt in the text colour). **Ring only**, whatever the menu bar shows
    (*user*: the Daruma's faces look alike that small, and it has no gold). A day Clew
    saw with tasks and nothing done shows the empty ring, as the menu bar did. A day
    with no ring shows just its date (and its face if it has a level, "How did today
    feel?"): a day before recording began, a day Clew was not
    running (or never woke), a day with nothing on Today; days after today too, their
    dates fainter. Never red, never "missed".
  - **Today** shows the live ring, the menu bar's own (just its date when Today is
    empty, and its face if answered); its date is in the accent colour.
  - **What a day's ring counts** is what the menu bar's `done/total` counted when Clew
    last saw that day (the items on Today, plus Goals & Later items ticked that day;
    gold for the priorities on Today), kept for each day from this feature on, less what was
    deleted since (Trash, "Its past days"). A day's
    items and priorities stop changing once Clew has seen a later day (within a week),
    even if the clock or time zone then goes back. **Done is live**: one of those items counts as done when it
    has a live tick dated that day, so a habit made up later for that day, or a time
    block's tick that came late (the Mac slept), fills its part, and a tick removed or
    a block's "Not finished" empties it; a goal ticked that day stays in the day and
    done even if a next round began after (the menu bar then shows it to do again, so
    here the ring can show more than the menu bar did). Making up an item that was not on that day's list adds no
    part. (So the rings can count less than Done so far's "+N that day", which counts
    every tick: the rings show the day's plan, the line what got done.)
  - **Over the grid**, one quiet line for the month, today included: "12 days all done
    · 9 priorities" (days all done: every part done, above 0, drawn as the filled ✓ or
    the closed ring with a face; priorities done on any day, all
    done days too; "1 day all done", "1 priority"; a part that is 0 is left out; no
    line when both are).
  - **Clicking a day** with a ring selects it: a soft accent tint behind it (only
    today's date is accent-coloured). Opening the pane selects today if it has a ring,
    otherwise nothing. Clicking the selected day keeps it. Whenever the section is read
    again or the month changes, the selection stays if its day is in the month shown and
    still has a ring; otherwise nothing is selected. With nothing selected, nothing shows
    under the grid (no divider).
  - **Under the grid**, the selected day: "Wed, Nov 18 · 4 of 5 done · 1 h 20 min
    focus" (the year added when not this year; focus as the details page writes it:
    live focus sessions dated that day, any item, left out when 0), then its items as
    rows, one line each (titles truncate): priorities first, then the others in that
    day's order (Today's rows, then Goals & Later items ticked that day). Each row is
    drawn as Today's list draws it: its circle, filled with a ✓ when done; a
    priority's circle gold, done or not, the others' the accent colour when done and
    plain when not; a done title in the secondary colour; title only. A deleted item has no row and no part in the ring (*user*, 2027-01-01;
    before, it kept its title here): see Trash, "Its past days".
    (The user's mock drew them otherwise; this follows the list.) Read-only: nothing to
    tick or change here. Days without a ring do nothing.
  - **Fresh:** read when the pane opens, Settings comes forward, or Today changes (so
    today's cell follows the menu bar). Light and dark follow the system.
  - **VoiceOver:** ‹ and › are "Previous month" and "Next month"; weekday names are
    not read (each day says its own); the month line is read as words ("12 days all
    done, 9 priorities"). Each day with a ring is a button: "Wednesday, November 18: 4
    of 5 done, priorities done: 1"; all done reads "all 5 done" in place of "5 of 5
    done"; the priorities part whenever above 0; today starts with "Today, " (with or
    without a ring); the selected day has the selected trait. A day without a ring reads
    its date (and its level, "How did today feel?"). The line under the grid reads as that day's button does (the year too when
    shown), then the focus: "Today, Monday, December 7: all 5 done, priorities done: 1, 1
    hour 20 minutes of focus"; each row "Send the tax form, priority, done" ("not done";
    "priority" only for one).

- **Keyboard in the menu (user, 2026-12-09).** The rows of Today and Goals & Later can
  be used without the mouse.
  - **↓ / ↑** move a highlight (a soft accent band) over the rows: Today's, then Goals
    & Later's, as shown; it stops at the first and last row and scrolls the row into
    view. Steps are not rows: they move with their task. Nothing is highlighted until
    the first arrow key, so opening the menu looks as before: ↓ starts at the first
    row, ↑ at the last.
  - On the highlighted row: **Space** ticks it as its circle would (a goal: +1; a
    reached goal, whose circle takes no click, nothing);
    **Return** opens its details; **→** shows its steps and **←** hides them (a task
    with steps); **Delete** deletes it, with Undo as always, and the highlight moves to
    the next row (the previous at the end).
  - **Esc** clears the highlight; with none, Esc does what it did before.
  - **Cleared** when the mouse really moves in the menu (rows scrolling under a still
    pointer do not count), when the menu closes, and when its row leaves the list (an
    Undo bringing the row back does not bring the highlight).
  - **Off** while a name or a step is typed (Add Step…'s line, renaming a step, a new
    task on the timeline), while the repeating-event question, What next? or How did today feel? is open
    (their own Return and Esc), and while a mouse button is down (a drag): the keys are
    theirs, as for Delete.
  - VoiceOver keeps its own row navigation; the keys are not announced as buttons.

- **Goals reached (user, 2026-12-09).** A record of each goal that reached its total,
  and the way back to one after its day has passed (a reached goal hides from Goals &
  Later the next day, see "Today and Goals & Later").
  - **Where:** Settings › History, a section "Goals reached" under the month of rings.
  - **Each row:** the goal's title, under it "Total 30 · reached Sat, Dec 5" (with more
    than one round reached: "Total 30 · reached 3 times, last Sat, Dec 5"), the latest
    reached first (same day: by title). Days and rounds come from the goal's live ticks
    and rounds, as Done so far's dots do. A deleted goal is not listed (it is in Trash).
    None yet: "No goal reached yet." The footer: "Next round starts the goal again from
    zero, back in Goals & Later."
  - **Next round** shows on a goal whose current round is reached: as on its row, a new
    round from zero with the same total; the goal is back in Goals & Later (or stays on
    Today if it was moved there today, as with its row's Next round) and the button goes
    (the row stays, a record). Ticks dated after today (the clock set back) count, as
    for its bar. Raise target stays in Edit.
  - **Read** with the month (the pane opening, Settings coming forward, Today changing). A failure shows
    in the section, not in the menu.
  - **VoiceOver:** each row reads its title and line; the button is "Start a next round
    of Read 2 books".

- **Daruma (user, 2026-12-10).** Badges for what got done, each a Daruma doll with one
  character on its belly in a master calligrapher's real hand (Design rules: celebrate what
  got done; lifetime totals only, never streaks, nothing "missing").
  - **The Daruma:** the app icon's own doll (body, brows, round eyes, moustache). On
    these badges the face is about 16% shorter and 7% narrower, lifted mostly at its
    lower edge to give the word 31% more vertical room (*user*, option C, 2026-12-12).
    The three middle belly stripes are left out for **one character**, written in gold
    (the stripes' gold) as large as the belly allows between the face and the stripes,
    never touching the face, not down at the foot. The whole doll shows,
    nothing cut (*user*). The same in light and dark. A **blank eye** is the cream face colour
    inside its gold ring, no pupil; the doll's left eye (the viewer's right) is painted
    first, as by custom.
  - **A colour per kind** (*user*, after a render; the traditional Daruma colours): the
    painted body is recoloured, its shading kept (the nose marks with it). **Red** (the
    icon's own) for done; **blue** for goal rounds; **green** for a habit's days; **gold**
    for days all done, its word in deep red and its side stripes darker so they show;
    **black** for goal rounds in all, the word in gold. **Deep purple** for lifetime
    active days, with a gold cursive 永 (*user*, B1, 2026-12-12). **White** for days
    looked back, the word in ink and the side stripes darker (*user*, from renders,
    2026-12-13).
  - **The words** are cut from museum scans of the masters' own works and traced (never a
    font, never images from sites that do not allow it; *user*): one master per Daruma, a
    different master for each. Each scan is public domain, or published under
    [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (the National Palace
    Museum, Taipei): free to adapt, with credit, a link to the licence and a note that it
    was changed. About gives all three in its Daruma calligraphy section (*user*,
    2026-12-14).

    | Earned by | Word | Master, work |
    |---|---|---|
    | 1 done | 初 | 智永《真草千字文》, cursive |
    | 10 done | 十 | 黃庭堅《廉頗藺相如列傳》 |
    | 100 done | 百 | 王羲之《集王聖教序》 |
    | 500 done | 登 | 俞和《篆隸千文》 |
    | 1,000 done | 千 | 顏真卿《多寶塔碑》 |
    | 5,000 done | 遠 | 康熙《御書千字文》 |
    | 10,000 done | 萬 | 趙孟頫《前後赤壁賦》 |
    | each goal round reached | 成 | 文徵明《四體千字文》, regular script |
    | a habit done on 7 days | 起 | 祝允明《千字文》 |
    | a habit done on 30 days | 恆 | 柳公權《金剛經》 (written 恒) |
    | a habit done on 100 days | 常 | 文彭《千文》 |
    | a habit done on 365 days | 年 | 蘇軾《黃州寒食詩帖》 |
    | 10 days all done | 福 | 米芾《行書三札卷》 |
    | 100 days all done | 和 | 董其昌《楷書千文》 |
    | 365 days all done | 歲 | 王寵《千字文》 |
    | 10 goal rounds reached in all | 滿 | 懷素《自敘帖》 |
    | 50 goal rounds reached in all | 達 | 邊武《千文》 |
    | 100 goal rounds reached in all | 功 | 張照《千字文》 |
    | 1,000 active days | 永 | 趙雍《草書千文》, cursive |
    | 30 days looked back | 省 | 歐陽詢《行書千字文》 |
    | 100 days looked back | 省 | 宋高宗《千文》 |

  - **Worked out, never stored** (GPT Astra review: a stored award's date depended on
    when Clew happened to run). The shelf is a function of the data each time it is
    read (the live facts, plus what they are measured by: a goal's total, History's
    day records, today), as History's numbers are: undone ticks, a raised total or a changed Today
    can take a Daruma away or move its day, and it comes back when the facts do.
    Milestones are only ever added in later versions, never raised or
    removed, so an update never takes one away. Past ticks count: history earns its
    Daruma at once.
  - **Counting and dating** (a Daruma's day is the day its milestone was reached, by
    the facts' own days, not when they were recorded; same day: by the time ticked).
    Ticks and rings dated after today (the clock set back) are left out until their
    day, as in Done so far, so no Daruma is ever dated after today:
    - **done n:** as Done so far counts (each item once on each day it has a live tick;
      YouTube, X and Articles items left out; ticks of items deleted since count; a
      step's tick never): the day of the nth. The captions give the exact totals;
      登 (ascend) and 遠 (far) are words for the journey, not numerals.
    - **a goal round:** reached and dated exactly as its dot in Done so far (live ticks'
      amounts; an earlier round's total is the one recorded at Next round, the current
      round's the goal's own; a made-up amount on its day, or the round's first day if
      that is later). A total lowered in Edit dates it by the tick that reached the new
      total. Rounds are the goal's live ones: round 1 from the goal's making, then each
      live Next round; an undone Next round is no round.
    - **a habit's 7, 30, 100 or 365 days:** its distinct days with a live tick,
      made-up days included: the nth. Each habit separately, no streak required.
    - **10, 100 or 365 days all done:** the days whose ring in History is all done
      (every part done, above 0: the filled ✓, or the closed ring with a face; today's
      as it is now): the nth, not necessarily consecutive. A task deleted since still
      counts as it was here, though the ring no longer shows it (Trash, "Its past days").
    - **10, 50 or 100 goal rounds in all:** every goal's reached rounds, deleted goals'
      included, by their days: the nth.
    - **1,000 active days:** the 1,000th distinct day counted by Progress › Active days,
      over all history through today, not just the last 7 or 14 days. A live check-in
      (including YouTube, X and Articles) or a standing step tick counts, and a
      check-in made on its day still counts when undone or taken back later (*user*,
      2026-12-16: Clew was used that day); a check-in added later does not. Many ticks in a day still count once. Gaps of any length
      are fine. One lifetime Daruma, 永 (enduring), not one per item or per year.
    - **30 or 100 days looked back:** the distinct days with a level ("How did today
      feel?"), through today: the nth, in all, never in a row. A day answered and then
      cleared is no day looked back. Same day as the others: after them.
  - **Deleted items:** a deleted habit's or goal's own Daruma are not shown while it is
    deleted (`deletedAt`, in Trash or not), and are back with Restore; its ticks and
    rounds still count for the others (done, days all done, goal rounds in all, active days).
  - **The eye rite** for goals: a goal's details show its current round's Daruma beside
    its counts (the one Daruma an item's details show; *Out of scope* keeps the rest
    for later): the left eye painted (the round has begun), the right eye blank until
    the round is reached, then painted. On a reached goal's row, its congratulation
    shows the Daruma with both eyes painted on the days it shows (a round not celebrated
    yet keeps its right eye blank until the moment paints it). Shelf Daruma have both
    eyes painted.
  - **Celebrated once:** Clew keeps the Daruma already celebrated, by key (done n; a
    goal round: the goal and its round; a habit's n days: the habit and n; days all
    done n; goal rounds n; active days n; days looked back n), in its settings (exported and backed up; two Macs would
    merge them as a set, never losing one). A Daruma earned and not in that set is
    **celebrated** when its day is today, and added **quietly** otherwise (an earlier
    day: a late tick, a made-up day); on the first launch
    with Daruma, every earned one is added quietly. Undone and earned again, it is in
    the set: no second celebration. Once per Mac's data: a backup from before a
    celebration, restored, can celebrate it again, and two Macs used the same day may
    each celebrate it once. A goal round's key is the goal and the round's start (the
    goal's making for round 1, its Next round's own record after), never its number,
    so undoing a Next round gives no round another's key.
  - **The moment:** while the menu shows its list (or the next time it does that day:
    not while it shows a details page or Settings; at the rollover, what was not shown
    is added quietly). A **goal round**: its row's congratulation paints the right eye
    in front of you (about half a second; with Reduce Motion it simply appears), at the
    same time as the first of the others, if any; a row scrolled out of view keeps the
    eye blank until it is scrolled wholly into view (GPT Astra review). **The others**, one after another in the table's
    order, each for 4 seconds in the line above Today's rows ("All done for today"'s
    line): the small Daruma and its name ("100 done"); then the line shows what Today
    now calls for. Each is added to the set when it starts showing; one that is no
    longer earned is dropped; the menu closing keeps the rest for its next opening that
    day. Never a notification. The Daruma's red (and 福's deep-red word) is the doll's
    paint, a celebration: never a mark of something not done (Design rules: no red).
  - **The shelf:** Settings › History, a section "Daruma" under Goals reached: the
    earned Daruma in a wrapping grid, about 64 pt. Group them by the year of the day
    earned, newest year first. Show a heading for each year (also for VoiceOver) only
    when the shelf spans more than one year. Each year starts a fresh row. No empty
    years. Corrections move a doll to its new year and the headings follow the years
    still represented (*user*, 2026-12-12). Within each year,
    newest first (same day: in the table's order; habits and goals by title, then by
    when they were made, then by their identity; a goal's rounds in order).
    Under each, its name and date: "100 done",
    "Walk · 30 days", "Read 2 books" (with "· round 2", its place among the goal's live
    rounds, when the goal has more than one reached round), "10 days all done", "10 goal rounds",
    "1,000 active days", "30 days looked back"; "Dec 7" (the year when not
    this year). Hovering one shows its word, master and work ("百 · 王羲之《集王聖教序》").
    None yet: "Daruma come from what you get done." Nothing is shown for what is not
    earned yet. Read when the rest of History is (each section reads the data once on
    its own, as Goals reached does; GPT Astra review: not one shared read).
  - **An earned Daruma's card:** each doll on the shelf is a button (click, or Space
    with keyboard focus). It opens a read-only popover: the full achievement name and
    date including year, the doll enlarged, then the character and its meaning here,
    its master and work, a short quotation showing the actual character in that work
    (恒 for 恆), and the collection. “View original” opens the source scan in the browser
    only on request. No title, date or other personal information goes in the link.
    Escape or a click outside closes the card. It follows the shelf when History
    refreshes and goes away if the Daruma is no longer earned. No card for a blank
    space, a goal under way or an About credit.
  - **Credits:** Settings › About lists each word, its master and work, and the
    collection its scan comes from. The footer credits the National Palace Museum,
    Taipei, with a link to its CC BY 4.0 licence and notes the tracing and recolouring.
    The sources and the tracing are kept in the repository (design/daruma/).
  - **VoiceOver:** each Daruma on the shelf is one element: "Daruma, 100 done, earned
    Monday, December 7, the word 百 by 王羲之"; the goal's details: "Daruma, left eye
    painted" or "both eyes painted"; the moment is announced ("Daruma earned: 100 done").

- **How did today feel? (user, 2026-12-13; Gemini Neon and GPT 6.3 reviews; faces by GPT
  6.3, chosen by the *user* from mocks).** A one-click look back at the day: how good it
  felt, and, if the person wants, the one thing done today they liked best. Choosing
  only, no typing to Clew (docs/AGENT.md §1.3); the few words below are the person's
  own record, never read by the AI (*changed* 2026-12-15, *user*); always skippable, never a streak, never "missed"
  (Design rules). (*changed* the same day, *user*: first a cup that filled, "How full was
  today?"; rejected after a mock, as the answer is how good the day felt, not an amount.)
  - **The faces:** a circle with eyes and a mouth, drawn in the text colour (no colour of
    their own), one per level, left to right **Heavy, Mixed, Okay, Happy, Delighted**:
    Heavy a gentle eyes-closed sigh (never a frown or tears), Mixed a wavy mouth, Okay a
    straight one, Happy a smile, Delighted smiling eyes and an open smile. The eyes change
    as well as the mouth, so they stay apart when small. **Not yet** is the empty circle.
  - **The button:** "Reflect" with a sunset icon, as Add, Note and Next are drawn (*user*
    2026-12-13: not a circle; name proposed by GPT 6.3, chosen by the user), in the menu's
    bottom bar's left group right after Next (*user* 2026-12-13: next to Next, not the
    gear), so after Note while Next is not shown; the bar's gaps are 16 pt so all fit in
    the menu (*user*). Today's face shows in the panel and History,
    not on the button. Hover: "How did today feel?". It shows whenever the list shows, Today empty or not. Pressing
    it while its panel shows closes the panel.
  - **The panel** sits where What next?'s does, just above the bottom bar, as wide as
    the list, on the same faint card (the menu grows to fit it and no row moves; in a menu as tall as the screen the list
    gives way instead, 2026-12-28). One panel
    at a time: opening it closes What next?'s (a closing the person did not choose there:
    nothing recorded) and pressing Next closes it. Esc, the Reflect button, the menu closing,
    leaving the list (Add, details, Settings) and the rollover close it. While it shows,
    the menu's keyboard is off as while What next? is open ("Keyboard in the menu").
    - **Five faces** in a row, Heavy to Delighted. Under the row a quiet line: "How did
      today feel?", always: it never names a face, hovered or picked (*changed*
      2026-12-15, *user*: a name that followed the mouse flickered back to the question
      in the gaps between faces; the marked face shows the pick). Hovering one lifts it
      slightly; clicking it picks it: it gives a small bounce (about a third of a second;
      with Reduce Motion none) and stays marked. Clicking another changes the level;
      clicking the marked one again clears today's level, so a slip of the mouse is undone
      in one click (the best is kept, hidden, and shows again with a level). Any time
      until the rollover.
    - **Only today:** the panel is for the day it opened on (Clew's day, 4 a.m.
      rollover); a click in it after that day has ended changes nothing and closes it.
      An earlier day cannot be given a level, here or in History. The best shows only
      with a level.
    - **Today's best?** (a heading) under the faces while today has a level: the items
      done today, each a small button with its title (truncated): the items on Today
      or Goals & Later with a live tick dated today, whatever their kind (a goal given
      Next round since still counts; not steps, YouTube, X or Articles items; an item
      deleted today is gone from it, and back if restored), Today's priorities first,
      then the rest, each group by its latest live tick today, newest first (same time:
      by title, then identity). At most 6, the best always among them (in the 6th place
      if it would fall below); with more, **More…** shows the rest in the same panel.
      Clicking one makes it today's best (a small gold star); clicking it again unpicks
      it; clicking another moves the star. Nothing done today: the heading and line are
      left out.
    - **A few words** (the diary, *user* 2026-12-15): last in the panel, a tinted
      text box (no line above it: the box sets it apart, *user* 2026-12-15) with the prompt "A few words about today…", always there: with a level
      or none, something done or not. It is 3 lines high and grows as it is typed to 6,
      then scrolls; a click anywhere in it types there. It does not take the keyboard
      when the panel opens (the faces come first). Return makes a new line (nothing to
      submit); Esc closes the panel. At most **1,000 characters** (*user*; counted as
      Notes count them, an emoji 2): typing or pasting past them takes nothing more;
      from 900 a quiet count shows under the box ("937/1000").
      - **Saved as typed**, no Save button: half a second after the last change, and
        whenever the panel closes (Esc, the button, the menu closing, leaving the
        list, What next?). Only today, as the faces: after the rollover a panel opened
        before it writes nothing and closes. Emptied, the box saves the emptiness.
      - **Not an answer:** it gives no level, counts for no Daruma (days looked back
        count levels), and neither starts nor clears the evening dot.
      - **In History**, the selected day shows its words under its line, as written
        (line breaks kept, selectable to copy); a day with only blanks shows none.
        Read-only, and only on days History can select (with a ring), as the rest of
        the day's details.
      - **Kept:** ARCHITECTURE's `DayDiary`, a row of its own per day (its text, last
        writer wins by `updatedAt`; never deleted, an emptied one stays with no text),
        written by the same rule as the level (today, not once a later day is
        recorded). In backups and the JSON export; never sent anywhere. **The AI never
        reads it** (*user*): no job, no Memory, whatever Settings › AI allows; enforced
        by where it lives in the code and a lint rule (docs/AGENT.md §10).
      - **VoiceOver:** the box is "A few words about today"; the count reads as shown;
        in History the words read after the day's line.
  - **The evening dot** (GPT 6.3 review; default chosen by the *user*): from an hour of
    the evening until the rollover (past midnight too), the Reflect button gets a small
    accent dot, as the gear's update dot, on a day something got done (an item in
    "Today's best?") and today has no level. It comes at the hour even while the menu
    shows. Opening the panel clears it for that evening, answered or not (an invitation,
    not a task left undone). Never a notification, never a sound. Settings › General ›
    **"Invite me to look back"**: Off, or an hour from 6 PM to 11 PM (written as the
    system writes hours); **9 PM** by default, and it starts only once a level has been
    picked on any day: someone who never answers never sees the dot (answering once is
    the opt-in). Its footer: "A small dot in the evening, once you have answered. Never a
    notification."
  - **Kept:** ARCHITECTURE's `DayReflection` (one row per day: its level 1–5 or none,
    its best item or none; last writer wins by `updatedAt`, so two Macs answering the
    same day keep the later answer, level and best together; the same `updatedAt`: the
    higher level, then the best's identity). Written only while its day is today, and
    not when any of the next 7 days has a day record (the clock set back across the
    rollover), as History's day records. A cleared level stays a row (no level, its
    best kept). A best item is shown as the day's best only while it has any live tick
    dated that day (a goal's several ticks: any one; a tick undone hides the star and a
    tick back shows it again); a deleted item is no longer named (*changed* 2027-01-01,
    Trash "Its past days"). Changing the
    level keeps the best. In backups and the JSON export (every row, cleared ones too);
    never sent anywhere; the AI and Memory do not read it (not in this step). Rows dated
    after today (the clock set back) are left out until their day, as History's rings
    are.
  - **In History** (no extra room: the face lives in the day's ring): a day with a level
    draws that day's face, smaller, **inside its ring**; the ring's parts, gold
    priorities and gaps are unchanged. **All done with a face** (*user*, option 3 of six
    mocks): the ring closes, one unbroken ring in the text colour, the face inside, no ✓
    and no fill (the filled ✓ disc stays for all-done days without a level). A day with
    a level and no ring (nothing on Today) shows the face on its own, with its circle, at
    the ring's size, and is not selectable (selection stays as for rings). The month
    range reaches back to the first month with a ring or a level. The selected day's line
    adds its level and best: "Wed, Nov 18 · 4 of 5 done · 1 h 20 min focus · Happy ·
    Best: Walk" (each part left out when it has none). Read-only.
  - **A Daruma** (a step of its own, after the faces were used; its row and counting are
    in "Daruma"): **days looked back**, the distinct days with a level, in all (never in
    a row): 30 and 100, each the word 省 ("to reflect": 吾日三省吾身, the Analects) by a
    different master, told apart by their hands and captions ("30 days looked back"):
    歐陽詢 for 30, 宋高宗 for 100, on a white doll with the word in ink (*user*, from
    renders, 2026-12-13).
  - **VoiceOver and text:** every string in the String Catalog. The Reflect button: "How
    did today feel?", its value the level ("Happy"), none before one is picked; with the
    evening dot, the hint "Evening: a moment to look back". Each of the five faces is a
    button with its name (selected when picked; hint when picked: "Click again to
    clear"); the line under the row is hidden from VoiceOver. The heading "Today's
    best?"; each item a button with its title, "today's best" added when it is. The
    Settings picker "Invite me to look back" reads its value ("Off", "9 PM"). In
    History, a day's button adds ", Happy, best: Walk" (the parts it has); a face-only
    day reads its date and level ("Today, " first when it is today); the selected day's
    line reads as before (the focus included), then its level and best.

- **Board (user, 2026-12-15; three browser mocks reviewed by the user).** A window to see
  the days side by side, a week or a month at a time, and to work on them: each day's
  face, its few words, its tasks (done, not done, or planned) and its notes. (*user*:
  first skipped, as the menu bar is fine; asked for once the diary was there.) It ships
  in five steps; each later step is written here in full, reviewed, before it is built.
  The board has no rules of its own: everything it shows or changes is what Clew
  already shows or changes elsewhere, by the same rules.
  - **Opening it (step 2):** a **calendar** button (the system's calendar symbol),
    icon-only, in the menu's bottom bar right before the Settings gear (*user*: in the
    menu, not in History), 12 pt from it; Add, Note, Next and Reflect keep their 16 pt gaps,
    so the bar stays on one line in the 340 pt menu (with the calendar and 16 pt between
    all, the labels wrapped). Help and VoiceOver: "Board". It opens the Board window, or
    brings it forward if it is open; the menu closes as it does for Settings.
  - **The window:** "Board", a normal window that stays open beside other apps until it
    is closed (*user*), resizable (at least 900 × 560 pt), its size and place kept. Light
    and dark follow the system. Its top bar, left to right: **Week | Month**, the period, as
    the system writes a range of days ("Dec 14 – 20, 2026"; "Dec 28, 2026 – Jan 3, 2027";
    a month "December 2026"), then on the right **Diary | Notes | Tasks | All** (*user*),
    **‹ ›** and **Today**. It opens on the week last shown and the view and part last
    used while Clew runs (today's week, Week and All when Clew starts). ‹ › move a week or a month; ‹ stops at the first month
    with anything to show (a day record, a level, a few words or a note), › has no
    limit (later days can hold plans). Today is dimmed when today is shown.
  - **Week (step 2):** seven columns, **Monday to Sunday**, the calendar week (*user*:
    not the last seven days), even early in the week when most columns are still empty.
    No side pane (*user*). Today's column is faintly tinted and its date is in the
    accent colour. Each column, top to bottom:
    - **Its head:** "Tue 15", and on the right the done count ("4/6") and the day's
      ring, drawn as History draws it (its face inside when it has a level). A later
      day's head has only its date.
    - **A few words:** the day's words in a faint tinted box (as Reflect's box), line
      breaks kept, selectable. Left out when blank.
    - **Tasks** (a later day: **Planned**): the day's rows, as History's selected day
      lists them (the same rows, done or not, without deleted items), each a
      small card with its circle, ✓ when done, gold for a priority; done first, then
      the rest, priorities first in each; a ★ before the day's best; a ↻ at the end of a
      habit. Not done on a past day (*user*: kept, faint): the title in the tertiary
      colour, never red, never "missed".
    - **Notes:** the notes written that day (by Clew's day, 4 a.m. rollover; deleted ones
      left out; done ones too, as written), oldest first, each a card with its text and
      a quiet line: its time and "During: <title>" when it has one.
    - **A foot line:** "45 min focus" (focus as History counts it), left out when 0.
    - A long column scrolls on its own. A past day with nothing shows "Nothing
      recorded."; a later day with no plan is empty.
    - **What a day holds (step 1, ClewCore's `board(from:through:)`, at most six weeks a
      read):** a past day: its day record's rows and live ticks (as
      History), its level and best, its few words, its notes, its focus. Today: the
      live list (Today's rows, then Goals & Later items ticked today), as History's
      today. A later day: the tasks waiting for that day ("A day for Later": a once task
      or link in Goals & Later whose earliest live plan is that day), in Goals & Later's
      order; habits are not shown ahead (they follow their own schedule), nor goals.
  - **The parts (step 2):** Diary | Notes | Tasks | All shows only that part in every
    day (*user*). **Diary**: the face (no ring) and the few words (today's box taller,
    step 4); a past day without words: "No words this day." **Notes**: the notes only (no ring, no face);
    a past day without any: "No notes." **Tasks**: the tasks, the done count, the ring
    (no face: the face is Diary's; a day with no tasks shows no ring) and the focus line.
    **All**: everything, the ring with the face inside as History draws it.
  - **Month (step 3):** **Week | Month** at the top bar's left, before the period
    ("December 2026"); ‹ › go by month ("Previous month", "Next month"), ‹ stopping at
    the first month with anything, and Today comes back to today's month. A month grid,
    weeks from Monday, the weekday names above it. The month's line, as History writes
    it from History's own counts ("5 days all done · 7 priorities"; Tasks and All only;
    none when both are 0), sits in the top bar after the period, grey, and is the first
    to be cut with … when the bar is narrow (*user*, 2026-12-17: over the grid it moved
    the grid when the part changed). The days of the month only: the cells
    before the 1st and after the last are blank. Each day a cell: its date (today's in
    the accent colour, its cell tinted; later days' grey), on the right the same mark as
    Week (All: the ring with the face inside; Tasks: the ring alone; Diary: the face
    alone; Notes: neither; later days: none), then by part: **All** the words and the
    planned tasks of a later day, and at the cell's foot a count line
    ("4/6 done · 1 note", each half only when more than 0); **Diary** the words, as
    many lines as the cell holds, the last cut with … ; **Notes** each note; **Tasks**
    each task as "✓ Title" or "○ Title", done first (a later day: its planned tasks,
    "○ Title"). The words and each note wrap to up to three lines and tasks are one
    line, each cut with … (*user*, 2026-12-17: "a lot of space to show more text").
    When a cell's lines do not fit, it shows what fits and then "+N more" (*user*,
    2026-12-16); a long line that does not fit whole shows its start, cut with … ,
    rather than going into "+N more" alone. Clicking a day shows Week on that day's week.
    Switching to Month shows today's month when today's week is shown, else the month of
    the shown week's Monday; switching to Week shows today's week when today's month is
    shown, else the month's first week. VoiceOver reads each cell as its Week head
    ("Today, Wednesday, December 16: 2 of 3 done, Happy"), then what it shows, as a button
    that shows its week.
  - **Motion (*user*, 2026-12-17; a clickable mock reviewed by the user): switching never
    jumps.** Each later part below is written here before it is built.
    - **Week ⇄ Month zooms:** the shown week's seven days grow out of their row of the month
      into the columns while the rest of the month fades; back to Month they shrink into
      their row and the other days fade in. A click on a day of the month zooms into its
      week. About 0.4 s, no bounce.
    - **‹ ›, Today and the swipe slide:** the shown week (or month) drifts a little toward
      the side it leaves and fades, and the next comes in from the other side (about 0.4 s in
      all). In the period only the characters that change roll: up going forward, down going
      back. Clicks during a slide never queue: it ends on the last one (three quick › show
      the third week, once).
    - **The swipe (*user*: "rubber band"):** two fingers sideways on a trackpad over the days.
      The days follow the fingers; once they have moved 90 pt the week (or month) turns, one
      per swipe, the next when the fingers move left (as pages move); let go before, and the
      days spring back. Where ‹ stops, a swipe toward earlier days gives a little (at most
      44 pt) and springs back. A mostly upright swipe scrolls a column as before; a mouse
      wheel and the swipe's momentum do nothing (as the timeline's swipe); a card being
      dragged takes no swipe.
    - **Reduce Motion** (System Settings): every switch is a short plain fade, the swipe
      turns without following the fingers, and the blue fades in instead of spreading.
    - **The parts glide:** choosing Diary, Notes, Tasks or All, what stays moves to its new
      place, and what goes or comes fades and drifts a little (6 pt) down (about 0.3 s). The
      selectors stay macOS's own (*user*, 2026-12-18: their highlight moves at once; a
      hand-made gliding one was offered and declined).
    - **The ink drop (*user*):** a done task's card is the menu bar's blue (its progress
      fill: the accent colour at 18%). Ticked, the blue spreads from the circle across the
      card and stays, and the circle fills with its check; unticked, the blue fades. No line
      through a done task, as in the menu. A done card is blue on every day, past ones too.
    - **A card glides to its new place (*user*, 2027-01-02: "show the process of the task
      item moving up or down"):** done cards come first, so finishing a task moves its card
      up and taking it back moves it down. It glides there in about half a second, above
      the cards it passes, and they make room; the same when its star is set or removed.
      With Reduce Motion it is there at once. Week only.
  - **Working on it (step 4, Week; *user*, 2026-12-16: "very functional"; Gemini Neon
    design review):** In Month a click shows the week; Month's lines are only moved and right-clicked
    (steps 5 and after, below). In Week, the
    Board calls the same Clew actions as the menu, Reflect, Make up and Notes, and shows
    their own refusal texts; what it adds is said here.
    - **Today's tasks** (Tasks and All): a card's circle does what the row's circle
      does in the menu. A task, link, video or habit: done, and a done one undone (the
      latest of today's ticks voided, as the menu's undo). A goal: +1 each click, its
      card showing its count after the title ("3/30"); a reached goal's circle shows ✓
      and does nothing (its choices are in the menu); the Board has no "−" (right-click ›
      Not finished takes the last one back). No rating is asked on the Board (the menu is closed; the row's rating
      stays there, on hover, as usual). The rest of the card drags it (Moving, below).
    - **Today's face and words** (Diary and All, only today, as Reflect): the five faces
      in a row under the head (a click picks one, a click on the picked one clears it);
      the words in a text box ("A few words about today", 1,000 characters, the count
      from 900 as Reflect, kept as typed), saved 0.5 s after typing stops and at once
      when the box goes (the window closes, or the view, part or week changes). The box
      grows with the words in the same moment as they wrap, so the text never scrolls
      inside it and drops back (*user*, 2026-12-17: "trembling when I am typing"). While
      typing, a quiet line under the box says "Esc to finish", and "Saved · Esc to
      finish" once a save has taken (a refused one says why at the foot instead); Esc or a click anywhere else in the window finishes: the words
      save at once and the box lets go of the keyboard (*user*, 2026-12-17). The words
      are plain text: no Markdown (*user*, 2026-12-17). The
      best (★) is shown, picked only in Reflect (*user*). If Clew refuses (the clock set
      back, the day already over): "This day can no longer be changed."
    - **+ Add task** (Tasks and All) under today's tasks and under every later day's
      Planned (shown on an empty later day too, the heading with only the button): a
      one-line box; one box open in the window at a time. Return with text adds it as
      the menu's Add does with just that text (a link becomes a link, as Add) and leaves
      the box open for the next; Return with nothing does nothing; Escape or clicking
      away closes it and drops what was typed. Today's adds to Today; a later day's adds
      a task waiting for that day (as Add with "On a day"). The box closes at the
      rollover. Add's refusals as Add's (too long, and so on). Past days have none.
    - **Not finished (*user*, 2027-01-01; before, only a habit could be taken back):** what
      was done on a past day can be taken back, the task itself kept: by clicking its
      blue circle, or right-click › **Not finished** (above Delete, in Month too).
      - **A habit, a task or a link:** not done that day any more, every live tick of it
        that day voided, never deleted. The card stays, faint, an open circle. A task or
        link is open again, back on Today or in Goals & Later, where it was; the step
        whose tick finished it is open again too.
      - **A goal:** one click takes back the latest of that day's counts (a made-up "+4"
        is one), so its circle stays blue while any is left. Not for a round that Next
        round has closed: that one stays as it was, and its circle can't be clicked.
      - **A time block:** one that ticked it stays on that day's timeline, not finished,
        and doesn't tick again; one recorded there later goes, as Remove.
      - **Undo:** "Not finished: “Call the bank” · Undo" shows at the window's foot for a
        few seconds. Undo puts back just what was there: the day, the time, the rating,
        the block, the step. If the task changed since (done again, deleted, a next round
        begun): "This task has changed."
      - **Today:** a done card has Not finished in its right-click as well: the latest of
        today's ticks, as the menu's undo. So a goal's last +1 can be taken back here,
        though its circle still adds one.
    - **A past day's empty circle (*user*, 2027-01-02; before, only a habit's):** a click
      marks it done **for that day**, not today; clicked again, it is taken back (above).
      What can be recorded, and how it counts, is as on that day's timeline ("An earlier
      day", without a block): a tick dated that day, added later, so no active day, no
      rating asked and nothing Memory learns from.
      - **A task or link** not done yet: it leaves Today or Goals & Later, and stops
        waiting for a later day. Its blocks on today's timeline go with it; taken back,
        they return, but for one whose time has passed.
      - **A habit:** made up, as Make up, on its make-up days (from its creation day to
        yesterday; its refusals as Make up's); one done often enough that week leaves
        Today as a task does.
      - **A goal with a total:** one more, from its creation day, while its round is not
        reached; larger amounts are in Edit. Its circle is then blue: the next click takes
        one back.
      - **Right after Not finished,** while its Undo still shows, the click is that Undo:
        the time, the rating and the block it had come back too. If the task changed since
        (a goal with no room for what was taken), it is marked anew instead.
      - **Cannot be clicked:** a task or link done on another day (it counts once), one
        paused, archived or a collection's, and a later day's rows.
    - **What follows a take back:** the unsent memory of those ticks is dropped, as the
      menu's undo (Undo doesn't bring it back); what the AI was already sent stays.
      Everything counted from ticks follows (History's ring and counts, the heatmap, days
      done, Done so far, the Daruma shelf, Progress). A badge
      lost and earned again shows no moment again (moments are once ever). Last week's
      card, once shown, is not shown again. A habit taken back on a day of this week
      may be due on Today again (as if not ticked that day). Days' records stay as
      they were (the rows a day had do not change). **Active days do not drop:** a
      tick made on its day counts there even when undone or taken back later (see
      Progress, *user*, 2026-12-16).
    - **A note's right-click** (a Week note card or a Month note line, any day; *user*, 2026-12-17: the → Task
      button took too much room, and the Board offers what the menu bar does): as the
      Notes page, **Add to Today** and **Add to Later** on an open note, then, below a
      line, **Delete** on any note; the same are its VoiceOver actions. A deleted note
      shows "Deleted note · Undo" at the window's foot for a few seconds, as on the
      Notes page. A note made a task reads "→ Today" or "→ Later", faint, as on the
      Notes page; a note done without a task reads "Done", faint. If the note changed
      elsewhere first: "This note has changed." and the board reads again.
    - **Refusals** say why in a short line at the window's foot that goes by itself after
      3 s, never red, and VoiceOver announces it.
    - **Settings › History** reads again after every refresh too (as the Board), so a
      day taken back on the Board shows there at once when both are open.
    - **VoiceOver:** today's circle: "Mark Walk done" / "Mark Walk not done"; a goal's
      "Add one to Read, 3 of 30", reached "Read, reached"; on a past day "Make up Walk
      for Tue, Dec 8", a task's "Mark Call the bank done on Tue, Dec 8", a goal's "Add one
      to Read on Tue, Dec 8" / "Take back Walk on Tue, Dec 8", a goal's "Take back the last of Read on
      Tue, Dec 8"; a circle that cannot be clicked is not a button. **+ Add task**: "Add a task for today" / "Add a task for Thu,
      Dec 17", its box the same. The faces as
      Reflect's. Each card stays one element with its circle a separate button.
  - **Moving (step 5, *user* 2026-12-16; Gemini Neon design review):** a task moves to
    another day by dragging its card, in Week and in Month, or by right-clicking it.
    Nothing new is kept: a move is the menu's Move to Today, "On a day" or Move to
    Later, done by one Clew command that first checks the task is still where the
    Board saw it.
    - **Where a task is:** a task that can have a day (a once task or link, nothing
      ticked today or toward it, not archived, paused or in a collection) is
      in one of three places: **on Today** (its own or moved there), **waiting for a
      day**, or **in Later** with no day. The Board reads each such task's place with
      its days; a card is the task's wherever it shows.
    - **What moves:** cards whose task has a place: on today's column, on a later day,
      or a past day's "Not done" card (*user*: to plan it again; the past card stays
      as it was, faint, as history). Habits, goals, ticked tasks and past cards whose
      task was since done or archived have no place: the card does not lift
      and its menu has no Move items. Past cards lift in any week, also one with no
      day that takes them.
    - **Where it lands:** a column or cell takes the card when its day is today or
      later and is not the task's place now; only those light up (a soft accent tint)
      while the card is over them. Today: the task comes to Today as Move to Today (a
      priority at the end of the priorities, otherwise at the end). A later day: it
      waits for that day as "On a day"; from Today it goes to Later first (its block
      on today's timeline goes with it, and a focus running on it ends, as when any
      task leaves Today), and from another day its block planned on that day goes.
      Where in the column it is dropped does not matter: the Board shows each day's
      tasks in their own order (Today's; a later day's in Goals & Later's). ‹ ›, Today
      and the parts take no drops. Only the Board's own cards are taken: text or files
      dragged in from other apps light nothing up and are not taken.
    - **The feel (*user*, 2026-12-16: "I like the look a task is tilted when held"):**
      the card lifts a little larger (3%), tilted about 2°, with a deeper shadow; over a
      day that would take it, it shows that day after its title ("→ Today", "→
      Tomorrow", "→ Fri 18"), and in Week a dashed slot the card's height shows at the
      end of that day's tasks, where it will land (Month: the tint and the date only).
      On a drop it flies into the slot with a short spring; a drop not taken slides back
      to where it was. Today's ring crossfades to its new count. With Reduce Motion: no
      growing, spring or crossfade; the tilt, date and slot stay. (The drag is the
      Board's own, inside its window, as the timeline's: so nothing from other apps is
      ever taken.)
    - **A past card whose task was moved on:** a past day's "Not done" card whose task
      is now on Today or waiting for a day shows where, quiet, at its end ("→ Today",
      "→ Fri 18"); one in Later with no day or done shows nothing more.
    - **Month:** only task lines drag (Tasks, and later days in All; never words or
      notes), and only those visible: what "+N more" hides does not, though a cell
      with "+N more" still takes drops; cells outside the month take none. A click on
      a line still shows its week; a right-click on a task line opens its menu. A cell
      stays one button for VoiceOver: its moves are in Week's actions.
    - **Right-click** a card (or a Month task line) whose task has a place (*user*):
      **Move to Today** (not when on Today), **Move to Tomorrow** (not when waiting
      for tomorrow), **Move to a Day…**, and **Move to Later** (not when in Later; it
      then leaves the Board's days, as in the menu). The same four are the card's
      VoiceOver actions. A card done that day has **Not finished** instead (above). Move to Later, and moves to a day the view does not show
      (another month, or tomorrow on a month's last day), are right-click and
      VoiceOver only: the Board has no Later to drop on, and does not turn weeks while
      dragging (*user*). (The menu bar list keeps its own right-click menu without
      days, 2026-11-18; this is the Board's.) Then, below a line, **Delete** on every
      task card and Month task line, habits and goals too and on any day, as the menu's
      Edit: the task goes to Trash, and the window's foot shows "Deleted “Title” · Undo"
      for a few seconds, as the menu does; its cards leave the past days too (*user*, 2026-12-17: "everything as edit", the
      Board has the menu bar's functions). Delete is also a Week card's VoiceOver action.
      Delete's and Undo's refusals show at the Board's foot.
    - **Move to a Day…:** a popover from the card with the calendar the menu's "On a
      day" uses: days after today, opening on the month of the task's day (marked) or
      tomorrow's. A click picks a day and closes it; its own day does nothing. Esc, a
      click away, a change of view, part, week or month, and the rollover close it.
    - **The rollover and changes elsewhere:** every move carries the day the Board
      read as today and the place it saw. If the rollover came first, or the task was
      ticked, deleted, archived or moved elsewhere (the menu, another Mac), nothing
      moves: the foot line says "This task has changed." and the board reads again. A
      store error: "That didn't save. Try again."
    - **VoiceOver:** after any move, by drag or menu, "Moved Call the bank to Today"
      (or "to Tomorrow", "to Thu, Dec 17", with the year when not this year, "to
      Later") is announced.
  - **Fresh:** read when the window opens, when the store changes (the menu, another
    Mac), and at the rollover. Clew watches the store, so a window brought forward is
    already current and reads nothing more.
  - **Kept:** nothing new: it reads what the menu, History, Reflect and Notes keep. Its
    week, view and part are kept while Clew runs (not across launches); the window's
    frame is macOS's. **The AI reads none of it**
    (the board lives in the app, outside the AI's code; the diary's lint rule holds).
  - **VoiceOver and text:** every string in the String Catalog. Week | Month and the
    parts are pickers ("View", "Show"); ‹ › "Previous week" / "Next week" ("month" in
    Month); Today "Back to today". A column reads "Tuesday, December 15" ("Today, "
    first), then its count as History's day reads; each task as History's rows read; a
    note its text, time and During. A month cell is a button: its date, then what it
    shows.

- **Trash (user, 2026-12-08).** A way to get back something deleted after its few
  seconds of Undo have passed.
  - **Where:** Settings › **Trash**, a pane of its own under Data.
  - **What it lists:** tasks, habits, goals and links, and notes, deleted in the last
    **30 days** (*user*), the newest first. Not steps (a task's Undo covers them; Empty
    Trash clears them, below), and not a collection's videos, posts and articles (their
    own list's sync decides those).
    Each row: an icon for its kind, its title (a note's first line), "Task · Deleted
    Dec 5" under it, **Restore**, and a small trash button (**Delete for good**, below).
    Nothing deleted in that time: "Nothing to restore from the last 30 days." (*changed*
    2026-12-26: "Nothing deleted" was wrong above a box that counts a step). The footer: "What you delete stays here for 30 days. Restore puts
    it back as it was."
  - **Restore** does what Undo would have: a task comes back with its reminder and its
    blocks from today on that the delete took, except a block whose time passed while
    it was deleted: that one stays removed, as back it would tick the task at once
    (Gemini review); a note open or done as it was. A failure shows in the pane ("Couldn't read
    Trash. Try again.", or why Restore was refused), not in the menu. The row goes.
  - **Its past days (*user*, 2027-01-01):** deleted, a task, habit, goal or link is gone
    from every past day in History and on the Board too: its row, its part of the ring
    and the count, and its name as a day's best. A day left with no task has no ring.
    Restore (or Undo) brings all of it back. What was done stays done: Done so far,
    active days and focus time don't change. For the Daruma a past day all done counts
    by the list that day had, so deleting a task neither earns nor loses one there; today
    is the list as it is now, and a deleted habit's or goal's own Daruma go with it
    ("Daruma", Deleted items). A
    collection's video, post or article leaves Clew when its site's list does, which can
    mean finished: this isn't a delete, and its days stay.
  - **Clew never erases by itself (*user*, 2026-12-26).** A delete only marks it deleted
    (ARCHITECTURE §4.2), so after 30 days it only stops being listed. Only Delete for
    good and Empty Trash erase.
  - **Delete for good (*user*, 2026-12-26; it replaces "no Delete Forever").** The trash
    button on a row always asks first: "Delete “Book flights” for good?", then what goes
    and what stays. Never done, or a note: "It's removed from Clew and its backups on this
    Mac. You can't undo this." Done on some days: "Its name is removed from Clew and its
    backups on this Mac. The 35 days you did it still count in Done so far. You can't
    undo this." Buttons: **Delete for Good**, **Cancel**.
    - **What goes:** its title, note, link and steps, or the note's whole text; its name
      in other notes ("During …"); alerts on screen that name it; what the AI's recent
      activity says about it. All this at once from the data, and right after from every
      backup Clew keeps (daily, weekly, before a restore, before an update) and from the
      data the last restore set aside (ARCHITECTURE §7 "Erasing").
    - **What stays (*user*):** the ticks, so Done so far, active days, the Daruma and focus
      time don't change (its past days lost it when it was deleted, above). Restore and any
      Undo still on screen no longer bring it back, nor does restoring an old backup.
    - **Only what was asked about:** restored, or restored and deleted again, while the
      question was open, it stays, and Trash says it couldn't be done.
    - **While the backups are being cleared** the footer says "Removing deleted words
      from your backups…". One that can't be cleared stays as it was, and the footer says so: "Some
      deleted words may still be in 2 of Clew's files. Clew will try again." It tries
      again at the next launch and once a day.
    - **What Clew can't reach:** files you exported, copies made by Time Machine or by
      hand elsewhere, what was already sent to the AI, and what Clew noticed about how you
      work (its notes are in Settings › AI, each with Delete). Data that once wouldn't open
      is kept as it was; when there is any, the footer says so, with **Show in Finder**.
    - A collection's videos, posts and articles aren't in Trash, so they have none.
  - **Empty Trash (*user*, 2026-12-26).** Under the list, a box of its own while there is
    anything to erase: "42 deleted in all", under it "4 listed above and 38 older ones"
    ("Listed above", "Deleted more than 30 days ago" when they are all one or the other),
    and **Empty Trash…**. Its footer: "Deletes them for good, from Clew and its backups on
    this Mac." It is Delete for good for everything at once, what left the list after 30
    days too: the same goes, stays, and can't be reached.
    - **Steps too (*user*, 2026-12-26):** a step deleted from a task that is kept, whenever
      that was. The list doesn't show it, so before this its name stayed for ever. The task,
      its other steps and every step tick stay. Counted in "deleted in all", then named
      apart: "4 listed above, 38 older ones and 5 steps"; steps only: "Steps deleted from
      tasks you keep". The steps of a deleted task aren't counted: they go with it.
      What else names such a step goes too: its alert, what the AI's recent activity says
      about that task's steps, and its name in a note written during its block ("During:
      Move house - Call the landlord" becomes "During: Move house"). A note that ends with
      no step's name of today has an older one, maybe this step's: it becomes the task's
      name too, unless the note is older than the step. Its task deleted while the question was open: none goes, as below.
    - **It asks first:** "Empty Trash?", then "42 things are removed from Clew and its backups
      on this Mac, 38 of them deleted more than 30 days ago. What you did still counts in
      Done so far. You can't undo this." (the second sentence only when
      any was done). With steps it adds "5 steps you deleted from tasks go too."; one thing and
      steps: "“Walk” is removed from Clew and its backups on this Mac. 5 steps you deleted
      from tasks go too. You can't undo this."; steps only:
      "5 steps you deleted from tasks are removed from Clew and its backups on this Mac. You
      can't undo this." Buttons: **Empty Trash**, **Cancel**. With one thing in Trash it asks
      about that one, by its name, as its trash button does: it may be one not listed.
    - **Only what was asked about, all or nothing:** deleted while the question was open, it
      stays in Trash. One restored meanwhile: none goes, and Trash says it couldn't be done
      (the reason stays as the question closes; the next button in Trash drops it, or the
      next time Trash is read, 5 seconds later or more).
  - **Read** when the pane opens and when Settings comes forward, like History.
  - **VoiceOver:** each row reads its title, kind and date; its buttons are "Restore Book
    flights" and "Delete Book flights for good".

- **About and updates (user, 2026-11-13).**
  - **Opening Settings closes the menu** (the gear button and ⌘,), like any menu
    item that opens a window: the menu closes first, then Settings comes forward. The Settings window is **720 × 520** (was 620 × 440).
  - **About** (sidebar icon `info.circle`) is the last section of the sidebar: Clew's icon, "Clew", "Version 1.5.0
    (6)" (from the app itself), "Made by Zihao Qi" with a link to
    github.com/Zihao-Qi, and a link "Clew on GitHub" to github.com/Zihao-Qi/Clew.
  - **How to upgrade**, always shown (a sandboxed app cannot tell how it was
    installed): "With Homebrew" and `brew update && brew upgrade --cask clew` with a
    Copy button (it reads "Copied" for 2 seconds); "Otherwise" a link "Download the
    latest release" to github.com/Zihao-Qi/Clew/releases/latest. Then: "The browser
    extension is on the same page (Clew-Extension zip); load the new one in your
    browser." Clew never installs anything itself.
  - **Check for updates automatically**: a switch, **off** by default. When on, Clew
    asks GitHub for the latest release when a check is **due**: on launch, on wake
    and every hour, it checks if the last attempt (automatic or Check Now, worked or
    not) was 24 hours ago or more, or never happened, or is in the future (the clock
    was set back). Turning the switch on checks at once if due. One `https` request to
    `api.github.com/repos/Zihao-Qi/Clew/releases/latest`, no cookies, no cache, a
    plain "Clew" user agent, nothing about the user or their data. Only the release's
    tag (`v1.5.1`) is read; its link is built from the tag
    (github.com/Zihao-Qi/Clew/releases/tag/v1.5.1), never taken from the reply. Drafts
    and pre-releases are never offered (GitHub's "latest" leaves them out).
  - **Check Now** asks at once, whether the switch is on or off; while asking it is
    disabled and reads "Checking…". Then one line says what it found: "Clew is up to
    date." or "Couldn't check for updates." (no network, an error reply, no release
    yet, or a tag that is not `v` plus numbers). An automatic check that fails says
    nothing.
  - Whenever a release newer than the running Clew is known (from any check that
    worked, kept across relaunches), About shows "Clew 1.5.1 is available." with a
    "Release notes" link, also after a later check failed. "Last checked" shows the
    date and time of the last check that worked (the system's abbreviated date and
    short time, e.g. "Nov 13, 2026 at 8:30 PM"), or "Never".
  - Versions compare by number, part by part (`1.10.0` is newer than `1.9.2`; a
    missing part is 0); a tag is `v` plus numbers, the running version is the same
    numbers without the `v`.
  - **The dot:** while a newer version than the running one is known and About has
    not been shown since it was found, the menu's gear button has a small dot
    (VoiceOver: "Settings, update available"), and the gear (and ⌘,) opens Settings at
    About. Showing About clears it: opening it, or a check finding the version while
    the Settings window is open on About and not minimized (in front or not); a
    still newer version brings it back. After upgrading, the known version is no
    longer newer, so there is no dot. No notification.
  - The switch and what the checks found belong to **this Mac**, not to Clew's data:
    they are not in the export, a restore does not change them, and they will not
    sync.
- **Watch Later import (v1.1, 2026-11-09):** a paired Chrome extension copies
  YouTube's Watch Later into Clew when the Watch Later page is opened. A video removed
  from Watch Later **counts as finished** (*changed* 2026-11-10, user decision: before,
  it just left Clew and an unticked one was never recorded): one not ticked yet gets a
  tick dated the day Clew saw it gone, whether or not any progress was seen, and it
  stays in the collection's Done group. "Not finished" (right-click) takes it out of
  Done and the heatmap. This happens only when the page showed the whole list (never
  from an empty list); a video re-added comes back, to watch again (its automatic tick
  is undone; one the user made stays). What the user deleted stays gone (for X, a
  bookmark click is the one exception; see "X bookmarks").
- **X bookmarks (v1.1, 2026-11-10):** the second collection ("X bookmarks  5 to
  read ›"). A post's title is the title of the X Article it shares, else its own text
  (not a quoted post's), else "Post by @name". **Adding:** opening Bookmarks in Chrome
  (x.com/i/history, where X moved it; the Likes tab is ignored) reads the posts
  as you scroll (newest first, so new ones are seen at once), and bookmarking a post
  anywhere on x.com in Chrome adds it right away. **Removing = read** (same rule as
  Watch Later): unbookmarking in Chrome marks it read at once. The page shows no count
  and loads as you scroll, so it is compared as a whole list only once its **end** has
  been seen (below); until then the **gap rule**: Clew remembers the order it last saw,
  and a post missing from *between* two posts still on the page (seen without a break
  from the top) was removed, so a removal on the phone is caught the next time
  Bookmarks is opened in Chrome and scrolled past where it was. Nothing below what was
  seen is decided, unless the end was seen. **A page loaded before the last bookmark
  click decides nothing** (*changed* 2026-12-02, GPT and Gemini reviews, fix agreed by the
  user: another tab, opened earlier, cannot show the new post at the top, and its scan
  marked it read): no removal by either rule, and the order stays as it was; a page
  loaded since does. Unbookmark clicks do not count (the post has already left). An
  older extension that does not say when the page loaded: a click in the last 10
  minutes counts. Known limits: X showing an earlier copy of the list (its cache, or
  a photo or compose window closed over an old Bookmarks page) looks like a new page;
  a click made while the Mac's clock was ahead stops scans until the next click or
  until that time passes. **The end of the list** (*changed*
  2026-11-13, user: posts removed below the last remaining bookmark stayed in Clew for
  good): when the posts read without a break from the top reach X's last row, that row
  is on screen and empty (no text, no button: not a loading or "Retry" row), nothing is
  loading, every row above it held a readable post, and nothing changes for 3 seconds
  (checked again on each scroll and when sending), within 10 minutes of the page
  loading: then the scan is the whole list, and every post in Clew it did not see was
  removed (read), as with Watch Later. Never from an empty page, never a post Clew
  changed in the last 10 minutes (bookmarked, brought back or renamed: the page may be
  stale), and never more than 20 posts that are also more than half the list at once
  (then the gap rule alone, as before; a guard against a broken page). A short list
  ends after one scroll to the bottom; a long one when scrolled all the way down. A post its author
  deleted also disappears, so it counts as read (accepted). A post deleted in Clew
  comes back when bookmarked again with a click (*changed* 2026-11-10: it stayed
  gone); a scan never brings it back, since it cannot tell "still bookmarked" from
  "bookmarked again". A scan also cannot undo a removal made in the last 10 minutes
  (a stale tab, or rows read just before the click); a click can. Posts bookmarked again on
  the phone jump to the top and are never taken as a gap; in the rare case where only
  such posts were seen, a post can wrongly count as read ("Not read" undoes it). Bookmarked again: back to
  read. "Not read" (right-click) undoes an automatic "read".
  These automatic removals are not counted as the user's "let go" (*changed*
  2026-11-15: the user's let go is gone; the count with it). Unbookmarking a post
  means it was read. Pairing: Settings › Browser
  shows a 6-digit code.
- **Articles (2026-12-02, user):** the third collection ("Articles  4 to read ›"):
  pages saved from Chrome with the extension, for reading later, and where the
  reading got to.
  - **Saving:** the extension's button shows the page's title and "Save to Clew"
    (no right-click item: Chrome cannot hide one while Articles is off). Any http or
    https page. The title is the page's own (its og:title, else its tab title). The
    address is the page's canonical one when it is on the same site, else its own;
    either way without the `#` part, without tracking parameters (`utm_*`, `fbclid`,
    `gclid`), and with `http` read as `https`, `www.` and a trailing `/` ignored when
    matching. A canonical address that is the site's home page is ignored, and so are
    the canonical and og:title of a page whose address changed without loading again
    (they may be the last page's): then its own address and tab title. A page is matched
    to a saved article by its address or its canonical one. Saving a page already saved changes nothing and says "Already in Clew"
    ("Already read" when it is in Done); saving one deleted in Clew brings it back to
    To read (as a bookmark click does for X). With Clew not running or not paired, the
    button says so and nothing is saved. A PDF is saved by its file name, with no
    progress or resume.
  - **The collection:** as the others (Collections, below): To read (newest saved
    first), In progress (most read first), Done; a heatmap of days an article was
    read. In the week's card they count as "read", with X posts.
  - **Tracking a site:** after saving, the button offers "Track reading on
    medium.com" until that is allowed: Chrome's own question for that site only (it
    reads "Read and change your data on medium.com"). A site is its host, with and
    without `www.`; another subdomain (`foo.substack.com`) is another site. Without it the page is still
    saved, with no progress or resume there. The extension never asks for all sites.
    Allowing it again, or taking it back, is in Chrome's own extension settings too.
  - **Progress:** the share of the article's text that has been read, part by part.
    The text is the element holding most of the page's paragraph text; its parts are
    its paragraphs, headings, list items, quotes and code blocks (one taller than the
    window counts by the share of it shown). Parts are read one after another, from the
    first unread one on screen: each takes as long as its words at 600 words a minute
    (at least a second; text without spaces, as Chinese or Japanese, at 1,200
    characters a minute), and the clock runs only while that part is on screen, the tab
    is the one shown and its Chrome window is the one in front. So a screen of text is
    read in about the time reading it takes, wherever the reader looks. What has been
    read is kept in Chrome, so an article read over several sittings adds up.
    Progress only grows. Shown as a video's watch progress is. Only for saved pages on
    tracked sites.
  - **Read by reading:** 90% of the text read that way marks it read: a tick dated
    that day, and it moves to Done. Jumping to the end (End, a link to the comments, a
    page opened at its bottom) reads only what was then on screen long enough.
    "Not read" (right-click, on any article in Done) undoes the tick and starts its
    reading again from 0, in Chrome too (an older sitting's progress still on its way
    is not counted). Reading it again after that counts again.
  - **No circle (user, 2026-12-03):** an article is read mostly by reading, so its
    row has no circle. Right-click offers **Mark as read** (a tick dated that day, as
    reading it does; for a page on a site that is not tracked, or read elsewhere) and
    **Delete**; on an article in Done, **Not read** and Delete.
  - **Resume by default:** a saved article not yet read opens where the reading
    stopped, from Clew or any other way, in Chrome on a tracked site: the window
    scrolls to where its top last was, once the page has grown that far (waiting up to
    10 seconds for text that loads late), and a small "Back where you left off · Start
    over" shows at the top for a few seconds (Start over: back to the top; progress
    stays). Not when the address has its own `#` place, nor for an article in Done.
    Clew opens articles in the default browser, as other links; there is resume only
    in Chrome, where the extension is.
  - **What stays in Chrome:** the extension keeps the saved articles' addresses
    itself (it gets them from Clew), so a page is matched in Chrome: Clew is told only
    about pages that are saved (their address, title and progress), never which other
    pages were visited. It checks with Clew once a minute while Chrome is open (and
    when its button is opened, and after a save), so a change made in Clew (a
    deletion, "Not read", a switch) reaches Chrome within a minute. Progress made while
    Clew is not running is kept in Chrome and sent when Clew is back; resume works from
    what Chrome kept. A page
    that changes its address without loading again (as on Substack or Medium) is
    matched again at its new address.
  - **Known limits:** the same article under two addresses the rules above do not
    join is saved twice; a page behind a login or paywall is saved as it showed then
    (its title and text), and a short teaser read there can count as read; a window
    over the text that Chrome cannot tell from the page (a cookie or newsletter box)
    lets the text behind it count; pages that keep adding articles as you scroll count only
    the first; a page laid out differently since (another window size, an edit) may
    resume a little off.
- **Collections (v1.1, 2026-11-09):** an imported list is **one collection**, not one
  task per video: a row below the tasks, after a thin divider and with no heading
  ("YouTube Watch Later  9 to watch ›", "X bookmarks  5 to read ›", "Articles  4 to read ›"; *changed* 2026-11-10 from
  "1 of 3", since Done keeps growing). It has no circle and does not
  count toward today's `done/total`. Its videos never appear on Today, in Later or in
  Pick (*changed*: they were Later items with their own details page). The row stays
  while the collection has anything finished, even if the list is emptied, so its
  heatmap stays reachable. Clicking it opens its page: a heatmap of days a video was ticked, ticked this
  week / last 30 days / all time, and the whole list (In progress, most watched first;
  Not started (posts and articles: To read) in the site's own order (articles: newest saved first), Watch Later's or X's newest
  bookmark first (*changed* 2026-11-10 from "newest first", which gave no order to
  videos imported together); Done, including videos that left the list). **Every group
  starts folded**, with its count ("To read (4)"), each time the page opens, and a click
  anywhere on its header row unfolds it (*changed* 2026-11-13, user: only Done was folded,
  and only its small arrow opened it).
  **A peek on hover** (*user*, 2026-11-13): resting the pointer on a collection's row
  for about 0.1 s opens a small panel beside Clew's menu, like a macOS submenu, with
  only what is left (In progress, then Not started, as on the page), one title per line
  (one line each, truncated), and no heading above them; VoiceOver names the panel
  "To watch (3)" or "To read (4)" (*changed* 2026-11-13, user: no "To watch" title, and
  0.1 s, not 0.3 s, which felt slow). On macOS 26 it is drawn with the same glass as the
  menu (the older material looked darker beside it). Pressing a title opens
  it in the browser, as on the page (the browser comes forward and the menu closes, so
  one link per opening); nothing else is done there (no ticking, no Done group). The
  panel is 280 points wide, flush against the menu (no gap) on the side with room on
  the menu's own screen (left first, since Clew lives at the right of the menu bar),
  its top level with the row (moved up when it would pass the screen's bottom), at most
  about 12 lines tall (it scrolls beyond).
  - **Opens** only after the pointer *moved* onto the row (arriving on it by moving
    counts) and rested there; never under
    a pointer that did not move (the menu opening with ⌘., the list moving under it, or
    coming back from the page with Esc), never during a drag of a row or block, and not
    again after a click on the row until the pointer has left the row.
  - **Stays** while the pointer is on the row, inside the panel, or moving from the row
    toward the panel's side (crossing other rows on the way, like a macOS submenu).
  - **Closes** 0.2 s after the pointer leaves both and stops heading for the panel; at
    once on the row's click (its page opens), when a drag starts, when the list is scrolled
    (2026-12-28; then it opens again once the pointer moves), when the menu closes
    or leaves the list (also by ⌘N or ⌘L; ⌘L is gone since 2026-11-15), and when nothing is left. The other
    collection's panel replaces it only after resting on that row; time spent heading
    for the open panel does not count as rest. Esc does what it does without the panel.
  - It never takes the keyboard, so the menu stays open and its keys keep working.
    Titles read "Open <title>" to VoiceOver; the page stays the way in for the keyboard.
  Each video and post has a circle (undo is for today's tick, and only while it is on the
  list); an article has none (*changed* 2026-12-03, user): it is read by reading or
  "Mark as read", and undone with "Not read" (Articles, above)
  and a title that opens it. Deleting an item in Clew takes it out of the heatmap and
  the counts too (*changed* 2026-11-10). Each list (Watch Later, X bookmarks, Articles) can be
  turned **off** in Settings › General › Lists (2026-11-10): its row is hidden and imports are
  refused; what it holds stays and comes back when it is turned on. **The extension stops
  too** (*changed* 2026-12-02, user: before, it still read the pages and Clew refused
  them): with Watch Later off it does not read the Watch Later page; with X bookmarks off,
  neither Bookmarks nor bookmark clicks; with Articles off, no Save button (it says
  Articles are off in Clew), no progress and no resume. The extension keeps the switches
  Clew last told it (all on until it first hears), from its check once a minute (see
  Articles), so it decides at once on a page without asking Clew each time: a switch
  changed in Clew reaches it within a minute, either way. Its button shows a list that is
  off as off.
- **Watch progress (v1.1, 2026-11-09):** read only from the red bars on the Watch
  Later page, when it is opened (not while a video plays: simpler, and it covers
  videos watched on other devices). Shown on the video's row in its collection, in
  the chosen bar style. It never ticks anything (a video ticks when it leaves Watch
  Later, whatever its progress; see Watch Later import).
- **Progress bars (2026-11-09):** Settings › General › Progress bars picks one of two
  styles for counted goals, started videos and articles (*changed* 2026-11-13: collection rows
  have no bar): *behind the title* (the row's rounded
  background fills from the left, default) or *under the title* (a long bar under the
  name, almost to the row's end) or *no bar*. The short bar beside the count is gone;
  `10/30` stays. Pick shows a link's site ("medium.com", no "www.") but not for
  YouTube videos (*changed* 2026-11-15: Pick is gone; Goals & Later rows show it).
  The same bar will show a focus timer's time later.
- **One-off details (2026-11-09):** once-tasks and saved links have no
  heatmap (videos had this page too until they moved to their collection's page). Their details show where the item is (In Later, On Today, Done Nov 9; *changed* 2026-11-15: In Goals & Later),
  watch progress for videos, a short history (saved, picked, kept, done · felt), and
  Open video / Open link.
- **Focus timer (v1.2, 2026-11-10):** a tomato clock on a task on Today. Right-click
  the row → Focus → **15, 30 or 45 minutes** (*changed* 2027-01-01, *user*: 10, 25 or 45
  before; quarter hours, as blocks on the timeline) (*changed* the same day: a ▶ on hover sat
  before the count, so it moved between goal and plain rows); one timer at a
  time (a running focus must be stopped first; a break is simply replaced). The task's
  bar fills with the time in the chosen bar style, and the menu bar shows the
  countdown. While it runs, the time, Pause and Stop sit right after the title (a long
  title truncates; nothing else moves); sleep and quitting lose nothing. When time
  is up a notification fires and the row asks **Done / +1, 5 more min, Break, Stop**;
  it never ticks by itself. **Break:** 5 minutes, offered when Settings › General ›
  Focus timer › "Offer a break after focusing" is on (default on), with its own
  notification. A timer whose task leaves Today ends. **Recording (step 2):** a focus
  that is stopped, finished with Done, or followed by a break is saved as a session of
  its real minutes (pauses left out, at least half a minute; a break never counts), on
  the day it started; past Time's up, at most 15 more minutes count (*changed*
  2026-12-07, review: a timer left running overnight recorded 12 hours; "5 more min"
  moves Time's up, so longer work is still counted; pressed later than those 15
  minutes, the time past them is left out). Settings › Focus timer › "Record focus time" (default on) turns
  that off; sessions already saved stay. **By hand:** the task's details › Focus › "Add
  time…" (a day up to today, 1–720 minutes), always allowed, since the timer may be
  forgotten or the Mac not there. Details show "N this week · N in all" and the latest
  sessions, each removable (a void).
- **Day timeline (v1.2, 2026-11-10):** today's hours, **above the list in the menu**,
  so a plan and the list are one glance. Settings › General › Day timeline › "Show the
  day timeline" (default on) turns it off and the menu is as before. About **6 hours show** (*changed*
  2026-11-10 after use, from 4; about
  60 points an hour), it scrolls up and down through Clew's day (4 a.m. to 4 a.m.), and
  it opens with now a third of the way down (2 hours behind, 4 ahead; re-centred every
  time the menu opens; *user*, 2026-11-11; back on the list from another page inside one
  opening — details, an event, Edit, Move to… — it shows the hours it showed, *user*,
  2026-12-01), with a quiet line at the current time. No system scroll bar (with a mouse
  connected macOS draws a heavy grey one): a thin faint bar in the right margin shows
  where in the day the view is, only while the hours scroll, gone soon after, and not for
  the jump to now as the menu opens (*user*, 2026-12-06). It sits
  in its own inset card with a faint tint, its hour lines and blocks stopping short of the
  right edge, so it reads apart from the list (*changed* 2026-11-19, *user*: the card
  floats just above the menu, as the foreground of what to do now and next: in light, a
  nearly opaque white sheet with a tight shadow and a faint edge; in dark, a slightly
  lighter surface than the glass with a faint light edge, brighter along the top; its
  shadow stays below a dragged row's in both, so a drag still rises highest. Briefly engraved
  the same day; the user preferred floating for focus and dark mode); the block running now stands out a little
  (a stronger tint and an accent edge); the menu grows taller
  by that much, but never past the screen (the list scrolls when it must, down to about three rows). It
  opens on today; other days are a step away (*changed* 2026-12-09, *user*: it was
  today only; see "Other days" below). Nothing of Clew's own on it is red or says "missed".
  - **Text** (*user*, 2026-11-13): titles the size of the list's tasks (13 points),
    times and hour labels 11. A block or event shows its time under the title only when
    it lasts **more than 30 minutes**; one of 30 minutes or less shows just the title (a
    slot block's "Done?" or a running focus timer follows it on the same line), centred
    in a 15-minute one. A counted goal's block shows its count ("10/30", as its row) at the
    right end of the title line, where the list has it; the title truncates first. A range names a
    shared AM or PM once: "9:00 – 10:00 AM" (24-hour clocks show none); a range past
    midnight shows both in full.
  - **Placing moves the task** (*changed* 2026-11-10 after first use: the row stayed in
    the list too, so it looked copied, not moved). Drag a task's row from Today's list
    onto an hour (the timeline scrolls when the drag nears its top or bottom edge): the
    task **leaves the list and lives on the timeline** for the day, as a **30-minute
    block** snapped to 15 minutes. Drag a block to move it and its bottom edge to resize
    it (15 minutes at least, ending at 4 a.m. at the latest). **Its top edge** resizes it
    too (*user*, 2026-12-01): the start moves by quarter hours and the end stays (15
    minutes at least, starting at 4 a.m. at the earliest); as a move does, it undoes the
    block's tick and lets it decide again. On a block or event under 30
    minutes the bottom-edge grip is a strip of a quarter of it (at least 3 points), so a
    15-minute one is easy to move too (*user*, 2026-11-22); the top-edge grip is the
    same strip at its top, and the half between them moves it (an event's top edge too,
    2026-12-01). **Dragging a block back
    onto the list** removes it; a task with no blocks left is back in the list, in the
    gap it was dropped in (*changed* 2026-11-15: dropped in Goals & Later, an item
    moved to Today moves back, an unticked once task or link moves to Later, and
    anything else lands at Today's end). **One lifted card** carries what is dragged (*changed*
    2026-11-10 after use: a dashed outline and a different chip looked like other
    things): over the list it looks exactly like a row being reordered, and the rows
    slide apart where it would land; over the hours it is the block it would become, at
    the quarter hour under the pointer; one tint for both, and its shape changes
    smoothly as it crosses the line. Only tasks
    on Today can be placed (*changed* 2026-11-15: and Goals & Later rows, which move
    to Today); the collection rows cannot. Blocks may overlap each other and
    events; overlapping ones sit side by side. Tasks on the timeline still count in the
    menu bar's `done/total`. With the timeline turned off, every task is in the list.
  - **On a block** (right-click, also accessibility actions): **Done** / **+1** and
    **Undo** (the row's tick, by hand; *user choice*: right-click only, no circle on the
    block), **Focus** (the timer, with its controls there while it runs), **Move to…**
    (a start-time and length picker), **Length** (15, 30, 45, 60, 90, 120 minutes;
    lengths that would pass 4 a.m. are not offered), **Add another block** (right after it, the
    same length; not offered when that would pass 4 a.m.), **Not finished**, **Remove
    block**, **Delete**. **Double-clicking** a block opens the task's details; a single
    click does nothing (*changed* 2026-12-01, *user*: as on a row, and as in Calendar).
  - **On today's timeline, in Edit** (*user*, 2026-11-18: the row's right-click ›
    Put on timeline… moved here, to keep the right-click menu short). Edit of a task
    that is not a habit (a once task, link or goal not reached, on Today or in Goals &
    Later; not a collection's item), while the timeline is shown: a checkbox **"On
    today's timeline"** with **"at [10:15] for [30 min]"** indented under it, as a
    habit's slot reads (a habit keeps its own repeating "On the timeline").
    - Opened with a block of today that has not ended: checked, at that block's start and
      length. Otherwise unchecked, ready at the next quarter hour for 30 minutes.
    - Save: checked, and new or changed → the task is placed there as dropping it on an
      hour does (its earliest block that has not ended moves, or one is added; a Goals &
      Later task is moved to Today, and a day for Later is dropped). Unchecked when it
      was checked → that block is removed, as Remove block does. Ended blocks and their
      ticks are not touched. Lengths that would pass 4 a.m. are not offered.
    - "On a day" and "On today's timeline" exclude each other: checking one unchecks
      the other (a day sends it to Later; the timeline brings it to Today).
    - Several blocks are still made with a block's Add another block.
  - **The row's right-click menu** (*changed* 2026-11-18): Undo, Details, Edit…, Add Step…
    (one-off tasks, 2026-11-21), Focus,
    then Move to Today / Move to Goals & Later / Move to Later (whichever applies), and
    Delete. **Put on timeline…**, **Later until ›** and **Move Up / Move Down** are gone
    from it (*user*: keep the right-click simple). Move Up / Move Down stay as VoiceOver
    actions, so the list can be reordered without dragging.
  - **Times on the timeline** (Edit's "On today's timeline", a block's Move to…, a
    habit's slot; *user*, 2026-11-18):
    one time field, as Remind me has. Click the hour or the minutes, and the arrow keys
    (or the field's stepper) change that part; the minutes step a quarter hour and carry
    into the hour (8:00 ↓ is 7:45). A typed minute shows as typed, and becomes the
    nearest quarter hour when the field is left (8:37 → 8:30). Before 4 a.m. a time is
    the night at the timeline's end.
  - **The Delete key** deletes the task under the pointer (or the row the arrow keys
    highlight, which comes first; see "Keyboard in the menu"), a row or a block, like the
    menu's Delete (*user*, 2026-11-10: delete is a real delete; taking a block off the
    timeline is Remove block or dragging it back). Every delete shows "Deleted “Write
    intro” · Undo" for a few seconds; Undo brings the task back with its reminder and
    today's blocks where they were (*changed* 2026-12-01, *user*: it came back without
    them, in the list); a block removed before the delete stays removed, and so does
    one whose time passed while deleted (*added* 2026-12-08, Settings › Trash). A step's
    Undo brings its blocks back the same way.
  - **Several blocks** are allowed (Add another block); the first comes from dragging the
    row or Edit's "On today's timeline".
  - **A new task from the timeline** (*user*, 2026-11-13). **Double-click** an empty
    spot (or a calendar event Clew cannot change, which takes no clicks) and a small name box opens right
    there, like Calendar's: a **30-minute block** at the quarter hour under the pointer
    (cut at 4 a.m.), in the column the block will take (beside an event it overlaps), so
    nothing jumps on Return. It scrolls with the hours. Type a name and press **Return**:
    a **today task** is made and placed there in one step (its row's place, once it is
    back in the list, is at the end, as with `+ add`). A name Clew refuses (too long)
    keeps the box open with its text and the usual notice.
    - **Cancel:** Esc, a name that is empty or only spaces, clicking anywhere else, the
      menu closing, leaving the list (Add, Settings, details) and the rollover all
      close the box and drop what was typed; nothing is made. A click that closes it
      still does what it does (a circle ticks; a block needs a double-click for its
      details, 2026-12-01). A
      double-click elsewhere on the timeline opens a new, empty box there. While an
      input method is composing (Pinyin, Kana), Return and Esc belong to it.
    - **Links:** a link pasted into the box works as in `+ add`: its page title is filled
      in, editable, and Return saves what the box shows. Copy the link first: switching
      to the browser closes the menu, and the box with it.
    - **No choices in the box:** the kind is a today task (*changed* 2026-11-17: a
      task's kind is never changed; a habit or goal is made in `+ add`), and the length changes by dragging the block's bottom or top edge.
    - **Past hours are allowed:** a block that has already ended ticks at once, as when a
      row is dropped there, so the task is made done (Not finished undoes it).
    - **While the box is open** the keyboard edits the name: the Delete key does not
      delete the task under the pointer, and the timeline does not re-centre on now.
    - **Drag to make one** (*user*, 2026-11-19, as in Calendar): press on an empty spot
      (or a calendar event Clew cannot change) and drag down or up; a light block shows the time it covers,
      from the quarter hour pressed to the quarter hour nearest the pointer (at least 15
      minutes, inside the day), in the column it will take. Near the timeline's top or
      bottom edge the hours scroll. Letting go opens the same name box on that block, and
      Return makes the task with that length; everything about the box is as above. A
      plain click still does nothing; a block's own drag still moves the block.
    - Double-clicking a block opens its details (a single click does nothing,
      2026-12-01); for a double-click's length after opening the details take no clicks,
      so a quick extra click cannot land on their buttons.
    - VoiceOver gets a "New task on the timeline" action on the timeline, which opens
      the box at the next quarter hour (the day's last one if none is left). Without
      VoiceOver, `+ add` and then Edit's "On today's timeline" does the same.
  - **A block's end ticks the task** (*new rule*: until now only the user and a
    finished external list ticked; the focus timer still never ticks by itself). It is a
    real tick, dated the block's day: the row is done, it counts on the heatmap and in
    the week, and a counted goal gets **+1**. **A block decides once**, when its end
    passes (or at once, if it is placed or changed so that it has already ended): it
    ticks, or it skips. The outcome is kept; only changing its start or end makes it decide
    again. It **skips** when the task needs nothing: a task already done today (not a
    counted goal), a counted goal whose total is reached, or a tick **made by hand since
    the block was placed**, not undone, that no other block used (each hand tick covers
    one block, so ticking by hand before the end never counts twice; a hand tick a block
    used stays with that block: it covers it again after a move and is not freed when
    the block is removed; the circle, `+1`, a
    reminder's Done and a focus timer's Done are all "by hand"). A focus timer's Done
    adds nothing when a block of the same task ticked between that timer's start and its
    Done and that tick still stands (one sitting, one tick). If the Mac sleeps or Clew is not running at the end, the block decides
    when Clew runs again, still for its own day, even after 4 a.m.; a block ending at
    exactly 4:00 belongs to the day that ends then.
  - **Undo:** right-click a block that ticked › **Not finished** (or Undo, which takes
    back the task's latest tick today, as the row's undo does); the block stays, quieter, and does not tick again. **Changing a block's start or end**
    (move, resize from either edge) undoes its tick and lets it decide again, also after Not finished.
    **Removing** a block that ticked also undoes its tick (the tick belongs to the
    block); ticks made by hand are never touched. **Rounds:** once a counted goal's next
    round has started, a block whose tick came before that
    keeps the tick: it can still be removed (tick kept) but not moved or un-finished.
    **Earlier days:** a tick made for an earlier day (the Mac was asleep past 4 a.m.)
    shows one line per task above the list, "Ticked for yesterday: Write intro · Not
    finished" (or "for Friday"), until dismissed or the next rollover. Its Not finished
    undoes all of that task's ticks made that way, and is left out when the rule above
    keeps them. A goal whose total was reached that way shows its congratulation and
    choices on Today (*changed* 2026-11-15: on its row in Goals & Later).
  - Blocks are **not focus time**: only the focus timer and time added by hand are
    recorded. A focus timer can run on a task with a block.
  - **Leaving Today:** whenever a task is no longer on Today's list, for any reason but
    the rollover (moved to Later, deleted, edited or un-ticked off it), its blocks are
    removed for good (blocks not ended never tick; ticks already made stay). If it comes back the
    same day, it comes back without blocks (except Undo of a delete, above). Blocks belong to their day: at 4 a.m. the
    timeline starts empty (but for blocks planned ahead for that day, Other days) and an unfinished task rolls forward as usual, without its
    block. The rollover is not leaving Today: a block that ended the evening before still
    decides.
  - **Start alert:** "Write intro · Now until 10:30" when a block starts (no buttons,
    like the focus timer's). Settings › Notifications › Day timeline › "Block alerts" (the
    start alert, and a slot block's "Done?"; renamed from "Alert when a block starts"
    when slots arrived; default on; first in General, as Settings had no Notifications pane;
    *changed* 2026-12-07, *user*: the Summaries pane became Notifications, holding the
    summaries and this; a menu bar list cannot be opened from a notification;
    *changed* 2026-12-08, *user*: clicking a notification opens the menu, see "Gentle reminders"). None
    for a block placed after its start or a task that needs nothing (done today, not a
    counted goal; a goal: total reached). Notification permission
    is asked when the first block is placed (if this is on); if it is denied, Settings
    says so.
  - **A repeating task's time slot** (*user*, 2026-11-10). A habit or a counted goal
    (*changed* 2026-11-15: habits only) can have a slot, set in Add and Edit: "On the timeline: at 8:00 for 60 min" (a
    checkbox, then "at [time] for [length]" indented under it; the start is one time
    field in quarter hours (see "Times on the timeline"), *changed* after use 2026-11-18:
    it was an hour menu and a minutes menu;
    a start on a quarter hour of the wall clock, a length of 15, 30, 45, 60, 90 or 120
    minutes; off by default). Clew then places that block by itself.
    - **When:** a slot block is placed when the task has a slot, is on Today and still
      needs something (a habit not done today; a goal not reached, even after a +1
      today), the timeline is on, the
      slot's **start is still ahead**, and the task has had **no block today** (live or
      removed). Clew checks at the day's start, whenever it runs, and right after the
      slot is saved, so a slot set at 7:00 for 8:00 appears today. A Mac opened at 8:30
      for an 8–9 slot gets no block that day; the task stays in the list (*user*).
      Blocks of earlier days decide first. On a day the task is not due (a weekday not
      chosen, a weekly target met) there is none.
    - **It never ticks by itself** (*user*: a slot that ticked daily would fill the
      heatmap and active days with no action). Otherwise it is a block like any other;
      where a hand block would tick at its end, a slot block **asks** instead (where a
      hand block would skip or be covered, it does so quietly): it shows "Done?", a
      notification "Done with Write intro?" offers **Done** (or **+1**), and right-click
      › Done / +1 works as on any block. Done is a hand tick that answers the block for
      good (undoing it leaves the block quiet; Not finished is not offered). Any hand
      tick made after it asks answers it the same way (a goal: the first one no other
      block used), and its notification is withdrawn. Unanswered,
      the task stays undone that day and nothing is counted; **the question ends at the
      rollover** (the notification is withdrawn, nothing is ticked late). While the
      timeline is off, slot blocks neither alert nor ask; one that ended meanwhile shows
      "Done?" when the timeline is back on, without a notification. The start alert and "Done?"
      share one switch: Settings › Notifications › Day timeline › "Block alerts". A focus
      timer's Done adds nothing when the task got a block's tick or an answer to a slot
      block while the timer ran, and that tick still stands. Blocks placed by hand keep ticking at their end.
    - **Direct changes are for today only** (*user*): moving, resizing, removing it or
      dragging it back to the list changes today's block; tomorrow it is at the slot
      again. A block removed today does not come back today.
    - **The repeating slot changes only in Edit** (*user*). A change applies to today's
      block too if that block is untouched (not moved, resized or removed by hand) and
      has not started: it moves to the new slot, or is removed if the new slot has
      already started (nothing ticks). Turning the slot off removes an untouched block
      that has not started. Otherwise the change starts tomorrow.
    - **Time:** the slot is wall-clock time in the current zone. On a DST day a time
      that does not exist moves to the next quarter hour, a time that occurs twice is
      the first one, and the length is real minutes. A slot is cut at 4 a.m., like a
      dropped block. Once-tasks and links have no slot. Notification permission is asked
      when a slot is saved.
  - **A goal that reaches its total on the timeline goes back to the list** (*user*,
    2026-11-10, for every block): its row there shows the congratulation and Next round /
    Raise target / Done; its block stays on the timeline, done. The row stays in the list
    (after Next round or Raise target too, so nothing moves under the pointer) until it
    is placed again, and cannot be placed while the goal is reached.
  - **Calendar events (step 2)** show on the timeline as blocks (read only until step 3) (*user*,
    2026-11-11: a thin stripe in the calendar's colour, a very light fill, the title in
    secondary text; they sit side by side with overlapping task blocks): title and time,
    nothing to click (except an event you may change, step 3), never ticked, never counted,
    never alerted by Clew (Calendar has its own alerts). All-day events sit as a thin
    line at the top. Declined events are hidden. Clew reads **every calendar in macOS
    Calendar** (Google, iCloud, Exchange too, once added in System Settings › Internet
    Accounts); Settings › Calendar lists them with checkboxes, and Clew remembers only
    the ones unticked, so a new calendar shows by default. Events are read live: never
    saved or exported, and never sent anywhere (*changed* 2026-11-26: What next? no
    longer sends anything; it chooses on this Mac and reads no events). Clew writes to a calendar only when you change an
    event on the timeline (below).
    Access is asked only when "Show your calendar" on the timeline (or in Settings) is
    clicked; without it the timeline works with tasks alone. "Show your calendar" sits at
    the top of the timeline card until used or closed with ×; Settings › Calendar turns
    events on or off and lists the calendars by account. If macOS does not allow access,
    the timeline and Settings say so, with a way to the privacy settings.
  - **Editing an event** (*user*, 2026-11-19, as in Calendar; *changed*: until now
    events were read only). An event you may change (its calendar allows changes, and it
    is not an invitation from someone else) takes clicks and drags on the timeline;
    there is no setting. Others (an invitation, a subscribed or Birthdays calendar, one
    that reaches past the timeline's 4 a.m. edges) stay read only, as above.
    - **Double-click** opens a small page (*changed* 2026-12-01, *user*: a click did; a
      single click now does nothing, as on a block): its title, when it starts and when it ends (any
      minute, on the timeline of the day shown), Cancel and Save. A title cannot be empty, and the end
      must come after the start.
    - **Drag** it to move it, by whole quarter hours (its length kept, inside the day).
      **Drag its bottom edge** to change its end, by quarter hours (at least 15 minutes,
      or its own length if shorter); **its top edge** changes its start the same way and
      keeps its end, starting at 4 a.m. at the earliest (*user*, 2026-12-01, as a block's).
      Near the timeline's top or bottom edge the hours scroll, as when making a task.
      While dragged it lifts as a dragged block does: a solid card with its shadow, over
      the blocks too (*user*, 2026-12-01; it stays in the hours).
    - **A repeating event** asks, as Calendar does, before anything is saved: **This
      event only** or **All future events** (or Cancel). After a drag the event waits at
      its new place with the question just below the hours (so nothing in them moves); Esc, Cancel, the menu closing and
      the rollover put it back.
    - Each change shows "Moved “Standup” · Undo" (or "Changed …") for a few seconds;
      Undo puts back its title and times, with the same choice for a repeating one.
      After "All future events" Calendar splits the series in two, and Undo finds the
      changed event in the new one: checked live on an On My Mac calendar (2026-11-21,
      `CLEW_EVENTKIT_UNDO_TEST`); iCloud and Google calendars are not checked (this Mac
      has none). Undo leaves the series split, each day's event back at its old time.
    - A task cannot be made by double-clicking or dragging on such an event: make it
      beside it, or elsewhere, and drag its block there (*user*, 2026-11-19).
    - If Calendar refuses (the event was changed or deleted elsewhere), nothing changes
      and a notice says so.
  - **Other days (user, 2026-12-09; Gemini Neon and GPT reviewed the plan).** The
    timeline moves to any day, earlier or later. It ships in three steps; each later
    step is written here in full, reviewed, before it is built.
    - **Moving (step 1):** a line at the top of the card, above the all-day line, names
      the day: "Today", "Yesterday", "Tomorrow", else "Thu, Dec 10" ("Thu, Dec 10,
      2027" in another year). **‹ ›** beside it move one day; a two-finger sideways
      swipe on the hours does the same (one day per swipe, the way pages move: a swipe
      to the left shows the next day). Away from today a **Today** button brings it
      back. No limit either way. The hours shown stay as they were (the same clock
      hours, clamped to the day). VoiceOver: "Previous day", "Next day", "Back to
      today"; the timeline reads "Timeline for Thursday, December 10" (today: "Today's
      timeline").
    - **Back to today:** the menu opens on today: closing it, or the rollover, brings
      it back. Within one opening, returning from details or an event's page shows the
      day it showed.
    - **Changing day cancels** what is under way on the hours: a name box, a drag, a
      repeating event's question (the event goes back), as clicking elsewhere does.
    - **Shown on every day:** that day's calendar events (read again when Calendar
      changes) and Clew's live blocks of that day, of any task not deleted (done ones
      too), with their state; the line at the current time only on today.
    - **Events** can be edited on any day as on today (drag, edges, double-click and
      its page, whose times are on the shown day's timeline).
    - **Clew's blocks on other days (step 1): read only** (step 2 changes this for
      later days, step 3 for earlier ones). No drag, edge, right-click
      menu or block actions; double-clicking one opens its task's details, as on today.
      The Delete key does nothing over them (it would delete the task). Rows cannot be
      dropped on another day's hours (the dragged row stops at the timeline's bottom
      line), and double-clicking or dragging on its empty
      hours makes nothing. Nothing is settled, ticked or scheduled for the day shown:
      the timeline is only read.
    - **A later day (step 2; user, 2026-12-09: the four choices below).** Plan ahead.
      - **What can go there: once tasks and links** that can have a day (not ticked, not
        a collection's item), from Today or Goals & Later. A habit, a goal or a step is
        refused with "Only a task or link can be planned on a later day."; a row ticked
        today with "Done today. Undo the tick to move it." (as moving it down) (*user*:
        habits have their repeating "On the timeline"; goals and steps may come later).
        A refused row stays a row, a refused step its card with no time; either stops
        at the timeline's bottom line while the pointer is over the hours (*changed*
        2026-12-09, user: as wide as the menu over the hours it looked broken), and the
        notice shows when it is let go.
      - **Placing:** drop the row on the day's hours, or make a new task there as on
        today (double-click, or drag across its empty hours for the drag's length; a
        link's title is fetched as on today). In one step the task **gets that day**, as
        Edit's "On a day" sets it (a task of Today's own goes to Goals & Later's end, one
        in Goals & Later keeps its place, a new one goes to its end; it shows the day
        there), and **a block** at the quarter hour under the pointer, 30 minutes long
        (cut at the day's end) or, if it already has a later-day block, that block's
        length. Today's blocks of it are removed, as Move to Later does (A day for Later).
      - **One plan (*user*):** placing it again, on that day or another later day,
        moves the plan and its block; nothing is added (a block moved to another day is
        removed and made anew there: a block's day never changes). Add another block is
        not offered on a later day.
      - **Its block there:** drag to move it and its edges to resize it, on that day, as
        today; right-click: Details, Edit…, Length, Remove block, Delete (no Done, Focus,
        Not finished, Move to… or Add another block: nothing ticks before the day);
        VoiceOver: Details, Edit…, Remove block and Delete (Length is the menu's, as on
        today). It shows its step count as on today. Double-click
        opens the details. The Delete key deletes the task, as on today.
      - **Drag the block back onto the list (*user*):** the block is removed and the
        task lands where it is dropped: in Today it is on Today now (its day dropped); in
        Goals & Later its row (already there) moves to the drop's place and waits with no
        day. **Remove block** keeps the day: the task
        still waits for it, with no time.
      - **The day dropped or changed** any other way (Move to Today, Edit's "On a day" or
        "On today's timeline"): its later-day block is removed for good; a changed day
        has no time until it is placed again. **A tick while it waits** (the circle, a
        step's last tick) hides the block and its alert, as it hides the day; undoing
        the tick shows both again. A later-day block shows and alerts only while its
        task waits for that day.
      - **Delete and Undo:** deleting the task takes its later-day block with it; Undo
        and the Trash bring both back, the day included, as for today's blocks (not a
        block whose time passed while deleted, nor a day that passed).
      - **On that day:** the task is on Today (as any day for Later) and lives on the
        timeline, not in the list; from then on its block is today's: it ticks, decides
        and can be changed as any. If the Mac sleeps through the block, it decides for its
        own day when Clew runs again, as any block (Ticks); a task with no block that
        day goes back as "A day for Later" says.
      - **Time zones:** a block is a moment, not a clock time. If a zone change puts a
        later-day block outside its day's hours, it is removed at the next refresh and
        the task keeps its day, with no time. Once its day has come it is a today's block,
        which a zone change leaves as it is.
      - **Start alert (*user*):** planned ahead, as reminders are (within the same seven
        days), while the task still needs something; it goes when the block moves, is
        removed or its task is done.
    - **An earlier day (step 3; user, 2026-12-09: the eight choices below).** Record what
      was done.
      - **Recording:** drag a row onto the day's hours, or make a new task there as on
        today (double-click, or drag across its empty hours; a link's title is fetched as
        on today; VoiceOver: "New task on this day" opens the box at 9:00). In one step
        it gets **a tick for that day** and **a block** at the quarter hour under the
        pointer, 30 minutes long (cut at the day's end), whose tick it is. A notice says
        "Recorded “Write” for Tue, Dec 8 · Undo" for a few seconds; **Undo** takes back
        the tick and the block, and the task is where it was, with today's blocks the
        recording took (below); a task made there is deleted (to the Trash, as Delete
        does).
      - **The tick (*user*):** Making up's kind (dated that day, `at` when it was
        recorded, source `addedLater`): it counts on its day where a tick counts, as
        Making up's does (heatmap, bars, days done, a habit's week, a goal's round
        under way), and is not an active day, shows no "Ticked for yesterday", asks no
        rating and is not what Memory learns from. It is never "Ticked for yesterday"
        (no late-tick line) and never stands for a focus session's tick (Gemini review).
        Details show it done on that day. A once task or link is then done before today:
        gone from both lists (as one ticked on an earlier day), so a task of Today leaves
        it as Move to Later does: today's count drops by it, its today's blocks (a
        step's) are removed and a focus timer on it stops; a task of Goals & Later or
        one made there changes nothing today. A task waiting for a later day stops
        waiting, as a tick hides its day (step 2). History's ring for that day counts it
        only if it was on that day's list (as Making up).
      - **What can be recorded (*user*):** once tasks and links on any earlier day (the
        task may be written down after it was done; a new one made there too); a habit
        or a goal with a total from its creation day, as Making up allows (a goal gets
        1). Refused, with a notice when it is let go: a step, a goal with no total or a
        collection's item ("Only a task, link, habit or goal with a total can be
        recorded on an earlier day."); a task or link ticked today ("Done today. Undo
        the tick to move it."); a habit or goal before its creation day ("Not in Clew
        yet on Mon, Dec 7."); a habit already done that day ("Already done on Tue, Dec
        8"); a goal whose round is reached ("This round is reached. Start the next round
        first."). A refused card stops at the timeline's bottom line, as on a later day.
      - **A recorded block** (its tick is one added later): drag to move it and its edges
        to resize it, on that day; its tick stays. A goal's recorded block whose round
        has ended (Next round) is read only and keeps its tick, as Making up's tick then
        can no longer be removed (Delete still deletes the task). Right-click: Details, Edit…, Length,
        Remove block, Delete (no Done, Focus, Not finished, Move to… or Add another
        block). VoiceOver: Details, Edit…, Remove block and Delete. Double-click opens
        the details; the Delete key deletes the task, as on today.
      - **Blocks from when that day was today stay read only (*user*):** done, skipped,
        covered and slot blocks, as in step 1: they are what happened.
      - **Remove block** takes back its tick (voided, never erased). **Dragging it back
        onto the list (*user*)** does the same, and a task or link lands where it is
        dropped (in Today, or in Goals & Later), as a today's block does; a habit or goal
        keeps its own row. A task made there, its tick taken back this way, is on
        Today. Removing the tick elsewhere (Edit's "Add for an earlier day",
        the heatmap) removes its block too.
      - **Delete and Undo (*user*):** Delete deletes the task (to the Trash, with Undo);
        its recorded blocks and ticks come back with it, as for any block.
      - **Time zones:** a recorded block keeps its day; a zone change never removes it.
  - **Steps:** (1) the timeline with task blocks, ticks and start alerts; (2) calendar
    events; (3) editing events.
- Weeks start on **Monday**; "N× per week" items reset then.
- A counted goal's step is always **+1** per click.
- The rating row is offered **every time**, and is always skippable.
- Ratings are 5 points (rough … great), shown after a tick and on hover; Settings has
  a sidebar: General, Summaries, Progress, Data (2026-11-09; more sections since, the
  last one About, 2026-11-13; Summaries became Notifications and History came after
  Progress, 2026-12-07).
- "Still want this?" lives only in the Later picker (*changed* 2026-11-15: removed
  with the picker); untouched = not saved, edited,
  moved to Later or kept for 42 days. Rating dots are built off by default, as a
  Settings switch (2026-11-09).
- Clicking a row opens its details; the link mark, not the title, opens a link
  (*changed* 2026-11-21: double-clicking; see "Steps in a task").
  Goal bars align in one column. Rows can be dragged to reorder (2026-11-08, after use).
- Reminders fire on every day the item is on Today until done, once per day; "Later"
  moves a once-item or link to the Later pile (*changed* 2026-11-15: fires in either
  list; the Later button is removed); "Open" appears only for links
  (2026-11-08, v1b). *Changed* 2026-12-08 (Opus review): yesterday's reminder, left
  in Notification Center, ticked today when its Done was tapped the next morning; now a
  reminder is withdrawn at the rollover, like a slot block's "Done?", and a stale Done
  ticks nothing.
- Counted goals have rounds; reaching the total stops counting until the user picks
  next round, a higher target, or done (2026-11-08, after first use).
- A pasted link goes to Today by default, not Later; `↗` is replaced by a clickable
  title with a link mark (2026-11-08, after first use).
- Pasted links get their page title fetched (2026-11-08, after first use); this is
  then the app's only internet use (the v1.1 extension connection stays on this Mac;
  the update check, off by default, was added 2026-11-13). A link in an entry box,
  typed or pasted, is loaded once typing pauses (0.4 s), not at every key; a load not
  yet started is dropped when the box no longer holds a bare link, or is saved or
  cancelled (2026-12-08).
- The menu bar title is an icon plus `done/total`, not the word "Clew" (2026-11-08, v1a;
  *changed* 2026-11-18: a ring, or `done/total` alone; the icon only with nothing on Today).
- **The menu bar ring (2026-11-18, *user*):** Settings › General › Menu bar picks
  **Ring** (default) or **Count** (`done/total`, as before but without the icon in front:
  *changed* the same day, *user*). The ring
  is a small circle split into one part per task on Today (the same `total`), filled
  as they are ticked, so what is left can be counted; above 8 tasks it is one
  smooth ring that fills by the share done. Nothing ticked yet: the empty ring. All
  done: a filled circle with a ✓. No tasks: the plain icon, as before. A running
  focus timer shows its countdown in any style. VoiceOver reads "Clew, 1 of 3
  done" in all of them.
- **The menu bar Daruma (2026-11-18, *user*):** a third choice, **Ring · Daruma ·
  Count**. A Daruma doll whose face changes with the day, in five stages: (1) nothing
  done: stern, both eyes blank; (2) the first task done: calmer, one eye painted
  (the viewer's right, as the custom paints the doll's left first); (3) smiling and
  (4) laughing, spread evenly over the counts between (2 done … all but one: the
  first half smiles, the second laughs; an odd one out smiles, so 6 tasks: 2–3
  smile, 4–5 laugh; 5 tasks: 2–3 smile, 4 laughs; 3 tasks: 2 smiles); (5) everything
  done: both eyes painted, laughing. One colour like the other menu bar icons; drawn
  after Gemini Neon's design, rounded by the user (about as tall as it is wide, so it
  reads round; *changed* the same day: it was a little taller). Sizes (*user*, same day): the Daruma
  20 pt and the ring 18 pt (16 looked small in a notch Mac's 33 pt bar; 22 is the most
  the bar holds).
- A counted goal's undo is a small `−` beside its count, shown only after a `+1` today;
  it removes the last `+1`. It sits apart from the circle so rapid ticks can't hit it
  (2026-11-08, v1a). Its click area is larger than the mark (*changed* 2026-11-19,
  *user*: a near miss opened the details): from the dots' column to the row's end, nearly
  the row's height. While hidden, that place acts like the rest of the row.
- Summary defaults: **9:00** and **21:00**, off until switched on.
- **Opening the menu refreshes once (2026-11-19, *user*):** one refresh per opening, from
  the menu's own window becoming key, on whatever screen it opens; other windows (Settings)
  becoming key do not refresh it (it was refreshed twice per opening, once for any window).
- **Slow refreshes are logged on this Mac (2026-11-19, *user*):** a refresh that takes
  100 ms or more writes one line to the system log (subsystem `io.github.zihao-qi.clew`,
  category `performance`): the total and its slowest steps, in milliseconds, by step name
  only (never a title, note or calendar event). Nothing leaves the Mac. It is how the
  occasional slow opening is traced to its step before anything is changed.
- **Priority tasks (2026-11-19, *user*):** a task on Today can be marked **Priority**
  (right-click › Priority, or the Priority switch in Add and Edit): one kind, no levels.
  - **Up to 3** unfinished priorities on Today. Marking a fourth is refused with a short
    hint ("Up to 3 priorities. Finish or unmark one first."); finished ones don't count,
    so another can be marked once one is done. If a returning repeating task makes 4,
    all 4 show; only new marks wait.
  - **Until done.** The mark belongs to the task: a once task or link keeps it until it
    is done (it then leaves with the day, as before); a repeating task keeps it every
    day it is on Today, until unmarked. A goal or Later item moved to Today keeps it too;
    in Goals & Later it shows no mark and no order. Only rows on Today can be marked.
  - **First rows, no section.** Priority tasks are the first rows of Today, in your drag
    order; the others follow in theirs. No header or divider. A drag stays within its
    own group (a priority dropped among the others lands at the group's end, and the
    other way round). Ticking still never moves a row; unmarking returns the row to its
    place among the others.
  - **The mark: gold (kin-iro, 金色), flat** like the other marks. An unfinished
    priority's circle is gold; done, a gold ✓. Light mode `#B88A0E` (3.1:1 on white;
    pure kin-iro `#C99A12` is 2.6:1, too faint for an empty circle), dark `#E6B422`.
    VoiceOver reads "Priority" with the title.
  - **The ring:** done priorities are its gold parts. The ring fills from the top as
    before, done priorities first (they are Today's first rows), so the gold parts lead
    and the other done parts follow in black or white; an unfinished priority looks like
    any part left. Above 8 tasks, the smooth ring's first share (priorities done of all
    tasks) is gold. All done: the filled ✓ as before, no gold. With gold in it the ring
    is drawn in the menu bar's own colour by Clew (the system tints only one-colour
    icons). Daruma and Count are unchanged. VoiceOver adds "Priorities done: 1".
    (*Changed* the same day, *user*: first a gold dot in the ring's middle.)
  - Add offers Priority for Today and Habit; Edit for a task on Today, a habit, or one
    already marked (to unmark it).

- **Steps in a task (2026-11-21, *user*; Gemini Neon review).** A one-off task (a once
  task or a link) can be split into a few steps ("Prepare the talk": Make slides, Speech
  notes, Practice), ticked one by one (SPEC's "chunk big goals" for a task with an end).
  One level only. Habits, goals and a collection's items have no steps.
  - **Adding:** right-click a task › **Add Step…** (after Edit…; also a VoiceOver action),
    or in its details. *Changed* 2026-11-22 (*user*): also on a task done today, and
    adding a step then **reopens it**: the task's tick is undone (today's count drops by
    one), the steps done before stay done (the one whose tick finished the task too), and
    the new step is open; steps that were only shown done because the task's own circle
    finished it are open again, as when unticking. A task done on an earlier day has left
    the list; its details offer no Add Step (that would change a past day). Add has no steps. Add Step… unfolds
    the task with an empty step line after its steps; Return adds the step and opens the
    next line; Esc, Return on an empty line, a click elsewhere, the menu closing, leaving
    the list and the rollover close it (a typed step not yet added is dropped). The
    details list the steps with their circles: add, tick, rename and delete them there.
    Deleting a step never ticks or unticks the task; deleting the last one makes it a
    plain task again.
  - **Folded and unfolded:** a task with steps shows only its own row, folded, with a
    small arrow after its title (and after its link mark, if any): pointing right when
    folded, down when unfolded. **A click on the row unfolds or folds it**, at once, with
    no wait for a second click. Unfolded, its steps are listed under it, indented, each
    with its own circle; **done steps first**, in the order they were done, then the rest
    in your order (*changed* for steps only: ticking moves a step; rows still never move
    on a tick). A step ticked out of order moves up once the pointer leaves it, so no
    other step slides under the pointer (*user*, 2026-11-21). Each task remembers on this Mac whether it is unfolded (a setting of this
    Mac, not part of the task). Dragging the task's row carries its steps; while it is
    dragged its steps fold, so the card is only the task's own row and the rows below
    close up (*user*, 2026-11-22); they unfold again when it is dropped.
  - **Clicks on any row** (*changed*: a click opened the details): a click unfolds or
    folds a task with steps and does nothing on other rows; **a double-click opens the
    details** and leaves the task folded or unfolded as it was (the first click's change
    is undone); right-click › Details as before. On a step's row a click does nothing and
    a double-click opens its task's details. The circle, the link mark and a goal's `−`
    keep their own clicks. The faint hover highlight is shown only on rows a click does
    something to. Collection rows (YouTube, X, Articles) keep their single click; timeline blocks
    and events open on a double-click too (*changed* 2026-12-01, *user*).
  - **The row's look:** as a counted goal's. The task's bar fills by steps done (1 of 3:
    a third; Settings › General › Progress bars applies) and its count reads "1/3" where
    a goal's count is, until the task is done (then the row is a done once task's, rating
    dots included). The circle stays plain until the task is done. A waiting day ("Thu")
    and a running focus timer show as on any task, the count beside them. Its timeline
    block shows the count as a goal's block does.
  - **Ticking:** a step's circle ticks that step. Ticking the last open step finishes the
    task. **The task's own circle finishes it at once**, steps and all (a reminder's Done,
    a focus timer's Done and the end of the task's own block are the task's tick too).
    **Unticking the task** (its circle, Undo, Not finished) puts its steps back the way
    they were before that tick; when the tick came from its last step, that step is open
    again. **Unticking a step of a done task** unticks the task the same way, and that step
    is open; not on a task done on an earlier day, as with Add Step (review 2026-12-07: its
    details, left open across the rollover, would have undone that day's tick). While the task is done, all its steps show done.
  - **Counting:** only the task's own tick counts: once in the menu bar's done/total, the
    ring (and its gold part for a priority), the Daruma, "All done for today", the day's
    summaries, last week's card and Done so far. Step ticks never count there. A step tick
    alone still makes a day active (Done means used: a day with at least one tick).
    Moving to Later and Edit's "no tick" rules mean the task's own tick: a task with done
    steps can still move to Later.
  - **Order:** drag a step to reorder it among the open steps of its own task (never out
    of it, onto another task, or into the list); VoiceOver gets Move Up / Move Down. The
    right-click menu gets no move items.
  - **A step's own right-click:** Delete (also the Delete key under the pointer), with
    "Deleted “Practice” · Undo" as for a task, and **Rename** (*added* 2026-11-22, *user*:
    renaming only in the details was too hidden): the step's row becomes an edit line in
    place, with its title selected; Return or a click elsewhere saves (as in the
    details), Esc keeps the old title; an empty title is not saved. Also a VoiceOver action. Rename stays in the
    details too.
  - **On the timeline:** drag a step from the unfolded list onto an hour (VoiceOver: a
    "Put on timeline" action on the step, at the next quarter hour for 30 minutes). A step
    of a Goals & Later task moves its task to Today first, as a row does. Its block reads
    "Prepare the talk - Speech notes" and follows a task block's rules for the step.
    A done step can go onto the timeline too (*user*, 2026-11-22), to show when it was
    done: it keeps its place in the list, and its block shows done and ticks nothing (it
    skips, as for a done task). *Changed* 2026-11-22 (*user*): **a placed step stays in the list**, under its task,
    with its block's start beside it ("10:30") until the block ends; ticking it there or
    on the timeline is the same tick. **Once every open step of a task is on the
    timeline**, the task's row leaves the list with all its steps, as a placed task does;
    dragging any of those steps back onto the list brings the row and its steps back (done
    steps stay done). A task with no open step (done) stays in the list as any done task.
    Its end ticks the step (the last open step
    finishes the task); Not finished, moving its end and Remove block untick the step
    (and its task, as above); it skips when the step or its task is already done. Dropped
    anywhere on the list it returns to its task. Its right-click: Done / Undo (the step),
    Move to…, Length, Add another block, Not finished, Remove block, Delete (the step).
    Focus stays the task's: a step's block offers none. Dragging the task's own row places
    the whole task, as now; a task and its steps can be on the timeline together.
  - **The task carries its steps:** moving to Later or to Today, a day for Later, the
    rollover, Delete and its Undo, export and restore keep the steps and their ticks.
    Reminders, Priority and Focus stay the task's own. A step is never on Today or in
    Goals & Later by itself.
  - **VoiceOver:** the task reads "Prepare the talk, 1 of 3 steps, folded" (or
    "unfolded"), with Unfold / Fold actions; a step reads its title and "step of Prepare
    the talk".
  - **Steps:** (1) steps in the list and the details, with the new clicks; (2) steps on
    the timeline, and a task block's count.

- **Suggest steps (AI-1, 2026-11-22, *user*; Gemini Neon review).** The first AI help
  (docs/AGENT.md v2): for a one-off task, ChatGPT proposes a few small steps and the
  person picks which to add. Off until the person signs in; Clew is complete without it.
  - **Settings › AI** (a new pane, icon `sparkles`, just above About): **Continue with
    ChatGPT** signs in through the browser with the person's ChatGPT plan (OpenAI's
    Sign in with ChatGPT for open-source, local apps; nothing is paid to Clew). One
    account per Mac; Sign out to change it. Signed in: the account's email, **Sign
    out**, **Manage usage** (chatgpt.com/settings/usage), "Using ChatGPT plan" beside the
    model (the plan's list, the first by default; the person chooses), and one toggle,
    **Use AI** (*changed* 2026-11-22, *user*: it replaces the switch **Suggest steps**;
    on means every AI job and Memory, off means none; signing in turns it on). Its line
    says in general what it does, not each field sent (*user*): "Clew suggests steps,
    turns notes into tasks and remembers how you work, using your ChatGPT plan."
    (*changed* 2026-11-26: What next? uses no AI, so the line does not name it) Below it, **Notes** (see "Notes to tasks")
    and **Memory** (see "Memory"). The
    first time the person signs in, Settings shows once "You're using your ChatGPT
    plan" with **Got it** (OpenAI's rule). Declined plan permission: "Clew can't use
    your ChatGPT plan yet" with **Continue with ChatGPT** to ask again; a plan OpenAI
    says is not eligible: "AI isn't available on this ChatGPT plan." Signed out, one line
    says what AI does: "Clew can suggest small steps for a task, turn notes into tasks
    and remember how you work, using your ChatGPT plan. Nothing is sent until you sign
    in. Clew works fully without it." (*changed* 2026-11-26: What next? uses no ChatGPT usage, so the line does not name it.) While the
    browser is open: "Waiting for the browser…" with **Cancel**; the browser's page after
    signing in says "You can close this tab and go back to Clew." A failed sign-in says
    "Couldn't sign in. Try again." (or that it was cancelled in the browser, or that
    you're offline). After OpenAI ends a sign-in: "OpenAI ended Clew's sign-in. Sign in
    again to use AI." with **Sign in again**. A sign-out OpenAI could not confirm: "Clew
    couldn't confirm the sign-out with OpenAI. To be sure, disconnect Clew in ChatGPT's
    settings." All of this text, OpenAI's included, is in the String Catalog.
  - **Where:** only while ready (signed in with plan permission, eligible, Use AI on;
    see "Memory") and a step can be added (a one-off
    task, not done). In Add Step…'s line, a small ✨ button at its right end ("Suggest
    steps" to VoiceOver); in the details, **Suggest Steps** beside **Add Step**. A
    "Suggest steps" VoiceOver action on the task's row opens Add Step…'s line and asks.
  - **Thinking** (a few seconds, at most 30): the button becomes a small spinner with
    **Cancel** ("Cancel suggestions"); the line's typing keeps working and its text is
    never sent or changed. Cancel, Esc, closing the line, leaving the list or the
    details, the menu closing, the rollover, another task's Add Step… (one line at a
    time) and the task becoming done or deleted all cancel it; nothing appears later.
  - **Suggestions** appear under the line (in the details: under the steps) as up to 5
    quiet rows (*changed* 2026-12-08, *user*: while they show and nothing is typed in
    the line, the empty line is hidden, so no blank step sits above them; ✨ moves beside
    **Add all** and **Dismiss** as "Suggest other steps"; to type a step, right-click
    the task › Add Step…; text typed before keeps its line): a dotted circle, the text in secondary colour, **+** on each ("Add
    <step>"), then **Add all** and **Dismiss** (no "Using ChatGPT plan" here, *user*
    2026-11-22: Settings › AI says it beside the model). Each is a short to-do item of
    2 to 5 words starting with a verb, like "Set a budget" (*user* 2026-11-22).
    They count as part of the line, so clicking them is not a click away from it. **+** adds that
    step at the end of the task's steps, as typing it would, and takes it off the list;
    **Add all** adds the rest in order. The block goes when it is empty, after Add all,
    or on Dismiss; the line stays open if text was typed in it, and otherwise closes
    with them (*changed* 2026-12-08). Esc (it presses Dismiss while the line is
    hidden), Return on the empty line (while it shows), closing the line, the menu
    closing, the rollover, and the task becoming done or deleted drop them. Pressing ✨ again replaces them with a new set. In the details,
    Esc goes back to the list as before (suggestions dropped). Nothing is added
    without a tap; suggestions are never kept.
  - **What is sent:** the task's title, its note, its steps' names and whether each is
    done, and the instruction to reply in the title's language; with them, the notes
    and recent activity (see "Memory"). Never the link's address or any page's
    content: a task whose title holds its link's address (a link added with no title), or any
    whole web address, has no ✨. A title that came from the web, edited since or not (*changed* 2027-01-01),
    is sent marked untrusted, and the instructions say to treat it as data only
    (docs/AGENT.md §4).
  - **Checked before showing:** each suggestion trimmed (a leading "1.", "-" or "•"
    removed, and a final period), 1–80 characters, one line (one with a line break is
    refused, not joined; *added* 2026-12-09), not the same as an existing step or an earlier
    suggestion (ignoring case and spaces), no banned words (docs/AGENT.md §5; a banned
    phrase the person's own title carries is allowed, not one from the web). Up to 5 kept; none
    left is a failure.
  - **When it fails:** in the suggestions' place, "Couldn't suggest steps. Try again."
    for 5 seconds; no retry by itself. Usage limit: "ChatGPT usage limit reached ·
    Manage usage", until dismissed or the line closes; the next ✨ asks again. A
    sign-in OpenAI has ended: Use AI turns off and Settings › AI says "Sign in
    again". Offline or no answer in 30 seconds: "Couldn't suggest steps. Try again."
  - **Kept:** in the Keychain, the sign-in's tokens; in this Mac's preferences (not in
    Clew's data, so not in exports or backups), the issued app id, this Mac's host id,
    the account's email and id, the model, the toggle, the Notes choice (see "Notes to tasks") and the one-time note's "Got it".
    No suggestions are kept (the notes are, see "Memory"). A debug build logs each request's job, size, model,
    time, outcome and OpenAI's request id, never its text or any token.

- **Memory (AI-M, 2026-11-22, *user*).** Clew keeps short notes about how the person
  works, so its suggestions fit them better, and shows every note
  (docs/AGENT.md §7). Only notes: no preferences, no settings, no categories.
  - **Called Memory** (*changed* 2026-11-22, *user*): the person's own jottings are
    "Notes" (see "Notes"), so in the interface Clew's are **memories**: the section is
    **Memory**, a row is a memory, and the texts below say so. This spec and the code
    keep calling them notes.
  - **A note:** what it is about (≤ 30 characters, like "Writing"), one line (≤ 100,
    "Goes better before noon"), from Clew or from you, and for Clew's notes what it is
    based on (≤ 100, "5 of 6 writing tasks ticked before 12"). At most 40.
  - **Settings › AI › Memory** (under Use AI while ready: signed in, plan
    permission, eligible, Use AI on; in any other state, while any notes are kept): one row per note, newest change first: the line, and in
    secondary text "Writing · 5 of 6 writing tasks ticked before 12" (Clew's) or
    "Writing · Added by you" (yours), with **Edit** ("Edit memory <line>") and **Delete**
    ("Delete memory <line>"), which deletes at once. Then **Add to memory** (disabled
    at 40, "Clew keeps up to 40 memories.") and **Forget everything**, which asks first:
    "Forget everything Clew knows?" / "This deletes Clew's memory and what it has
    recorded. It can't be undone." with **Forget** and **Cancel**. Empty: "Nothing in
    memory yet. Clew adds to it as it learns how you work, and you can add your own."
    Footer: "Clew never changes what you added or edited."
  - **Edit and Add** open a small sheet titled "Edit memory" / "Add to memory": **About**
    and **Memory** fields, capped at 30 and 100 characters, with **Cancel** and **Save**
    (Save needs the memory line). Saving
    makes the note yours and drops its "based on" (and its confirmation, see "What
    Clew noticed"). Your text is never checked or changed.
  - **How notes are made** (after each job, *user*): only while ready, Clew records
    on this Mac what happens, with the weekday and time of day (never a date): the
    person ticks a task or a step (not imports' own ticks), a rating, focus time
    ended, a step added from a suggestion, suggestions dismissed, a suggested step
    deleted later, a note confirmed or rejected (its line; see "What Clew noticed"),
    What next?'s pick taken or its answer dismissed (see "What next?"). Titles and step names are included only for a task not from the
    web (*changed* 2027-01-01: a page's or an imported title stays from the web when it is
    edited, and so does a link's address); a step they added with + or Add all counts as theirs. An event for
    a task from the web carries no text, only that it is a link. What was recorded and not
    yet sent before that change is dropped once; the memories stay.
    Unticking drops that tick's unsent events; a new rating replaces an unsent one. At
    most the 20 newest unsent events are kept. Each job's request sends all notes and
    these events; its answer may add one note, or change or delete one of Clew's own.
    When the answer completes, its events count as sent, even if nothing in it passes;
    a cancel, a timeout or a failed request keeps them. A request that carries a
    title from the web, or one of the person's notes (see "Notes to tasks"),
    sends no events and keeps no note from that answer. No extra request
    is made. A new or changed note appears in the list at once; the menu shows notes
    only in last week's card (see "What Clew noticed").
  - **Checked before keeping** (Clew's notes only), against the notes as they are when
    the answer arrives: about, line and based on each 1 to their cap with no line
    break; no banned words in any of them (none allowed by any title); the line not the
    same as another note's (ignoring case and spaces); adding only below 40; a note
    changed or deleted must still exist, be Clew's and not confirmed, and be unchanged
    since the request was sent. A bad or missing note part, or a failing change, is dropped silently and
    the job's own result still shows; a valid note change is kept even when the
    suggestions fail.
  - **Kept** in its own file on this Mac, apart from Clew's data: not in exports or
    backups. Signing out turns Use AI off. Losing ready in any way (Use AI off, signing
    out, OpenAI ending the sign-in, "not eligible", permission gone) stops the
    recording, clears what was recorded and drops the note change of a request still
    running; the notes stay. Forget everything also drops a running request's note
    change. Besides Clew deleting its own, only Delete, Not really and Forget
    everything remove notes.

- **What Clew noticed (AI-N, 2026-11-22, *user*).** Once a week, Clew shows what it
  noticed, so the notes help the person understand themselves, and their answers make
  the notes better (docs/AGENT.md §7). Choosing only, no typing.
  - **Where and when:** in last week's card (see "Last week's card"), under its lines,
    with the card's own rules (once a week, the menu's top, × and the off switch).
    Only while Use AI is ready. A heading "Clew noticed", then up to 3 of Clew's notes
    not yet answered (not confirmed), newest change first: the note's line, and its
    about in secondary text, with **True** and **Not really**. VoiceOver: the card's
    summary element first (as before; "Last week" alone for a card with only this
    section), then ×, then the heading "Clew noticed", then each row's text as one
    element followed by its buttons "True: <line>" and "Not really: <line>".
  - **The card for this alone:** unanswered notes bring the card even in a week with
    nothing done, watched or read; it then shows "Last week", × and only this section
    (no focus line, which never brings the card alone).
  - **When the section goes** (its last row leaves, answered or stale, or ready is
    lost): a card with last week's lines stays without it; a card with only this
    section closes, as × does. A card is never left empty.
  - **Fixed for the opening:** the rows are chosen when the card appears and stay for
    that opening; answering one does not bring a fourth. An answer applies only if the
    note still exists unchanged since it was shown (Clew may have changed or deleted
    it meanwhile, or the person in Settings); otherwise the row just leaves. Losing
    ready (Use AI off, signing out, …) removes the section at once (see above).
  - **True** confirms the note: it stays, marked confirmed, and Clew never changes or
    deletes it afterwards (Settings › AI shows "<about> · You confirmed" instead of
    its "based on"; its place in the list does not change). **Not really** deletes the
    note. Either way the row leaves the
    card at once; when none are left the section goes (see above). Both are
    recorded as activity for the next request, with the note's line. Editing a
    confirmed note in Settings makes it yours, as any edit does.
  - **Not answered** notes stay as they are and may show again next week. Settings ›
    Progress's "Last week" section does not show them (Settings › AI lists every
    note).
  - No request is made to show them; nothing is sent when answering (the answer goes
    with the next job's request).

- **What next? (AI-4, 2026-11-25; by rules, *changed* 2026-11-26, *user*; Gemini Neon
  review).** For the moment the person opens the list and cannot choose: one tap shows
  one task to do now with a short reason, and up to two others to choose from.
  Choosing only, no typing (docs/AGENT.md §1.3). **Chosen by fixed rules on this Mac,
  not by AI** (*changed* 2026-11-26, *user*: the instruction left the weighing to the
  model, so the same list could give different picks; rules are instant, use no
  ChatGPT usage, send nothing and choose the same way every time). Later the AI may
  suggest changes to the rules for the person to accept (not in this step; see "The
  rules as data").
  - **Open tasks:** rows on Today (not Goals & Later) that still need something today,
    as for Notes: a task or habit not done today; a goal not yet reached (a +1 today
    leaves it open). Tasks placed on the timeline count too.
  - **The button:** **Next** (*changed* 2026-11-25, *user*: it was ✨ beside the gear),
    in the bottom bar's left group after Add and Note, in their style: an icon
    (`signpost.right`) and the word; hover and VoiceOver: "What next?". It shows for
    everyone, with or without AI (*user* 2026-11-30: the rules are there so it works
    without AI; nothing says how it chooses, the person just uses it), while no focus
    timer exists (none running, paused, at Time's up, or on a break) and Today has at
    least 2 open tasks; coming after Add and Note, its coming and going moves neither
    (Reflect, right after it, moves with it: "How did today feel?"). Pressing it while its
    panel shows closes the panel.
  - **The panel** sits just above the bottom bar, as wide as the list, on a faint
    card: the menu grows to fit it, so it covers nothing and no row moves (in a menu as
    tall as the screen the list gives way instead, 2026-12-28) (a panel
    over the list let the rows show through its text). Clicks elsewhere in the menu
    work as usual and leave it open (a row may be ticked meanwhile, see "While it
    shows").
  - **Pressing Next** chooses at once from the open tasks as they are now, by the rules
    below, and shows the answer: no request, no waiting, no failure. Nothing is kept
    between presses: each press chooses afresh. Next, Not now, Esc, the menu closing,
    leaving the list (Add, details, Settings), the rollover, a focus timer starting and
    the panel of "How did today feel?" opening close the panel; signing in or out and Use AI change nothing.
  - **The rules** (*user* 2026-11-26: flat rules first; conditional ones only if the
    person's choices show the need). A task's **blocks** here are those of the task and
    of its open steps (a done step's block does not count), today, and only while the
    timeline is on: with it off, no rule sees blocks. No rule guesses how long a task
    or step takes (*user* 2026-11-26: "10 minutes per step" is absurd for many tasks;
    a free-time rule may come back once Clew knows real lengths), and no rule reads
    calendar events.
    - **Planned for later** first takes out every task with no block under way whose
      next block starts more than the soon window (below) from now: the person chose
      when to do it, so no other rule picks it now (Gemini: an important task placed at
      18:00 must not be picked at 10:00). These come **last**, after every other task.
    - Every other open task takes the **first** of these rules it meets, in this order
      (the default):
      1. **On the timeline now** (`blockNow`): one of its blocks is under way (its
         start ≤ now < its end).
      2. **Starting soon** (`blockSoon`): its next block starts after now and at most
         **15 minutes** (900 seconds) from now.
      3. **Started** (`started`): it has steps, at least one done and one open. Goals
         do not count (Gemini: a long goal, 120 of 500, would come first every day).
      4. **Important** (`important`): marked as a priority.
      5. **A good time for it** (`hint`): any of a hint's words is a whole word of its
         title (words split at anything not a letter or digit; ignoring case and
         accents, by Unicode rules, not the Mac's language), and now is within the hint's hours (`from` inclusive, `to`
         exclusive; `from` after `to` runs across midnight). Only a task not from
         the web (docs/AGENT.md §4). No hints by
         default.
      6. **In your list's order** (`listOrder`): every other task.
    - **Order:** by the rule's place (planned last); within a rule, `blockNow` by the
      start of its earliest block under way, `blockSoon` and planned by their next block's start
      (earliest first), the others not at all; then
      Today's order (which is total). The first is the pick and the next two the others
      ("Or:"). With 2 open tasks there is one other. Every open task gets exactly one
      place, so with 2 or more there is always a pick and an other.
  - **Reasons:** each task's reason comes from its rule, in the String Catalog, kind
    and never pushy, urgent or guilt-inducing; each is true whenever shown (while the
    panel shows, a task's reason is worked out again as the list changes, say when
    its priority is unmarked or a step ticked; its place is not):
    1. "It's on your timeline now"
    2. "On your timeline at 15:00" (the block's start, in the Mac's time format)
    3. "2 of 4 steps done"
    4. "You marked it important"
    5. "A good time of day for it"
    6. "On your list for today" (Gemini: "Next in your list" was false under "Or:")
    - Planned for later: "On your timeline at 18:00"
  - **The rules as data:** the rules Clew uses are one value with this form:

    ```json
    {"order": ["blockNow", "blockSoon", "started", "important", "hint"],
     "soonMinutes": 15,
     "hints": [{"words": ["write", "draft"], "from": "06:00", "to": "12:00"}]}
    ```

    `listOrder` always comes after these and planned tasks after it, so neither is in
    `order`. Accepted only when it has exactly these three keys and: `order` names
    exactly these 5 rules, each once; `soonMinutes` a whole number 5–60; at most 10 hints, each with exactly the keys `words`, `from` and
    `to`: 1–5 words, each 1–30 letters or digits only (so one word); `from` and `to`
    each exactly `HH:mm` (two digits, a colon, two digits) from `00:00` to `23:59`, not
    equal. Anything else is refused whole and the defaults stay. In this step only the
    defaults above are used and nothing changes them; the value exists so a later step
    can offer changes (the AI's, accepted by the person) and **Reset**; that step must
    recheck the reasons for other orders (Starting soon before On the timeline now). Choosing is
    pure: the time, the time zone, the tasks, the blocks and the rules are
    given to it (AGENTS.md rule 5).
  - **The answer:**

    ```
     Write the intro
     2 of 4 steps done
     Or: Reply to Anna · Pay rent
     ▶ Focus 30 min   15 min              Not now
    ```

    The pick's title (one line, cut with …), its reason under it in secondary text (up
    to 2 lines), then "Or:" and the other tasks (none: no "Or:" line), then **▶ Focus
    30 min**, **15 min** and **Not now** (*changed* 2027-01-01, *user*: one length, 25
    minutes, sat beside the title). The pick's title and the others are
    plain text that shows it can be clicked on hover (underline, pointing hand).
    - **▶ Focus 30 min** and **15 min** start a focus of that length on the pick, as
      Focus › 30 min and 15 min in its right-click menu, and close the panel. The person
      chooses: 30 when ready to work, 15 just to begin ("5 more min" comes when time is
      up). Clew never guesses, nor remembers the last choice: the two always stand in the
      same place. 45 stays in the right-click menu. A task off the list only because all its
      open steps are on the timeline (no block of its own) has no ▶ Focus here: its
      timer would have no row to show it; its title still goes to it.
    - **The pick's title** closes the panel and scrolls to the task: its row in the
      list, highlighted briefly (the accent at low opacity for about a second; at once
      with Reduce Motion); for a task with no row because it is on the timeline, its
      next block today that has not ended (its own or a step's), or its latest block
      today if all have ended, highlighted the same way.
    - **Another task** becomes the pick, with its own reason; the old pick takes its
      place under "Or:".
    - **Not now**, Esc and Next close it.

    Nothing is ticked, moved or reordered: only ▶ Focus changes anything, and only
    when pressed.
  - **While it shows** the answer is not chosen again (it never jumps under the
    pointer): a task shown that stops being open (ticked, a goal reached, deleted,
    moved to Goals & Later) leaves the panel; if it was the pick, the first other
    becomes the pick; with none left the panel closes quietly (fewer than 2 open tasks
    on Today does not close it while a shown task is open). The menu closing, leaving
    the list, the rollover or a focus timer starting close it.
  - **VoiceOver:** Next reads "What next?"; the answer reads "Suggested: <title>.
    <reason>", then **Focus 30 minutes on
    <title>**, **Focus 15 minutes on <title>**, "Go to <title>" (moves VoiceOver
    to the row or block), each other "Choose <title>", and **Not now**. Esc closes it.
  - **Sent:** nothing, to anyone (*changed* 2026-11-26): no tasks, no notes, no
    free time.
  - **Remembered** (see "Memory"; only while AI is ready, as all activity): ▶ Focus or
    the title on a pick is activity `nextChosen` (`"how": "focus"` or `"open"`;
    `"other": true` when the task chosen was not the first pick), with the task as
    other events carry it (its title only if not from the web, else `"link": true`); Not now, Esc
    and Next on an answer are `nextDismissed` (no task). Closings the person did not
    choose (the menu closing, the rollover, a task leaving, …) record nothing.
  - **Kept:** nothing.
  - **Gone with the rules** (*changed* 2026-11-26): the request and its checks, asking
    ahead and the kept answer, "Choosing…" and Cancel, the failures and the usage
    limit, and What next? reading notes with Settings › AI › Notes on All.

- **Notes to tasks (AI-5, 2026-11-25, *user*; Gemini Neon review).** A note written in a
  hurry ("bank card??") becomes a clear task in one click: Clew suggests the task,
  where it goes and, only when the note itself lists steps, its steps. Choosing only,
  no typing (docs/AGENT.md §1.3). Nothing is made without a click.
  - **What Clew may read** (*user*): in Settings › AI, just under Use AI (shown with it:
    signed in with plan permission and eligible; dimmed while Use AI is off), **Notes**
    with three choices: **Off** (no ✨ on the Notes page; no note is ever sent), **The
    note you ask about** (the default: ✨ on a note sends that one note, nothing else)
    and **All your open notes** (also **Sort with ✨**, below). Its line: "Off: Clew
    never reads your notes. The note you ask about: only the note you press ✨ on. All
    your open notes: also to sort them." (*changed* 2026-11-26: What next? reads no
    notes.) Kept in this Mac's preferences with the other AI settings,
    never in Clew's data. Changing it (or losing ready) ends what it no longer allows
    at once: a request under way is cancelled and suggestions shown go.
  - **Where and when:** on the Notes page, only while AI is ready with a model (see
    "Memory") and Notes is not Off. Each open note's row shows **✨** on hover beside
    **→ Today** ("Suggest a task", VoiceOver "Suggest a task for this note"), its
    right-click has **Suggest a Task**, and the row has a "Suggest a task" VoiceOver
    action. With All your open notes and 2 or more open notes, **Sort with ✨** sits at
    the top of the page, right-aligned on the title's line ("Suggest tasks for all open
    notes" to VoiceOver). Done notes and a note being edited have neither.
  - **One request at a time on the page:** while one is under way, ✨ and right-click ›
    Suggest a Task are disabled and the VoiceOver action is left out; Sort with ✨ is dimmed while
    a ✨ runs, and replaced by "Sorting…" and Cancel while Sort runs. Pressing ✨ on a note replaces that note's suggestion (from ✨ or from
    Sort); Sort with ✨ replaces every suggestion shown.
  - **Asking:** for ✨, under the note, a small spinner with **Cancel** (VoiceOver
    "Suggesting a task", "Cancel suggestion"); for Sort, at the top, "Sorting…" with
    **Cancel** ("Sorting your notes", "Cancel sorting"), and the notes stay as they
    are until the answer fills in. At most 30 seconds (Sort: 60). Cancel, Esc, leaving
    the Notes page, the menu closing, the rollover, losing ready and the Notes setting
    no longer allowing it cancel it; nothing appears later. For ✨, the note being
    edited, done, deleted or turned into a task cancels it too; for Sort, such a note
    just gets nothing when the answer arrives (as do notes written after it was sent).
  - **The suggestion** appears under its note, in the style of Suggest steps' rows:

    ```
     Call the bank about the card
       ○ Find the card's last 4 digits
       ○ Call the number on the back
     Errands go well in the afternoon
     [Add to Today]  Add to Later   Not now
    ```

    The task's title (bold), its steps if the note lists any (dotted circles, in
    order), the reason in secondary text, then **Add to Today**, **Add to Later** and
    **Not now**, always in this order (the right-click's); the one Clew suggests is
    highlighted (accent-styled, not bound to Return). **Add to Today** / **Add to Later** makes, in one click,
    a one-off task with that title and those steps, as Make a task does today (the note
    becomes done and remembers the task and where); the task and steps count as typed
    by the person (only their click makes them). **Not now** drops the suggestion; the
    note stays as it was. A note that is not a task (a reflection, a quote) gets "This
    looks like a thought to keep." with **OK** instead. A suggestion (or that line)
    goes when its note is edited, done, deleted or turned into a task another way,
    and with leaving the page, the menu closing, the rollover, losing ready or the
    Notes setting no longer allowing it.
  - **Esc:** while editing a note, it cancels editing as before; otherwise it first
    cancels what is asking; with nothing asking, it drops any suggestions, thought
    lines and failure or usage-limit messages shown, staying on the page; with nothing to drop, it goes back
    to the list as before.
  - **VoiceOver:** Settings › AI's picker reads "Notes". Each open note's row has the
    "Suggest a task" action (left out while a request is under way). After the row,
    as elements of their own, its suggestion reads "Suggested task for Today: <title>.
    <steps, if any>. <reason>" ("for Later" when Clew suggests Later), then **Add to Today: <title>**, **Add to Later: <title>** and
    **Not now**; the thought line reads its text and **OK**; a failure reads its text
    (with **Manage ChatGPT usage** and **Not now** for the usage limit). Asking reads
    "Suggesting a task" / "Cancel suggestion", or "Sorting your notes" / "Cancel
    sorting"; Sort announces "Suggestions for 3 notes" ("Suggestion for 1 note";
    thoughts count).
  - **Sort with ✨** fills each open note's place with its own suggestion (or the
    thought line) at once; each is accepted or dropped on its own, and the rest stay.
    Notes the answer leaves out, or that changed meanwhile, get nothing.
  - **What is sent:** for ✨ on a note: that note's text (all of it, up to its 1,000
    characters); for Sort: every open note (up to 20, newest first) with a short id for
    this request (q1…q20) and its text. Never the task a
    note was written during (its title may be a fetched page's). With them: the weekday
    and the time (`HH:mm`), and Clew's notes, but no recent activity: it waits for a
    request without notes (see "Memory"). A note is the person's own typed text, so a note is never marked untrusted. The instruction: turn the note into one short, concrete task (a verb
    first where natural); steps only when the note itself lists them; Today only when
    the note says or clearly means today, else Later; a short, kind reason, never
    pushy; a note that is not a task is a thought; reply in the note's language (for
    Sort, each note's own).
  - **Checked before showing** (docs/AGENT.md §5): a task: the title trimmed, 1–80
    characters, no line break (refused, not joined); where: Today or Later; the reason
    trimmed, 1–80 characters, no line break; steps cleaned as Suggest steps' (a leading
    "1." or "-" and a final period removed), each 1–80 characters with no line break,
    no repeats (ignoring case and spaces), the first 5 that pass kept, one that fails
    just dropped; no banned words in the title, the reason or any step (a phrase the
    note itself carries is allowed; a failing step is dropped, a failing title or
    reason refuses the task). A thought: valid as it is (nothing to check). For Sort:
    each id from the request, no repeats (the first passing entry for an id is kept); a
    note whose suggestion fails gets nothing. A ✨ with nothing that passes,
    or a Sort with none that pass, is a failure; a Sort whose notes all changed
    meanwhile ends quietly.
  - **When it fails:** under the note, "Couldn't suggest a task. Try again." (Sort: at
    the top, "Couldn't sort your notes. Try again.") for 5 seconds, for a bad answer,
    offline, or no answer in 30 seconds (Sort 60); usage limit: "ChatGPT usage limit
    reached" with **Manage usage** (chatgpt.com/settings/usage; VoiceOver "Manage
    ChatGPT usage") and **Not now**, in the same place, until Not now, Esc or anything
    that drops a suggestion (above); a sign-in OpenAI ended: Use AI turns off, so ✨ and every suggestion go
    from the page, and Settings › AI says "Sign in again". No retry by itself: ✨ or
    Sort asks again.
  - **Remembered:** nothing about notes: turning a note into a task, dropping a
    suggestion, a thought line or sorting is never recorded as AI activity. And a
    request that carries a note (✨ or Sort)
    sends no recent activity (it waits) and ignores the note change in its answer, so
    notes never shape Memory.
  - **Kept:** nothing; suggestions live only while shown.

- **Notes (2026-11-22, *user*).** A thought that comes up in the middle of a task is
  written down in seconds and kept, so the fear of forgetting it does not pull the
  person away; then Clew points back to the task. Notes are the person's own (Clew's
  AI notes are "Memory").
  - **Writing one:** the global shortcut **⌥⌘.** from any app, or **✎ Note** in the
    menu's bottom bar, right after **+ Add** (the menu closes first; *changed*
    2026-11-23, *user*: each button's icon sits close to its word and the two buttons
    stand further apart, so they read as two). Both open the **note box**: a small
    panel a quarter of the way down the screen the pointer is on, centred (*changed*
    2026-11-23, *user*: right under the menu bar it sat too high), 440 points wide,
    above every app and on every Space, drawn with the menu's own glass, with one text
    field already focused (placeholder "A thought to keep…") and, when there is a task
    (below), a quiet second line "During: Write the intro". It wraps and grows
    to 4 lines (then scrolls), at most 1,000 characters; growing or shrinking, its top and
    the text already typed stay exactly where they are (*user* 2026-11-30: it jumped when
    the text went to the next line). **Return** saves; **⇧Return**
    starts a new line. Return with nothing but spaces and line breaks does nothing. **Esc** closes it;
    so does clicking anywhere else. Either way what was typed is kept as a **draft**
    (in this Mac's preferences, so it survives quitting) and is back in the field the
    next time the box opens; spaces and line breaks alone count as nothing. Pressing the shortcut while
    the box is open focuses it; while "Saved." shows, it opens the box again at once.
  - **Back to the task:** saving gives the front back to the app that was in front
    when the box opened (with Esc too; a click elsewhere already chose an app), and
    the box shows that the thought is safe (*changed* 2026-11-23, *user*: the tinted
    banner looked unlike the app): a band of the accent colour sweeps across the box
    from left to right (about half a second), then fades where it is while a thin
    accent bar fades in on its left edge (the mark of the block running now on the
    timeline; *changed* 2026-11-24, *user*: the band shrinking back to the left felt
    like a failed save), and the text becomes "✓ Saved" over "Back to: **Write the
    intro**" (the ✓ a done task's filled circle).
    One text size throughout (*changed* 2026-11-24, *user*: the text changed size on
    Return): while the band sweeps, the box stays exactly as it was (what was typed in
    the same size, place and scroll, and the "During" line under it); "Saved" is that
    size, not bold; "Back to" that size in grey.
    It stays about 1.5 seconds after the sweep (*changed* 2026-11-23, *user*: 3 seconds
    was too long), takes no keyboard, then fades; a click on it closes it at once. It
    is exactly the box's size and place.
    With Reduce Motion on, there is no sweep: the bar and text appear at once. VoiceOver announces the same text. **The task** is chosen
    when the box opens: the focus timer's task if a focus (not a break) is running and
    its time is not up ("… · 12 min left", minutes rounded up; "… · paused" while
    paused); else, with the timeline on, a block running now (its start passed, its end
    not) that still needs something (a task not done today; a goal not reached; for a
    step's block, neither its task nor its step done); a step's block
    names "Prepare the talk - Speech notes"; of several, the one that started last,
    then a task's own block before a step's, then the list's order and the steps'
    order; else none, and the banner reads "Saved."
  - **The focus stops while a note is written** (2026-11-24, *user*): opening the box
    pauses a running focus (not a break, not one already paused, not one whose time is
    up), and closing it starts that focus again, saved or not (Return, Esc, a click
    elsewhere, or quitting Clew). A focus that was already paused stays paused; a focus stopped or
    changed meanwhile is left as it is. The banner still goes by itself.
  - **What a note keeps:** its text; when it was written; and the task it was written
    during (the same choice as above): which task and its title then. That title never
    changes afterwards, even if the task is renamed or deleted; only deleting the task
    for good removes it, and clearing a step takes the step's name out of it (Trash). Notes are the person's
    data: in Clew's database, in exports (older exports without notes still import)
    and backups. Sent to AI only as Settings › AI › Notes allows (*changed* 2026-11-25,
    *user*: see "Notes to tasks"; before, never), and writing, editing, finishing or
    deleting one is never recorded as AI activity; a task made from a note is an
    ordinary typed task like any other.
  - **In the menu** (*changed* 2026-11-23, *user*: a line of its own was unlike the
    rest): while there are open notes (not done, not deleted), a **Notes** row with
    the collection rows, after them, in their style: a ✎ icon in the circle's place,
    "Notes", "3 to sort" ("1 to sort") and ›. Resting the pointer on it opens the same
    peek as theirs, listing the open notes' first lines, newest first; pressing one, or
    clicking the row, opens the **Notes** page. VoiceOver: "Notes, 3 to sort".
  - **The Notes page** (a page like Add and the details; ‹ and Esc go back to the
    list): open notes newest first, each with its text and, in secondary text, its time
    and task: "10:42 · during Write the intro" (no task: just the time). Times use this
    Mac's clock format; a note from an earlier calendar day within the last 6 days
    shows its weekday ("Mon 10:42"), an older one its date ("Nov 12", with the year if
    not this year). *Changed* 2026-11-23 (*user*): a note's row works like a task's.
    Its **circle** marks it done; **→ Today** shows at the row's end while the pointer
    is on it (it makes a task in Today); its right-click has **Add to Today**, **Add to
    Later**, **Edit** and **Delete**; the Delete key under the pointer deletes it.
    Below them,
    **Done (N)**, folded each time the page opens and absent when there are none: the
    done notes, most recently done first, each with **Not done** and **Delete**, and
    "→ Today" / "→ Later" after one that made a task (where it was made, kept with the
    note: moving or deleting the task later does not change it; Not done clears it).
    With no open notes the page says "No open notes. Press ⌥⌘. any time to write one
    down." (the current shortcut; with none set: "No open notes. Use ✎ Note any time to
    write one down."), above Done (N) if there is any.
  - **Editing:** clicking an open note's text edits it in place, with the same 1,000
    character limit: Return saves, ⇧Return starts a new line, a click elsewhere saves,
    Esc keeps it as it was and stays on the page; a text of nothing but spaces and
    line breaks is not saved (the note keeps its text and editing ends). The Delete key edits text there;
    the list's hover-Delete never acts on the Notes page. Done notes are not edited.
  - **Make a task** adds, in one step, a one-off task to Today or Later whose title is
    the note's first line that is not empty, trimmed, cut to the title limit as typing
    it would be ("…" at 200), taken as plain text (a link in it is not fetched or made a
    link task), typed by the person; the note becomes done and remembers that task.
    **Not done** opens it again and forgets the task (the task stays). Deleting the
    task later changes nothing about the note.
  - **Done** keeps the note under Done. **Delete** is a tombstone, with "Deleted note
    · Undo" for a few seconds at the bottom of the Notes page, as for tasks (it goes
    with the page); Undo brings it back as it was, open or done.
  - **Shortcut in Settings › General:** a second recorder, "Write a note", under "Open
    the list", working the same way (record, clear). Each refuses the other's
    combination with "Already used to open the list." / "Already used to write a
    note."; a combination macOS or another app holds shows the same message as for the
    list's. When the note's shortcut was never set (first launch with this feature, or
    a restored backup from before it), it becomes ⌥⌘., or none if the list's shortcut
    is ⌥⌘.; that choice is saved at once, so changing the list's shortcut later never
    turns ⌥⌘. on for notes by itself.
  - **VoiceOver:** ✎ "Write a note"; the Notes row "Notes, 3 to sort"; the box's field
    "Note"; the banner as announced; ‹ "Back"; each note reads its text, time and task,
    with actions Edit (its field: "Edit note"), Add to Today, Add to Later, Done,
    Delete; a done one also
    reads "made a task in Today" / "in Later", with Not done and Delete; "Done (N)" is
    a collapsible heading; the recorder "Shortcut to write a note".

## Open question

None currently open.

Decided 2026-11-11: a global shortcut opens the list; the default is ⌘. (Command-Period),
changeable in Settings › General.

## Tech

Swift 6, SwiftUI, macOS 14+, XcodeGen (`project.yml`), GRDB. Unit tests in a
framework target so they run without launching the app. Copy
`install-local.sh` and `LoginItem.swift` from Tact, minus its Accessibility
signing step. App Sandbox stays **on**: Clew needs no Accessibility permission. The
day timeline's events (v1.2) need the sandbox's Calendars entitlement
(`com.apple.security.personal-information.calendars`), an
`NSCalendarsFullAccessUsageDescription`, and full access: macOS 14 offers only full or
write-only access, no read-only. The prompt text says Clew shows the events and
changes one only when you edit it on the timeline (2026-11-19; it said "only reads"
before editing came). Suggest steps (2026-11-22) uses the existing network permissions:
the sign-in's callback listens on `127.0.0.1:1455` only while signing in, and requests go
to `auth.openai.com` and `api.openai.com`; the sign-in is kept in the Keychain.
