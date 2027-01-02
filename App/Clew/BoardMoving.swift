import ClewCore
import ClewDomain
import SwiftUI

// Moving tasks on the Board (SPEC "Board": Moving, step 5): a card (or a Month task
// line) is dragged by a gesture inside the window, as the timeline's blocks are, so only
// the Board's own cards are ever taken; or moved by its right-click menu and VoiceOver
// actions.

/// A place's name: on a card while dragged ("Fri 18") and when spoken ("Thu, Dec 17").
enum BoardDayName {
    static func short(_ place: TaskPlace, today: LocalDay) -> String {
        switch place {
        case .today: String(localized: "Today")
        case .later: String(localized: "Later")
        case .day(let day):
            day == today.adding(days: 1) ? String(localized: "Tomorrow")
                : day.noon.formatted(.dateTime.weekday(.abbreviated).day())
        }
    }

    static func spoken(_ place: TaskPlace, today: LocalDay) -> String {
        switch place {
        case .today: String(localized: "Today")
        case .later: String(localized: "Later")
        case .day(let day):
            day == today.adding(days: 1) ? String(localized: "Tomorrow")
                : day.year == today.year ? day.noon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                : day.noon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        }
    }
}

/// The Move items a card's menu and its VoiceOver actions offer (SPEC "Board": Moving).
enum BoardMoveItem: Hashable {
    case today, tomorrow, aDay, later

    static func items(from: TaskPlace, seen: LocalDay) -> [BoardMoveItem] {
        var items: [BoardMoveItem] = []
        if from != .today { items.append(.today) }
        if from != .day(seen.adding(days: 1)) { items.append(.tomorrow) }
        items.append(.aDay)
        if from != .later { items.append(.later) }
        return items
    }
}

/// A card being dragged: what it is, where it was picked up, and where the pointer is,
/// in the Board's coordinate space.
struct BoardDrag: Equatable {
    let row: DayDetail.Row
    let from: TaskPlace
    let sourceDay: LocalDay
    /// The pointer's offset inside the card, and the card's size.
    let grab: CGSize
    let size: CGSize
    let start: CGPoint
    var location: CGPoint
    /// Dropped: flying to its slot or back; no more targets.
    var settling = false
    /// Where it was dropped, kept while it flies (the tint and slot stay).
    var landed: LocalDay?
}

/// The Board's moving: the places read with its days, the drag under way, and the days'
/// frames to drop on.
@MainActor @Observable final class BoardDragger {
    /// Each task that can have a day, and where it is (read with the board).
    var places: [UUID: TaskPlace] = [:]
    /// The day the places were read on: every move carries it (a rollover refuses).
    var seen: LocalDay?
    var drag: BoardDrag?
    /// The columns' (Week) or cells' (Month) frames, and Week's landing slot.
    @ObservationIgnored var targets: [LocalDay: CGRect] = [:]
    @ObservationIgnored var slot: CGRect?
    /// A drag dropped because its task changed while held: the same gesture lifts
    /// nothing more until it ends.
    @ObservationIgnored var cancelled: (UUID, LocalDay)?
    /// The drop's flight, in seconds (the check slows it to look mid-flight on a slow CI).
    nonisolated(unsafe) static var settle: Double = 0.25

    static let space = "board"

    /// Where a row on `day` can move from, or nil: a task with a place, and on a past
    /// day only a "Not done" card.
    func place(of row: DayDetail.Row, on day: BoardDay) -> TaskPlace? {
        // A done card's task has no place (ticked), so only "Not done" past cards lift.
        places[row.item.id]
    }

    /// The place a day stands for.
    func place(for day: LocalDay) -> TaskPlace? {
        guard let seen, day >= seen else { return nil }
        return day == seen ? .today : .day(day)
    }

