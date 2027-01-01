import ClewCore
import ClewDomain
import SwiftUI

/// What next? (SPEC "What next?", *changed* 2026-11-26): chosen by rules on this Mac
/// when Next is pressed; nothing is asked, sent or kept between presses.
@MainActor @Observable
final class WhatNextPanelState {
    /// `picks[0]` is the pick; `first` is the first pick of this press. Empty: closed.
    private(set) var picks: [WhatNext.Choice] = []
    private(set) var first: UUID?
    #if DEBUG
    /// The debug render's answer.
    func showForRender(_ shown: [WhatNext.Choice]) {
        picks = shown
        first = shown.first?.itemId
    }
    #endif

    var isOpen: Bool { !picks.isEmpty }

    /// The picks still open, as drawn: a task that just left never shows (nor an empty
    /// card) before update(_:) takes it out.
    func shown(_ model: AppModel) -> [WhatNext.Choice] {
        let open = model.whatNextOpenIds
        return picks.filter { open.contains($0.itemId) }
    }

    /// Next: closes what shows (the person chose to), or chooses now.
    func toggle(_ model: AppModel, now given: Date? = nil) {
        let now = given ?? model.now()
        if isOpen { return closeByPerson(model) }
        guard model.canShowNext else { return }
        // One panel at a time (SPEC "How did today feel?").
        model.closeFeeling()
        let chosen = WhatNext.choose(model.whatNextCandidates(), now: now, calendar: .current)
        picks = Array(chosen.prefix(3))
        first = picks.first?.itemId
    }

    /// Not now, Esc, Next: counts as dismissed.
    func closeByPerson(_ model: AppModel) {
        if isOpen { model.ai?.recordNextDismissed() }
        close()
    }

    /// Closings the person did not choose: nothing is recorded.
    func close() {
        picks = []
        first = nil
    }

    /// Another task becomes the pick; the old pick takes its place under "Or:".
    func choose(_ itemId: UUID) {
        guard let i = picks.firstIndex(where: { $0.itemId == itemId }), i > 0 else { return }
        picks.swapAt(0, i)
    }

    /// ▶ Focus 30 min, or 15 min, on the pick.
    func focus(_ model: AppModel, minutes: Int) {
        guard let pick = picks.first, let row = model.row(pick.itemId) else { return }
        model.ai?.recordNext(task: row.item.title, typed: row.item.titleOrigin == .typed, focus: true,
                             other: pick.itemId != first, item: pick.itemId)
        close()
        model.startFocus(row, minutes: minutes)
    }

    /// The pick's title: the panel closes and the list goes to the task.
    func goTo(_ model: AppModel) {
        guard let pick = picks.first, let row = model.row(pick.itemId) else { return }
        model.ai?.recordNext(task: row.item.title, typed: row.item.titleOrigin == .typed, focus: false,
                             other: pick.itemId != first, item: pick.itemId)
        close()
        model.requestReveal(pick.itemId)
    }

    /// Keeps the panel in step with the list (SPEC "What next?": While it shows). Never
    /// chosen again: tasks only leave.
    func update(_ model: AppModel) {
        guard isOpen else { return }
        guard model.focus == nil else { return close() }
        let open = model.whatNextOpenIds
        let left = picks.filter { open.contains($0.itemId) }
        if left.isEmpty { close() } else if left != picks { picks = left }
    }
}

extension AppModel {
    /// Today's open tasks (SPEC "What next?", as Notes): not done today; a goal not yet
    /// reached. In Today's order, wherever a task is placed.
    var whatNextOpenRows: [TodayRow] {
        (today?.rows ?? []).filter { $0.item.progress.target != nil ? !$0.isGoalReached : !$0.isDone }
    }

    var whatNextOpenIds: Set<UUID> { Set(whatNextOpenRows.map(\.id)) }

    /// Next shows for everyone, with or without AI: no focus timer at all, at least 2
    /// open tasks.
    var canShowNext: Bool {
        focus == nil && whatNextOpenRows.count >= 2
    }

    /// The open tasks as the rules see them. Blocks: the task's own and its open steps',
    /// today, only while the timeline is on.
    func whatNextCandidates() -> [WhatNext.Candidate] {
        let blocks = timelineShown ? (timeline?.blocks ?? []) : []
        return whatNextOpenRows.map { row in
            let steps = allSteps(of: row.id)
            let openSteps = Set(steps.filter { !$0.isDone }.map(\.id))
            let mine = blocks.filter { b in
                b.block.itemId == row.id && (b.block.stepId.map(openSteps.contains) ?? true)
            }
            return WhatNext.Candidate(itemId: row.id, title: row.item.title, typed: row.item.titleOrigin == .typed,
                                      isGoal: row.item.progress.target != nil, priority: row.item.priority,
                                      stepsDone: steps.filter(\.isDone).count, steps: steps.count,
                                      blocks: mine.map { WhatNext.Block(start: $0.block.start, end: Self.end($0)) })
        }
    }

