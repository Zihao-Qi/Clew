# Clew Architecture

Status: **proposal**, 2026-11-08. Companion to [SPEC.md](../SPEC.md). Decisions
marked **ADR-n** are recorded at the end with their alternatives.

## 1. What the architecture must survive

v1 is small: one menu bar list on one Mac. The plans around it are not, and
each one hardens into a constraint that is expensive to retrofit:

| Planned later | What it forces now |
|---|---|
| Public release, possibly the App Store | App Sandbox **on from day one**; no Accessibility; no spawning user binaries |
| Browser extension (YouTube Watch Later + watch %, X bookmarks) | Idempotent import keyed by external ID; a local API with auth |
| Opt-in AI coach (AGENT.md) | One command layer every client goes through; attribution of who changed what; agent kept out of user data |
| Daruma goals, levels, badges | History kept as facts, so rewards are derived and stable |
| Dayflow connection | A change feed that sync can resume from |
| iPhone + iCloud sync | UUID identity, tombstones, and an explicit merge policy per field |
| Obsidian / Markdown export | Read models separate from storage |

The guiding rule: **build only v1's features, but put v1's seams where these
plans will need them.** Every port below exists in v1; most have exactly one
implementation until their phase arrives.

## 2. Shape

```
            ┌──────────── Clew.app (single process, sandboxed) ─────────────┐
            │                                                               │
 user ────▶ │  MenuBar UI ─┐                                                │
            │  Notifications ─┤                                             │
            │  Settings ───┤      ┌────────────┐     ┌──────────────┐       │
            │              ├────▶ │ ClewCore   │ ──▶ │ ClewStore    │──▶ SQLite (WAL)
            │  Gateway ────┘      │ commands + │     │ GRDB, migr., │    + rolling backups
            │  (127.0.0.1, v1.1)  │ queries    │     │ change feed  │       │
            │       ▲             └─────┬──────┘     └──────────────┘       │
            │       │                   │ uses                              │
            │       │             ┌─────▼──────┐                            │
            │       │             │ ClewDomain │  pure Swift: no I/O,       │
            │       │             │ rules      │  no clock, no UIKit/AppKit │
            │       │             └────────────┘                            │
            └───────┼───────────────────────────────────────────────────────┘
                    │ HTTP + bearer token (localhost only)
     ┌──────────────┼───────────────────┬─────────────────────┐
 Chrome extension   clew-mcp (stdio)    Dayflow connector     CLI / scripts
 (YouTube, X)       ◀── Pi / Claude     (outbound, v2)
```

**One process owns the database. Everything else is a client of ClewCore**,
whether it is a button click, a notification action, the extension, or the AI
agent. That gives exactly one place where rules are enforced, one transaction
boundary, and one change feed. (ADR-1)

## 3. Modules

A Swift package with library targets and a thin app target. SwiftPM target
dependencies make the layering a **compile error** rather than a lint rule:

| Target | Depends on | Holds |
|---|---|---|
| `ClewDomain` | Foundation only | Entities, `LocalDay`, schedule evaluation, progress, achievement rules. Pure functions; `Clock` and `Calendar` are injected. |
| `ClewCore` | Domain | Use cases (commands + queries), validation, attribution, the `ClewStore` *protocol*, the `Notifier` *protocol*. |
| `ClewStore` | Core, GRDB | GRDB implementation: schema, migrations, change feed, backups, observation. |
| `ClewGateway` (v1.1) | Core | Local HTTP API `/v1`, pairing and auth, the loopback listener (Network). Apple platforms only (CryptoKit). |
| `ClewAI` (AI-1) | Foundation only | Model providers: the ChatGPT plan's sign-in rules, tokens and refresh, the streamed Responses request and its errors, over an injected transport (docs/AGENT.md §2–3). |
| `ClewAgent` (AI-1) | Domain, ClewAI | Jobs (Suggest steps), their input snapshots and Swift validation of every answer; never the store (AGENTS.md rule 7). |
| `ClewApp` (app target) | all | SwiftUI `MenuBarExtra`, notifications adapter, settings, composition root. |
| `clew-mcp` (v1.2, executable) | none of the above | Thin stdio MCP server that calls the Gateway. |

An iPhone app later reuses Domain, Core and Store unchanged; only the UI target is new.

## 4. Data model

### 4.1 Definitions vs facts (ADR-2)

The core split: **what you intend** is mutable; **what happened** is append-only.

- **Definitions** (edited freely, soft-deleted): `Item`, `Reminder`, `Settings`,
  `TimeBlock` (v1.2), `Step` (2026-11-21), `QuickNote` (2026-11-22, SPEC "Notes").
  Delete for good (2026-12-26) clears a tombstone's words and keeps the row: §7 "Erasing".