    /// The day under the pointer that would take the card: today or later, and not its
    /// place now. Past days and the card's own never light up.
    var landing: LocalDay? {
        guard let drag else { return nil }
        if drag.settling { return drag.landed }
        guard let day = targets.first(where: { $0.value.contains(drag.location) })?.key,
              let to = place(for: day), to != drag.from else { return nil }
        return day
    }

    func changed(_ row: DayDetail.Row, from: TaskPlace, on day: LocalDay, frame: CGRect, _ value: DragGesture.Value) {
        if drag?.settling == true { return }
        if let (id, source) = cancelled, id == row.item.id, source == day { return }
        if let drag, drag.row.item.id != row.item.id || drag.sourceDay != day { return }
        if drag == nil {
            let grab = CGSize(width: value.startLocation.x - frame.minX, height: value.startLocation.y - frame.minY)
            drag = BoardDrag(row: row, from: from, sourceDay: day, grab: grab, size: frame.size,
                             start: value.startLocation, location: value.location)
        } else {
            drag?.location = value.location
        }
    }

    /// Dropped: on a day that takes it, it flies to the slot and moves; otherwise it
    /// slides back (as macOS does). Reduce Motion: at once.
    /// Read again: a held card whose task is no longer where it was picked up from
    /// (ticked, deleted, moved elsewhere) drops out: "This task has changed." (review).
    func reread(model: AppModel) {
        guard let d = drag, !d.settling, places[d.row.item.id] != d.from else { return }
        cancelled = (d.row.item.id, d.sourceDay)
        drag = nil
        model.boardSay(String(localized: "This task has changed."))
    }

    /// A gesture over (ended or cancelled): its card can lift again.
    func gestureOver(_ row: DayDetail.Row, on day: LocalDay) {
        if let (id, source) = cancelled, id == row.item.id, source == day { cancelled = nil }
        if let d = drag, !d.settling, d.row.item.id == row.item.id, d.sourceDay == day { drag = nil }
    }

    func ended(model: AppModel, reduceMotion: Bool) {
        guard let d = drag, !d.settling, let seen else { drag = nil; return }
        let day = landing
        // Taken: into Week's slot, or (Month, no slot) where it was dropped; not taken:
        // back where it came from (review: Month's drops flew back first).
        var end = day == nil ? d.start : d.location
        if day != nil, let slot, slot.width > 0 {
            end = CGPoint(x: slot.minX + d.grab.width, y: slot.minY + d.grab.height)
        }
        let move: () -> Void = {
            guard let day, let to = self.place(for: day) else { return }
            model.boardMove(d.row.item.id, title: d.row.item.title, from: d.from, to: to, seen: seen)
        }
        drag?.settling = true
        drag?.landed = day
        guard !reduceMotion else {
            move()
            drag = nil
            return
        }
        // The slot and tint stay while it flies (it flies into the landing day).
        withAnimation(.spring(duration: Self.settle, bounce: 0.2)) { drag?.location = end }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.settle))
            move()
            self.drag = nil
        }
    }
}

/// The days' frames, reported up to the Board (Week's columns, Month's cells).
struct BoardTargetsKey: PreferenceKey {
    static let defaultValue: [LocalDay: CGRect] = [:]
    static func reduce(value: inout [LocalDay: CGRect], nextValue: () -> [LocalDay: CGRect]) {
        value.merge(nextValue()) { a, _ in a }
    }
}

/// Week's landing slot's frame.
struct BoardSlotKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = value ?? nextValue() }
}

extension View {
    /// Reports this view's frame as `day`'s drop target.
    func boardTarget(_ day: LocalDay) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: BoardTargetsKey.self, value: [day: g.frame(in: .named(BoardDragger.space))])
        })
    }
}

/// One right-click item on the Board; the same list gives the VoiceOver actions, and the
/// check picks from it (a right-click menu cannot be driven).
struct BoardMenuItem: Identifiable {
    /// Its English name, for the check ("Delete").
    let id: String
    let title: LocalizedStringKey
    var destructive = false
    /// Below a line (Delete, as the menu's).
    var divided = false
    let action: @MainActor () -> Void
}