    /// A shown task's reason, worked out again from the list as it is now (its rule, not
    /// its place: the order is never chosen again), so it stays true while the panel
    /// shows (SPEC "What next?": Reasons).
    func whatNextReason(_ choice: WhatNext.Choice, now given: Date? = nil) -> String {
        let now = given ?? self.now()
        let reason = WhatNext.choose(whatNextCandidates(), now: now, calendar: .current)
            .first { $0.itemId == choice.itemId }?.reason
        return whatNextText(reason ?? choice.reason)
    }

    /// A reason's words (SPEC "What next?": Reasons).
    func whatNextText(_ reason: WhatNext.Reason) -> String {
        switch reason {
        case .onTimelineNow:
            return String(localized: "It's on your timeline now")
        case .onTimelineAt(let start):
            let time = start.formatted(date: .omitted, time: .shortened)
            return String(localized: "On your timeline at \(time)")
        case .stepsDone(let done, let of):
            return String(localized: "\(done) of \(of) steps done")
        case .important:
            return String(localized: "You marked it important")
        case .goodTime:
            return String(localized: "A good time of day for it")
        case .onList:
            return String(localized: "On your list for today")
        }
    }

    static func end(_ block: TimelineBlock) -> Date {
        block.block.start.addingTimeInterval(TimeInterval(block.block.minutes * 60))
    }

    /// ▶ Focus only where the timer can show: the task's row in the list, or its own
    /// block on the timeline (not a task off the list only through its steps' blocks).
    func whatNextCanFocus(_ itemId: UUID) -> Bool {
        if listRows.contains(where: { $0.id == itemId }) { return true }
        return timelineShown && (timeline?.blocks ?? []).contains { $0.block.itemId == itemId && $0.block.stepId == nil }
    }

    /// The block to show for a task with no row: its next one that has not ended (its own
    /// or a step's), else its latest today.
    func whatNextBlock(_ itemId: UUID, now given: Date? = nil) -> TimelineBlock? {
        let now = given ?? self.now()
        let mine = (timeline?.blocks ?? []).filter { $0.block.itemId == itemId }
        return mine.filter { Self.end($0) > now }.min { $0.block.start < $1.block.start }
            ?? mine.max { $0.block.start < $1.block.start }
    }
}

/// The panel above the bottom bar.
struct WhatNextPanel: View {
    let ask: WhatNextPanelState
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let shown = ask.shown(model)
            if !shown.isEmpty { answer(shown) }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 8)
        .background {
            // Esc closes it (SPEC "What next?").
            Button { ask.closeByPerson(model) } label: { EmptyView() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .debugFrame("whatNextPanel")
    }

    private var notNow: some View {
        Button("Not now") { ask.closeByPerson(model) }
            .accessibilityLabel(Text("Not now"))
    }

    private func answer(_ picks: [WhatNext.Choice]) -> some View {
        let pick = picks[0]
        let title = model.row(pick.itemId)?.item.title ?? ""
        let reason = model.whatNextReason(pick)
        let others = picks.dropFirst().compactMap { p in model.row(p.itemId).map { (p.itemId, $0.item.title) } }
        return VStack(alignment: .leading, spacing: 4) {
            ClickableText(text: title, bold: true) { ask.goTo(model) }
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityLabel(Text("Go to \(title)"))
                .accessibilitySortPriority(1)
                .debugFrame("whatNextTitle")
            Text(verbatim: reason)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text("Suggested: \(title). \(reason)"))
                .accessibilitySortPriority(3)   // read first, then Focus, Go to, the others, Not now
            if !others.isEmpty {
                HStack(spacing: 4) {
                    Text("Or:").foregroundStyle(.secondary).fixedSize()
                    ForEach(Array(others.enumerated()), id: \.element.0) { i, other in
                        if i > 0 { Text(verbatim: "·").foregroundStyle(.secondary).accessibilityHidden(true) }
                        ClickableText(text: other.1, bold: false) { ask.choose(other.0) }
                            .lineLimit(1)
                            .accessibilityLabel(Text("Choose \(other.1)"))
                    }
                }
            }
            // Two lengths, always in the same place; the person chooses, Clew never guesses
            // how long a task takes (SPEC "What next?").
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                if model.whatNextCanFocus(pick.itemId) {
                    Button { ask.focus(model, minutes: 30) } label: { Label("Focus 30 min", systemImage: "play.fill") }
                        .fixedSize()
                        .accessibilityLabel(Text("Focus 30 minutes on \(title)"))
                        .accessibilitySortPriority(2)
                        .debugFrame("whatNextFocus")
                    Button("15 min") { ask.focus(model, minutes: 15) }
                        .fixedSize()
                        .accessibilityLabel(Text("Focus 15 minutes on \(title)"))
                        .accessibilitySortPriority(2)
                        .debugFrame("whatNextFocusShort")
                }
                Spacer()
                notNow
            }
            .padding(.top, 2)
        }
        // Its order stays inside the panel, never above the list's rows (review).
        .accessibilityElement(children: .contain)
    }
}

/// Plain text that shows it can be clicked on hover: underlined, a pointing hand.
private struct ClickableText: View {
    let text: String
    let bold: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: text)
                .fontWeight(bold ? .semibold : .regular)
                .underline(hovering)
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .modifier(LinkPointer())   // the hand comes and goes with the view (review: a push leaked)
    }
}
