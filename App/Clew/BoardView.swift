import AppKit
import ClewCore
import ClewDomain
import SwiftUI

/// Which part of each day the Board shows (SPEC "Board": the parts, *user*).
enum BoardPart: String, CaseIterable, Identifiable {
    case diary, notes, tasks, all
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .diary: "Diary"
        case .notes: "Notes"
        case .tasks: "Tasks"
        case .all: "All"
        }
    }

    var showsDiary: Bool { self == .diary || self == .all }
    var showsNotes: Bool { self == .notes || self == .all }
    var showsTasks: Bool { self == .tasks || self == .all }
}

/// Week or Month (SPEC "Board": Month, step 3).
enum BoardScope: String, CaseIterable, Identifiable {
    case week, month
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .week: "Week"
        case .month: "Month"
        }
    }
}

/// The Board window (SPEC "Board", 2026-12-15): a week of days side by side, Monday to
/// Sunday, or a month grid. Read only so far.
struct BoardView: View {
    static let windowID = "board"
    let model: AppModel

    @State private var days: [BoardDay] = []
    /// The cards that last took another place in a day (finished, taken back), which glide
    /// above those they pass, and how many times that day's cards did.
    @State private var gliding: [LocalDay: Set<UUID>] = [:]
    @State private var glides: [LocalDay: Int] = [:]
    /// Month: History's line for the month ("5 days all done · 7 priorities").
    @State private var monthLine: String?
    @State private var firstMonth: LocalDay?
    @State private var ownWindow = WindowRef()
    /// Moving (SPEC "Board", step 5): the places read with the days, and the drag.
    @State private var dragger = BoardDragger()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Motion (SPEC "Board": Motion): the zoom's days, one in Week and in Month.
    @Namespace private var zoomSpace
    /// The slide: the days' sideways shift (the swipe's too) and fade.
    @State private var shift: CGFloat = 0
    @State private var fade: Double = 1
    /// Where the slide in flight ends (the week's Monday, the month's 1st): a click while it
    /// runs moves this, so clicks never queue.
    @State private var turning: LocalDay?
    @State private var turnTask: Task<Void, Never>?
    /// The period rolls on a slide only (up going forward, down going back).
    @State private var rolls = false
    @State private var countsDown = false
    /// This swipe turned already: one week (or month) per swipe.
    @State private var swipeTurned = false
    /// A slide runs, from its start until it has come in: no swipe acts.
    @State private var sliding = false
    @State private var slideCount = 0
    /// This swipe began while a slide ran or a card was held: it does nothing until the
    /// fingers lift (review).
    @State private var swipeIgnored = false

