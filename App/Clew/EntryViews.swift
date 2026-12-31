import ClewCore
import ClewDomain
import SwiftUI

/// What `+ add` creates. Mirrors `NewItemShape` for the picker.
enum AddKind: Hashable, CaseIterable {
    case today, habit, goal, later

    /// The line under the choice (SPEC 2026-11-17, wording confirmed by the user).
    var explanation: LocalizedStringKey {
        switch self {
        case .today: "Done once. Stays on Today until you tick it."
        case .habit: "Comes back to Today when it repeats."
        case .goal: "A total to reach, one +1 at a time. Lives in Goals & Later."
        case .later: "For another day. Waits in Goals & Later until you get to it."
        }
    }

    /// With "On a day" switched on (SPEC 2026-11-17).
    static var laterOnADay: LocalizedStringKey { "Comes to Today on that day." }
}

/// Editable form of a habit's schedule.
struct ScheduleDraft: Equatable {
    enum Mode: Hashable { case daily, days, perWeek }
    var mode: Mode = .daily
    var days: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    var times = 3

    init() {}

    init(_ schedule: Schedule) {
        switch schedule {
        case .daily, .unscheduled: mode = .daily
        case .weekdays(let d): mode = .days; days = d
        case .timesPerWeek(let n): mode = .perWeek; times = n
        }
    }

    var schedule: Schedule {
        switch mode {
        case .daily: .daily
        case .days: .weekdays(days)
        case .perWeek: .timesPerWeek(times)
        }
    }
}

struct ScheduleEditor: View {
    @Binding var draft: ScheduleDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(selection: $draft.mode) {
                Text("Daily").tag(ScheduleDraft.Mode.daily)
                Text("Days").tag(ScheduleDraft.Mode.days)
                Text("Per week").tag(ScheduleDraft.Mode.perWeek)
            } label: {
                Text("Repeats")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(Text("Repeats"))

            switch draft.mode {
            case .daily:
                EmptyView()
            case .days:
                HStack(spacing: 4) {
                    ForEach(Weekday.allCases, id: \.self) { day in
                        Toggle(isOn: binding(for: day)) {
                            Text(verbatim: Self.shortName(day))
                                .frame(minWidth: 18)
                        }
                        .toggleStyle(.button)
                        .accessibilityLabel(Text(verbatim: Self.fullName(day)))
                    }
                }
            case .perWeek:
                Stepper(value: $draft.times, in: 1...7) {
                    Text("\(draft.times)× a week")
                }
                .accessibilityLabel(Text("Times a week"))
                .accessibilityValue(Text("\(draft.times)"))
            }
        }
    }

    private func binding(for day: Weekday) -> Binding<Bool> {
        Binding(
            get: { draft.days.contains(day) },
            set: { on in if on { draft.days.insert(day) } else { draft.days.remove(day) } }
        )
    }

    /// Display only, in the user's language. Monday-first order comes from `Weekday`;
    /// Calendar's symbol arrays start on Sunday.
    private static func symbolIndex(_ day: Weekday) -> Int { day.rawValue % 7 }
    static func shortName(_ day: Weekday) -> String {
        Calendar.current.veryShortStandaloneWeekdaySymbols[symbolIndex(day)]
    }
    static func shortWeekdayName(_ day: Weekday) -> String {
        Calendar.current.shortStandaloneWeekdaySymbols[symbolIndex(day)]
    }
    static func fullName(_ day: Weekday) -> String {
        Calendar.current.standaloneWeekdaySymbols[symbolIndex(day)]
    }
}

struct TargetField: View {
    @Binding var target: Int

    var body: some View {
        HStack {
            Text("Total")
            TextField(value: $target, format: .number) { Text("Total") }
                .frame(width: 70)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(Text("Total"))
                .debugFrame("total")
            Stepper(value: $target, in: 1...Clew.maxTarget) { EmptyView() }
                .labelsHidden()
                .accessibilityLabel(Text("Total"))
        }
    }
}

struct AddView: View {
    let model: AppModel
    let done: () -> Void

