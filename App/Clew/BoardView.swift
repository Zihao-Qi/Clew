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
    /// Month: History's line for the month ("5 days all done · 7 priorities").
    @State private var monthLine: String?
    @State private var firstMonth: LocalDay?
    @State private var ownWindow = WindowRef()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            switch model.boardScope {
            case .week: week
            case .month: month
            }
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
                    .accessibilityLabel(isMonth ? Text("Previous month") : Text("Previous week"))
                    .debugFrame("boardPrev")
                Button { go(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                    .accessibilityLabel(isMonth ? Text("Next month") : Text("Next week"))
                    .debugFrame("boardNext")
            }
            .buttonStyle(.borderless)
            Button("Today") { goToday() }
                .disabled(isMonth ? isTodaysMonth : isTodaysWeek)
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

    // MARK: - The month

    private var month: some View {
        BoardMonthGrid(month: model.boardMonth ?? MonthGrid.month(of: today ?? LocalDay(year: 2000, month: 1, day: 1)!),
                       days: days, part: model.boardPart, today: today,
                       line: model.boardPart.showsTasks ? monthLine : nil) { day in
            // A day's cell shows its week (SPEC "Board": Month).
            model.boardWeek = day.weekStart
            model.boardScope = .week
            read()
        }
    }

    // MARK: - Reading

    private var today: LocalDay? { model.currentDay }
    private var isMonth: Bool { model.boardScope == .month }
    private var shown: LocalDay? { model.boardWeek }
    private var isTodaysWeek: Bool { shown == today?.weekStart }
    private var isTodaysMonth: Bool { today.map { model.boardMonth == MonthGrid.month(of: $0) } ?? false }
    /// ‹ stops at the week (or the month) holding the first of the first month with
    /// anything to show.
    private var canGoBack: Bool {
        guard let firstMonth else { return false }
        if isMonth { return (model.boardMonth.map { $0 > firstMonth }) ?? false }
        guard let shown else { return false }
        return shown > firstMonth.weekStart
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
        switch scope {
        case .month:
            model.boardMonth = MonthGrid.month(of: isTodaysWeek ? today : (shown ?? today))
        case .week:
            model.boardWeek = isTodaysMonth ? today.weekStart : (model.boardMonth ?? today).weekStart
        }
        model.boardScope = scope
        read()
    }

    private func read() {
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
            days = model.board(from: start, through: start.adding(days: 6)) ?? []
        }
    }

    private func go(_ n: Int) {
        if n < 0, !canGoBack { return }
        if isMonth {
            guard let m = model.boardMonth else { return }
            model.boardMonth = MonthGrid.adding(n, to: m)
        } else {
            guard let shown else { return }
            model.boardWeek = shown.adding(days: 7 * n)
        }
        read()
    }

    private func goToday() {
        if isMonth { model.boardMonth = today.map(MonthGrid.month(of:)) } else { model.boardWeek = today?.weekStart }
        read()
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

    var body: some View {
        if day.when != .later {
            if part.showsTasks {
                DayRingMark(counts: day.counts.total > 0 ? day.counts : nil, level: part == .all ? day.level : nil,
                            day: day.day, tag: tag)
            } else if part == .diary, let level = day.level {
                FeelingFace(level: level, size: 18).frame(width: 22, height: 22).debugFrame("\(tag)Face:\(day.day)")
            }
        }
    }
}

/// The month (SPEC "Board": Month, step 3): the month's line, the weekday names from
/// Monday, then the month's days in rows of seven; the cells outside it blank.
struct BoardMonthGrid: View {
    let month: LocalDay
    let days: [BoardDay]
    let part: BoardPart
    let today: LocalDay?
    let line: String?
    let open: (LocalDay) -> Void

    private var rows: [[LocalDay?]] {
        var cells = MonthGrid.cells(of: month, firstWeekday: 2)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    var body: some View {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(spacing: 0) {
            if let line {
                Text(verbatim: line)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .debugFrame("boardMonthLine")
            }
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
                                    BoardMonthCell(day: day, part: part, today: today ?? d) { open(d) }
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    /// The short weekday names, Monday first, as the system writes them.
    static var weekdayNames: [String] {
        let names = Calendar.current.shortWeekdaySymbols                    // Sunday first
        return Array(names.dropFirst()) + [names[0]]
    }
}

/// One day of the month: its date and mark, then one-line lines for the part, "+N more"
/// when they do not fit (*user*, 2026-12-16). A click shows its week.
private struct BoardMonthCell: View {
    let day: BoardDay
    let part: BoardPart
    let today: LocalDay
    let open: () -> Void

    struct Line {
        /// Its debug key ("words", or the task's or note's text; two may share one).
        let key: String
        let text: String
        let spoken: String
        let style: AnyShapeStyle
    }

    static let lineHeight: CGFloat = 15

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
                    if let words = day.diary {
                        Text(verbatim: words)
                            .font(.system(size: 11.5))
                            .lineLimit(4)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .debugFrame("boardCellWords:\(day.day)")
                    }
                    Spacer(minLength: 0)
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
            let fit = max(0, Int(g.size.height / Self.lineHeight))
            let shown = all.count <= fit ? all.count : max(0, fit - 1)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(all.prefix(shown).enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line.text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(line.style)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(height: Self.lineHeight, alignment: .leading)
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

    /// What the part lists, one line each (SPEC "Board": Month).
    private var lines: [Line] {
        var out: [Line] = []
        if part == .all, let words = day.diary {
            let first = words.split(whereSeparator: \.isNewline).first.map(String.init) ?? words
            out.append(Line(key: "words", text: first, spoken: words, style: AnyShapeStyle(.primary)))
        }
        if part == .tasks || (part == .all && day.when == .later) {
            for row in day.when == .later ? day.rows : day.cards {
                let style = row.done ? AnyShapeStyle(.secondary) : day.when == .past ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary)
                let state = day.when == .later ? "" : ", " + (row.done ? String(localized: "done") : String(localized: "not done"))
                out.append(Line(key: row.item.title, text: (row.done ? "✓ " : "○ ") + row.item.title,
                                spoken: row.item.title + state, style: style))
            }
        }
        if part == .notes {
            for note in day.notes {
                let first = note.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? note.text
                out.append(Line(key: note.text, text: first, spoken: note.text, style: AnyShapeStyle(.primary)))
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
