import ClewCore
import ClewDomain
import SwiftUI

// Making up a missed day (SPEC 2026-12-02): a habit or goal done on an earlier day but
// not ticked then is added later, for that day, in Edit or from the details heatmap.

extension LocalDay {
    /// "Tue, Dec 1".
    var shortLabel: String { noon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
}

/// One earlier day: Mark done (a habit) or an amount and Add (a goal), what was added
/// later for that day with Remove, and why not when something is refused. Acts at once.
struct MakeUpDayView: View {
    let model: AppModel
    let item: Item
    /// Fixed: a new day is a new view (`.id(day)` where it is used).
    let day: LocalDay

    @State private var missed: MissedDay?
    /// As typed: Add reads it as it is now (no Return needed) and is off while it is not
    /// a number of at least 1 (SPEC).
    @State private var text = "1"
    @State private var refusal: String?

    private var amount: Int? { Int(text.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 1 ? $0 : nil } }

    private var isGoal: Bool { item.kind == .goal }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isGoal {
                HStack(spacing: 8) {
                    TextField(text: $text) { Text("Amount") }
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .onSubmit(add)                       // Return adds (the field takes it, not Save)
                        .accessibilityLabel(Text("Amount"))
                        .debugFrame("makeUpAmount:\(day)")
                    Button("Add", action: add)
                        .disabled(amount == nil)
                        .debugFrame("makeUpAdd:\(day)")
                        .accessibilityLabel(Text("Add for \(day.shortLabel)"))
                    Spacer(minLength: 0)
                }
            } else if let missed, missed.tickedOnTheDay > 0 {
                Text("Done on \(day.shortLabel)").font(.callout).foregroundStyle(.secondary)
            } else if missed?.added.isEmpty ?? true {
                Button("Mark done", action: add)
                    .accessibilityLabel(Text("Add for \(day.shortLabel)"))
                    .debugFrame("makeUpMark:\(day)")
            }
            ForEach(missed?.added ?? []) { tick in
                HStack(spacing: 8) {
                    Text(isGoal ? "+\(tick.amount) added later" : "Done, added later")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Remove") { remove(tick.id) }
                        .controlSize(.small)
                        .debugFrame("makeUpRemove:\(tick.id)")
                        .accessibilityLabel(isGoal ? Text("Remove \(tick.amount) added later")
                                                   : Text("Remove done added later"))
                }
            }
            if let refusal {
                Text(verbatim: refusal).font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: load)
    }

    private func load() { missed = model.missedDay(item.id, day) }

    private func add() {
        let wanted = isGoal ? amount : 1
        guard let wanted else { return }
        refusal = model.makeUp(item.id, day: day, amount: wanted)
        if refusal == nil { text = "1" }
        load()
    }

    private func remove(_ id: UUID) {
        refusal = model.removeMadeUp(id)
        load()
    }
}

/// Edit's section (*user*: in Edit, not a button beside it): a day, then the day's view.
struct MakeUpSection: View {
    let model: AppModel
    let item: Item
    let days: ClosedRange<LocalDay>

    @State private var day: LocalDay
    @State private var open = false

    init(model: AppModel, item: Item, days: ClosedRange<LocalDay>) {
        self.model = model
        self.item = item
        self.days = days
        _day = State(initialValue: days.upperBound)          // yesterday
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {          // as Edit's rows (visual review)
            HStack(spacing: 8) {
                Text("Add for an earlier day")
                Button { withAnimation(EditTrial.kind == "none" ? nil : .snappy(duration: 0.25)) { open.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: day.shortLabel)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel(Text("Day to add"))
                .debugFrame("makeUpDay")
                .accessibilityValue(Text(verbatim: day.noon.formatted(.dateTime.weekday(.wide).month(.wide).day())))
                Spacer(minLength: 0)
            }
            .frame(minHeight: CheckRow.height)
            if open {
                MonthCalendar(selection: Binding(get: { day }, set: { picked in
                    day = picked
                    withAnimation(.snappy(duration: 0.25)) { open = false }
                }), first: days.lowerBound, last: days.upperBound)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                .transition(.opacity)
            }
            MakeUpDayView(model: model, item: item, day: day)
                .id(day)                                     // the chosen day's entries
        }
    }
}

/// The heatmap's panel, under the chart (in the menu, not a popover): the day picked.
/// Escape closes it; so do a click outside the chart and panel (DetailView watches),
/// the menu closing and the rollover.
struct MakeUpPanel: View {
    let model: AppModel
    let item: Item
    let day: LocalDay
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: day.shortLabel).font(.callout.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(Text("Close"))
            }
            MakeUpDayView(model: model, item: item, day: day)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .debugFrame("makeUpPanel:\(day)")
    }
}