- **Facts** (inserted, never updated in substance; corrected by voiding):
  `CheckIn`, `Plan`, `GoalRound`, `LaterReview` (`Award` is derived, not stored: §9),
  `StepTick` (2026-11-21). (`WatchProgress` is
  latest-state; see §4.2. `DayRecord`, 2026-12-07, is a snapshot of a day's list: see
  "Days" in §6. `DayReflection`, 2026-12-13, is the day's own answer to "How did today
  feel?": one mutable row per day, last writer wins, see §8 and SPEC. `DayDiary`,
  2026-12-15, is that day's few words, the same way: its own row per day, in ClewCore
  so the AI's targets cannot see it.)

Everything the UI shows (today's list, the `4/6`, progress bars, levels, recaps)
is **derived** from definitions + facts by pure Domain functions. This is not
full event sourcing: definitions are ordinary rows. It is the smallest split that
makes history trustworthy, rewards stable, and sync rules small and explicit (§8).

### 4.2 Entities

```
Item            id (UUID), kind, title, titleOrigin: typed | fetched, fromWeb: no | page | address, url?, note?, parentId?,
                schedule (JSON value type), progress (JSON value type),
                state: active | later | paused | archived,
                plannedDay?, sortKey, source, externalRef?, slot? (v1.2), priority (2026-11-19),
                createdAt, updatedAt, deletedAt?
CheckIn         id, itemId, localDay, at (UTC), timeZoneId, amount (default 1),
                rating? (1–3), ratedAt?, source, voidedAt?, voidReason?
Plan            id, itemId, localDay, at, source, todaySortKey? (2026-11-15), voidedAt?   ← "moved to Today", kept as history
GoalRound       id, itemId, startedAt, localDay, target, source, voidedAt?   ← "next round" of a goal
LaterReview     id, itemId, decision: keep | letGo, at, localDay, source, voidedAt?   ← "still want this?"
Reminder        id, itemId, time (hour, minute; local), day? (one-day: 2026-11-15), enabled, updatedAt, deletedAt?
                ← at most one live reminder per item; it fires on days the item is in
                  Today or Goals & Later and not done (2026-11-15)
Settings        key (PK), value (JSON), updatedAt
— later phases —
WatchProgress   itemId (PK), fraction (0–1), observedAt, source   (v1.1) ← latest only, YouTube watch %
FocusSession    id, itemId, localDay, at, minutes (1–720), kind: timer | manual, voidedAt?   (v1.2) ← a fact
TimeBlock       id, itemId, localDay, start, minutes, placedAt, updatedAt, decidedAt?, tickId?,
                coverId?, removedAt?, stepId?, stepTickId?   (v1.2; steps 2026-11-21) ← a definition: the day
                  timeline (§6); a step's block keeps its step (trigger)
Step            id, taskId, title, sortKey, createdAt, updatedAt, deletedAt?   (2026-11-21) ← a definition:
                  a step of a once task or link; keeps its task (trigger)
StepTick        id, stepId, taskId, localDay, at, source, finishedCheckInId?, voidedAt?   (2026-11-21) ← a fact
QuickNote       id, text, createdAt, duringItemId?, duringTitle?, doneAt?, taskId?, madeTo: today | later?,
                updatedAt, deletedAt?
                  (2026-11-22) ← a definition: the person's own note (SPEC "Notes"); text, done and
                  task are mutable (latest updatedAt wins), Delete is a tombstone; exported and backed up;
                  during* are fixed (a trigger), but for Delete for good (§7 "Erasing")
DayRecord       localDay (PK), itemIds (JSON, Today's order), priorityIds (JSON), updatedAt
                  (2026-12-07) ← a snapshot, not a fact: what `done/total` counted on that day
                  (SPEC "Days"); written only while its day is today, frozen after
ChangeLog       seq (monotonic), entity, entityId, op, at, source  (v1.1) ← for Gateway "changes since" and sync
DayReflection   localDay (PK), level (1–5)?, bestItemId?, updatedAt
                  (2026-12-13) ← SPEC "How did today feel?": written only while its day is today
DayDiary        localDay (PK), text (≤ 1,000 UTF-16 units, Core's rule), updatedAt
                  (2026-12-15) ← SPEC "A few words": today only, as DayReflection; never
                  deleted (emptied: text ""); never read by the AI (lint `diary`)
Award           (v1.3 plan; not stored, 2026-12-10: Daruma are derived, see §9)
```

- `kind` is `once | habit | goal | link`. SPEC's "Once / Repeating / Counted goal"
  map to `once | habit | goal`; `link` is a saved link (Later pile items).
  *Later pile* = items in state `later` (shown as Goals & Later since 2026-11-15).
  "Pick for today" set `plannedDay` **and** recorded a `Plan` fact; since 2026-11-15
  moving to Today records only the `Plan` (see "Today and Goals & Later").
  A Later task **waiting for its day** (SPEC "A day for Later", 2026-11-17) has a
  live `Plan` for a future day, recorded when the day was set, with `todaySortKey`
  nil; on that day it is moved to Today like any plan. Core's `settlePlans()` (run
  with `settleBlocks()` on refresh) gives each of today's nil-key plans of a Later
  item a key at Today's end (void + insert, in `at` order). Until
  its day, its every-day reminder is quiet (a live plan after the evaluated day);
  NotificationPlanner passes each day's plans for the days ahead. History lists
  plans with `localDay <= today`, dated by `localDay`, skipping plans voided before
  their day began.
- **"Finished" is derived, not stored:** a goal is reached when
  `sum(amount of non-voided CheckIns since the current round started) >= target`;
  a once-item when it has a non-voided CheckIn. Undoing the last tick therefore
  un-finishes it, with no stored state to repair.
- **Goal rounds:** round 1 starts at creation and has no row. "Next round" inserts a
  `GoalRound`; the current round is the latest non-voided one, and check-ins before
  its `startedAt` belong to earlier rounds. Lifetime totals still count every
  check-in. A reached goal accepts no `+1` until a next round or a higher target.
- **`titleOrigin`:** `fetched` while the title is as the web page gave it, so a rescan may
  replace it; editing the title makes it `typed`.
- **`fromWeb`** (v20, 2027-01-01): whether the words came from the web, for the agent (AGENT
  §4): a page's title, or the link's address. Set at creation, raised by a later title
  that holds the address, never lowered (a trigger refuses it).
- **Composite progress:** `progress` is `.none`, `.counter(target)` (ML course
  10/30), or `.children` (**v1.1**, for imports: the "Watch later" row = done
  children / all children). A YouTube playlist imported as a course becomes a
  parent with 30 children, with no new concepts.
- `source` is `user | notification | extension.youtube | extension.x | dayflow |
  import | timeline | addedLater` (a time block's own tick, v1.2; a habit or goal's
  tick for an earlier day, added later, SPEC 2026-12-02). Every write is attributed. **`agent` is never a source of user data**
  (ADR-4); agent writes exist only in `AgentOutput`.
- `(source, externalRef)` is unique, so imports are **idempotent upserts**:
  re-scanning Watch Later never duplicates.
- Undo is `voidedAt` on the fact, never `DELETE`.
- **Fields mutated after insert are named, with their merge policy** (see §8):
  `rating` (last writer wins by `ratedAt`), and `voidedAt`/`voidReason`
  (monotonic: once voided, stays voided). `DayReflection`'s `level` and `bestItemId`
  are not a fact's: its row is the day's latest answer (§8); `DayDiary`'s `text` the
  same, the day's latest words.
- **Steps in a task (SPEC 2026-11-21).** Steps live in their own tables, not as child
  items, so nothing that lists, counts or notifies about items ever sees one; step ticks
  are not `CheckIn`s, so done/total, the ring, summaries, last week's card and Done so far
  count only the task's own tick. What a task's steps show is derived
  (`TaskSteps.make`): while the task has a live check-in every step shows done; otherwise
  a step is done when it has a live tick that stands. A tick made by the last open step
  also makes the task's check-in in the same write and records it as
  `finishedCheckInId`; it stands only while that check-in does. So unticking the task,
  by any path (the circle, Undo, a block's Not finished), puts the steps back as they
  were with nothing to repair, and that step is open again. Unticking a step of a done
  task voids the task's live check-ins and that step's ticks. Active days include
  standing step ticks. Which tasks are unfolded is a per-Mac `UserDefaults` value, not
  part of the task (it would bump `updatedAt` and lose to other devices' edits, §8).
  **A step's block** (schema v15) is a `TimeBlock` with `stepId`; `itemId` is its task,
  which stays in the list (`TimelineDay.placedItems` leaves it out; `placedSteps` holds
  the steps that leave their task's list). Its end ticks the step through the same
  in-write tick as a step's circle (`source = timeline`; the last open step also makes
  the task's check-in) and records `stepTickId`; it skips when the step or task is done.
  Not finished, a move and Remove block untick the step (and the task, if done) only while
  that tick stands; a step ticked by hand is never touched. A deleted step's blocks go.
  Edit's open block and a task row's drop never pick a step's block.
- **Watch progress is latest-state, not a fact stream.** It arrives with each
  Watch Later scan (`ExternalEntry.progress`, 0–1, rounded to 0.01; out of range is
  ignored, the video still imported). `WatchProgress` keeps one row per item, the
  newest `observedAt` wins, and an unchanged reading writes nothing, so re-scans
  never bloat the database. Progress itself never creates a `CheckIn` (*changed from
  the plan*, user decision 2026-11-09: progress is shown, not acted on); the only
  automatic tick is the one a video gets when it leaves Watch Later (*changed*
  2026-11-10, "removed means finished", see Import rules), whatever its progress. A video the user deleted gets no progress. It is named
  `WatchProgress`, not `ItemProgress`, to keep it apart from `Item.progress`.

### 4.3 Time (ADR-3)

Dayflow's hardest bugs were day-boundary bugs. So the day is a **stored value
type, not something recomputed from timestamps later:**

- `LocalDay` = (year, month, day). It is computed **once**, when the fact is created, from
  the injected clock, the current time zone and the **day rollover hour**. It is stored
  on the fact together with `timeZoneId`.
- **Day rollover hour**: a setting, default **04:00** (decided 2026-11-08). Ticking
  something at 1 a.m. counts for the day you were still living in. Changing the
  setting affects only new facts; stored `LocalDay`s are never rewritten.
- Weeks start Monday (SPEC decision), using a **pinned ISO-8601 calendar** in Domain,
  never `Calendar.current`. In an en_US locale `Calendar.current` starts weeks on
  Sunday, which would silently move Sunday into the next week. "N× per week" is
  evaluated over the `LocalDay`s of facts, never over UTC ranges.
- `LocalDay(of: instant)` = the calendar date of `instant − rolloverHour`, computed
  with calendar arithmetic in the stored zone, so DST days stay correct.
- **Reminder times earlier than the rollover hour belong to the previous day.** A
  01:00 reminder on Monday's item fires at Tuesday 01:00 on the wall clock.
- Domain never calls `Date()`. Tests pin clock, zone, locale and DST transitions.

### 4.4 Schedules are values, evaluation is pure

```swift
enum Schedule: Codable { case daily, weekdays(Set<Weekday>),
                         timesPerWeek(Int), unscheduled }
func dueState(item: Item, on day: LocalDay, facts: [CheckIn]) -> DueState
//   .due, .doneToday, .satisfiedThisWeek, .notDue
```

The day an item is meant for lives in **one** place, `Item.plannedDay`. There is no
`.once(day)` schedule case, which would duplicate it.

**Today's list, precisely:**
- *once / link* with `plannedDay <= today` and no non-voided CheckIn → `.due`.
  "Quietly moves to tomorrow" is this rule; no background job rewrites anything.
- *habit* `daily` / `weekdays` → `.due` on matching days, `.doneToday` once ticked.
- *habit* `timesPerWeek(n)` → `.due` until it has check-ins on n distinct days this
  ISO week; then `.satisfiedThisWeek`. A week where n is no longer reachable still
  shows it as `.due`: doing one is fine, and "behind" is never shown.
- **Hidden from Today:** `.satisfiedThisWeek` items, unless ticked today.
- Items ticked today **stay visible until rollover**, so the rating row and undo
  work, and finishing a goal never makes it vanish under the pointer.
- The `done/total` title counts exactly the visible items.

Adding a schedule kind later (every N days, monthly) means one enum case plus a
property test. It needs no schema migration, because the schedule is stored as
versioned JSON.

## 5. Command layer (ClewCore)

Every mutation is a named command with input validation, one transaction, a
ChangeLog entry, and an attributed `source`:

`AddItem`, `EditItem`, `CheckIn`, `VoidCheckIn`, `Rate`, `PlanForToday`,
`MoveToLater`, `StartNextRound`, `DeleteItem` (tombstone), `ArchiveItem`,
`SetReminder`, `Export`; later
`ImportExternal(batch)` (also carries watch progress, v1.1), `Reflect` (v1.2).

Queries are read models: `Today`, `Later(filter)`, `History(range)`,
`Goal(id)`, `Recap(range)`.

- **Idempotency:** commands accept an optional client `requestId`. A retried
  extension or agent call is a no-op. (Dayflow's `MutationReceipt` pattern, kept.)
- **Agent boundary (ADR-4):** the agent **never changes user data**. It has
  read-only queries, plus write access to its **own namespace** of `AgentOutput`
  records only: recaps, suggestions, link summaries. Applying a suggestion is
  a user action, which runs the normal command with `source = user`. The
  Gateway enforces this with token scopes (`read`, `agent-output`, `import`), not
  by convention.

## 6. Adapters

**Menu bar UI.** `MenuBarExtra` (window style). It observes the `Today` read model through
GRDB `ValueObservation`, so the list updates live when the extension or agent
writes. Every action is a command; the UI has no business logic. A global shortcut
(default ⌘., stored in Settings as `openListShortcut`) opens the list by clicking
Clew's own status item; Carbon registers the hotkey, so no Accessibility permission
is required (2026-11-11).
**Today and Goals & Later (2026-11-15; Fable review).** **Moved to Today** is a live
`Plan` fact for today (`Plan` already records picks) carrying a **Today sort key**
(new optional column, absent in older exports and rows: decoded as nil). Plans are
facts (immutable substance, §4.2): reordering a moved row inside Today voids its plan
and inserts a new one with the new key; moving back voids it. For one item and day
the earliest live plan wins. Nothing else changes on the item: a Later item keeps
`state == .later` and `plannedDay == nil`, a goal stays `.active`, so the next day,
with no plan, it is in Goals & Later again. **Guards that change:** `checkIn` (and a
reminder's Done) accept `.later` items; a block decides (ticks) for a `.later` item
with a live plan on the block's day, also late after the rollover; `settleBlocks`'
"left Today" test reads the plan; the Core `today()` query and the notification
planner read `.later` items with a plan for the day, not only `.active`. Moving back or
deleting a moved item void the plan and remove today's
blocks by the "Leaving Today" rule (ended blocks keep their ticks), not `removeBlock`
(which voids its own tick); a running focus timer on it ends. **Domain:** `todayList`
gains the Goals & Later rows and the counts: Today = items due today (once/link with
`plannedDay <= day`, habits by schedule, as now) plus items with a live plan for the
day (ordered by their plan's Today sort key, merged with Today's own `sortKey`s; a
nil key, or an item due on its own, uses the item's `sortKey`);
Goals & Later = active goals not reached (a goal reached today keeps its congratulation
row where it is, then hides as now; Next round / Raise target bring it back; one
reached by Edit, its total lowered to what is done, keeps it in Goals & Later that day:
Edit voids today's plan and saves the setting `goalReachedByEdit.<id>` = {day, round
start}, which any later change of the total sets to null, 2026-12-07) and
`.later` non-collection items not done (a once/link with a live tick on an earlier day
is done and left out, as `dueState` does), minus those planned for the day, ordered by
`(sortKey, createdAt, id)`; `done/total` = Today's rows plus Goals & Later rows ticked
today (counted, not moved). `maxSortKey` covers live plans' Today keys too, so
"Today's end" is past both; `moveItem` reads the neighbours' effective keys in their
list; `renumber` renumbers each list (Goals & Later spans `.active` goals and `.later`
items; renumbering Today voids and re-inserts the moved rows' plans). History and the
measures in docs/AGENT.md read one pick per (item, day): the latest plan, live or not,
so a reorder's re-inserted plan is not a second pick (a reorder on one device and a
move back on another is left for v2 sync). **Core:** `moveToToday(itemId:atKey:)` (insert the plan; the drop on an hour
inserts the block in the same write), `moveBack(itemId:)`, `moveToLater` (a once task
or link with no tick: `.later`, its own `sortKey` at Goals & Later's end, and today's
plan voided if any), reorder per list; `planForToday` (Pick 1–3) is removed, and so are the user's Later review commands
(`keepLater`, `letGo`, `laterPile`, `lettingGoCount`, `letGoCount`); the `LaterReview`
table, `insert`/`voidLaterReview` for imports (an item that left a site's list) and
the "kept" line in details history stay. `NewItemShape.goal` loses its schedule; `validSchedule` and `editItem`
accept a goal with `.unscheduled`. **Migration** (one GRDB step, runs once; plain SQL, no clock):
every goal's `schedule` becomes `.unscheduled` and its `slot` nil (definition fields,
mutable per §4.2); for every goal with a live, undecided block, a plan is inserted for
that block's own `localDay` (`at` = the block's `placedAt`, source `user`, no Today key),
so `settleBlocks` keeps the block. Other facts are not touched. **App:** one `ScrollView` holds both lists, and the imported lists' and Notes rows under them (2026-12-28), always, as tall as its rows up to `rowsLimit`
(`CappedHeight`; a list that scrolls keeps that height while a row is dragged, though the
dragged task's steps fold; swapping it in only for long lists rebuilt the rows, losing a step being typed) (opens at the top; new: the list scrolls while a drag nears its edge); the drag that reorders
rows crosses the label (drop above it: Today, below: Goals & Later; into the gap) and
reaches the timeline, as Today rows already do. **Reminders:** the notification planner
reads both lists for each day (Today's due items and Goals & Later's items, not done
that day; a goal not reached), so a reminder fires the same wherever the item is; the
notification's Later action is removed (Done and Open stay). A reminder gains an optional
`day: LocalDay?` (definition field, mutable): nil = every day (all existing rows), a
day = that Clew day only, computed in Core from the injected clock when saved (a time
already past that day is refused, `ClewError.notAllowed`). The planner plans a
one-day reminder only for its day; after it, it is off for every reader:
`reminder(forItem:)`, `details`, `wantsNotifications` and the planner's filter (the
row stays; Edit's switch reads it as off). Older exports decode a missing `day` as
nil. The Edit view checks the reminder before saving the edit (its change test
includes the choice), so a refused Today time saves nothing. An old delivered
notification's "later" reply is ignored. **Schema** (one step with the migration
above): nullable `reminder.day` and `plan.todaySortKey`; `plan_substance_immutable`
covers `todaySortKey`.

**Last week's card (2026-11-15; Fable review).** **Domain** `WeekRecap` (pure):
from the week's live check-ins (each with its item: kind, `source`, list order, whether
the user deleted it, and for collection items whether it left the site's list) and
live focus sessions it computes done (sum of `amount` on items whose `source` is not a
collection source), watched and read (distinct `extension.youtube` / `extension.x`
items ticked that week, leaving out user-deleted ones and lists turned off), focus
minutes and the highlights (habits and goals not deleted, ≥ 2 ticks or +1s, most first,
ties by list order, at most 2); it is empty unless done, watched or read is above 0.
**Core** passes the deletion facts: an item's `deletedAt` alone cannot tell "the user
deleted it" from "it left the site's list" (soft-deleted with its tick), so Core reads
each collection item's latest let-go source, as the collection page does, and the lists
turned off. New store queries: the live check-ins (with items) and focus sessions with
`localDay` in a range. `Clew.lastWeek()` (the recap or nil; for Settings › Progress)
and `Clew.weekCard()` (the same, or nil when the switch is off or `weekCard.shown`
equals this week's Monday) read the clock once, after `settleBlocks`: today's
`LocalDay`, its week's Monday, and last week as the 7 days before. Settings keys
`weekCard.on` and `weekCard.shown` (Clew's data, observed like `calendarPromptClosed`).
**App:** the card is model state. `AppModel.menuOpened()` runs when the **menu's own
window** becomes key (filtered to that window, as the peek does: the existing
unfiltered `didBecomeKey` handlers also fire for Settings and system panels), after
`refresh()`, and only when `screen == .list`; it takes `weekCard()`, marks the week
shown (`markWeekCardShown`) only when it took a card, and keeps that copy. The card
ends when the menu window resigns key or closes, when the list is left, or on ×.
Whether the first opening after launch reaches the key notification, or needs the
list's first appearance in a session too, is measured with a probe of the real menu
before building. The debug snapshot sets the card directly. `rowsLimit` subtracts its
height like the timeline's: what stays put above the list and below it is measured (a fixed
allowance for it let the bottom bar leave the screen, 2026-12-28).

**Days: a month of rings (SPEC 2026-12-07; Gemini Neon review).** **Store:** table
`dayRecord` (migration v17), one row per Clew day: `itemIds` are the items `done/total`
counted (Today's rows, then Goals & Later rows ticked that day), `priorityIds` the
priorities among **Today's rows** (as `prioritiesDone` counts; Goals & Later shows no
priority). Not a fact and not a definition the user edits: a snapshot of the list.
Trigger: no delete. Not in `observeChanges`' region (its write must not start another
refresh). **Core** `recordDay(_ list: TodayList)` computes `list.day`'s ids: the list's
ids, then any id of the existing row not in the list that is a goal, not deleted or
archived, with a live tick dated that day (ticked, then given a next round the same
day: it leaves `TodayList`'s counts but stays in the day, done); `priorityIds` are only
the list's Today rows that are priorities (an unmark mid-day clears it). It upserts when
either differs (`itemIds` in order), an empty list included (empty ids: no ring that
day, and the day counts as seen), and writes nothing when any of the next 7 days has a
row (the clock or time zone went back across the rollover: the passed day stays as it
was; bounded, so a stray far-future row from a wrong clock blocks nothing for long).
Enforced in Core only, not by a trigger, so §8's merge and imports can still write any
day. `refresh()` calls it with the very list
it shows (one day, no second clock read), so launch, every change, the rollover and
waking record the day; a day the app never refreshed (not running, or asleep or napping
through it) has no row. **Core** `DayRing` (pure, beside `MenuBarRing`): a record and
the live ticks dated that day give `done` (record ids with a live tick that day, any
source: `addedLater`, a late block's tick; regardless of goal rounds), `total`
(`itemIds.count`, less the items deleted since), `gold` (done ids in `priorityIds`). Today uses the live `TodayList`,
so its cell, its rows and its share of the month line and of the first month come from
the live list (Today's rows, then Goals & Later rows ticked today, those never
priorities). `daysMonth(month, today:)` (one read) returns each day's ring (rows dated
after today ignored), the month line's counts, the first month with a ring (or, from
2026-12-13, a `DayReflection` level) on or before today, and, for a day, its rows (without items the person deleted, `leftItsDays`, 2027-01-01, which take no part in the ring either; priorities first, then
the record's order: Today's rows, then the ticked Goals & Later ones) and its focus minutes (live
`FocusSession`s dated that day, any item). Exports and backups carry `dayRecord` (older
exports read as none); restore replaces it with the rest. **App:** `DaysSection`, the
Settings › History pane (its own, under Progress), re-read when the pane opens, Settings comes forward, or
`model.today` changes. The ring is `MenuBarRingImage` at 20 pt, its cache keyed by
light/dark too (a gold ring is drawn for one appearance), drawn for the Settings
window's appearance.

**About and updates (2026-11-13; Gemini review).** **Core** `UpdateCheck` (pure,
injected time): parses a version (`v`-prefixed for a tag, bare for the running app;
dot-separated numbers, else nil), compares part by part (missing parts 0),
`isDue(lastAttempt:now:)` (none, ≥ 24 h ago, or in the future), and
`showsDot(running:latest:seen:)` (latest newer than running and not equal to seen).
The state (switch, last attempt, last success, latest known tag, tag seen in About) is
per Mac, so the **app** keeps it in `UserDefaults`, not in Clew's settings table
(which export, restore and a future sync carry). **App:** `UpdateChecker` does the
one request (ephemeral `URLSession` with no cookie storage and no URL cache, 15 s
timeout, `User-Agent: Clew`, `Accept: application/vnd.github+json`), reads only
`tag_name`, and builds the release link from the tag; any other status, a missing or
bad tag, or a network error is a failed check. It runs on its own only while the
switch is on: `AppModel` asks Core whether one is due at launch, on wake, every hour
and when the switch is turned on.
**Opening Settings from the menu** first clicks Clew's status item **synchronously**
(`performClick` while the menu is still open: it closes the menu), then opens Settings
and activates. Measured with a probe of the real app: the menu closed and opened again
normally three rounds in a row with another window brought forward right after.
`NSWindow.close()` on the menu's window was rejected: it hides the menu, but SwiftUI
still counts it as open, so the next click on the menu bar did nothing. The deferred
click in `MenuBarExtraToggle` is not used here (it could land after the menu closed by
itself and open it again). A
request to show About travels through `AppModel`, so an already open Settings window
switches to it.

**Collection peek (2026-11-13; Fable review).** The panel lists
`CollectionDetails.inProgress + notStarted` (it reads `model.collections` like the page,
so it re-renders on changes). **Core** holds the pure parts, tested with injected time:
`PeekState` (events: pointer moved on/off a row with its **screen** position
(`onContinuousHover(coordinateSpace: .global)`, so a row sliding under a still pointer
is not movement: "moved" needs two different positions), entered/left the panel, tick,
row clicked, drag began, list left (the list view's `onDisappear`: ⌘N, ⌘L, details;
it also clears the click block), list scrolled (2026-12-28: closes it, and nothing opens
until the pointer moves), menu closed, list emptied → open/closed for which
source; open after 0.1 s of rest that began with movement (arriving on a row at a new
position is movement; the row under the pointer is found by the controller from the
rows' screen frames (their bounds: SwiftUI does not clip hosted views, so `visibleRect` is the whole window; cut to the list's scroll view, 2026-12-28) on each hover event, since SwiftUI's `onHover` for a row can come
after the list's hover event); while closing, the 0.2 s
restarts as long as the pointer moves toward the panel's side; another row takes over
only after its own rest, and time heading for the open panel is not rest; no reopen
after a click until the row is left) and
`peekFrame` (280 pt wide, flush with the menu window, left if the screen's visible
frame has room else right, top at the row, moved up to fit). **App:** a borderless
`NSPanel` (`.nonactivatingPanel`, `canBecomeKey`/`canBecomeMain` false, clear
background, `hasShadow`; on macOS 26 SwiftUI's `.glassEffect(.regular)` in a 12 pt
rounded rectangle, the glass the `MenuBarExtra` window draws (`CABackdropLayer` with
`glassBackground`), else `.regularMaterial`), attached with `addChildWindow(_:ordered:
.above)` to the menu's window; every close does `removeChildWindow` and `orderOut` (a
child ordered out with its parent would come back with it). Its `NSHostingView`
subclass accepts the first mouse, and a title opens on **mouse-down** (whether the
menu window closes on a click in another window of the app is private; opening on
the press works either way). Hover in the panel comes from an `NSTrackingArea`
(`.activeAlways`, `.mouseEnteredAndExited`, `.mouseMoved`), not SwiftUI's `onHover`
(unverified in a never-key window). The list reports row hover with positions
(`onContinuousHover`), clicks and drags; the menu window's `didResignKey`/`willClose`
close it and cancel any pending open, one main-queue turn later (as the name box's
watcher does), so the panel's own mouse-down is handled first. A title is pressed, not
a SwiftUI `Button`, so it carries `.isButton`, the label "Open <title>" and a default
accessibility action that opens it.

**Title fetcher.** The app's network use, with the opt-in update check (entitlement
`com.apple.security.network.client`): when a link is pasted into `+ add`, one load of
that URL (following http(s) redirects) with an ephemeral session (no cookies, no cache), `text/html` only, at most
3 MB, stopping once a complete `<meta property="og:title">` has been read (checked every
256 KB; `</head>` is no signal:
YouTube playlist pages contain one inside a script before their title). `PageTitle` (Core, pure) reads `og:title`, then
`twitter:title`, `<meta name="title">`, `<title>`. LinkPresentation was rejected: it
returns only the artist for YouTube music videos.

**Notifications.** This adapter is a **reconciler**, not a scheduler. It computes the
*desired* set of pending requests for a **rolling 7-day window** from reminders, due
state and summary settings. It diffs that against what is actually pending, and
adds, replaces or removes the difference. Requests use stable identifiers, so
replacing one is idempotent.
- **When it runs:** at launch, after every command, on the rollover-hour timer, on
  wake from sleep, and on clock or time-zone change. Timers can be late after sleep
  or App Nap, so wake and launch are what guarantee correctness; the window means
  tomorrow is already scheduled even if Clew does nothing overnight.
- **Two timings** (`NotificationTiming`, 2026-12-21). A *moment* (focus and break end,
  block start, "Done with X?") is scheduled as UTC components with UTC attached, so it
  doesn't move with the zone and is right in the repeated hour of a clock change. A
  *wall-clock* time (reminders, summaries) is scheduled as local components with no
  zone, which the system reads in the Mac's zone. On a Mac set to another calendar
  (Buddhist, Japanese) both name the Gregorian one: the system would read the year in the
  Mac's own and never fire. The fingerprint is the timing, its components, the text and the
  buttons, so travel alone replaces no reminder or summary (a block's text has its end's
  local time). A time a clock change skips (2:30) is kept as chosen; the system fires it
  an hour later there.
- **Shown once a day** (`WallClockMemory`, per device in the preferences, not in the
  data). After a flight west a wall-clock time is ahead again, so Clew remembers what it
  set. The system reports no delivery to an app that isn't running, so one is worked
  out: Clew set it, didn't take it back, its time came (in the zone it was planned in or
  the current one) or Notification Center lists it, and it is no longer pending. It is
  not set again unless its time or its Today / Every day choice changed. One missing
  before its time was lost: it is forgotten, and set again. When Clew finds
  notifications off, it first counts as shown what was due and is no longer waiting, then
  forgets the rest; what Notification Center lists doesn't count then, as it may be the
  alert from before its time was changed. One whose time passed while they were off, with
  no look by Clew between their going off and its time, can't be told from a showing: it
  counts as shown.
  Entries go after three days. The 64 below are counted after this, so one already shown
  never takes the place of one to come.
- **Summary text is fixed when a request is scheduled**, so future evening summaries
  are pre-scheduled with a **curated zero-tick line**. On a day's first tick, that
  day's request is replaced with "k/N done", and replaced again on each later
  change. A static "0/6 done" can therefore never fire. The morning "N today" is
  replaced whenever that day's list changes.
- Notification actions (Open / Done) dispatch the same commands as the UI,
  with `source = notification`.
- **Split (v1b):** `NotificationPlanner` (Core, pure, Linux-tested) plans the window
  and diffs id → fingerprint maps; the app adapter only renders localized text,
  reads what is pending and applies the difference, touching only `clew.` ids.
  At most 64 requests are kept (the system's per-app limit), earliest first. The
  curated zero-tick lines live in the app's String Catalog.
- **Permission** is asked the first time a summary or reminder is switched on, never
  at launch. If it is off in System Settings, Settings and the reminder row say so.

**Gateway (v1.1, `ClewGateway`; built 2026-11-09).** HTTP/1.1 on `127.0.0.1` only,
`/v1` JSON, one request per connection:
- **port:** the first free port of **39271–39275**; clients probe `GET /v1/hello`
  across that range, trying the last port that answered first;
- **pairing once:** Settings › Browser shows a 6-digit code, valid 5 minutes and 5
  tries, single use. `POST /v1/pair` exchanges it for a client id, a scoped bearer
  token and a per-client secret. The extension gets the `import` scope only (`read`
  and `agent-output` arrive with their endpoints). Clew keeps the clients **in the
  login Keychain** (one item; tokens only as SHA-256 hashes), never in the database,
  so exports and backups never carry them. Settings lists paired browsers with Remove.
  **macOS may ask before it lets Clew read the Keychain** (after every update: Clew's
  certificate is its own, so each version is new to it), and the read waits for the
  answer. So at launch it is read away from the main thread (`KeychainReads`, the AI's
  sign-in too), and Clew works meanwhile: no browser is listened to, none can be paired,
  and Settings › Browser says it waits;
- **the server proves itself before the client sends a token:** `hello` takes a
  client nonce (and the client id) and returns `HMAC-SHA256(secret, nonce)`. A
  client that cannot verify it sends nothing; an answer without a proof means "Clew
  no longer knows this browser" (pair again). The client never follows redirects
  (`redirect: "error"`), so a squatter cannot bounce `hello` to the real Clew and
  then receive the token on its own port. Pairing itself has no proof: it is a
  one-time, user-attended step;
- **list switches (2026-12-02):** `GET /v1/lists` (scope `import`) answers which lists
  are on in Settings › General › Lists. The extension's service worker asks once a
  minute (`chrome.alarms`), after pairing and when its popup opens, and keeps the lists
  that are off in `chrome.storage.local` (`listsOff`); a 409 from an import adds that
  list at once. Content scripts read that copy through `ListGate` (`src/lists.ts`): shut
  until storage is read, then they neither scan nor read clicks for a list that is off,
  without asking Clew per page. Clew not running: the last answer stays;
- **Articles, saving (2026-12-02):** `POST /v1/articles` (scope `import`, under the
  import lock) saves the page in front when the popup's Save to Clew is pressed: its
  own address, its canonical one and og:title only when the page loaded at its current
  address (`src/articles.ts`, read with `chrome.scripting` under `activeTab`: no host
  permission, nothing read before the click). Clew applies the address rules itself
  (`Articles.swift`: http(s) only, no `#` part, user or tracking parameters; the
  canonical only on the same site and not its home page) and matches on a key with
  `http`/`https`, `www.` and a trailing `/` ignored, kept as the item's `externalRef`.
  The order (newest saved first) is the list order setting, as for X. The other
  address a page was saved under (its own beside a canonical) is remembered in the
  `articleAliases` setting, so the page is found again without its canonical one; a
  title that is the page's own address is replaced by the clean one (2026-12-03);
- **Articles, reading (2026-12-03):** Chrome matches pages itself, so Clew hears only
  about saved ones: `GET /v1/articles` lists the saved articles (their keys, read or
  not, progress and reading round), refreshed with the minute's list check, on the
  popup and after a save. `src/address.ts` computes keys by Clew's rule, both checked
  against `Contract/v1/article-keys.json`. The page script (`content-article.ts`) is
  registered with `chrome.scripting.registerContentScripts` only for the sites the user
  allowed from the popup (`optional_host_permissions`, one site at a time; the
  extension's own sites excluded). It finds the text (`page-text.ts`) and counts it
  with `ReadingClock` (`reading.ts`: the first unread part on screen, its words at 600 a
  minute, only while the tab and window are in front); the background merges what each
  page read per article and round, keeps it in `chrome.storage.local` and sends the
  share with `POST /v1/articles/progress` when it grows by a point. Clew keeps it as
  the item's `WatchProgress` (only growing), ticks the article at 90%, and refuses a
  share from an earlier round: "Not read" and saving again after a delete start a new
  round (the `articleRounds` setting) at 0. Resume (2026-12-04) is Chrome's alone: the
  page keeps where the window's top is as a part and the share into it (`resume.ts`,
  so a page laid out differently lands near it), the background keeps it with the
  round's reading, and a page opened at its top without a `#` place scrolls there once
  that part exists (up to 10 s), with a note in its own shadow root;
- **the listener runs only while a browser is paired or a code is shown**, and while
  it runs Clew holds a `ProcessInfo` activity (`userInitiatedAllowingIdleSystemSleep`)
  against App Nap. Whether App Nap would delay replies without it is still
  unmeasured. The extension cannot launch Clew, so when Clew is unreachable it says
  "Open Clew";
- `Host` must be exactly `127.0.0.1:<port>` (DNS-rebinding defence; `localhost` is
  refused); an `Origin`, if present, must be the extension's fixed ID
  (`chrome-extension://jonldjbmjcdehoffcnkeobpapjkoebga`, from the manifest `key`);
  no wildcard CORS. Bodies up to 4 MB, `Content-Length` only, JSON only;
- while a restore swaps the database, imports get `503` and the client retries on
  its next scan; the swap first waits for an import already running to finish;
- **contract:** example requests and responses live in `Contract/v1/*.json`. Swift
  tests decode and re-encode each one unchanged and check that the import example's
  response is the Gateway's real answer; the extension's tests run its validators
  and request builders against the same files, and both sides check one fixed HMAC
  vector. *Changed from the plan* (JSON Schema plus generated types): a code
  generator was more machinery than six small messages need; revisit if the API grows.
- Sandbox entitlement: `com.apple.security.network.server`.

**Import rules (`ImportExternal`, Core).** Idempotent by `(source, externalRef)`.
The URL is built from the id (YouTube: exactly 11 of `A–Z a–z 0–9 _ -`), never taken
from the client; titles are cleaned, cut to 200 characters and stored as `fetched`
(untrusted). A title the user edited is never overwritten. A scan counts as the
**whole list** only when the page's own count, the rows on the page and the entries
read all agree, no entry was malformed, and the list is not empty (a "No videos" page
also shows when signed out or broken, so an empty read is never trusted: emptying
Watch Later entirely leaves the collection as it is). Only then are items from that
source that left the list let go, ticked or not (*changed* 2026-11-09 with
collections; before, items on Today or ticked were never touched) (a `LaterReview` with the import's
source, so Settings' "let go" count, which counts the user's own, skips it). **Removed
means finished** (SPEC 2026-11-10): in the same transaction, each one without a live
check-in gets one (`amount` 1, the import's `source`, today's `localDay`); one already
ticked is not ticked again. An item let go that way comes back if it reappears: its
let-go is voided, and so are the ticks the import gave it (source = the import's), so
it is to watch again; a tick the user made stays. Anything the user deleted stays gone
for scans; only an X bookmark click brings a deleted post back (see the state table). A source
turned off (`collectionsOff`, setting `collectionsOff`: a JSON array of source raw
values; unknown ones are dropped) refuses the import with `ClewError.listTurnedOff`
before anything is read or written; the Gateway answers 409 and the extension shows
"turned off in Clew".

**X bookmarks (SPEC 2026-11-10).** `extension.x` refs are post ids (1–19 digits, no
leading zero, within `Int64`); the URL is `https://x.com/i/status/<id>`. X is an
*ordered source*: its scans are `complete` only when the extension saw the list's end
(never from a stray `listTotal`). Removals come from:
- **The end of the list** (2026-11-13), `ImportBatch.reachedEnd` (API
  `ImportRequest.reachedEnd`, optional: older extensions omit it, older Clews ignore it).
  The batch is the whole list when `reachedEnd`, the scan report agrees, nothing was
  skipped, the entries are not empty and `fromTop == entries.count` (one unbroken run
  from the top). Then every live item not in it leaves (`leaveList`), except items
  whose `updatedAt` is within `restoreAfter` (10 minutes: bookmarked, brought back or
  renamed, so the page may predate it); the order becomes those kept items, then the
  entries. **Cap:** if more than 20 would leave and that is more than half the live
  items, nothing leaves by this rule (the gap rule runs as before). The extension sets
  `reachedEnd` only when the scan's run is unbroken, every row above the last held a
  readable post, the last row (by `translateY`) holds no post, no text and no button,
  is inside the viewport, no `[role="progressbar"]` is on the page, the row count and
  entries stayed the same for 3 seconds (re-checked on scroll and when sending), and
  the visit began less than 10 minutes ago. Checked on the signed-in page
  2026-11-13 (4 bookmarks): the last row is an empty `cellInnerDiv` 200 points tall,
  and nothing loads after scrolling to it; a long list's last row before more load is
  not verified, which is why it must stay still on screen.
- **Pages older than the last bookmark click** (2026-12-02; GPT and Gemini reviews:
  another tab, loaded before a click, sent a run without the new post at the top and the
  gap rule took it as read; patching the gap rule with a 10-minute freshness window
  failed three review rounds, since such a page also misorders the list). The
  extension sends `pageLoadedAt` (API `ImportRequest.pageLoadedAt`, ms since 1970,
  optional; `ImportBatch.pageLoadedAt`), and a bookmark click (bookmarked, not
  unbookmarked) records its time in the setting `lastBookmarkClick.<source>` (derived
  state). A scan whose page loaded before that click returns before both rules: nothing
  leaves and the order is not saved (its new posts are still added). Without
  `pageLoadedAt`, a click within `restoreAfter` counts. The extension takes the load
  time from `performance.timeOrigin` for the document's first route, else the moment a
  route change is first noticed (synchronously in the MutationObserver callback, not
  after the 250 ms timer, which a background tab slows). Known limits: X showing an
  earlier copy of the list (its cache on a new visit, or a photo or compose route
  closed over an old Bookmarks page) gives a load time newer than the data; a click
  stored while the clock was ahead stops scans until the next click or that time.
- **The gap rule**, on `ImportBatch.fromTop`, the leading entries the extension saw as
  one unbroken run from the top. Only when the scan report agrees and nothing was
  skipped (else the run is 0); a negative run is 0. `gapRule(previous:top:)` takes the
  order Clew last saw (live items only) and the run. A post bookmarked again on the
  phone (unseen) jumps to the top, so the list is a block of moved posts above the
  rest in its old order. Only the part of the run *after its last step backwards* in
  the old order is trusted (Gemini review 2026-11-10: pairs inside the moved block
  prove nothing). For each pair of consecutive known posts there, every post between
  them in the old order that is not in the run was removed. With nothing out of order,
  the top of the list is a bound too, so the newest bookmark removed on the phone is
  caught. Once the run reaches the
  posts that never moved, every gap is real; a run lying wholly inside a moved block
  of two or more posts is the remaining blind spot ("Not read" undoes it). The new
  order is the run, then the rest as before. It is kept in the setting
  `listOrder.extension.x` (a JSON array of refs; derived state, rewritten only when it
  changes).
- **The bookmark button**, `bookmarkChanged(source:entry:bookmarked:)` (Gateway
  `POST /v1/bookmark`): bookmarked adds the post at the top of the order, restores it
  if it had left (to read again), or brings it back if the user had deleted it (ticks
  voided); posts no longer live are dropped from the order;
  unbookmarked makes a live post leave the list
  like any removal (`leaveList`: tick unless ticked, the import's let-go). Unknown
  posts are ignored when unbookmarked; a bookmark needs a title.
Both refuse a list turned off (`listTurnedOff`, 409).

**Collection item states (2026-11-10).** Every rule above is one cell of this table,
so no two of them can disagree. States: **to do** (on the list, not ticked), **done
on list** (ticked, still on the list), **left** (the import's let-go is the latest;
ticked, so in Done), **not read** (left, ticks voided by "Not finished/Not read":
hidden), **deleted** (deleted by the user: hidden, its ticks out of the heatmap and
counts).

| Event ↓ / state → | to do | done on list | left | not read | deleted |
|---|---|---|---|---|---|
| Scan sees it | — | — | to do*, keeps a user tick; only if it left ≥ 10 min ago | to do, same wait | stays deleted |
| Scan says it is gone (whole list / gap rule) | left + tick | left (no 2nd tick) | — | — | — |
| Bookmark click (X) | to top | to top | to do*, at once | to do, at once | to do, ticks voided |
| Unbookmark click (X) | left + tick | left | — | — | — |
| Tick / undo today | done on list | undo today only | — | — | — |
| Not finished / Not read | — | — | not read | — | — |
| Delete | deleted | deleted | — | — | — |
| List turned off | everything refused; nothing changes | | | | |

\* "to do" unless the user had ticked it themselves: then done on list. Auto ticks
(source = the import's) are voided on the way back; the user's never are. The
10-minute wait (`Clew.restoreAfter`) is what keeps a stale scan, such as another tab
still showing the post or rows read just before a click, from undoing a removal; a
click is never stale.

**Focus timer (v1.2, SPEC 2026-11-10).** Not a fact: the one running timer,
`FocusTimer {phase: focus | rest, itemId, startedAt, length, pausedAt?, pausedFor}`, is
kept in the setting `focusTimer` (JSON; `null` when none; an unreadable one is no
timer), so it survives sleep and quitting. All times are absolute; elapsed time never
goes below zero if the clock moves back. Commands: `startFocus(itemId:minutes:)`
(only `focusMinutes` = 15/30/45, only items on today's list, which never holds a
collection's items; a running focus throws `focusRunning`, a break is replaced),
`pauseFocus`, `resumeFocus` (adds the paused span), `extendFocus` (focus only: +5 min
from now, or from the planned end if not up yet), `startBreak` (only from a focus whose
time is up, only when breaks are offered), `finishFocus` ("Done/+1": the tick the
circle would make but never an undo, since `checkIn` keeps a day's existing tick; no
+1 past a goal's target; then the timer ends), `stopFocus` (returns what ran). The end is a planned notification (`clew.focus`, first in the plan
so the 64-pending cap never drops it), absent while paused, once over, or when its
task is no longer active (moved to Later). The app ends
a timer whose task left Today and a break that is over, and refreshes at `endsAt`.

`stopFocus`, `finishFocus` and `startBreak` save the focus that ended as a
`FocusSession` (kind `timer`: real minutes rounded, pauses left out, at least 1, at
most 15 past Time's up; "5 more min" pressed later than that leaves the rest out as a
pause, 2026-12-07; `at`
and `localDay` from its start; never a break; nothing if the task was deleted, since
its details are gone) when the setting `focusRecordsTime` is on (default). `addFocusTime(itemId:day:minutes:)` adds a `manual` one (1–720 minutes, a day
up to today, a live task, not a collection item; allowed with recording off; the app's
picker stops at Clew's today, which before the 4 a.m. rollover is still yesterday).
`removeFocusSession(id:)` voids one (twice changes nothing). `focusSummary(itemId:)`:
minutes this week and in all (days up to today, voided left out) and the latest
sessions, newest day first. The table has the fact triggers (no delete, substance
immutable, monotonic void) and `minutes BETWEEN 1 AND 720`; exports carry it (older
exports read as none). The app
only redraws the timed row and the menu bar label every second, from the model's
one-second tick (`clockTick`, running only while a timer exists). Never a
`TimelineView` in the menu bar label: SwiftUI then redraws the status item without
end (measured 2026-11-10: 99% CPU in a minimal MenuBarExtra, 0.1–2% with the tick).

**Day timeline (v1.2, SPEC 2026-11-10).** A placed task is a `TimeBlock`, a
**definition** (it moves and resizes), tombstoned with `removedAt`, never deleted:
`TimeBlock {id, itemId, localDay, start, minutes, placedAt, updatedAt, decidedAt?,
tickId?, coverId?, removedAt?}`. `start` is an instant on a 15-minute step counted from
the day's start (the rollover instant, so DST days stay right); `minutes` is a multiple
of 15, at least 15, and the block ends by the next rollover. A block's own tick is a
normal `CheckIn` with `source = timeline` and `localDay` = the block's day (an
exception to "the day comes from the clock at creation", §4.3, as is `addedLater`: a
missed day made up later is dated that day, SPEC 2026-12-02); its `at` is when it was
made, so a goal's rounds and "ticked while a focus ran" compare real instants.
`tickId` points at it; `coverId` at the hand tick the block used instead. "Hand" ticks
are every source but `timeline` and `addedLater`; `addedLater` ticks are not active days
either (Clew was not used that day). A tick made on its day keeps its day active when it
is later voided (undone, or taken back on the Board; SPEC "Board", *user* 2026-12-16):
active days count check-ins voided or not, `addedLater` aside.
`takeBack(itemId:day:)` (Core `TakeBack.swift`; the Board's Not finished, *user* 2027-01-01)
voids an earlier day's live ticks (a goal's latest only, refused once its round closed) and
removes the blocks of `addedLater` ones, bringing back today's blocks that adding them took
(`restoreReleased`, but for one that ended meanwhile); other blocks keep `tickId` and `decidedAt`, so they
show undone and never tick again. Its Undo, `putBack`, never lifts a void: it writes copies
under new ids (same day, `at`, rating, source), moves the block's `tickId` or `coverId`, the finishing
step tick and a closed late line (`lateTicksSeen`) to them, and refuses with `taskChanged` when the
item no longer has room for them (a goal: up to its total, or what it had before) or has them already.
This is the one way a `user` tick is written for an earlier day.

- **Deciding** (`settleBlocks`, Core): a live block whose end has passed and has no
  `decidedAt` decides once, then keeps `decidedAt`. Its task must be live and active
  (else the block is removed and never ticks). It **skips** when the task needs
  nothing: a once-task or link done (on any day), a habit ticked on the block's day, a
  goal reached in its current round. A goal is **covered** by the earliest live hand
  tick on the block's day made at or after `placedAt` that no other block (removed ones
  included) uses; it is kept in `coverId`, so after a move the same tick covers it again
  and another block cannot take it. Otherwise it **ticks**. States are derived:
  `pending` (no `decidedAt`), `ticked` (`tickId` live), `undone` (`tickId` voided),
  `covered` / `skipped` (decided, no `tickId`).
- **Commands:** `placeOnTimeline(itemId:start:minutes?)` (the row's drag and "Put on
  timeline…": moves the task's earliest block not ended, else adds one; 30 minutes by
  default, and a moved block's length, cut at the day's end; only rows on today's list), `moveBlock(id:start:)`,
  `resizeBlock(id:minutes:)`, `addBlock(after:)` (same length, right after; refused if it
  would pass the day's end), `removeBlock(id:)`, `blockNotFinished(id:)`,
  `addOnTimeline(title:titleOrigin:url:start:minutes:)` (2026-11-13, the timeline's double-click:
  in **one write**, the today task `addItem(.today)` would make and a 30-minute block at
  `start`, cut at the day's end, deciding at once if it has ended; a `start` outside
  today, e.g. after a rollover, refuses the whole command and makes nothing; the clock is
  read once, for the task's `plannedDay` and the block's day; 2026-11-19: a drag on the
  timeline passes `minutes`, checked like any block's length, and `Clew.sweep` turns the
  press and the pointer into that range: the pressed quarter hour plus the pointer's
  nearest one, down or up, inside the day). Moving or
  resizing changes the end, so it voids a live `tickId`, clears `decidedAt`/`tickId`
  (keeps `coverId`) and decides at once if the new end has passed. Removing voids a live
  `tickId`. **Rounds:** a `tickId` made before the goal's current round started is
  kept: move and Not finished are refused (`notAllowed`), remove keeps it. Every command
  works on today's blocks only.
- **Leaving Today:** `settleBlocks` first removes today's live blocks whose task is not on
  today's list (any reason; the rollover never runs this on an earlier day's blocks),
  then decides. It writes only when something changes, so the app can run it on every
  refresh (launch, wake, every change, the next block's end) without a loop.
- **Earlier days:** `lateTicks()` = live block ticks with `localDay` before today and
  made today (`LocalDay(of: at)` = today), grouped by task, minus the ids in the setting
  `lateTicksSeen` (dismissed). Their Not finished voids all of a task's listed ticks,
  unless the rounds rule keeps one. A goal whose current round was reached that way
  stays on Today's list (`todayList(keepReached:)`), so its congratulation shows.
- **Focus:** `finishFocus` makes no tick when a live block tick of the same task was
  made between the timer's `startedAt` and now.
- **Alerts:** the plan adds `clew.block.<id>` at each of today's pending blocks' start
  (after now), for a task that still needs something, when the setting `blockAlerts`
  is on (default). `wantsNotifications` counts it; the app asks permission when the
  first block is placed (by a drop, Put on timeline… or `addOnTimeline`). Blocks
  planned on a later day add theirs too, within `NotificationPlanner.windowDays`,
  while their task waits for that day.
- **Planned ahead** (SPEC "Other days", step 2; `PlanAhead.swift`): `planOnDay` sets a
  once task's or link's day for Later (`setLaterDay`) and saves one block on that day,
  in one write; `addOnDay` makes a Later task with both; `putPlannedBack` drops the
  day and places the task in the list. `voidDaysAhead` removes the task's blocks after
  today with its days (a block's `localDay` never changes: placing again is a new
  block). Move, resize and remove accept a later day's block only while its task
  waits for that day (`waitingDays`), which also decides what that day's timeline
  shows; a tick hides the block without writing. `settleBlocks` removes a later
  block a zone change put outside its day. On its day the task is on Today (a booked
  plan), so the block is an ordinary today block.
- **Recorded on an earlier day** (SPEC "Other days", step 3; `RecordDone.swift`):
  `recordOnDay` checks `recordRefusal` (kind, ticked today, before the item existed,
  already done that day, round reached), then writes an `addedLater` tick (amount 1,
  `at` now) and a block holding it (`tickId`) at once, and releases the task's blocks
  left today. `markDone(itemId:on:)` (the Board's empty circle on a past day, *user*
  2027-01-02) does the same without a block; `DayDetail.Row.canMarkDone` asks the same rule
  of facts read once for all the days shown. `addRecordedOnDay` makes a `.today` task with both. A recorded block is
  live, before today, without a step, its tick live and `addedLater`: only it moves,
  resizes (the tick kept) or goes; `takeBack` (Remove block, a drag to the list:
  `putRecordedBack`, which places a once task or link) voids the tick and removes the
  block, refused once its goal round closed. `undoRecording` (refused likewise, and
  for a deleted task) also deletes a task made there, or brings back only today's
  blocks the recording took: removed or released at its tick's `at` (the same write).
  A closed round's recorded block keeps Details, Edit… and Delete. An `addedLater`
  tick is never a late tick, never ends a focus timer's tick, and its details are
  dated its day.
- **Display** (`timeline(on:)`, today when nil): the day's start and end, and today's live blocks of
  tasks on the list (another day, SPEC "Other days": that day's live blocks of any task
  not deleted, with a step not deleted, an earlier day read only except its recorded blocks (`recorded`); a later
  day only blocks of tasks waiting for it) with title, state, `canChange` (the rounds rule) and a lane, so
  overlapping blocks sit side by side (the double-click's open name box joins that layout
  as a draft block while it is open, so neighbours make room at once and nothing moves on
  Return). `placedItems` = tasks with a live block today:
  while the timeline shows, the app leaves them out of the list's rows (they still
  count in `done/total`, which Core computes from the whole list). The setting
  `timelineShown` (default on) hides the timeline and puts every task back in the list. The table `timeBlock` (v8) has no-delete; exports carry it (older read as none).

**Priority tasks (SPEC 2026-11-19).** `Item.priority: Bool`, a definition field
(column `priority`, migration v13, `NOT NULL DEFAULT 0`; exports carry it, and older
exports without it decode as false). `todayList` puts Today's priority rows first, each
group in its own key order; Goals & Later ignores it. `setPriority` (and Add / Edit)
marks a task on Today or a habit while `prioritiesOpen < 3`; a row done today adds
nothing; unmarking always works. `place(in: .today)` maps a drop's neighbours into the
placed row's own group (`groupNeighbours`), so keys stay ordered within each group. The
menu bar ring takes `prioritiesDone` as its gold parts; with gold it is a coloured (not
template) image that draws its ink from the drawing appearance.

**Time slots (v1.2, SPEC 2026-11-10).** `Item.slot: TimeSlot? {hour, minute, minutes}`
(a definition field, JSON column `slot`, migration v9; habits and goals only; `ItemEdit.slot`
is `.keep` or `.set(slot?)` so older edit paths never clear it). `TimeBlock` gains
`origin: hand | slot`, `touchedAt` (moved, resized or removed by hand: today's own),
`askedAt` (a slot block asking "Done?") and `releasedAt` (a goal that reached its total
went back to the list); exports from before read `origin` as `hand`.
- **settleBlocks, in order:** earlier days' blocks decide (a slot block's question ends:
  `decidedAt`, no tick); today's blocks whose task left the list are removed, and those
  of a goal now reached are released; today's blocks whose end passed decide; then, while
  the timeline shows, slot blocks are placed (`placeSlotBlocks`): a task with a slot, on
  the list, needing something, with no block today (removed ones count), whose slot
  starts after now.
- **A slot block never ticks.** `decide` computes one outcome (skip / cover / tick); a
  slot block turns *tick* into asking (`askedAt`, only while the timeline shows) and is
  answered when a later evaluation gives skip or cover (any hand tick). Asking blocks
  stay pending (`decidedAt` nil), and asking again writes nothing.
- **Edit** (`slotChanged`, inside the edit's write) moves today's slot block only if
  untouched and not started, else removes it when the new slot has started or the slot
  is off. Hand changes set `touchedAt` and clear `askedAt` and `releasedAt`.
- **Wall clock:** `slotPlacement` takes `LocalDay.instant(at:)`; a time a DST change
  skipped moves to the end of the gap; cut at the day's end.
- **Notifications:** `clew.ask.<blockId>` at a waiting slot block's end ("Done with …?",
  Done or +1), under `blockAlerts` and only while the timeline shows, as its start alert (a
  block placed by hand alerts either way). Its action answers by block
  (`answerSlotBlock`), never for an earlier day; the app removes delivered questions for
  blocks no longer asking (`askingBlockIds`).
- `placedItems` leaves out released blocks; placing a reached goal is refused; a hand
  move un-releases.

**Calendar events (v1.2, step 2).** Read live through EventKit in the app
(`EventKitCalendar`, behind `CalendarReading` so the snapshot uses made-up events), never
stored: no table, no export. Full access is requested only from "Show your calendar"
(macOS 14 has no read-only access; `NSCalendarsFullAccessUsageDescription` says Clew
changes an event only when the user edits it on the timeline); the sandbox entitlement is `com.apple.security.personal-information.calendars`.
Declined invitations are skipped by the adapter; `EKEventStoreChanged` refreshes. Core's
`Clew.timelineEvents(_:day:hidden:)` (pure, tested) drops hidden calendars and events
outside Clew's day, keeps all-day ones apart, cuts timed ones to the day, and lays out
blocks and events together (`blockPlaces`, `eventPlaces`; `timelineLayout`, which also places
the double-click's open name box as a draft block, 2026-11-13). Settings: `calendarShown`
(default off), `calendarPromptClosed`, `calendarsHidden` (only unticked ids, so new
calendars show).

**Editing an event (2026-11-19, step 3).** The adapter marks `CalendarEvent.canEdit`
(calendar `allowsContentModifications`, and not an invitation whose organizer is someone
else) and `repeats` (`hasRecurrenceRules`); `timelineEvents` keeps `canEdit` only for an
event wholly inside Clew's day. `CalendarReading.change(_:title:start:end:span:)` finds the
occurrence by its id (`calendarItemIdentifier@startEpoch`) and saves it with
`.thisEvent` or `.futureEvents`, returning the id afterwards (a "future" change may start a
new series), or nil (then `store.reset()`). Nothing about events is stored in Clew:
`AppModel` holds the drag's waiting change (`pendingEventChange`, for a repeating event's
question) and the last change for Undo (`lastEventChange`, a few seconds) in memory only.
Core's `Clew.movedEvent`, `Clew.resizedEnd` and `Clew.eventEditProblem` (pure, tested) do
the quarter-hour snapping, the day's limits and the page's checks. On the timeline, an
editable event is in `isOnBlockOrBox`, so double-clicks and sweeps leave it to its own
click (its page, `Screen.event`) and drags.

**Site order (2026-11-10).** Every collection keeps the order its site shows in the
setting `listOrder.<source>`, and its page lists what is left in that order (items
not placed yet last, newest first). X's comes from the gap rule, the list's end and the button.
Watch Later's is rewritten by each scan: the live items it saw, in page order, then
the live items it did not see, as before (so a partial scan moves nothing it did not
see). The extension drops a post from the visit's scan when it is unbookmarked there,
and never counts a row that shows the "Bookmark" button: before, a scan sent after
the click brought the post straight back (seen 19 → 18 → 19).

**Collections (v1.1, SPEC 2026-11-09).** Items whose source is in
`Clew.collectionSources` (YouTube, then X) form one collection per source. There
is no parent row: a collection is derived from `source`, so nothing needs migrating.
Today, Later, Pick, reordering and notifications all filter collection items out
(including ones picked before collections existed); `PlanForToday` refuses them;
`CheckIn` accepts them in any state, since they are ticked on the collection's page.
Queries: `collections()` (the rows below the tasks, for sources turned on:
`toWatch`, live and unticked; `done`, the Done group; `onList`; a source with no
items left keeps its row while it has any tick) and `collection(source)` (the page:
groups, and ticks per day including items since removed). The Done group is ticked
items that are live or **left the list** (removed, and the import's let-go is their
latest). Items the user deleted are not in it, and their ticks are out of the heatmap
and counts too (*changed* 2026-11-10, user: a deleted article still coloured the
heatmap while Done said 0); the facts themselves stay. `markNotFinished(itemId:)` voids every live tick of an item that left the
list (reason "not finished"), taking it out of Done and the heatmap; it refuses items
still on the list, ones the user deleted, and tasks. Done-ness uses every live tick, like the row and `CheckIn`, even one dated
after today (clock or time zone moved back); the heatmap and counts show days up to
today only. The Gateway's import answer reports `listCount`, the items on the list
(`onList`; *changed from* `laterCount`).

**Browser extension (v1.1, `Extension/`, TypeScript, built with Bun).** Chrome MV3.
- **Scrapers are quarantined:** one module per site (`src/youtube.ts`, `src/x.ts`), with selectors
  in a single table and a `SELECTOR_VERSION`. Tests run against saved HTML snapshots.
  Verified on 2026-11-08: `ytd-playlist-video-renderer` for Watch Later rows and
  `.ytThumbnailOverlayProgressBarHostWatchedProgressBarSegment` (style width %)
  for progress. The older resume-playback selector matched nothing. The list's own
  count ("12 videos", "No videos") is read from the playlist header (byline and
  sidebar, both seen on the real page 2026-11-09; no broader fallback); a count in
  another language is not read, so nothing is ever removed then.
- **Health report, not silence:** every scan posts `{found, parsed, selectorVersion}`.
  If rows are found but not all read, an entry is rejected, or the page's count says
  it has items while none were read, Clew shows "YouTube import needs an update"
  (list footer and Settings) and removes nothing.
- The content script scans when the Watch Later page opens (YouTube is a single-page
  app: `yt-navigate-finish`) and again as more rows load; the service worker is the
  only part that talks to Clew, and skips an identical scan within a minute.
- Sends `ImportExternal` batches, each video with its watch progress when its
  thumbnail shows the red bar (verified 2026-11-09 on the Watch Later page:
  `ytw-thumbnail-overlay-resume-playback-renderer` > a div with `style="width: N%"`;
  the 2026-11-08 class is kept as a fallback). Progress is read only from the
  Watch Later page, not while a video plays (user decision 2026-11-09: no second
  scraper on the player). It does not compute anything else.
- **X (`src/x.ts`, `src/content-x.ts`, on x.com only).** X keeps only the rows near
  the screen, so `BookmarkScan` builds one scan from what it sees while you scroll
  (rows sorted by their `translateY`). The run from the top starts only if the first
  row seen is at `translateY(0px)`, and ends at the first look with no post in common
  with what was seen (the page jumped); later rows are added, not compared. A row it
  cannot read raises `found` above `parsed`, so Clew compares nothing. Looks are
  throttled to every 250 ms and the scan is sent 1.5 s after the page settles. A
  capture-phase click listener on `document` sees the bookmark button before X flips
  it (`bookmark` = being bookmarked, `removeBookmark` = being removed) and posts to
  `/v1/bookmark` at once. Checked on the signed-in page 2026-11-10: Bookmarks lives
  at `/i/history` (its Bookmarks tab; `/i/history/likes` is Likes and is ignored;
  `/i/bookmarks` still accepted); rows are `cellInnerDiv` with `translateY` (fractions
  too); the button is `<button data-testid="bookmark|removeBookmark">`; quotes are in
  `div[role="link"]` with their own time link. An X Article has no `tweetText`: its
  title is the first `[dir="auto"]` text in the card around `article-cover-image`
  (never the author's name, never a quoted article's), and it is preferred to the
  post's own text.

**MCP server (v1.2).** `clew-mcp` is a tiny stdio executable. Its tools map 1:1 onto
Gateway endpoints and are **read-only** (`get_today`, `get_history`, `get_later`,
`recap_data`), plus writes into `AgentOutput` only (`post_suggestions`, under the
`agent-output` scope). It has no tool that changes user data (ADR-4). It holds no
logic, so Pi, Claude Code and anything else get identical behaviour. `clew-mcp` itself is not sandboxed, so if Clew is
not running it launches it in the background (`open -g -b <bundle id>`) and
retries once; only then does it report "Clew isn't running". Whether App Nap
delays a menu bar app's listener is **unverified** and must be measured in v1.1.

**AI (ADR-5, revised 2026-11-22).** Designed in [AGENT.md](AGENT.md) v2. In short:
two SwiftPM targets, `ClewAI` (requests, streaming, the provider's rules; Foundation
only, over an injected HTTP transport) and `ClewAgent` (jobs: input snapshot → typed,
validated output; depends on ClewDomain and ClewAI, never on the store or ClewCore's
writer). The app supplies the transport, the browser sign-in, PKCE hashing, the ID
token check and the Keychain. The provider is the person's ChatGPT plan through
OpenAI's Sign in with ChatGPT. Jobs return suggestions; only the person's tap writes
user data, and the agent's only kept writes are its own memory notes (AGENT §7).
Clew works fully with AI off.

**Dayflow connector (v2).** Outbound only, driven by `ChangeLog.seq` with a stored
cursor. It sends `X-Dayflow-Mutation-Id` so replays are safe. The mapping (CheckIn
→ Dayflow task completion vs. activity) is decided then, against Dayflow's
evidence-integrity rules.

## 7. Storage

- GRDB `DatabasePool`, WAL mode, file in the app container's Application Support.
- **One Clew per data folder** (2026-12-08): before the database is opened, the app
  takes an exclusive `flock` on `clew.lock` beside it (`ClewStore.InstanceLock`), held
  until the process ends (the system releases it on a crash too). A second copy finds it
  held, posts the distributed notification `io.github.zihao-qi.clew.second-launch` (no
  data; the running Clew opens its menu) and exits. Opening the same running app again
  starts no process: `applicationShouldHandleReopen` opens the menu. Both, and a clicked
  notification, go through `AppModel.openMenu()`, which opens once per burst. A lock file that cannot be opened
  lets Clew start anyway. The debug checks start before this point, so they run beside
  a running Clew.
- **Forward-only, versioned migrations** using GRDB `DatabaseMigrator`. Every
  format a release had (its newest migration) has one data file, written by that
  release's own code (`scripts/make-old-data.sh`, kept as SQL text in
  `Tests/ClewStoreTests/OldData`) and never changed since. `OldDataTests` opens each one:
  it ends with exactly the tables, indexes and triggers of new data, every old value stays
  except what a migration says it changes, and it reads as it did, against expectations
  written by hand. Every column Clew writes has a value somewhere in each file, or losing it
  would go unnoticed. A new migration must be named as not released, and from its release on
  it needs its file (2027-01-01).
- **Rolling backups** with the SQLite online backup API: daily copies, keeping 14
  daily and, from older ones, the newest of each of 8 weeks (22 at most;
  `BackupRetention`, pure), plus any copy dated after today (clock or time zone moved
  back): never pruned, as it may be the newest; it joins the rotation once its day
  comes (review 2026-12-07). Safety copies (one per restore) keep the newest 3 and every
  one from the last 7 days (today included), at most 10, so restoring several in a row
  keeps the data from before the first. They are pruned only on a restore, after the
  chosen file is read: never by the daily pass, as one may be picked in Restore while it
  runs. The one being restored is not pruned by its own restore, which may still fail (so
  there can be one more than that, until another backup is restored; review 2026-12-26).
  One that can't be deleted (locked in Finder, say) stays, past these limits.
  Copies are numbered past the highest one there; if the folder can't be listed, the
  restore stops, as a number used twice would overwrite a copy. A future-dated safety
  copy is spared by the 7 days, not by the cap of 10. Each copy is switched to a
  single-file journal and LZFSE-compressed (about 4× smaller), in `Backups/` beside the
  database.
  Only the daily copy must pass Restore's check (`integrity_check` and Clew's tables)
  before it is compressed and saved (2026-12-28): damaged data often still opens, and its
  backups would push the sound ones out. If it fails nothing is saved, so nothing is pruned.
  Safety and update copies aren't checked, or Restore would stop just when it is needed.
  A failed daily backup throws `BackupFailure` (could not save, damaged, could not prune,
  folder unreadable; damaged is that check's answer or SQLite's CORRUPT or NOTADB, never a
  full disk); the app keeps it per Mac (`AppModel.foldDefaults`, outside the data), shows it
  in Settings › Data until a backup succeeds, says so in the menu once a day, and tries again
  at the first refresh after 10 minutes (the time is kept, so a relaunch waits too), not at
  every one. After a restore or a recovery in the running app it tries at once: that is other
  data. What is still owed is kept per Mac too: a save (until a new copy is made; also after
  damage) and a prune (until pruning works; retried once today's copy exists). The warning
  goes only when the folder reads and nothing is owed, so a later failure of
  another kind can't hide one. Damage found is kept as well, until a sound copy is saved or a
  backup is brought back in the running app (one finished at the next launch waits for the
  sound copy): the Restore window doesn't promise an undo meanwhile. With
  a backup brought back and no new copy yet, Settings says only that a save failed.
- **Update copies (SPEC 12).** `SQLiteStore.open(at:copyBeforeUpdate:)` opens the pool
  without migrating. A database with a migration this build doesn't know
  (`hasBeenSuperseded`) is refused (`StoreOpenError.newerVersion`), checked on a
  read-only `DatabaseQueue` before the pool opens (setting up a pool can write, and
  closing a writable connection can checkpoint that Clew's WAL); a WAL file without its
  -shm can't be opened read-only (SQLITE_CANTOPEN) and is read on a plain connection. One with
  migrations applied and more to run is first copied from the un-migrated pool
  (`clew-<day>-before-update-NNN-from-<applied>-to-<target>.backup`), at every such
  launch (the data may have changed in between, e.g. back in an older Clew); if that
  fails nothing migrates (`StoreOpenError.updateCopyFailed`). A restore applied at that
  open is a backup already: no copy. Update copies have their own rotation (as safety
  copies: newest 3, the last 7 days, at most 10) plus the first copy for the update
  being made (its target), so failed launches never push it out; never counted as
  daily or safety copies.
- **Recovery when the data won't open.** The menu shows `DataTroubleView`: what failed,
  the backups, Restore (asks first), Try again, Show in Finder. `Backups.recover` needs no
  open store: it unpacks the backup to `clew.sqlite.recovering`, checks it, refuses a
  newer one and migrates it on its own, and drops a restore staged earlier (the choice
  made now wins); then writes the marker `clew.sqlite.recovery`
  naming a new folder `Backups/Unopened/<day>-<id>/`, moves the current files (with
  -wal/-shm/-journal) there, moves the backup in and removes the marker. Clew never deletes
  `Unopened`. `SQLiteStore.open` first settles an interrupted recovery, never undoing a
  begun swap (that would need the kept files back, and an unreadable folder then would
  leave no data): with the main file still in place nothing had moved, so the
  candidate goes; otherwise side files still in place join the kept ones and the
  candidate (already checked and migrated) moves in; if that can't be done, open fails
  and nothing else is touched. Without a candidate the swap was done and only the
  marker goes. After a recovery the app opens the data the way launch does
  (notifications, observation, browser, AI, shortcuts), starting those only once: after
  a failed Restore it attaches the data to the ones running. A Restore whose reopen fails
  shows the same screen.
- **A missing or empty data file** (2026-12-27). Once a stopped recovery and a staged restore
  are settled, `SQLiteStore.open` finds no file, or one of 0 bytes, but backups beside its place
  (or a Backups folder it can't read): it makes nothing and throws `StoreOpenError.missing`. No backups:
  a first launch. The menu shows the other face of `DataTroubleView`: Restore is
  `Backups.recover`, whose folder under `Unopened` goes again if there was nothing to keep
  (Trash says that Clew keeps files while one is there). Start fresh is
  `SQLiteStore.openFresh`: a log left of the missing file is moved to `Unopened` first, as
  SQLite removes one beside a new file; if the file is back by then, it opens as it is.
  `AppModel.menuOpened` looks for the file at every opening, so there is no Try again, and
  so does Restore: a file that is back opens, and is never replaced unasked. An
  empty file is removed by Restore and Start fresh, never kept. Clew has to find it before
  SQLite does, which would take it for a new database and remove the log beside it.
- **Restore is staged, never live.** Swapping the file under an open `DatabasePool`
  (with its `-wal`/`-shm` files) risks corruption. So Restore unpacks the chosen backup
  and verifies it (`PRAGMA integrity_check` and Clew's tables), pauses imports (waiting
  for one running), writes a safety copy and only then stages the backup (read first:
  pruning old safety copies must not delete the chosen one; paused first: an import after
  the copy would be in neither; staged last: a crash must not leave a restore without
  its copy; reviews 2026-12-02), then **closes the pool**, swaps the file and reopens, inside the running
  app (v1c: same guarantee as a relaunch, without one). There the app makes the swap
  itself (`Backups.applyPendingRestore`), as it checks the staged file again and may drop
  it: Settings then says that the data is as it was, not "Restored" (and what failed, if
  the backup itself was fine). `SQLiteStore.open` also applies a staged restore
  before any connection opens, so a restore interrupted by a quit completes at the next launch; a damaged staged file is discarded and the
  current data opens. If that quit came after the data was set aside
  (`clew.sqlite.replaced`), the data goes back to its place first, log before main file, and
  only then is the staged file dropped: a quit in between starts there again, and if it
  can't go back the data doesn't open, rather than start empty. A recovery that drops a
  staged restore does the same. With nothing staged, `clew.sqlite.replaced` is a finished
  restore's and may be old: it is never brought back by itself. A swap begins by removing
  it, and doesn't begin if it can't; the main file moves first, as its place says how far
  a swap got. A swap that can't begin or be finished is undone the same way and its staged
  file dropped (`BackupError.cannotSwap`), here and at launch: left staged, it would replace
  the data at a later launch, after Settings had said that it failed (GPT review
  2026-12-26). It stays staged, and the data closed, only while the data isn't back in its
  place or the staged file (a damaged one too) can't be removed. A staged or recovered
  file is flushed to the disk before it is moved in (after a power cut it could be empty,
  which SQLite opens as new).
- **Erasing (SPEC "Trash": Delete for good, 2026-12-26).** `StoreWriter.erase` empties the
  words of an item (title, note, url, externalRef, its steps' titles, `duringTitle` in
  notes written during it) or of a note (text), in one transaction. The row stays a
  tombstone, told by its empty title or text (`isErased`; no live one can be empty), so
  no migration and no fact changes. `quickNote_fixed`, which keeps `duringTitle` as
  written, is dropped and put back word for word inside that transaction.
  - **SQLite keeps cleared words** in freed pages and in the WAL (measured 2026-12-26,
    with `secure_delete` too). So the data file is rebuilt (`VACUUM`) and its log emptied
    (a truncating checkpoint).
  - **Every copy** (all of `Backups/*.backup`, and `clew.sqlite.replaced`) is unpacked,
    cleared by the same code whichever version wrote it, rebuilt, checked
    (`integrity_check`, none of the words left in the rows, and every table and rule equal
    to before except the columns that may change in those rows), packed and only then
    swapped in, as one atomic write. The log of `clew.sqlite.replaced` is folded in by
    SQLite first, so that is one file too, and a quit at any point loses nothing. A copy with nothing of it
    is left alone. An item still live in a copy becomes deleted there, with its
    reminder, so that restoring it brings back no nameless task. `Unopened` is never
    touched. Working files a crash left are removed, by the exact names Clew and macOS
    give them; one that can't be is owed too.
  - **`clew.sqlite.erasing`** lists what is owed, by ids, with the copies done so far
    (never words). It is written before the words go; if it can't be, nothing is deleted.
    A copy is done by its name, size, file number and time of change, and the folder is
    read again after each one, so a copy renamed, added, or put in a cleared one's place
    isn't missed. The entry goes only after a run in which none failed. A folder that
    can't be read counts as failed, not as empty. A damaged list is made again from the
    tombstones in the data.
  - **Meant and sure.** An entry is only meant until the delete is known to be done (noted
    right after it, or seen in the data). Words still in the data: it was never done, and
    the entry goes. While the list isn't empty, a Restore or a recovery clears the chosen
    backup of what is sure before it becomes the data, never of what was only meant.
  - **Empty Trash** is the same for many: one entry in the list, one transaction, and one
    rewrite of each copy. `Clew.wholeTrash` reads what the list shows and what left it at one
    moment, and that is what the question and the delete are about.
  - **Steps** deleted from a task that is kept are erased by their own id (`Erasure.steps`):
    the title goes, the row, its place and its ticks stay. In a copy where the step was still
    there it becomes deleted. The steps of an erased item go with the item. A note written
    during a step's block holds "task - step" and only the task's id, so each copy finds
    those notes itself, before the step's title goes: those whose title ends with its name
    (the longest step name that fits), or with no step's name at all, as an older name of
    it would, unless the note is older than the step. They then hold the task's title.
  - The app runs it off the main thread, never beside a daily backup or a restore
    (`AppModel.finishErasing`), and again at launch and once a day while anything is owed.
- **Export:** versioned JSON (`clewExportVersion: 1`) of definitions + facts,
  including soft-deleted items and voided facts, which is a complete and lossless
  round-trip at the database's millisecond precision (times are ISO 8601 UTC with
  milliseconds). Settings › Export… writes it through a save panel
  (`com.apple.security.files.user-selected.read-write`). Markdown daily notes (Obsidian) are
  a separate read model.

## 8. Sync readiness (iPhone + iCloud, v2)

This needs no sync work in v1, but v1 must already follow these merge rules.
(The first draft claimed facts merge as a plain set union. Review showed that
was false, because some fact fields change after insert.)

| Data | Merge policy |
|---|---|
| CheckIn rows | union by `id`, which is then conflict-free |
| `CheckIn.rating` | last writer wins by `ratedAt` |
| `CheckIn.voidedAt` | monotonic: voided on any device means voided everywhere |
| Plan | union by `id`; void is monotonic |
| GoalRound | union by `id`; void is monotonic; the current round is the latest non-voided `startedAt` |
| LaterReview | union by `id`; void is monotonic |
| DayReflection | one row per `localDay`; last writer wins by `updatedAt` (equal: higher `level`, then `bestItemId`) |
| DayDiary | one row per `localDay`; last writer wins by `updatedAt` (equal: the longer `text`, then the greater) |
| Step | row-level last writer wins by `updatedAt`; its task never changes; tombstones |
| QuickNote | row-level last writer wins by `updatedAt`; `createdAt` and `during*` never change; tombstones (2026-11-22) |
| StepTick | union by `id`; void is monotonic |
| Item, Reminder, Settings | **row-level** last writer wins by `updatedAt` (every definition table has `updatedAt` + `deletedAt`). Field-level merge, if two devices editing different fields of one item ever matters, uses CKSyncEngine's server-record conflict callback with stored system fields; decided in v2 |
| `Item.fromWeb` | the highest of the two (`address` > `page` > `no`), whichever row wins; a record without it lowers nothing (2027-01-01) |
| Settings `celebratedAwards` | set union (2026-12-10: a Daruma celebrated on either device stays celebrated) |
| WatchProgress | newest `observedAt` wins |
| DayRecord | one row per `localDay`; last writer wins by `updatedAt` (two Macs on one day: the later list) |
| Deletes | tombstones (`deletedAt`), never hard deletes; Delete for good empties the tombstone's words and sets `updatedAt`, so it wins as any change does (2026-12-26). Another device's own backups are for v2 |

Two devices ticking the same daily habit offline produce two CheckIns. That is
correct data, not a conflict: "done today" is a yes/no derived from ≥1 check-in,
and lifetime habit totals count **distinct days**. Counted goals sum `amount`, so a
double tick there is a real +2, which the user can void.

UUID primary keys are used throughout, never autoincrement IDs.

Target: CloudKit via `CKSyncEngine` (macOS 14 / iOS 17), mapping one record type
per table.

## 9. Derived rewards and reward themes (v1.3)

- Rules are pure functions over facts: `rules(facts) -> [Award]`, read with the
  rest of History (2026-12-10, GPT Astra review: **not persisted**. A stored award
  was dated by when Clew happened to run, and voiding and earning again needed
  duplicate rows; derived, the same facts always give the same shelf). Each award is
  dated by its facts (SPEC "Daruma"). Milestones are only added, never raised or
  removed, so a new version never takes one away.
- **Undo** therefore takes an award away with no stored state to repair, as
  "finished" (§4) is derived.
- **Celebrated once:** the award keys already celebrated are a Settings value
  (`celebratedAwards`, merged as a set); the menu's celebration reads the derived
  awards against it. The kinds: `done(n)`, `goal.round(itemId, roundId?)` (nil for round 1, else its `GoalRound.id`; the
  ordinal is only a label),
  `habit.days(itemId, n)`, `days.allDone(n)`, `goal.rounds(n)`, `active.days(n)`, `looked.back(n)` (`goal.started` and
  `goal.halfway` are not awards: the first eye is the round itself).
- **Awards are culture-neutral milestones; themes only change how they look.** The
  kinds are neutral (the list above). A **RewardTheme** maps each kind to visuals and one
  short label. Switching theme re-skins every past award; no data changes.
- Theme catalogue (first is v1.3, others later): **Daruma** (Japan): first eye
  at start, second eye at finish; the kinds, words and masters are SPEC "Daruma"
  (2026-12-10). Candidates: stamp book (East Asian station
  stamps), laurel (Greco-Roman victory), constellation (a star lights up per
  milestone). Themes are data + assets, so adding one needs no schema change.
- Levels come from lifetime totals, never streaks (SPEC: no shame).

## 10. Quality

- **Dependency direction** is enforced by SwiftPM targets: Domain cannot import
  GRDB or SwiftUI, because it does not depend on them.
- **Domain:** unit tests plus property tests for schedules (random days ×
  random facts, e.g. "timesPerWeek(n) is never `.due` after n check-ins that
  week") and DST/time-zone fixtures.
- **Store:** migration-from-every-fixture test; backup → restore round-trip.
- **Gateway:** contract tests against the shared examples in `Contract/v1`;
  auth/Host/Origin negative tests; listener tests over real loopback sockets.
- **Extension:** HTML-snapshot scraper tests; a broken-selector test asserting
  the health report flags it.
- **Every new test must fail against a deliberately broken implementation**
  (AGENTS.md rule); a test that passes either way is deleted.
- CI: see §15.

## 11. Deliberately not doing

- No server, account, or cloud in v1–v1.3.
- No full event sourcing, CQRS buses, or plugin system.
- No AI helper process (the 2026-11-08 `clew-agent` plan, superseded 2026-11-22): AI
  requests run in the app, through `ClewAI`; credentials live in the Keychain.
- No Accessibility, CGEvent, or screen reading. If that is ever needed, it goes in a
  separate helper, never in the main app.
- No multi-process database writers (see ADR-1).

## 12. Phases

| Phase | Ships | New modules |
|---|---|---|
| v1a | Menu bar list, once/habit/goal, check-in + undo, Later pile (usable on day 1) | Domain, Core, Store, App |
| v1b | Reminders + summaries (reconciler), launch at login, JSON export | Notifications adapter |
| v1c | Ratings, "still want this?", rolling backups + staged restore | Backup service |
| v1.1 | Chrome extension: YouTube Watch Later + progress, X bookmarks | Gateway, extension |
| v1.2 | Evening question; AI daily coach, Later helper, daily dream; optional Reader | AgentRuntime, clew-agent, AgentOutput; clew-mcp |
| v1.3 | Daruma goals, levels | Award rules |
| v2 | Dayflow connector, iPhone + iCloud, Obsidian export | Sync, iOS UI |

## 13. Decisions

**ADR-1 Single-writer app process.** Every client (extension, MCP, CLI, Dayflow)
goes through ClewCore inside the app, via the Gateway.
*Alternative:* a helper opening the same SQLite file. That would work even when
the app is closed, but it would need shared App Group containers, multi-process
locking, and two copies of rule enforcement. *Revisit if:* clients routinely need
data while Clew is not running (it launches at login, so this should be rare).

**ADR-2 Mutable definitions, append-only facts.** *Alternatives:* plain CRUD
(simplest, but undo, sync, rewards and recaps all get harder); full event
sourcing (strongest, but heavy for a solo app). *Revisit if:* definitions need
history too, e.g. "show my goal as it was in March".

**ADR-3 Stored LocalDay with a rollover hour.** *Alternative:* derive the day from UTC
at read time. That is simpler, but wrong after time-zone changes and for 1 a.m. ticks.

**ADR-4 The agent never changes user data.** It reads, and writes only its own
`AgentOutput` namespace; the user applies anything it proposes. Memory notes
(AGENT §7, 2026-11-22) are such a namespace: their own file in Application Support,
not facts, not exported or backed up; the person may edit, add or delete them, the
agent only its own. *Alternative:*
agent writes directly, which is faster but risks silent list churn that undermines
trust. Automatic ingestion (e.g. new Watch Later videos into Later) belongs to
the *import* path (extension, `import` scope), not the agent.

**ADR-5, superseded 2026-11-22 (*user*):** AI runs in the app in Swift, using the
person's ChatGPT plan through OpenAI's Sign in with ChatGPT (a spike passed in the
sandbox); pi's design is kept as a shape (layers, small prompts, typed output). The
2026-11-08 text follows for the record.

**ADR-5 (2026-11-08) Agent is a bundled helper on Pi's lower layers.**
`pi-ai` brings every provider and the ChatGPT login; `pi-agent-core` brings the
loop and a pre-tool-call hook. *Rejected:* (a) the user's own `pi` CLI via launchd
(first draft): fine for one power user, too heavy for the public, and the coding
layer is unwanted; (b) rewriting a provider layer in Swift: loses Pi's providers
and logins; (c) requiring Node: poor install experience. *Cost:* about 85 MB+ helper
(a compiled Bun hello-world measured 85 MB), accepted for now. *Revisit if:* the helper's size or the JIT entitlement blocks distribution.
Users who run Pi themselves can still connect through `clew-mcp`.
**Packaging (decided 2026-11-08):** the helper is **bundled and signed at build
time** inside `Contents/Helpers`, for everyone. Review showed that an "optional
download" into the signed bundle breaks the code signature, and that a downloaded
executable conflicts with App Store rule 2.5.2. *For the public release, revisit:*
a separate signed "Clew AI" companion app, so users without AI don't pay the size.

**ADR-6 Localhost HTTP for the extension.** *Alternative:* Chrome Native
Messaging, which needs a host manifest written into Chrome's own directory (awkward
from a sandbox, and Chrome-only). A Safari Web Extension bundled in the app
remains an option for an App Store build.

## 14. Open questions

1. Distribution: Mac App Store is possible but unlikely (2026-11-08). The sandbox
   stays on anyway as a no-regret choice; the store-vs-Developer-ID decision waits
   until public release.
2. AI decisions are tracked in [AGENT.md](AGENT.md) §12.

## 15. Project-wide rules (decided 2026-11-08)

- **Bundle identifier:** `io.github.zihao-qi.clew`. It can change freely until Clew
  has real users; after that, a change needs a data migration, because the sandbox
  container, Keychain items and notification permission are keyed by it.
- **No tracking.** No analytics, no phoning home. Any future crash reporting is
  opt-in. The one exception is the update check (2026-11-13): off until the user turns
  it on, and it sends nothing but a plain request for the latest release. Slow
  refreshes write a line to the Mac's own system log (step names and milliseconds
  only; SPEC 2026-11-19); nothing is sent anywhere.
- **Localisation and accessibility from the first commit.** All UI text goes in a
  String Catalog (English first); every control has a VoiceOver label; the menu bar
  list is fully keyboard-navigable.
- **CI cost:** `ClewDomain` and `ClewCore` depend only on Foundation and are tested
  on Linux runners. A pull request that changes more than Markdown takes three macOS
  machines, at once if they are free: one for every package test, two that each build the
  app and run a share of its debug checks (`run-app-checks.sh --part`). They cost nothing
  on a public repo, 5 at a time ("Broken copies" takes 2). The `macos` check, which `main`
  requires, then passes only if all three did.
- **Releases (2026-12-27).** The signing key decides which app macOS lets open Clew's data,
  so what builds the app never meets it. `release.yml` builds without a key in one job; a
  second one signs, verifies and publishes, and runs only GitHub's and macOS's own tools.
  The key is a secret of the `release` environment: only a `v*` tag can use it, only after
  the owner approves the run, and only the owner can push such a tag. Pull requests
  rehearse the same script with a throwaway key.
  `release-verify.sh` refuses to publish anything but Clew's certificate and requirement,
  exactly `Clew.entitlements` (Xcode adds `get-task-allow`, which lets other programs read
  the app's memory: in the releases up to 1.19.0), the hardened runtime, both
  architectures and the right version. The cask names the published zip's SHA-256.
  Workflows pin every action to a commit (lint checks it).
- **Build time:** GitHub's compiler (Swift 6.3) needs far more time for a long `async`
  function than for the same code in several: 545 s of the app's build were one check's
  (2026-12-27). Such a check is cut into functions inside each other (`BoardHarness`).