extension View {
    /// The right-click menu and, when `actions`, the VoiceOver actions from `items`; a
    /// check's pick for `key` runs the item it names (DEBUG).
    func boardMenu(_ items: [BoardMenuItem], key: String, actions: Bool, model: AppModel) -> some View {
        contextMenu {
            ForEach(items) { item in
                if item.divided { Divider() }
                Button(item.title, role: item.destructive ? .destructive : nil, action: item.action)
            }
        }
        .accessibilityActions {
            if actions { ForEach(items) { item in Button(item.title, action: item.action) } }
        }
        #if DEBUG
        .onChange(of: model.boardMenuPick) { _, pick in
            guard let pick, pick.key == key else { return }
            model.boardMenuPick = nil
            // Its line and red as well as its name (Delete's), so the check sees them.
            model.boardMenuOffered = items.map { ($0.divided ? "— " : "") + $0.id + ($0.destructive ? " !" : "") }
            items.first { $0.id == pick.item }?.action()
        }
        #endif
    }
}

/// A card or Month line of a task: dragged when it can move, and right-clicked (or by
/// VoiceOver actions) to move it or delete it, as the menu's Edit (*user*, 2026-12-17).
struct BoardMovable<Content: View>: View {
    let model: AppModel
    let dragger: BoardDragger
    let row: DayDetail.Row
    let day: BoardDay
    /// VoiceOver actions here (Week's cards); Month's cells are one button each.
    var actions = true
    @ViewBuilder let content: () -> Content

    @State private var frame: CGRect = .zero
    @State private var pickingDay = false
    /// True while this card's drag gesture lasts: reset when it ends or is cancelled
    /// (the window losing focus mid-drag calls no onEnded), so a lifted card never stays.
    @GestureState private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var from: TaskPlace? { dragger.place(of: row, on: day) }
    private var seen: LocalDay? { dragger.seen }
    private var isLifted: Bool { dragger.drag?.row.item.id == row.item.id && dragger.drag?.sourceDay == day.day }

    var body: some View {
        Group { movable }
            // Its task changed elsewhere: the day picker closes (a held card is dropped
            // by the board's read, BoardDragger.reread).
            .onChange(of: from) { pickingDay = false }
            .boardMenu(menu, key: "\(day.day):\(row.item.id)", actions: actions, model: model)
    }

    /// Move to … where it can go, Not finished for one done that day, then Delete for every
    /// task (SPEC "Board": Moving, Not finished).
    private var menu: [BoardMenuItem] {
        var items: [BoardMenuItem] = []
        if let from, let seen {
            for item in BoardMoveItem.items(from: from, seen: seen) {
                switch item {
                case .today: items.append(BoardMenuItem(id: "Move to Today", title: "Move to Today") { move(from, .today, seen) })
                case .tomorrow: items.append(BoardMenuItem(id: "Move to Tomorrow", title: "Move to Tomorrow") { move(from, .day(seen.adding(days: 1)), seen) })
                case .aDay: items.append(BoardMenuItem(id: "Move to a Day…", title: "Move to a Day…") { pickingDay = true })
                case .later: items.append(BoardMenuItem(id: "Move to Later", title: "Move to Later") { move(from, .later, seen) })
                }
            }
        }
        if day.when == .past, row.canTakeBack {
            items.append(BoardMenuItem(id: "Not finished", title: "Not finished") { model.boardTakeBack(row.item, day: day.day) })
        } else if day.when == .today, let live = model.row(row.item.id), live.lastTickToday != nil, live.progressAmount > 0 {
            items.append(BoardMenuItem(id: "Not finished", title: "Not finished") { model.boardNotFinished(row.item.id) })
        }
        items.append(BoardMenuItem(id: "Delete", title: "Delete", destructive: true, divided: !items.isEmpty) { model.boardDelete(row.item.id) })
        return items
    }