    /// How many times slower the motion runs: checks set it to look mid-flight.
    static var motionScale: Double = 1
    #if DEBUG
    /// The cards' glide runs though the Mac has Reduce Motion on (GitHub's has), or doesn't
    /// though it is off: for its check.
    static var glideAnyway: Bool?
    #endif
    /// The swipe turns once the fingers have moved this far; where ‹ stops it gives this much.
    static let swipeTurn: CGFloat = 90
    static let swipeGive: CGFloat = 44
    #if DEBUG
    /// What moved, in order ("out +", "in", "zoom", "fade", "back", "cards"), for the checks.
    static var motionLog: [String] = []
    static func note(_ what: String) { motionLog.append(what) }
    #else
    static func note(_ what: String) {}
    #endif

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            shownDays
        }
        .coordinateSpace(name: BoardDragger.space)
        .onPreferenceChange(BoardTargetsKey.self) { targets in MainActor.assumeIsolated { dragger.targets = targets } }
        .onPreferenceChange(BoardSlotKey.self) { slot in MainActor.assumeIsolated { dragger.slot = slot } }
        // The card being dragged, over everything (SPEC "Board": the feel).
        .overlay(alignment: .topLeading) {
            if let drag = dragger.drag, let seen = dragger.seen {
                BoardLiftedCard(drag: drag, landing: dragger.landing.flatMap(dragger.place(for:)), today: seen)
            }
        }
        // Refusals (SPEC "Board", step 4): a short line at the foot that goes by itself.
        // A delete can be taken back for a few seconds, as in the menu and on the Notes page.
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                if let deleted = model.lastDeleted, !deleted.isStep {
                    undoLine(Text("Deleted “\(deleted.title)”"), label: Text("Undo deleting \(deleted.title)"),
                             key: "boardUndo:\(deleted.title)") { model.boardUndoDelete() }
                }
                if let last = model.lastTakenBack {
                    undoLine(Text("Not finished: “\(last.title)”"), label: Text("Undo: \(last.title) was finished"),
                             key: "boardUndoTake:\(last.title)") { model.boardUndoTakeBack() }
                }
                if model.lastDeletedNote != nil {
                    undoLine(Text("Deleted note"), label: Text("Undo deleting the note"), key: "boardUndoNote") { model.boardUndoDeleteNote() }
                }
                if let refusal = model.boardRefusal {
                    Text(verbatim: refusal)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.opacity)
                        .debugFrame("boardRefusal")
                }
            }
            .padding(.bottom, 14)
        }
        .animation(.easeOut(duration: 0.2), value: model.boardRefusal)
        .animation(.easeOut(duration: 0.2), value: model.lastDeleted?.id)
        .animation(.easeOut(duration: 0.2), value: model.lastDeletedNote)
        .animation(.easeOut(duration: 0.2), value: model.lastTakenBack?.taken)
        .frame(minWidth: 900, minHeight: 560)
        // Not restored at launch, as Settings: a menu bar app shows no window then.
        .background(NonRestorableWindow(ref: ownWindow))
        .onAppear { open() }
        // Closed mid-slide or mid-swipe: nothing left half-done for the next opening (review).
        .onDisappear {
            landTurn()
            swipeTurned = false
            swipeIgnored = false
        }
        // Fresh (SPEC "Board"): every refresh: Clew watches the store, so any change (the
        // menu, another Mac) and the rollover refresh the model; a window brought forward is
        // already current, so it needs no read of its own.
        .onChange(of: model.refreshGeneration) { _, _ in read() }
        // The + Add task box closes at the rollover (SPEC "Board", step 4).
        .onChange(of: model.today?.day) { _, _ in model.boardAdding = nil }
    }

    private func undoLine(_ text: Text, label: Text, key: String, undo: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            text.lineLimit(1).truncationMode(.middle)
            Button("Undo", action: undo)
                .buttonStyle(.borderless)
                .accessibilityLabel(label)
                .debugFrame(key)
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .frame(maxWidth: 420)
        .transition(.opacity)
    }

    // MARK: - The top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Picker(selection: Binding(get: { model.boardScope }, set: { show($0) })) {
                ForEach(BoardScope.allCases) { scope in Text(scope.title).tag(scope) }
            } label: { Text("View") }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(Text("View"))
                .debugFrame("boardScope")
            Text(verbatim: period)
                .font(.headline)
                // On a slide only the characters that change roll (SPEC "Board": Motion).
                .contentTransition(.numericText(countsDown: countsDown))
                .animation(rolls && !reduceMotion ? .smooth(duration: 0.3 * Self.motionScale) : nil, value: period)
                .fixedSize()
                .debugFrame("boardPeriod")
            // Month's line, here so the grid never moves with the part (*user*, 2026-12-17);
            // the first thing cut when the bar is narrow.
            if isMonth, model.boardPart.showsTasks, let monthLine {
                Text(verbatim: monthLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
                    .debugFrame("boardMonthLine")
            }
            Spacer(minLength: 8)
            Picker(selection: Binding(get: { model.boardPart }, set: { part in
                // The parts glide (SPEC "Board": Motion): what stays moves to its place, what goes
            // or comes fades and drifts a little. With Reduce Motion a plain fade.
            Self.note("part")
            withAnimation(reduceMotion ? .easeInOut(duration: 0.18 * Self.motionScale) : .smooth(duration: 0.32 * Self.motionScale)) {
                model.boardPart = part
            }
            })) {
                ForEach(BoardPart.allCases) { part in
                    Text(part.title).tag(part).debugFrame("boardPart:\(part.rawValue)")
                }
            } label: { Text("Show") }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(Text("Show"))
                .debugFrame("boardParts")
            HStack(spacing: 2) {
                Button { go(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                    .disabled(!canGoBack)
                    .accessibilityLabel(isMonth ? Text("Previous month") : Text("Previous week"))
                    .debugFrame("boardPrev")
                Button { go(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                    .accessibilityLabel(isMonth ? Text("Next month") : Text("Next week"))
                    .debugFrame("boardNext")
            }
            .buttonStyle(.borderless)
            Button("Today") { goToday() }
                .disabled(aimsAtToday)
                .accessibilityLabel(Text("Back to today"))
                .debugFrame("boardToday")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - The days

    /// Week or Month, sliding and fading as a whole (SPEC "Board": Motion); the swipe is
    /// watched over them, where they stand.
    private var shownDays: some View {
        ZStack {
            switch model.boardScope {
            case .week: week
            case .month: month
            }
        }
        .offset(x: shift)
        .opacity(fade)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .background(BoardSwipeWatch(onMove: swiped, onEnd: swipeEnded))
    }

    /// The zoom's shared days; none with Reduce Motion (a plain fade).
    private var zoom: Namespace.ID? { reduceMotion ? nil : zoomSpace }

    // MARK: - The week

    private var week: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.day) { i, day in
                if i > 0 { Divider() }
                BoardColumn(model: model, dragger: dragger, day: day, part: model.boardPart, today: today ?? day.day,
                            gliding: gliding[day.day] ?? [], glides: glides[day.day] ?? 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modifier(ZoomedDay(day: day.day, space: zoom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - The month

    private var month: some View {
        BoardMonthGrid(model: model, dragger: dragger,
                       month: model.boardMonth ?? MonthGrid.month(of: today ?? LocalDay(year: 2000, month: 1, day: 1)!),
                       days: days, part: model.boardPart, today: today, zoom: zoom) { day in
            // A day's cell shows its week (SPEC "Board": Month), zooming into it (Motion).
            zoomed {
                model.boardWeek = day.weekStart
                model.boardScope = .week
            }
        }
    }

    // MARK: - Reading

    private var today: LocalDay? { model.currentDay }
    private var isMonth: Bool { model.boardScope == .month }
    private var shown: LocalDay? { model.boardWeek }
    private var isTodaysWeek: Bool { shown == today?.weekStart }
    private var isTodaysMonth: Bool { today.map { model.boardMonth == MonthGrid.month(of: $0) } ?? false }
    /// Today is dimmed when today's week (or month) is shown, or the slide in flight ends
    /// there (review: a click on Today during a slide away was dropped).
    private var aimsAtToday: Bool {
        guard let today else { return true }
        return aim == (isMonth ? MonthGrid.month(of: today) : today.weekStart)
    }
    /// The week's Monday (Week) or the month's 1st (Month) shown, or where the slide in
    /// flight ends.
    private var aim: LocalDay? { turning ?? (isMonth ? model.boardMonth : shown) }
    /// ‹ stops at the week (or the month) holding the first of the first month with
    /// anything to show.
    private var canGoBack: Bool {
        guard let firstMonth, let aim else { return false }
        return isMonth ? aim > firstMonth : aim > firstMonth.weekStart
    }

    /// Opening: the week (or month) last shown while Clew runs, else today's.
    private func open() {
        if model.boardWeek == nil { model.boardWeek = today?.weekStart }
        if model.boardMonth == nil { model.boardMonth = today.map(MonthGrid.month(of:)) }
        read()
    }

    /// Week ⇄ Month (SPEC "Board": Month): today's when today's is shown, else the shown
    /// week's Monday's month, or the shown month's first week.
    private func show(_ scope: BoardScope) {
        guard scope != model.boardScope, let today else { return }
        zoomed {
            switch scope {
            case .month:
                model.boardMonth = MonthGrid.month(of: isTodaysWeek ? today : (shown ?? today))
            case .week:
                model.boardWeek = isTodaysMonth ? today.weekStart : (model.boardMonth ?? today).weekStart
            }
            model.boardScope = scope
        }
    }

    /// Week ⇄ Month (SPEC "Board": Motion): each day of the shown week moves between its
    /// column and its month cell while the rest fades; Reduce Motion: a plain fade. A slide
    /// in flight lands first.
    private func zoomed(_ change: () -> Void) {
        landTurn()
        rolls = false
        let k = Self.motionScale
        Self.note(reduceMotion ? "fade" : "zoom")
        withAnimation(reduceMotion ? .easeInOut(duration: 0.18 * k) : .smooth(duration: 0.4 * k)) {
            change()
            read()
        }
    }

    private func read() {
        if let read = model.boardTaskPlaces() {
            dragger.places = read.places
            dragger.seen = read.today
            dragger.reread(model: model)
        }
        // Every read: a restored backup or the oldest note emptied from Trash moves it
        // (review); four small queries.
        firstMonth = model.boardFirstMonth()
        if isMonth {
            guard let first = model.boardMonth else { return }
            let last = LocalDay(year: first.year, month: first.month, day: LocalDay.daysIn(month: first.month, year: first.year))!
            days = model.board(from: first, through: last) ?? []
            monthLine = model.daysMonth(year: first.year, month: first.month).flatMap(DaysSection.monthLine)
        } else {
            guard let start = model.boardWeek else { return }
            showWeek(model.board(from: start, through: start.adding(days: 6)) ?? [])
        }
    }

    /// A finished task's card goes up to the done ones, a taken back one goes down, and the
    /// cards between make room, all gliding there (SPEC "Board": Motion). Only that day's
    /// cards: anything else, and with Reduce Motion, is there at once.
    private func showWeek(_ read: [BoardDay]) {
        var still = reduceMotion
        #if DEBUG
        if let anyway = Self.glideAnyway { still = !anyway }
        #endif
        for (day, moved) in still ? [:] : BoardDay.changedPlace(from: days, to: read) {
            gliding[day] = moved
            glides[day, default: 0] += 1
            Self.note("cards")
        }
        days = read
    }

    private func go(_ n: Int, from drag: CGFloat = 0) {
        guard let aim, n > 0 || canGoBack else { return }
        turn(to: isMonth ? MonthGrid.adding(n, to: aim) : aim.adding(days: 7 * n), forward: n > 0, from: drag)
    }

    private func goToday() {
        guard let today, let aim else { return }
        let target = isMonth ? MonthGrid.month(of: today) : today.weekStart
        guard target != aim else { return }
        turn(to: target, forward: target > aim, from: 0)
    }

    /// The slide (SPEC "Board": Motion): out toward the side it leaves, the days swapped
    /// unseen, in from the other side; Reduce Motion: a fade out and in. A click while it
    /// runs only moves where it ends.
    private func turn(to target: LocalDay, forward click: Bool, from drag: CGFloat) {
        // Which way: from what shows, not from where an earlier click aimed (review: ›, ›, ‹
        // ends a week on, so it comes in from the right and rolls up).
        let showing = isMonth ? model.boardMonth : shown
        let forward = showing.map { target == $0 ? click : target > $0 } ?? click
        turning = target
        rolls = true
        sliding = true
        slideCount += 1
        let count = slideCount
        let k = Self.motionScale, calm = reduceMotion, way: CGFloat = forward ? 1 : -1
        turnTask?.cancel()
        Self.note(forward ? "out +" : "out -")
        withAnimation(.easeIn(duration: 0.14 * k)) {
            shift = calm ? 0 : drag - way * 28
            fade = 0
        }
        turnTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.14 * k))
            guard !Task.isCancelled, let target = turning else { return }
            countsDown = !forward
            if isMonth { model.boardMonth = target } else { model.boardWeek = target }
            turning = nil
            read()
            Self.note("in")
            withTransaction(Transaction(animation: nil)) { shift = calm ? 0 : way * 28 }
            // Drawn there first, then in.
            try? await Task.sleep(for: .seconds(max(0.02, 0.02 * k)))
            guard !Task.isCancelled else { return }
            withAnimation(calm ? .easeOut(duration: 0.15 * k) : .smooth(duration: 0.26 * k)) {
                shift = 0
                fade = 1
            }
            turnTask = nil
            // Come in: swipes act again (timed, so it can never stay on).
            try? await Task.sleep(for: .seconds(0.26 * k))
            if count == slideCount { sliding = false }
        }
    }

    /// A slide in flight ends at once (before a zoom).
    private func landTurn() {
        turnTask?.cancel()
        turnTask = nil
        if let target = turning {
            if isMonth { model.boardMonth = target } else { model.boardWeek = target }
            turning = nil
            read()
        }
        shift = 0
        fade = 1
        sliding = false
    }

    /// The swipe (SPEC "Board": Motion): the days follow the fingers (+ to the right), and
    /// turn once past `swipeTurn`; where ‹ stops they give a little. Reduce Motion: they
    /// turn without following.
    private func swiped(_ fingers: CGFloat) {
        guard !swipeTurned, !swipeIgnored else { return }
        guard !sliding, turning == nil, dragger.drag == nil else {
            swipeIgnored = true
            return
        }
        let forward = fingers < 0
        let wall = !forward && !canGoBack
        if !wall, abs(fingers) >= Self.swipeTurn {
            swipeTurned = true
            go(forward ? 1 : -1, from: reduceMotion ? 0 : shift)
            return
        }
        guard !reduceMotion else { return }
        let give = (fingers < 0 ? -1 : 1) * min(Self.swipeGive, abs(fingers) * 0.3)
        withTransaction(Transaction(animation: nil)) { shift = wall ? give : fingers }
    }

    /// The fingers lifted: unless it turned, the days spring back.
    private func swipeEnded() {
        defer {
            swipeTurned = false
            swipeIgnored = false
        }
        guard !swipeTurned, !swipeIgnored, !sliding, turning == nil, shift != 0 else { return }
        Self.note("back")
        withAnimation(.smooth(duration: 0.34 * Self.motionScale)) { shift = 0 }
    }

    /// "Dec 14 – 20, 2026", as the system writes a range of days; "December 2026".
    private var period: String {
        if isMonth { return model.boardMonth?.noon.formatted(.dateTime.month(.wide).year()) ?? "" }
        guard let start = shown else { return "" }
        return (start.noon..<start.adding(days: 6).noon).formatted(.interval.day().month(.abbreviated).year())
    }
}

/// One day of the week (SPEC "Board": Week).
private struct BoardColumn: View {
    let model: AppModel
    let dragger: BoardDragger
    let day: BoardDay
    let part: BoardPart
    let today: LocalDay
    let gliding: Set<UUID>
    let glides: Int

    /// Today's words as typed, until saved and read back.
    @State private var diaryDraft: String?
    @State private var diaryFocused = false
    /// The last save since the box took the keyboard took (its hint says "Saved").
    @State private var diarySaved = false
    @State private var diarySave: Task<Void, Never>?
    @State private var newTask = ""
    @FocusState private var addFocused: Bool

    private var isToday: Bool { day.when == .today }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A part's block coming or going (SPEC "Board": Motion): it fades and drifts down a
    /// little; with Reduce Motion it only fades.
    private var partFade: AnyTransition {
        reduceMotion ? .opacity
            : .opacity.combined(with: .offset(y: 6)).combined(with: .scale(scale: 0.97, anchor: .topLeading))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if isToday, part.showsDiary { faces.transition(partFade) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)
        }
        .background(isToday ? Color.accentColor.opacity(0.06) : .clear)
        // The day the dragged card would land on: a soft accent tint (SPEC "Board": Moving).
        .overlay {
            if dragger.landing == day.day {
                Rectangle().fill(Color.accentColor.opacity(0.10))
                    .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2))
                    .allowsHitTesting(false)
                    .debugFrame("boardLanding:\(day.day)")
            }
        }
        .boardTarget(day.day)
        .debugFrame("boardColumn:\(day.day)")
    }

    // MARK: Head

    private var head: some View {
        HStack(spacing: 6) {
            Text(day.day.noon.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            + Text(verbatim: " \(day.day.day)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isToday ? Color.accentColor : day.when == .later ? .secondary : .primary)
            Spacer(minLength: 4)
            if day.when != .later {
                if part.showsTasks, day.counts.total > 0 {
                    Text(verbatim: "\(day.counts.done)/\(day.counts.total)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .debugFrame("boardCount:\(day.day)")
                }
                BoardMark(day: day, part: part, tag: "board")
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: day.spokenHead(part: part, today: today)))
        .accessibilityAddTraits(.isHeader)
        .debugFrame("boardHead:\(day.day)")
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if part.showsDiary {
            // Today's box is swapped at once (its own .transition(.identity)), not glided.
            if isToday {
                diaryBox
            } else if let words = day.diary {
                Text(verbatim: words)
                    .font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(7)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .debugFrame("boardDiary:\(day.day)")
                    .transition(partFade)
            } else if part == .diary, day.when == .past {
                quiet(Text("No words this day.")).transition(partFade)
            }
        }
        // Today and later days always: + Add task is there (SPEC "Board", step 4).
        if part.showsTasks, !day.rows.isEmpty || day.when != .past {
            VStack(alignment: .leading, spacing: 4) {
                sectionTitle(day.when == .later ? Text("Planned") : Text("Tasks"))
                ForEach(day.cards) { row in
                    BoardMovable(model: model, dragger: dragger, row: row, day: day) {
                        BoardTaskCard(row: row, when: day.when, isBest: row.done && row.item.title == day.best,
                                      goal: goalCount(row), circle: circle(for: row), trailing: movedOn(row))
                    }
                    .debugFrame("boardTask:\(day.day):\(row.item.title)")
                    // The card glides as one: without it the circle and the blue, with animations
                    // of their own for a tick, would reach its new place before it (review).
                    .geometryGroup()
                    .zIndex(gliding.contains(row.id) ? 1 : 0)
                }
                // Where the dragged card will land: at the end (SPEC "Board": the feel).
                if dragger.landing == day.day, let drag = dragger.drag {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .frame(height: drag.size.height)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: BoardSlotKey.self, value: g.frame(in: .named(BoardDragger.space)))
                        })
                        .accessibilityHidden(true)
                        .debugFrame("boardSlot:\(day.day)")
                }
                if day.when != .past { adding }
            }
            .animation(.smooth(duration: 0.45 * BoardView.motionScale), value: glides)
            .transition(partFade)
        }
        if part.showsNotes {
            if !day.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if part == .all { sectionTitle(Text("Notes")) }
                    ForEach(day.notes) { note in
                        BoardNoteCard(note: note)
                            .boardMenu(BoardNoteMenu.items(note, model: model), key: "\(day.day):\(note.id)", actions: true, model: model)
                            .debugFrame("boardNote:\(day.day):\(note.text)")
                    }
                }
                .transition(partFade)
            } else if part == .notes, day.when == .past {
                quiet(Text("No notes.")).transition(partFade)
            }
        }
        if part.showsTasks, day.focusMinutes > 0 {
            Text("\(FocusSection.duration(day.focusMinutes)) focus")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .debugFrame("boardFocus:\(day.day)")
                .transition(partFade)
        }
        if part == .all, day.when == .past, day.isEmpty {
            quiet(Text("Nothing recorded.")).transition(partFade)
        }
    }

    // MARK: Working on it (SPEC "Board", step 4)

    /// Today's five faces, as Reflect's: a click picks one, on the picked one clears it.
    private var faces: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { level in
                let picked = day.level == level
                Button { model.boardFeeling(level, on: day.day) } label: {
                    FeelingFace(level: level, size: 19)
                        .padding(3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(picked ? Color.primary.opacity(0.12) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: Feeling.name(level)))
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityHint(picked ? Text("Click again to clear") : Text(verbatim: ""))
                .debugFrame("boardPick:\(level)\(picked ? ":on" : "")")
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    /// Today's few words: Reflect's box, saved half a second after typing stops and when
    /// the box goes (the window closes, the view, part or week changes).
    private var diaryBox: some View {
        let text = diaryDraft ?? storedWords
        return VStack(alignment: .trailing, spacing: 2) {
            // Diary: taller, the words are all it shows (SPEC "Board": the parts).
            NoteEditorField(text: Binding(get: { diaryDraft ?? storedWords }, set: { type($0) }),
                            placeholder: String(localized: "A few words about today…"),
                            maxLines: part == .diary ? 20 : 8, maxLength: DayDiary.maxLength,
                            font: NSFont.systemFont(ofSize: 12.5),
                            returnMakesNewLine: true, takesFocus: false, minLines: part == .diary ? 8 : 3,
                            onSubmit: {},
                            // Esc finishes: the box lets go of the keyboard, and the words save.
                            onCancel: { NSApp.keyWindow?.makeFirstResponder(nil) },
                            onFocus: { focused in
                                diaryFocused = focused
                                diarySaved = false
                                if !focused { saveDiary() }
                            },
                            endsOnClickAway: true)
                .padding(6)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityLabel(Text("A few words about today"))
                .debugFrame("boardDiaryBox")
            // Always there, so it showing nothing never moves what is below (*user*,
            // 2026-12-17): how to finish while typing, and the count near the end.
            HStack(spacing: 6) {
                if diaryFocused {
                    // "Saved" only after a save that took, since the box took the keyboard.
                    let saved = diarySaved && diaryDraft == nil
                    (saved ? Text("Saved · Esc to finish") : Text("Esc to finish"))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .debugFrame("boardDiaryHint:\(saved ? "saved" : "typing")")
                }
                Spacer(minLength: 0)
                if text.utf16.count >= DayDiary.maxLength - 100 {
                    Text(verbatim: "\(text.utf16.count)/\(DayDiary.maxLength)")
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(height: 13)
        }
        .onDisappear {
            saveDiary()
            diaryFocused = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in saveDiary() }
        // Made again when its height changes (Diary ↔ All): the field keeps its least
        // height from when it was made. Last, so the old one's onDisappear saves (review).
        .id(part == .diary)
        // Swapped at once even as the parts glide: the old box fading out would end
        // later and let go of the keyboard in the new one (review).
        .transition(.identity)
    }

    /// The words as stored: the model's, set at once when the Board saves (no flash of
    /// the older text before the board reads again).
    private var storedWords: String {
        model.feeling?.day == day.day ? (model.feeling?.diary ?? "") : (day.diary ?? "")
    }

    private func type(_ text: String) {
        guard DayDiary.fits(text) else { return }
        diaryDraft = text
        diarySaved = false
        diarySave?.cancel()
        diarySave = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            saveDiary()
        }
    }

    private func saveDiary() {
        diarySave?.cancel()
        diarySave = nil
        guard let text = diaryDraft else { return }
        let saved = model.boardSaveDiary(text, on: day.day)
        // Saved or refused, the draft goes: the box shows what is stored (review: a draft
        // left behind wrote over words saved later in Reflect). Typed since: kept.
        if diaryDraft == text {
            diaryDraft = nil
            diarySaved = saved
        }
    }

    /// + Add task: one box in the window at a time; Return adds and keeps it open,
    /// Escape or clicking away closes it and drops what was typed.
    @ViewBuilder
    private var adding: some View {
        if model.boardAdding == day.day {
            TextField(text: $newTask, prompt: Text("New task")) { Text(addLabel) }
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .focused($addFocused)
                .onSubmit {
                    if model.boardAdd(newTask, on: day.day) { newTask = "" }
                    addFocused = true
                }
                .onExitCommand { closeAdding() }
                .onChange(of: addFocused) { _, focused in if !focused { closeAdding() } }
                .onAppear { DispatchQueue.main.async { addFocused = true } }
                .accessibilityLabel(Text(addLabel))
                .debugFrame("boardAddField:\(day.day)")
        } else {
            Button {
                newTask = ""
                model.boardAdding = day.day
            } label: {
                Label("Add task", systemImage: "plus").font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
            .accessibilityLabel(Text(addLabel))
            .debugFrame("boardAdd:\(day.day)")
        }
    }

    private func closeAdding() {
        newTask = ""
        if model.boardAdding == day.day { model.boardAdding = nil }
    }

    private var addLabel: LocalizedStringResource {
        isToday ? "Add a task for today" : "Add a task for \(day.day.shortLabel)"
    }

    /// A goal's count on today's card (shown "3/30", read "3 of 30").
    /// A past "Not done" card whose task is now on Today or waiting for a day: where,
    /// quiet, at its end (SPEC "Board": Moving).
    private func movedOn(_ row: DayDetail.Row) -> BoardTaskCard.Trailing? {
        guard day.when == .past, !row.done, let place = dragger.places[row.item.id], place != .later,
              let seen = dragger.seen else { return nil }
        let name = BoardDayName.short(place, today: seen)
        return .init(text: "→ " + name, accent: false, key: "boardMovedOn:\(day.day):\(row.item.title):\(name)")
    }

    private func goalCount(_ row: DayDetail.Row) -> BoardTaskCard.Goal? {
        guard isToday, row.item.kind == .goal, let target = row.item.progress.target,
              let live = model.row(row.item.id) else { return nil }
        return .init(done: live.progressAmount, target: target)
    }

    /// What a card's circle does, if anything (SPEC "Board", step 4): today's as the
    /// menu's; on a past day, anything done is taken back (*user*, 2027-01-01), and what was
    /// not done is marked done for that day (2027-01-02).
    private func circle(for row: DayDetail.Row) -> BoardTaskCard.Circle? {
        circleAction(for: row).map { c in
            BoardTaskCard.Circle(label: c.label, key: "boardCircle:\(day.day):\(row.item.title)", action: c.action)
        }
    }

    private func circleAction(for row: DayDetail.Row) -> BoardTaskCard.Circle? {
        let id = row.item.id, title = row.item.title
        switch day.when {
        case .today:
            if row.item.kind == .goal {
                if model.row(id)?.isGoalReached == true { return nil }
                let n = goalCount(row).map { String(localized: "\($0.done) of \($0.target)") } ?? ""
                return .init(label: String(localized: "Add one to \(title), \(n)")) { model.boardTap(id) }
            }
            return .init(label: row.done ? String(localized: "Mark \(title) not done") : String(localized: "Mark \(title) done")) {
                model.boardTap(id)
            }
        case .past:
            let date = day.day.shortLabel
            if row.done {
                guard row.canTakeBack else { return nil }
                let label = row.item.kind == .goal ? String(localized: "Take back the last of \(title) on \(date)")
                    : String(localized: "Take back \(title) on \(date)")
                return .init(label: label) { model.boardTakeBack(row.item, day: day.day) }
            }
            guard row.canMarkDone else { return nil }
            let label = switch row.item.kind {
            case .habit: String(localized: "Make up \(title) for \(date)")
            case .goal: String(localized: "Add one to \(title) on \(date)")
            case .once, .link: String(localized: "Mark \(title) done on \(date)")
            }
            return .init(label: label) { model.boardMarkDone(row.item, day: day.day) }
        case .later:
            return nil
        }
    }

    private func sectionTitle(_ text: Text) -> some View {
        text.font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func quiet(_ text: Text) -> some View {
        text.font(.system(size: 11.5)).foregroundStyle(.tertiary).padding(.top, 4).padding(.leading, 2)
            .debugFrame("boardQuiet:\(day.day)")
    }
}

extension BoardDay {
    /// "Today, Wednesday, December 16: 2 of 3 done, Happy": the counts in Tasks and All,
    /// the face's name in Diary and All (SPEC "Board": the parts).
    func spokenHead(part: BoardPart, today: LocalDay) -> String {
        var s = (when == .today ? String(localized: "Today, ") : "") + DaysSection.wideDate(day, today: today)
        if when != .later, part.showsTasks, counts.total > 0 { s += ": " + DaysSection.spokenCounts(counts) }
        if part == .diary || part == .all, let level { s += ", " + Feeling.name(level) }
        return s
    }
}

/// A day's mark, the same in Week and Month (SPEC "Board": the parts): All the ring with
/// the face inside, as History draws it; Tasks the ring alone (the face is Diary's);
/// Diary the face alone; Notes nothing; a later day nothing.
private struct BoardMark: View {
    let day: BoardDay
    let part: BoardPart
    /// The debug frames' prefix ("board", "boardCell").
    let tag: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if day.when != .later {
            if part.showsTasks {
                // A task moved on or off: the ring crossfades to its new count (step 5).
                DayRingMark(counts: day.counts.total > 0 ? day.counts : nil, level: part == .all ? day.level : nil,
                            day: day.day, tag: tag)
                    .id("\(day.counts.done)/\(day.counts.total)")
                    .transition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: "\(day.counts.done)/\(day.counts.total)")
            } else if part == .diary, let level = day.level {
                FeelingFace(level: level, size: 18).frame(width: 22, height: 22).debugFrame("\(tag)Face:\(day.day)")
            }
        }
    }
}

/// The month (SPEC "Board": Month, step 3): the month's line, the weekday names from
/// Monday, then the month's days in rows of seven; the cells outside it blank.
struct BoardMonthGrid: View {
    let model: AppModel
    let dragger: BoardDragger
    let month: LocalDay
    let days: [BoardDay]
    let part: BoardPart
    let today: LocalDay?
    /// The zoom's shared days (SPEC "Board": Motion); nil with Reduce Motion.
    let zoom: Namespace.ID?
    let open: (LocalDay) -> Void

    private var rows: [[LocalDay?]] {
        var cells = MonthGrid.cells(of: month, firstWeekday: 2)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    var body: some View {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Self.weekdayNames, id: \.self) { name in
                    Text(verbatim: name)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .debugFrame("boardWeekday:\(name)")
                }
            }
            // As the grid below, so each name sits over its column's dates.
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Divider() }
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { j in
                            if j > 0 { Divider() }
                            Group {
                                if let d = row[j], let day = byDay[d] {
                                    BoardMonthCell(model: model, dragger: dragger, day: day, part: part, today: today ?? d) { open(d) }
                                        .boardTarget(d)
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            // A blank cell is its day too, so a week across the month's edge
                            // zooms whole.
                            .modifier(ZoomedDay(day: Self.day(in: row, at: j), space: zoom))
                        }
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The day at `j` in a row of the grid, the blank cells' too (a row always holds a day).
    static func day(in row: [LocalDay?], at j: Int) -> LocalDay {
        if let d = row[j] { return d }
        let (i, d) = row.enumerated().first { $0.element != nil }.map { ($0.offset, $0.element!) } ?? (0, LocalDay(year: 2000, month: 1, day: 1)!)
        return d.adding(days: j - i)
    }

    /// The short weekday names, Monday first, as the system writes them.
    static var weekdayNames: [String] {
        let names = Calendar.current.shortWeekdaySymbols                    // Sunday first
        return Array(names.dropFirst()) + [names[0]]
    }
}

/// One day of the month: its date and mark, then one-line lines for the part, "+N more"
/// when they do not fit (*user*, 2026-12-16). A click shows its week.
struct BoardMonthCell: View {
    let model: AppModel
    let dragger: BoardDragger
    let day: BoardDay
    let part: BoardPart
    let today: LocalDay
    let open: () -> Void

    struct Line {
        /// Who it is: the task's or note's id ("words" for the words), so a line keeps
        /// its identity (and a drag its task) when the lines change (review).
        let id: String
        /// Its debug key ("words", or the task's or note's text; two may share one).
        let key: String
        let text: String
        let spoken: String
        let style: AnyShapeStyle
        /// A task's line: it can move as its card does.
        var row: DayDetail.Row? = nil
        /// A note's line: its right-click, as its card's.
        var note: QuickNote? = nil
        /// The words and notes wrap to three lines; tasks are one (*user*, 2026-12-17).
        var maxLines = 1
    }

    static let lineHeight: CGFloat = 15
    static let font = NSFont.systemFont(ofSize: 11.5)
    /// One line of wrapped text at that size, as SwiftUI draws it (14 points; the text
    /// system's default line height is a point less, which clipped the last line; review).
    static let fontLine = (font.ascender - font.descender + font.leading).rounded(.up)

    /// How many lines `text` takes at `width`, up to `max`.
    static func lineCount(_ text: String, width: CGFloat, max: Int) -> Int {
        guard max > 1, width > 0 else { return 1 }
        let h = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: [.font: font]).height
        return Swift.max(1, Swift.min(max, Int((h / fontLine).rounded(.up))))
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(verbatim: "\(day.day.day)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(day.when == .today ? Color.accentColor : day.when == .later ? .secondary : .primary)
                    Spacer(minLength: 2)
                    BoardMark(day: day, part: part, tag: "boardCell")
                }
                .frame(height: 22)
                if part == .diary {
                    // As many lines as the cell holds, the last cut with … (*user*, 2026-12-17).
                    GeometryReader { g in
                        if let words = day.diary {
                            Text(verbatim: words)
                                .font(.system(size: 11.5))
                                .lineLimit(max(1, Int(g.size.height / Self.fontLine)))
                                .truncationMode(.tail)
                                .frame(width: g.size.width, alignment: .topLeading)
                                .debugFrame("boardCellWords:\(day.day)")
                        }
                    }
                    .debugFrame("boardCellWordsBox:\(day.day)")
                    .clipped()
                } else {
                    fitting
                    if let counts = countLine {
                        Text(verbatim: counts)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .debugFrame("boardCellCounts:\(day.day)")
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(day.when == .today ? Color.accentColor.opacity(0.06) : .clear)
            .overlay {
                if dragger.landing == day.day {
                    Rectangle().fill(Color.accentColor.opacity(0.10))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2))
                        .allowsHitTesting(false)
                        .debugFrame("boardLanding:\(day.day)")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A button still, its label in place of its content (as History's day cells).
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityHint(Text("Shows its week"))
        .debugFrame("boardCell:\(day.day)")
    }

    /// As many lines as fit, the last place given to "+N more" when some are left out.
    private var fitting: some View {
        GeometryReader { g in
            let all = lines
            let heights = all.map { Self.lineCount($0.text, width: g.size.width, max: $0.maxLines) }
            let fit = max(0, Int(g.size.height / Self.lineHeight))
            let allotted = Self.allot(heights, fit: fit)
            let shown = allotted.count
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(zip(all.prefix(shown), allotted)), id: \.0.id) { line, n in
                    lineView(line, lines: n)
                        .debugFrame("boardLine:\(day.day):\(line.key)")
                }
                // Not even "+N more" fits in a cell this short: nothing (review).
                if fit > 0, shown < all.count {
                    Text("+\(all.count - shown) more")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(height: Self.lineHeight, alignment: .leading)
                        .debugFrame("boardMore:\(day.day):\(all.count - shown)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipped()
    }

    /// The lines each shown line gets, given each one's height in lines and the cell's
    /// room: all when they fit; else in order, one line kept for "+N more" while others
    /// follow, the last one shown cut to the room left (a short cell shows the start of
    /// a long note, not only "+1 more"; review).
    static func allot(_ heights: [Int], fit: Int) -> [Int] {
        if heights.reduce(0, +) <= fit { return heights }
        var out: [Int] = []
        var used = 0
        for (i, h) in heights.enumerated() {
            let room = fit - used - (i == heights.count - 1 ? 0 : 1)
            if room < 1 { break }
            let n = min(h, room)
            out.append(n)
            used += n
            if n < h { break }
        }
        return out
    }

    @ViewBuilder
    private func lineView(_ line: Line, lines: Int) -> some View {
        let text = Text(verbatim: line.text)
            .font(.system(size: 11.5))
            .foregroundStyle(line.style)
            .lineLimit(lines)
            .truncationMode(.tail)
            .debugFrame("boardLineText:\(day.day):\(line.key)")
            .frame(height: Self.lineHeight * CGFloat(lines), alignment: .topLeading)
        if let note = line.note {
            text.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .boardMenu(BoardNoteMenu.items(note, model: model), key: "\(day.day):\(note.id)", actions: false, model: model)
        } else if let row = line.row {
            // Only visible task lines move; the cell stays one button for VoiceOver.
            BoardMovable(model: model, dragger: dragger, row: row, day: day, actions: false) {
                text.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
        } else {
            text
        }
    }

    /// What the part lists, one line each (SPEC "Board": Month).
    private var lines: [Line] {
        var out: [Line] = []
        if part == .all, let words = day.diary {
            out.append(Line(id: "words", key: "words", text: words, spoken: words, style: AnyShapeStyle(.primary), maxLines: 3))
        }
        if part == .tasks || (part == .all && day.when == .later) {
            for row in day.when == .later ? day.rows : day.cards {
                let style = row.done ? AnyShapeStyle(.secondary) : day.when == .past ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)
                let state = day.when == .later ? "" : ", " + (row.done ? String(localized: "done") : String(localized: "not done"))
                out.append(Line(id: row.item.id.uuidString, key: row.item.title, text: (row.done ? "✓ " : "○ ") + row.item.title,
                                spoken: row.item.title + state, style: style, row: row))
            }
        }
        if part == .notes {
            for note in day.notes {
                out.append(Line(id: note.id.uuidString, key: note.text, text: note.text, spoken: note.text,
                                style: AnyShapeStyle(.primary), note: note, maxLines: 3))
            }
        }
        return out
    }

    /// All: "4/6 done · 1 note", each half only when more than 0.
    private var countLine: String? {
        guard part == .all else { return nil }
        var parts: [String] = []
        if day.when != .later, day.counts.total > 0 { parts.append(String(localized: "\(day.counts.done)/\(day.counts.total) done")) }
        let n = day.notes.count
        if n > 0 { parts.append(n == 1 ? String(localized: "1 note") : String(localized: "\(n) notes")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var spoken: String {
        var s = day.spokenHead(part: part, today: today)
        let shown = part == .diary ? (day.diary.map { [$0] } ?? []) : lines.map(\.spoken) + (countLine.map { [$0] } ?? [])
        if !shown.isEmpty { s += ". " + shown.joined(separator: "; ") }
        return s
    }
}

/// A task on the board, drawn as History's rows are (SPEC "Board": Tasks).
struct BoardTaskCard: View {
    /// A circle that does something, and what VoiceOver calls it.
    struct Circle {
        let label: String
        /// Its debug key ("boardCircle:<day>:<title>").
        var key = ""
        let action: () -> Void
    }

    let row: DayDetail.Row
    let when: BoardDay.When
    let isBest: Bool
    /// A goal on today's card: its count.
    struct Goal {
        let done: Int
        let target: Int
        var reached: Bool { done >= target }
    }
    var goal: Goal? = nil
    var circle: Circle? = nil
    /// Quiet text at the card's end: where a past task went, or where a dragged card
    /// would go (in the accent colour).
    struct Trailing {
        let text: String
        let accent: Bool
        let key: String
    }
    var trailing: Trailing? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let circle {
                Button(action: circle.action) { mark.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: circle.label))
                    .debugFrame(circle.key)
            } else {
                mark.accessibilityHidden(true)
            }
            Group {
                (isBest ? Text(Image(systemName: "star.fill")).foregroundStyle(PriorityGold.color) + Text(verbatim: " ") : Text(verbatim: ""))
                    + Text(verbatim: row.item.title)
                    + (goal.map { Text(verbatim: "  \($0.done)/\($0.target)").foregroundStyle(.secondary).font(.system(size: 11).monospacedDigit()) }
                        ?? Text(verbatim: ""))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken))
            Spacer(minLength: 0)
            if let trailing {
                Text(verbatim: trailing.text)
                    .font(.system(size: 11))
                    .foregroundStyle(trailing.accent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .fixedSize()
                    .debugFrame(trailing.key)
            }
            if row.item.kind == .habit {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(row.done ? AnyShapeStyle(.secondary) : when == .past ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
        .lineLimit(3)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            BoardCardBackground()
            BoardInk(done: row.done, key: circle.map { $0.key.replacingOccurrences(of: "boardCircle:", with: "boardInk:") } ?? "")
        }
        .accessibilityElement(children: .contain)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mark: some View {
        Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 12))
            .foregroundStyle(row.priority ? PriorityGold.color : row.done ? Color.accentColor : Color.secondary)
            // The circle fills with its check as the ink drops (SPEC "Board": Motion).
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(.smooth(duration: 0.3 * BoardView.motionScale), value: row.done)
    }

    private var spoken: String {
        var parts = [row.item.title]
        // A reached goal: "Read, reached" (SPEC "Board": VoiceOver).
        if let goal {
            if goal.reached { return row.item.title + ", " + String(localized: "reached") }
            parts.append(String(localized: "\(goal.done) of \(goal.target)"))
        }
        if row.priority { parts.append(String(localized: "priority")) }
        if isBest { parts.append(String(localized: "best")) }
        if row.item.kind == .habit { parts.append(String(localized: "habit")) }
        if when != .later { parts.append(row.done ? String(localized: "done") : String(localized: "not done")) }
        if let trailing, !trailing.accent { parts.append(trailing.text) }
        return parts.joined(separator: ", ")
    }
}

/// A note on the board: its text, then its time and what it was written during.
private struct BoardNoteCard: View {
    let note: QuickNote

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: note.text)
                    .font(.system(size: 12))
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: line)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: note.text + ", " + line))
            Spacer(minLength: 0)
            if let state {
                state.font(.system(size: 11)).foregroundStyle(.tertiary).debugFrame("boardNoteState:\(note.text)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BoardCardBackground())
        .accessibilityElement(children: .contain)
    }

    /// A note made a task: where it went; done without one: Done (as the Notes page).
    private var state: Text? {
        switch note.madeTo {
        case .today: Text(verbatim: "→ ") + Text("Today")
        case .later: Text(verbatim: "→ ") + Text("Later")
        case nil: note.doneAt != nil ? Text("Done") : nil
        }
    }

    private var line: String {
        let time = note.createdAt.formatted(date: .omitted, time: .shortened)
        guard let during = note.duringTitle else { return time }
        return time + " · " + String(localized: "During: \(during)")
    }
}

/// A note's right-click, as the Notes page's (SPEC "Board": a note's right-click).
@MainActor enum BoardNoteMenu {
    static func items(_ note: QuickNote, model: AppModel) -> [BoardMenuItem] {
        var items: [BoardMenuItem] = []
        if note.isOpen {
            items.append(BoardMenuItem(id: "Add to Today", title: "Add to Today") { model.boardMakeTask(fromNote: note.id, in: .today) })
            items.append(BoardMenuItem(id: "Add to Later", title: "Add to Later") { model.boardMakeTask(fromNote: note.id, in: .later) })
        }
        items.append(BoardMenuItem(id: "Delete", title: "Delete", destructive: true, divided: !items.isEmpty) { model.boardDeleteNote(note.id) })
        return items
    }
}

/// The ink drop (SPEC "Board": Motion; *user*, 2026-12-17): a done task's card is the menu
/// bar's blue (its progress fill: the accent colour at 18%). Ticked, the blue spreads from
/// the circle across the card and stays; unticked, it fades. With Reduce Motion it fades in.
private struct BoardInk: View {
    let done: Bool
    /// "boardInk:<day>:<title>" on a card whose circle acts, for the checks.
    let key: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the circle's middle sits on the card (its padding and the 12 pt symbol).
    static let from = CGPoint(x: 14.5, y: 13)

    var body: some View {
        let k = BoardView.motionScale
        GeometryReader { g in
            let reach = 2 * hypot(max(g.size.width - Self.from.x, Self.from.x), max(g.size.height - Self.from.y, Self.from.y))
            Circle()
                .fill(Color.accentColor.opacity(0.18))
                .frame(width: reach, height: reach)
                .background { if !key.isEmpty { Color.clear.debugFrame(key + ":drop") } }
                .modifier(BoardInkSpread(amount: done || reduceMotion ? 1 : 0, key: key))
                // Spreads on a tick. On an untick it holds its size while the blue fades
                // (0.18 s), then is ready again: a curve that stays near its start until the
                // end (a zero-length step ignores its delay and shrank it at once).
                .animation(done ? .smooth(duration: 0.56 * k) : .timingCurve(1, 0, 1, 0, duration: 0.27 * k), value: done)
                .position(Self.from)
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .opacity(done ? 1 : 0)
        .animation(reduceMotion ? .easeInOut(duration: 0.2 * k) : done ? .easeOut(duration: 0.12 * k) : .easeOut(duration: 0.18 * k), value: done)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // No branch around the ink: a branch would remake it on each tick, and the blue
        // would appear at once instead of spreading (review).
        .background { if done, !key.isEmpty { Color.clear.debugFrame(key) } }
    }
}

/// The drop's size, 0 (at the circle) to 1 (over the card). Its body runs at each step of
/// an animation, so the checks can log the spread (`BoardInkSpread.log`).
struct BoardInkSpread: ViewModifier, Animatable {
    var amount: CGFloat
    let key: String
    nonisolated var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }
    #if DEBUG
    static var log: [String: [CGFloat]] = [:]
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        // Only for a key a check asked for: nothing piles up in everyday Debug use (review).
        Self.log[key]?.append(amount)
        #endif
        return content.scaleEffect(max(amount, 0.001))
    }
}

/// A card's face: the window's background, a hairline and a faint shadow.
private struct BoardCardBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
    }
}

/// The zoom (SPEC "Board": Motion): a day's column and its month cell are one, so Week ⇄
/// Month moves each from one to the other. None with Reduce Motion (a plain fade).
private struct ZoomedDay: ViewModifier {
    let day: LocalDay
    let space: Namespace.ID?

    func body(content: Content) -> some View {
        if let space { content.matchedGeometryEffect(id: day, in: space) } else { content }
    }
}

/// The Board's swipe (SPEC "Board": Motion): a trackpad's two-finger sideways swipe over the
/// days, told as it goes (how far the fingers have moved sideways, + to the right) and when
/// they lift. A mostly upright swipe, a mouse wheel and the swipe's momentum tell nothing
/// (as the timeline's `SwipeWatch`).
struct BoardSwipeWatch: NSViewRepresentable {
    let onMove: (CGFloat) -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> WatchView {
        let view = WatchView()
        view.onMove = onMove
        view.onEnd = onEnd
        return view
    }

    func updateNSView(_ view: WatchView, context: Context) {
        view.onMove = onMove
        view.onEnd = onEnd
    }

    static func dismantleNSView(_ view: WatchView, coordinator: ()) { view.stop() }

    final class WatchView: NSView {
        var onMove: ((CGFloat) -> Void)?
        var onEnd: (() -> Void)?
        private var monitor: Any?
        private var sideways: CGFloat = 0
        private var upDown: CGFloat = 0
        private var following = false

        private var away: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
            // ⌘Tab mid-swipe: its end goes to another app, so it ends here (review).
            away = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lift() }
            }
        }

        /// The fingers are gone, whatever told it.
        private func lift() {
            if following { onEnd?() }
            following = false
        }

        private func handle(_ event: NSEvent) {
            // A trackpad's own swipe only: it has a phase; its momentum does not count.
            guard let mine = window, event.momentumPhase.isEmpty, !event.phase.isEmpty else { return }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                if following { onEnd?() }
                following = false
                return
            }
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                // The last swipe's end never came (review): it ends now.
                if following { onEnd?() }
                sideways = 0
                upDown = 0
                following = false
            }
            // A trackpad's swipe has its window; one made in code has none and a screen
            // location: it counts while this window shows and the location is on the days.
            let windowless = event.window == nil
            guard event.window === mine || (windowless && mine.isVisible) else { return }
            let inWindow = windowless ? mine.convertPoint(fromScreen: event.locationInWindow) : event.locationInWindow
            guard following || bounds.contains(convert(inWindow, from: nil)) else { return }
            // The fingers' own direction, whatever the natural-scrolling setting.
            sideways += event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            upDown += abs(event.scrollingDeltaY)
            if !following {
                guard abs(sideways) >= 4, abs(sideways) > 2 * upDown else { return }
                following = true
            }
            onMove?(sideways)
        }

        /// Only watches: clicks and scrolls go to the days above it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stop() {
            lift()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let away { NotificationCenter.default.removeObserver(away) }
            away = nil
        }
    }
}