    init(model: AppModel, done: @escaping () -> Void) {
        self.model = model
        self.done = done
    }

    #if DEBUG
    /// Snapshots: Add with a kind chosen and "On a day" on or off.
    init(model: AppModel, kind: AddKind, onADay: Bool, dayOpen: Bool = false, slotOn: Bool = false,
         text: String = "", done: @escaping () -> Void) {
        self.model = model
        self.done = done
        var slot = SlotDraft()
        slot.enabled = slotOn
        _slot = State(initialValue: slot)
        _kind = State(initialValue: kind)
        _onADay = State(initialValue: onADay)
        _dayOpen = State(initialValue: dayOpen)
        _text = State(initialValue: text)
    }
    #endif

    @State private var text = ""
    @State private var kind: AddKind = .today
    @State private var schedule = ScheduleDraft()
    @State private var target = 30
    @State private var slot = SlotDraft()
    /// A priority (SPEC 2026-11-19): Today and Habit only.
    @State private var priority = false
    /// A Later task's day (SPEC 2026-11-17).
    @State private var onADay = false
    @State private var day = Date()
    @State private var dayOpen = false
    /// The title fetched for the pasted link, if any; it is put into the field so it
    /// can be edited, and recorded as `.fetched` only if left as fetched.
    @State private var fetchedTitle: String?
    @State private var fetchTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField(text: $text) { Text("Name or link") }
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(save)
                    .accessibilityLabel(Text("Name or link"))
                if fetchTask != nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text("Fetching the title"))
                }
            }
            .onChange(of: text) { textChanged() }

            // The type line sits close under the choice it explains (design review).
            VStack(alignment: .leading, spacing: 4) {
                Picker(selection: $kind) {
                    Text("Today").tag(AddKind.today)
                    Text("Habit").tag(AddKind.habit)
                    Text("Goal").tag(AddKind.goal)
                    Text("Later").tag(AddKind.later)
                } label: {
                    Text("Kind")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(Text("Kind"))

                // What each kind is, since it cannot be changed later (SPEC 2026-11-17).
                Text(kind == .later && onADay ? AddKind.laterOnADay : kind.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Goals have a total only; they live in Goals & Later (SPEC 2026-11-15).
            if kind == .habit {
                ScheduleEditor(draft: $schedule)
            }
            if kind == .goal {
                TargetField(target: $target)
            }
            if kind == .habit {
                SlotRow(draft: $slot)
            }
            if kind == .later {
                DayRow(model: model, on: $onADay, date: $day, open: $dayOpen)
            }
            if kind == .today || kind == .habit {
                PriorityRow(on: $priority)
            }

            NoticeView(text: model.notice)

            HStack {
                Spacer()
                Button("Cancel", action: done)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(12)
        .onAppear { focused = true }
        .onDisappear { fetchTask?.cancel() }
    }

    private func textChanged() {
        // A link is added to Today like anything else; Later only when chosen (SPEC §5).
        let parsed = QuickEntry.parse(text)
        if parsed.isBareLink, let url = parsed.url {
            fetchTitle(url, typed: text)
        } else {
            // No longer a bare link: a load still waiting for the pause is not wanted.
            fetchTask?.cancel()
            fetchTask = nil
        }
    }

    /// Fills in the page title, unless the user has typed something else meanwhile.
    private func fetchTitle(_ url: URL, typed: String) {
        fetchTask?.cancel()
        fetchTask = Task {
            let title = await model.fetchTitleOnceTypingPauses(for: url)
            guard !Task.isCancelled else { return }
            fetchTask = nil
            if let title, text == typed {
                fetchedTitle = title
                text = "\(title) \(url.absoluteString)"
            }
        }
    }

    private func save() {
        fetchTask?.cancel()
        fetchTask = nil
        let parsed = QuickEntry.parse(text)
        let shape: NewItemShape = switch kind {
        case .today: .today
        case .later: .later
        case .habit: .habit(schedule.schedule)
        case .goal: .goal(target: target)
        }
        let origin: TitleOrigin = parsed.title == fetchedTitle ? .fetched : .typed
        let timeSlot = kind == .habit ? slot.slot : nil
        let laterDay = kind == .later && onADay ? LocalDay(picked: day) : nil
        if model.add(NewItem(title: parsed.title, titleOrigin: origin, url: parsed.url, shape: shape, slot: timeSlot,
                             laterDay: laterDay, priority: (kind == .today || kind == .habit) && priority)) {
            done()
        }
    }
}

private struct EditFormHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

@MainActor enum EditTrial { static var kind = "" }   // TEMPORARY

struct EditView: View {
    let model: AppModel
    let item: Item
    let done: () -> Void

    @State private var title: String
    @State private var link: String
    @State private var schedule: ScheduleDraft
    @State private var target: Int
    @State private var remind: Bool
    @State private var remindAt: TimeOfDay
    /// Today only, or every day (SPEC 2026-11-15).
    @State private var remindToday = false
    @State private var slot: SlotDraft
    private let existingReminder: Reminder?
    /// A day for Later (SPEC 2026-11-17): offered on a once task or link with no tick.
    private let canHaveDay: Bool
    private let existingDay: LocalDay?
    @State private var onADay: Bool
    @State private var day: Date
    /// On today's timeline (SPEC 2026-11-18): offered for a task that is not a habit,
    /// while the timeline is shown; `openBlock` is what it showed when Edit opened.
    private let canPlace: Bool
    private let openBlock: TimeBlock?
    @State private var onTimeline: Bool
    @State private var time: TimeOfDay
    @State private var blockMinutes: Int
    @State private var dayOpen = false
    /// Priority (SPEC 2026-11-19): offered for a task on Today, a habit, or one marked.
    private let canBePriority: Bool
    @State private var priority: Bool
    /// Making up a missed day (SPEC 2026-12-02): the days it can be made up for.
    private let makeUpDays: ClosedRange<LocalDay>?

    init(model: AppModel, item: Item, done: @escaping () -> Void) {
        self.model = model
        self.item = item
        self.done = done
        _title = State(initialValue: item.title)
        _link = State(initialValue: item.url?.absoluteString ?? "")
        _schedule = State(initialValue: ScheduleDraft(item.schedule))
        _target = State(initialValue: item.progress.target ?? 30)
        _slot = State(initialValue: SlotDraft(item.slot))
        let reminder = model.reminder(for: item.id)
        existingReminder = reminder
        _remind = State(initialValue: reminder != nil)
        _remindToday = State(initialValue: reminder?.day != nil)
        _remindAt = State(initialValue: reminder?.time ?? TimeOfDay(hour: 18, minute: 0)!)
        canHaveDay = model.row(item.id).map(model.canHaveDay) ?? false
        existingDay = model.laterDay(item.id)
        _onADay = State(initialValue: existingDay != nil)
        _day = State(initialValue: existingDay?.noon ?? Date())
        let row = model.row(item.id)
        canPlace = item.kind != .habit && model.timelineShown && model.timeline != nil
            && row.map { !$0.isGoalReached } ?? false
        let open = canPlace ? model.openBlock(item.id) : nil
        openBlock = open
        _onTimeline = State(initialValue: open != nil)
        _time = State(initialValue: open.map { TimeOfDay(pickerDate: $0.start) }
            ?? model.timeline?.nextQuarter(after: model.now()) ?? TimeOfDay(hour: 9, minute: 0)!)
        _blockMinutes = State(initialValue: open?.minutes ?? Clew.blockDefaultMinutes)
        canBePriority = model.canBePriority(item)
        _priority = State(initialValue: item.priority)
        makeUpDays = model.makeUpDays(item)
    }

    /// On today's timeline, unless a round reached meanwhile (by Add below) took it away:
    /// a reached goal has none.
    /// Not for a goal reached by the Total as typed: saving it would keep the new Total
    /// and then refuse the block (GPT review: a partial save).
    private var placeable: Bool {
        guard canPlace, let row = model.row(item.id) else { return canPlace }
        return item.kind == .goal ? row.progressAmount < target : !row.isGoalReached
    }

    /// The day as it will be saved, if it differs from the one it has.
    private var dayChanged: Bool {
        guard canHaveDay else { return false }
        let wanted = onADay ? LocalDay(picked: day) : nil
        return wanted != existingDay
    }

    /// The reminder (on/off, time, Today / Every day) differs from the saved one.
    private var reminderChanged: Bool {
        let wanted: TimeOfDay? = remind ? remindAt : nil
        return wanted != existingReminder?.time || (wanted != nil && remindToday != (existingReminder?.day != nil))
    }

    /// Only habits repeat (goals lost "Repeats" and their slot, SPEC 2026-11-15).
    private var hasSchedule: Bool { item.kind == .habit }

    /// Edit's own height, measured: it scrolls when taller than the screen allows
    /// (SPEC "Making up a missed day": the calendar and made-up days add rows).
    @State private var formHeight: CGFloat?
    private var heightLimit: CGFloat { (NSScreen.main?.visibleFrame.height ?? 800) - 80 }

    var body: some View {
        switch EditTrial.kind {   // TEMPORARY
        case "group":
            scrolling { form.geometryGroup() }
        case "capped":
            CappedHeight(limit: heightLimit) { ScrollView { form }.scrollBounceBehavior(.basedOnSize) }
        case "still":
            scrolling { form.transaction { $0.animation = nil } }
        default:
            scrolling { form }
        }
    }

    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            content().background(GeometryReader { g in
                Color.clear.preference(key: EditFormHeight.self, value: g.size.height)
            })
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: formHeight.map { min($0, heightLimit) })
        .onPreferenceChange(EditFormHeight.self) { formHeight = $0 }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(text: $title) { Text("Name") }
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(Text("Name"))
            TextField(text: $link) { Text("Link (optional)") }
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(Text("Link"))
            if hasSchedule {
                ScheduleEditor(draft: $schedule)
            }
            if item.kind == .goal {
                TargetField(target: $target)
            }
            if hasSchedule {
                SlotRow(draft: $slot)
            }
            if canHaveDay {
                DayRow(model: model, on: $onADay, date: $day, open: $dayOpen)
            }
            if placeable {
                TodayTimelineRow(model: model, on: $onTimeline, time: $time, minutes: $blockMinutes,
                                 ownLength: openBlock?.minutes)
            }
            if canBePriority {
                PriorityRow(on: $priority)
            }
            ReminderRow(enabled: $remind, time: $remindAt, today: $remindToday,
                        passed: reminderChanged && remind && remindToday && model.reminderTimePassed(remindAt))
            if model.notificationsDenied, remind {
                NotificationsOffNotice()
            }

            if let makeUpDays {
                MakeUpSection(model: model, item: item, days: makeUpDays)
            }

            NoticeView(text: model.notice)

            HStack {
                Spacer()
                Button("Cancel", action: done)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .debugFrame("editSave")
            }
            .padding(.top, 4)   // as in Add (design review)
        }
        .padding(12)
        // A day sends it to Later; today's timeline brings it to Today: one at a time.
        .onChange(of: onADay) { if onADay { onTimeline = false } }
        .onChange(of: onTimeline) { if onTimeline { onADay = false } }
    }

    private func save() {
        // As shown now: saving a raised Total un-reaches the round, but a choice hidden
        // while it was reached is not taken (review).
        let canPlaceNow = placeable
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let url: URL?
        if trimmed.isEmpty {
            url = nil
        } else if let parsed = URL(string: trimmed) {
            url = parsed
        } else {
            model.notice = AppModel.message(for: .invalidURL)
            return
        }
        let edit = ItemEdit(
            title: title, url: url,
            schedule: hasSchedule ? schedule.schedule : nil,
            target: item.kind == .goal ? target : nil,
            slot: hasSchedule ? .set(slot.slot) : .keep,
            priority: canBePriority ? priority : nil
        )
        let wanted: TimeOfDay? = remind ? remindAt : nil
        // Today at a passed time: nothing is saved until the time or the choice changes.
        // An unchanged Today reminder whose time has passed is left as it is (Gemini
        // review: it blocked every other edit that day).
        if reminderChanged, let wanted, remindToday, model.reminderTimePassed(wanted) {
            model.notice = AppModel.message(for: .reminderTimePassed)
            return
        }
        guard model.edit(item.id, edit) else { return }
        if reminderChanged {
            guard model.setReminder(item.id, wanted, todayOnly: remindToday) else { return }
        }
        // Placing on today's timeline drops a day for Later by itself; clearing the day
        // first would lose it if placing failed (review).
        let placing = canPlaceNow && onTimeline
        if dayChanged, !(placing && !onADay) {
            guard model.setLaterDay(item.id, onADay ? LocalDay(picked: day) : nil) else { return }
        }
        // On today's timeline: only what changed; a day for Later already took it off.
        // Unticked, its block goes even when the choice is hidden (a Total reached as
        // typed); only placing needs the choice shown (Gemini review).
        if canPlace, !(canHaveDay && onADay), let timeline = model.timeline {
            // An untouched time keeps the block's own start (review: on the night clocks
            // go back, 1:30 names two instants).
            let start = openBlock.flatMap { time == TimeOfDay(pickerDate: $0.start) ? $0.start : nil }
                ?? timeline.start(at: time, rolloverHour: model.rolloverHour)
            let wanted = onTimeline ? (start: start, minutes: blockMinutes) : nil
            switch TimelineEdit(open: openBlock, wanted: wanted) {
            case .keep: break
            case .place(let start, let minutes):
                if canPlaceNow { guard model.place(item.id, at: start, minutes: minutes) else { return } }
            case .remove(let id):
                // Only if it has not ended meanwhile (review: that would undo its tick).
                if model.openBlock(item.id)?.id == id { guard model.removeBlock(id) else { return } }
            }
        }
        done()
    }
}

