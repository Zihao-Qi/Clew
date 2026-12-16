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

/// The Board window (SPEC "Board", 2026-12-15): a week of days side by side, Monday to
/// Sunday. Step 2: read only.
struct BoardView: View {
    static let windowID = "board"
    let model: AppModel

    @State private var days: [BoardDay] = []
    @State private var firstMonth: LocalDay?
    /// The day `firstMonth` was read on: read again only when the day changes.
    @State private var readOn: LocalDay?
    @State private var ownWindow = WindowRef()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            week
        }
        .frame(minWidth: 900, minHeight: 560)
        // Not restored at launch, as Settings: a menu bar app shows no window then.
        .background(NonRestorableWindow(ref: ownWindow))
        .onAppear { open() }
        // Fresh (SPEC "Board"): every refresh: Clew watches the store, so any change (the
        // menu, another Mac) and the rollover refresh the model; a window brought forward is
        // already current, so it needs no read of its own.
        .onChange(of: model.refreshGeneration) { _, _ in read() }
    }

    // MARK: - The top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Text(verbatim: period)
                .font(.headline)
                .debugFrame("boardPeriod")
            Spacer()
            Picker(selection: Binding(get: { model.boardPart }, set: { model.boardPart = $0 })) {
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
                    .accessibilityLabel(Text("Previous week"))
                    .debugFrame("boardPrev")
                Button { go(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                    .accessibilityLabel(Text("Next week"))
                    .debugFrame("boardNext")
            }
            .buttonStyle(.borderless)
            Button("Today") { goToday() }
                .disabled(isTodaysWeek)
                .accessibilityLabel(Text("Back to today"))
                .debugFrame("boardToday")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - The week

    private var week: some View {
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.day) { i, day in
                if i > 0 { Divider() }
                BoardColumn(day: day, part: model.boardPart, today: today ?? day.day)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Reading

    private var today: LocalDay? { model.currentDay }
    private var shown: LocalDay? { model.boardWeek }
    private var isTodaysWeek: Bool { shown == today?.weekStart }
    /// ‹ stops at the week holding the first of the first month with anything to show.
    private var canGoBack: Bool {
        guard let shown, let firstMonth else { return false }
        return shown > firstMonth.weekStart
    }

    /// Opening: the week last shown while Clew runs, else today's.
    private func open() {
        if model.boardWeek == nil { model.boardWeek = today?.weekStart }
        readOn = nil
        read()
    }

    private func read() {
        if readOn == nil || readOn != today {
            firstMonth = model.boardFirstMonth()
            readOn = today
        }
        guard let start = model.boardWeek else { return }
        days = model.board(from: start, through: start.adding(days: 6)) ?? []
    }

    private func go(_ weeks: Int) {
        guard let shown else { return }
        if weeks < 0, !canGoBack { return }
        model.boardWeek = shown.adding(days: 7 * weeks)
        read()
    }

    private func goToday() {
        model.boardWeek = today?.weekStart
        read()
    }

    /// "Dec 14 – 20, 2026", as the system writes a range of days.
    private var period: String {
        guard let start = shown else { return "" }
        return (start.noon..<start.adding(days: 6).noon).formatted(.interval.day().month(.abbreviated).year())
    }
}

/// One day of the week (SPEC "Board": Week).
private struct BoardColumn: View {
    let day: BoardDay
    let part: BoardPart
    let today: LocalDay

    private var isToday: Bool { day.when == .today }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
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
                if part.showsTasks {
                    // Tasks: the ring alone (the face is Diary's); All: as History draws it.
                    DayRingMark(counts: day.counts.total > 0 ? day.counts : nil, level: part == .all ? day.level : nil,
                                day: day.day, tag: "board")
                } else if part == .diary, let level = day.level {
                    // Diary: the face, no ring; Notes: neither (SPEC "Board": the parts).
                    FeelingFace(level: level, size: 18).frame(width: 22, height: 22).debugFrame("boardFace:\(day.day)")
                }
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spokenHead))
        .accessibilityAddTraits(.isHeader)
        .debugFrame("boardHead:\(day.day)")
    }

    private var spokenHead: String {
        var s = (isToday ? String(localized: "Today, ") : "") + DaysSection.wideDate(day.day, today: today)
        if day.when != .later, part.showsTasks, day.counts.total > 0 { s += ": " + DaysSection.spokenCounts(day.counts) }
        if part == .diary || part == .all, let level = day.level { s += ", " + Feeling.name(level) }
        return s
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if part.showsDiary {
            if let words = day.diary {
                Text(verbatim: words)
                    .font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(7)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .debugFrame("boardDiary:\(day.day)")
            } else if part == .diary, day.when == .past {
                quiet(Text("No words this day."))
            }
        }
        if part.showsTasks, !day.rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                sectionTitle(day.when == .later ? Text("Planned") : Text("Tasks"))
                ForEach(day.cards) { row in
                    BoardTaskCard(row: row, when: day.when, isBest: row.done && row.item.title == day.best)
                        .debugFrame("boardTask:\(day.day):\(row.item.title)")
                }
            }
        }
        if part.showsNotes {
            if !day.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if part == .all { sectionTitle(Text("Notes")) }
                    ForEach(day.notes) { note in
                        BoardNoteCard(note: note).debugFrame("boardNote:\(day.day):\(note.text)")
                    }
                }
            } else if part == .notes, day.when == .past {
                quiet(Text("No notes."))
            }
        }
        if part.showsTasks, day.focusMinutes > 0 {
            Text("\(FocusSection.duration(day.focusMinutes)) focus")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .debugFrame("boardFocus:\(day.day)")
        }
        if part == .all, day.when == .past, day.isEmpty {
            quiet(Text("Nothing recorded."))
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

/// A task on the board, drawn as History's rows are (SPEC "Board": Tasks).
private struct BoardTaskCard: View {
    let row: DayDetail.Row
    let when: BoardDay.When
    let isBest: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 12))
                .foregroundStyle(row.priority ? PriorityGold.color : row.done ? Color.accentColor : Color.secondary)
            (isBest ? Text(Image(systemName: "star.fill")).foregroundStyle(PriorityGold.color) + Text(verbatim: " ") : Text(verbatim: ""))
                + Text(row.item.title)
            Spacer(minLength: 0)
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
        .background(BoardCardBackground())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var spoken: String {
        var parts = [row.item.title]
        if row.priority { parts.append(String(localized: "priority")) }
        if isBest { parts.append(String(localized: "best")) }
        if row.item.kind == .habit { parts.append(String(localized: "habit")) }
        if when != .later { parts.append(row.done ? String(localized: "done") : String(localized: "not done")) }
        return parts.joined(separator: ", ")
    }
}

/// A note on the board: its text, then its time and what it was written during.
private struct BoardNoteCard: View {
    let note: QuickNote

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: note.text)
                .font(.system(size: 12))
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: line)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BoardCardBackground())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: note.text + ", " + line))
    }

    private var line: String {
        let time = note.createdAt.formatted(date: .omitted, time: .shortened)
        guard let during = note.duringTitle else { return time }
        return time + " · " + String(localized: "During: \(during)")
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