    /// One view whether it can move or not, so a tick that makes it unmovable (a once task
    /// done) keeps the card and lets its ink spread (review): the gesture is off instead.
    private var movable: some View {
        let canMove = from != nil && seen != nil
        return content()
            .opacity(isLifted ? 0.35 : 1)
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.frame(in: .named(BoardDragger.space)), initial: true) { _, f in frame = f }
            })
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(BoardDragger.space))
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { value in
                    guard let from else { return }
                    dragger.changed(row, from: from, on: day.day, frame: frame, value)
                }
                .onEnded { _ in dragger.ended(model: model, reduceMotion: reduceMotion) },
                including: canMove ? .all : .subviews)
            .onChange(of: dragging) { _, now in if !now { dragger.gestureOver(row, on: day.day) } }
            // Gone mid-drag (pushed under "+N more" in Month), or no longer movable: its
            // gesture ends with it, so nothing is left lifted or refused (review).
            .onDisappear { dragger.gestureOver(row, on: day.day) }
            .onChange(of: canMove) { _, now in
                if !now {
                    dragger.gestureOver(row, on: day.day)
                    pickingDay = false
                }
            }
            .popover(isPresented: $pickingDay, arrowEdge: .trailing) {
                if let from, let seen { picker(from: from, seen: seen) }
            }
            // Closed at the rollover and when the board shows something else (SPEC).
            .onChange(of: model.today?.day) { pickingDay = false }
            .onChange(of: model.boardScope) { pickingDay = false }
            .onChange(of: model.boardPart) { pickingDay = false }
            .onChange(of: model.boardWeek) { pickingDay = false }
            .onChange(of: model.boardMonth) { pickingDay = false }
    }

    private func picker(from: TaskPlace, seen: LocalDay) -> some View {
        let first = seen.adding(days: 1)
        var current: LocalDay { if case .day(let d) = from { d } else { first } }
        var hasDay: Bool { if case .day = from { true } else { false } }
        return MonthCalendar(selection: Binding(get: { current }, set: { picked in
            // Its own day does nothing: the calendar stays open (SPEC).
            guard TaskPlace.day(picked) != from else { return }
            pickingDay = false
            move(from, .day(picked), seen)
        }), first: first, marksSelection: hasDay)
        .frame(width: 260)
        .padding(12)
        .debugFrame("boardDayPicker")
    }

    private func move(_ from: TaskPlace, _ to: TaskPlace, _ seen: LocalDay) {
        model.boardMove(row.item.id, title: row.item.title, from: from, to: to, seen: seen)
    }
}

/// The card under the pointer while dragged: tilted about 2°, a little larger, a deeper
/// shadow, and the day it would go to after its title (SPEC "Board": the feel).
struct BoardLiftedCard: View {
    let drag: BoardDrag
    let landing: TaskPlace?
    let today: LocalDay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BoardTaskCard(row: drag.row, when: .today, isBest: false,
                      trailing: landing.map { BoardTaskCard.Trailing(text: "→ " + BoardDayName.short($0, today: today), accent: true,
                                                                     key: "boardLiftedTo:\(BoardDayName.short($0, today: today))") })
            // Its own width at least, wider for the day after its title (not wrapped).
            .frame(minWidth: max(drag.size.width, 150), alignment: .leading)
            .fixedSize()
            .scaleEffect(reduceMotion ? 1 : 1.03)
            .rotationEffect(.degrees(-2))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
            .debugFrame("boardLifted")
            // Placed by layout (not .offset, which moves only the drawing), so its frame is
            // where it is drawn; a pointer near the window's edge: the rest by offset.
            .padding(.leading, max(0, x))
            .padding(.top, max(0, y))
            .offset(x: min(0, x), y: min(0, y))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var x: CGFloat { drag.location.x - drag.grab.width }
    private var y: CGFloat { drag.location.y - drag.grab.height }
}