extension TimeOfDay {
    /// Today at this time, for a DatePicker (display only; Core works with TimeOfDay).
    var pickerDate: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    init(pickerDate date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        self = TimeOfDay(hour: c.hour ?? 9, minute: c.minute ?? 0) ?? TimeOfDay(hour: 9, minute: 0)!
    }
}

/// "Priority" in Add and Edit (SPEC 2026-11-19): first on Today, marked gold.
struct PriorityRow: View {
    @Binding var on: Bool

    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 4) {
                Text("Priority")
                Image(systemName: "circle").foregroundStyle(PriorityGold.color).imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(Text("Priority"))
    }
}

/// A repeating task's time slot as edited: on or off, a start and a length.
struct SlotDraft: Equatable {
    var enabled = false
    var hour = 8
    var quarter = 0
    var minutes = 60

    init() {}

    init(_ slot: TimeSlot?) {
        guard let slot else { return }
        enabled = true
        hour = slot.hour
        quarter = slot.minute / 15
        minutes = slot.minutes
    }

    var slot: TimeSlot? { enabled ? TimeSlot(hour: hour, minute: quarter * 15, minutes: minutes) : nil }
}

/// The checkbox rows of Add and Edit ("On a day", "On today's timeline", "On the
/// timeline", "Remind me") keep one height, checked or not, so they sit evenly and a
/// checkbox never jumps when its control appears (design review, 2026-11-18).
enum CheckRow {
    static let height: CGFloat = 24
}

