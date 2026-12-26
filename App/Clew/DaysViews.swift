import ClewCore
import ClewDomain
import SwiftUI

/// Settings › History (SPEC "Days: a month of rings", 2026-12-07): a month of
/// days, each drawn as the menu bar ring, and the selected day's tasks under it.
struct DaysSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again (Settings came forward).
    let reads: Int

    /// The first of the month shown.
    @State private var shown: LocalDay?
    @State private var data: DaysMonth?
    @State private var selected: LocalDay?
    @State private var detail: DayDetail?

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let data {
                header(data)
                LazyVGrid(columns: Self.columns, spacing: 4) {
                    ForEach(Self.weekdays, id: \.self) { name in
                        Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .accessibilityHidden(true)
                    // Each cell is its month's own: a month change makes new cells, not
                    // old ones showing other days.
                    ForEach(Array(MonthGrid.cells(of: data.first, firstWeekday: 2).enumerated()), id: \.offset) { i, day in
                        Group {
                            if let day { cell(day, in: data) } else { Color.clear.frame(height: 46) }
                        }
                        .id("\(data.first)#\(i)")
                    }
                }
                if let detail {
                    Divider().padding(.top, 2)
                    DayDetailView(detail: detail, today: data.today)
                        .debugFrame("daysDetail:\(detail.day)")
                        .id(detail.day)
                }
            }
        }
        .padding(.vertical, 4)
        // Opening the pane: today's month, today selected if it has a ring.
        .onAppear { open() }
        .onChange(of: reads) { _, _ in read(keeping: true) }
        // Today changed (a tick in the menu): today's cell follows the menu bar.
        .onChange(of: model.today) { _, _ in read(keeping: true) }
        // Beside the Board: a day changed there shows here at once (SPEC "Board", step 4).
        .onChange(of: model.refreshGeneration) { _, _ in read(keeping: true) }
        // Today's face given or changed in the menu (GPT 6.3 review).
        .onChange(of: model.feeling) { _, _ in read(keeping: true) }
    }

    private func header(_ data: DaysMonth) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: data.first.noon.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                Spacer()
                Button { go(-1) } label: { Image(systemName: "chevron.left") }
                    .disabled(!data.canGoBack)
                    .accessibilityLabel(Text("Previous month"))
                    .debugFrame("daysPrev")
                Button { go(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(!data.canGoForward)
                    .accessibilityLabel(Text("Next month"))
                    .debugFrame("daysNext")
            }
            .buttonStyle(.borderless)
            if let line = Self.monthLine(data) {
                Text(verbatim: line).font(.callout).foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: line.replacingOccurrences(of: " · ", with: ", ")))
            }
        }
    }

    @ViewBuilder
    private func cell(_ day: LocalDay, in data: DaysMonth) -> some View {
        let counts = data.days[day]
        let level = data.feelings[day]
        let isToday = day == data.today
        let content = VStack(spacing: 3) {
            Text(verbatim: "\(day.day)")
                .font(.system(size: 11, weight: isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? AnyShapeStyle(Color.accentColor)
                                 : day > data.today ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            DayRingMark(counts: counts, level: level, day: day, tag: "days")
        }
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(selected == day ? Color.accentColor.opacity(0.14) : .clear))
        .contentShape(Rectangle())
        .debugFrame("daysCell:\(day)")
        if let counts {
            Button { select(day) } label: { content }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: Self.spoken(day, counts: counts, today: data.today)
                                         + (level.map { ", " + Feeling.name($0) } ?? "")
                                         + (data.bests[day].map { ", " + String(localized: "best: \($0)") } ?? "")))
                .accessibilityAddTraits(selected == day ? .isSelected : [])
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: (isToday ? String(localized: "Today, ") : "") + Self.wideDate(day, today: data.today)
                                         + (level.map { ", " + Feeling.name($0) } ?? "")))
        }
    }

    // MARK: - Reading

    private func open() {
        guard let today = model.currentDay else { return }
        load(MonthGrid.month(of: today))
        selected = data?.openingSelection
        loadDetail()
    }

    private func read(keeping: Bool) {
        guard let shown else { return open() }
        load(shown)
        selected = data?.keeping(selected)
        loadDetail()
    }

    private func go(_ n: Int) {
        guard let shown else { return }
        load(MonthGrid.adding(n, to: shown))
        selected = data?.keeping(selected)
        loadDetail()
    }

    private func select(_ day: LocalDay) {
        selected = day
        loadDetail()
    }

    /// Reads `month`, then moves it inside the first month with a ring and today's.
    private func load(_ month: LocalDay) {
        guard var next = model.daysMonth(year: month.year, month: month.month) else { return }
        let inside = DaysMonth.clamped(month, firstMonth: next.firstMonth, today: next.today)
        if inside != month, let moved = model.daysMonth(year: inside.year, month: inside.month) { next = moved }
        data = next
        shown = next.first
    }

    private func loadDetail() {
        detail = selected.flatMap { model.dayDetail($0) }
    }

    // MARK: - Words

    /// Mon … Sun in the user's language, Monday first.
    static var weekdays: [String] {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        return Array(symbols[1...] + symbols[..<1])
    }

    /// "12 days all done · 9 priorities"; nil when both are 0.
    static func monthLine(_ data: DaysMonth) -> String? {
        var parts: [String] = []
        let all = data.daysAllDone, gold = data.prioritiesDone
        if all > 0 { parts.append(all == 1 ? String(localized: "1 day all done") : String(localized: "\(all) days all done")) }
        if gold > 0 { parts.append(gold == 1 ? String(localized: "1 priority") : String(localized: "\(gold) priorities")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Wednesday, November 18" ("…, 2025" when not this year).
    static func wideDate(_ day: LocalDay, today: LocalDay) -> String {
        day.year == today.year ? day.noon.formatted(.dateTime.weekday(.wide).month(.wide).day())
                               : day.noon.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    /// "4 of 5 done" or "all 5 done", then the priorities when any.
    static func spokenCounts(_ c: DayCounts) -> String {
        var s = c.allDone ? String(localized: "all \(c.total) done") : String(localized: "\(c.done) of \(c.total) done")
        if c.gold > 0 { s += ", " + String(localized: "priorities done: \(c.gold)") }
        return s
    }

    /// "Today, Monday, December 7: 4 of 5 done, priorities done: 1".
    static func spoken(_ day: LocalDay, counts: DayCounts, today: LocalDay) -> String {
        (day == today ? String(localized: "Today, ") : "") + wideDate(day, today: today) + ": " + spokenCounts(counts)
    }
}

/// A day's ring as History draws it (SPEC "Days" and "How did today feel?"), its face
/// inside when it has a level; also the Board's (SPEC "Board"). `tag` names its debug
/// frames ("daysFace:<day>").
struct DayRingMark: View {
    let counts: DayCounts?
    let level: Int?
    let day: LocalDay
    let tag: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let counts, let level, counts.allDone {
                // All done with a face (SPEC "How did today feel?", option 3): a closed
                // ring in the text colour, the face inside; no ✓, no fill.
                Circle().strokeBorder(.primary, lineWidth: 2.4)
                    .frame(width: 17, height: 17)
                    .overlay { FeelingFace(level: level, size: 20 * 0.78, circle: false) }
                    .debugFrame("\(tag)Face:\(day)")
                    .debugFrame("\(tag)ClosedRing:\(day)")
            } else if let ring = counts?.ring {
                let image = MenuBarRingImage.image(ring, size: 20, dark: scheme == .dark)
                Group {
                    if image.isTemplate {
                        Image(nsImage: image).renderingMode(.template).foregroundStyle(.primary)
                    } else {
                        Image(nsImage: image)
                    }
                }
                .overlay {
                    if let level {
                        FeelingFace(level: level, size: 20 * 0.78, circle: false).debugFrame("\(tag)Face:\(day)")
                    }
                }
                .debugFrame("\(tag)Ring:\(day)")
            } else if let level {
                // A face and no ring: the face with its circle, at ring size.
                FeelingFace(level: level, size: 20).debugFrame("\(tag)Face:\(day)").debugFrame("\(tag)FaceOnly:\(day)")
            } else {
                Color.clear
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// The selected day under the grid: its line, then its tasks as Today's list draws them.
struct DayDetailView: View {
    let detail: DayDetail
    let today: LocalDay

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: line).font(.callout).foregroundStyle(.secondary)
                .accessibilityLabel(Text(verbatim: spokenLine))
            // That day's few words, as written (SPEC "A few words", *user* 2026-12-15).
            if let diary = detail.diary {
                Text(verbatim: diary)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.vertical, 2)
                    .debugFrame("daysDiary:\(detail.day)")
            }
            ForEach(detail.rows) { row in
                HStack(spacing: 8) {
                    Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(row.priority ? PriorityGold.color : row.done ? Color.accentColor : Color.secondary)
                    Text(verbatim: row.item.shownTitle)
                        .italic(row.item.isErased)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(row.done ? .secondary : .primary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: Self.spokenRow(row)))
                .debugFrame("daysRow:\(row.item.shownTitle)")
            }
        }
    }

    /// "Wed, Nov 18 · 4 of 5 done · 1 h 20 min focus" (the year when not this year).
    private var line: String {
        let date = detail.day.year == today.year
            ? SettingsView.dayText(detail.day)
            : detail.day.noon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        var parts = [date, String(localized: "\(detail.counts.done) of \(detail.counts.total) done")]
        if detail.focusMinutes > 0 {
            parts.append(String(localized: "\(FocusSection.duration(detail.focusMinutes)) focus"))
        }
        // "· Happy · Best: Walk" (SPEC "How did today feel?").
        if let level = detail.level { parts.append(Feeling.name(level)) }
        if let best = detail.best { parts.append(String(localized: "Best: \(best)")) }
        return parts.joined(separator: " · ")
    }

    private var spokenLine: String {
        var s = DaysSection.spoken(detail.day, counts: detail.counts, today: today)
        if detail.focusMinutes > 0 {
            let wide = Duration.seconds(detail.focusMinutes * 60)
                .formatted(.units(allowed: [.hours, .minutes], width: .wide))
            s += ", " + String(localized: "\(wide) of focus")
        }
        if let level = detail.level { s += ", " + Feeling.name(level) }
        if let best = detail.best { s += ", " + String(localized: "best: \(best)") }
        return s
    }

    static func spokenRow(_ row: DayDetail.Row) -> String {
        var parts = [row.item.shownTitle]
        if row.priority { parts.append(String(localized: "priority")) }
        parts.append(row.done ? String(localized: "done") : String(localized: "not done"))
        return parts.joined(separator: ", ")
    }
}