/// "On the timeline", then "at [8:00 AM] for [60 min]" under it: the block Clew places by
/// itself each day the task is due (SPEC 2026-11-10). Moving it on the timeline changes
/// only that day. The start is one menu of quarter hours (user, 2026-11-18: the hour and
/// the minutes were two menus), indented like the reminder's second line.
struct SlotRow: View {
    @Binding var draft: SlotDraft

    /// The start as a time; the field keeps it on a quarter hour.
    private var start: Binding<TimeOfDay> {
        Binding(get: { TimeOfDay(hour: draft.hour, minute: draft.quarter * 15)! },
                set: { draft.hour = $0.hour; draft.quarter = $0.minute / 15 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("On the timeline", isOn: $draft.enabled)
                .frame(minHeight: CheckRow.height)
                .accessibilityLabel(Text("Put it on the timeline each day it is due"))
            if draft.enabled {
                AtForLine(time: start, minutes: $draft.minutes, lengths: TimeSlot.lengths)
                    .padding(.leading, 22)   // under the checkbox's text (design review: 20 was 1.5 pt short)
            }
        }
    }
}

/// "at [10:15] for [30 min]": a habit's slot, Edit's "On today's timeline" and a block's
/// Move to… read alike (user, 2026-11-18).
struct AtForLine: View {
    @Binding var time: TimeOfDay
    @Binding var minutes: Int
    let lengths: [Int]

    var body: some View {
        // On the text baseline, so the time's digits sit level with "at" and "for".
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("at")
            // Click the hour or the minutes; the arrow keys change it, the minutes by a
            // quarter hour.
            TimePicker(time: $time, quarterHours: true)
                .fixedSize()
                // The field reports no text baseline; its digits' baseline is 6 pt above its
                // bottom (measured), so they sit level with "at" and "for".
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 6 }
                .accessibilityLabel(Text("Start time"))
            Text("for").padding(.leading, 4)   // past the field's stepper (design review)
            Picker(selection: $minutes) {
                ForEach(lengths, id: \.self) { m in Text("\(m) min").tag(m) }
            } label: { EmptyView() }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(Text("Length"))
            Spacer()
        }
    }
}

/// Edit's "On today's timeline" (SPEC 2026-11-18): the row's right-click Put on
/// timeline… moved here. For a task that is not a habit, while the timeline is shown.
struct TodayTimelineRow: View {
    let model: AppModel
    @Binding var on: Bool
    @Binding var time: TimeOfDay
    @Binding var minutes: Int

    /// Lengths that fit before the timeline's end (4 a.m.), and the block's own length
    /// if it was resized by dragging to one not in the menu (review: a blank menu).
    var lengths: [Int] {
        guard let day = model.timeline else { return Clew.blockLengths }
        let room = max(TimelineMetrics.room(after: day.start(at: time, rolloverHour: model.rolloverHour), in: day),
                       Clew.blockStepMinutes)
        return Set(Clew.blockLengths + [ownLength].compactMap { $0 }).filter { $0 <= room }.sorted()
    }
    /// The block's length when Edit opened.
    var ownLength: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("On today's timeline", isOn: $on)
                .frame(minHeight: CheckRow.height)
                .accessibilityLabel(Text("Put it on today's timeline"))
                .debugFrame("onTimeline")
            if on {
                AtForLine(time: $time, minutes: $minutes, lengths: lengths)
                    .padding(.leading, 22)
            }
        }
        // Near 4 a.m. the default 30 minutes may not fit (review: Save failed at 3:45).
        .onChange(of: lengths, initial: true) { if let last = lengths.last, minutes > last { minutes = last } }
    }
}

/// "Remind me [18:00] [Today | Every day]": one gentle notification, today only or on
/// each day the item is in a list and not done (SPEC 2026-11-15).
struct ReminderRow: View {
    @Binding var enabled: Bool
    @Binding var time: TimeOfDay
    @Binding var today: Bool
    /// Today at a time already past: said under the row, and Save is refused.
    var passed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Remind me", isOn: $enabled)
                    .fixedSize()
                    .accessibilityLabel(Text("Remind me"))
                if enabled {
                    TimePicker(time: $time)
                        .fixedSize()
                        .accessibilityLabel(Text("Reminder time"))
                }
                Spacer()
            }
            .frame(minHeight: CheckRow.height)
            if enabled {
                // On its own line, under the switch's label, so "Remind me" never wraps.
                Picker(selection: $today) {
                    Text("Today").tag(true)
                    Text("Every day").tag(false)
                } label: {
                    Text("Repeat")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .padding(.leading, 20)
                .accessibilityLabel(Text("Remind today or every day"))
            }
            if passed {
                Text("That time has passed today.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct NotificationsOffNotice: View {
    var body: some View {
        HStack {
            Text("Notifications are off for Clew.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Turn on…") { NotificationsAdapter.openSystemSettings() }
                .accessibilityLabel(Text("Open notification settings"))
        }
    }
}
