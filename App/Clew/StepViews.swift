import ClewCore
import ClewDomain
import SwiftUI

/// An unfolded task's steps, under its row (SPEC "Steps in a task", 2026-11-21): done
/// steps first, in the order they were done, then the open ones in your order; each with
/// its own circle. Open steps reorder by dragging within their task, or go onto an hour
/// of the timeline when dragged up there (the list draws that card). A step on the
/// timeline stays listed with its time (SPEC 2026-11-22). A click on a step does nothing; a double-click opens its task's
/// details.
struct StepsList: View {
    let model: AppModel
    let row: TodayRow
    let steps: TaskSteps
    /// Add Step…'s line is open after the steps.
    let adding: Bool
    /// The line opened from the row's "Suggest steps" VoiceOver action: it asks at once.
    var suggestOnOpen = false
    let onAddClose: () -> Void
    let onOpen: () -> Void
    /// The step under the pointer: the Delete key deletes it.
    @Binding var hoveredStep: UUID?
    /// The list's coordinate space, where the timeline is too.
    var listSpace: String? = nil
    /// A step dragged in the list's space (nil: the drag ended or was cancelled); true
    /// while it is over the hours, where the list draws it as a block.
    var onTimelineDrag: (TaskSteps.Entry, CGPoint?) -> Bool = { _, _ in false }
    /// Dropped: true if it went onto the timeline.
    var onTimelineDrop: (TaskSteps.Entry) -> Bool = { _ in false }

    /// A step ticked out of order keeps its place until the pointer leaves it, so no other
    /// step slides under the pointer (SPEC, *user* 2026-11-21).
    @State private var held: (order: [UUID], step: UUID)?
    @State private var dragging: UUID?
    @State private var dragTranslation: CGFloat = 0
    @State private var dragSlot: Int?
    @State private var frames: [UUID: CGRect] = [:]
    @State private var dragFrames: [CGRect] = []
    /// Cleared by itself when a step drag ends or is cancelled (the menu closing, Esc).
    @GestureState private var dragLive = false
    @State private var draggedEntry: TaskSteps.Entry?
    @State private var overTimeline = false
    /// Where this list starts in the list's space: drags are measured there.
    @State private var origin: CGFloat = 0

    private var space: String { "steps-\(row.id.uuidString)" }

    /// The steps as drawn: the held order while a ticked step is under the pointer.
    private var shown: [TaskSteps.Entry] {
        // Placed steps stay listed, with their time (SPEC 2026-11-22).
        let entries = steps.entries
        guard let held else { return entries }
        let rank = Dictionary(uniqueKeysWithValues: held.order.enumerated().map { ($1, $0) })
        return entries.enumerated().sorted { a, b in
            (rank[a.element.id] ?? held.order.count + a.offset) < (rank[b.element.id] ?? held.order.count + b.offset)
        }.map(\.element)
    }

    private var openIds: [UUID] { shown.filter { !$0.isDone }.map(\.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { entry in
                stepRow(entry)
            }
            if adding {
                NewStepLine(model: model, taskId: row.id, taskTitle: row.item.title, suggestOnOpen: suggestOnOpen,
                            close: onAddClose)
            }
        }
        .coordinateSpace(name: space)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(listSpace ?? space)).minY } action: { origin = $0 }
        .onPreferenceChange(StepFrames.self) { frames = $0 }
        .onChange(of: dragLive) { _, live in
            // A cancelled drag leaves nothing behind (review).
            if !live, dragging != nil { endDrag() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            // The menu closing: no step stays held or hovered (review).
            held = nil
            if let h = hoveredStep, steps.entries.contains(where: { $0.id == h }) { hoveredStep = nil }
        }
        .onDisappear {
            // Folded without the pointer leaving (VoiceOver's Fold): the Delete key must
            // not reach a step that is no longer shown (review).
            if let h = hoveredStep, steps.entries.contains(where: { $0.id == h }) { hoveredStep = nil }
            // Gone mid-drag: the list's card goes too (review).
            if dragging != nil { endDrag() }
        }
        .onChange(of: steps) { _, now in
            // A step that is gone (deleted elsewhere) is no longer held.
            if let held, !now.entries.contains(where: { $0.id == held.step }) { self.held = nil }
        }
    }

    private func tap(_ entry: TaskSteps.Entry) {
        // Held only under the pointer: ticked another way (VoiceOver), it moves at once.
        // The order as drawn now, so a second tick under the pointer keeps it too (review).
        if hoveredStep == entry.id { held = (shown.map(\.id), entry.id) }
        model.tapStep(entry)
    }

    private func offset(_ id: UUID) -> CGFloat {
        guard let dragging, let from = openIds.firstIndex(of: dragging), let index = openIds.firstIndex(of: id) else { return 0 }
        if id == dragging { return dragTranslation }
        let height = Double(dragFrames.indices.contains(from) ? dragFrames[from].height : 0)
        return CGFloat(Clew.dragShift(index: index, from: from, to: dragSlot ?? from, draggedHeight: height))
    }

    private func endDrag() {
        if let draggedEntry { _ = onTimelineDrag(draggedEntry, nil) }
        draggedEntry = nil
        overTimeline = false
        dragging = nil
        dragTranslation = 0
        dragSlot = nil
    }

    private func reorder(_ entry: TaskSteps.Entry) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(listSpace ?? space))
            .updating($dragLive) { _, live, _ in live = true }
            .onChanged { value in
                // Done steps keep their place in the list, but may go onto the timeline
                // (user, 2026-11-22); the drag still belongs to the step, never its task's row.
                if entry.isDone {
                    guard model.timelineShown else { return }
                    if dragging == nil {
                        dragFrames = []
                        dragging = entry.id
                        draggedEntry = entry
                    }
                    let over = onTimelineDrag(entry, value.location)
                    if over != overTimeline { overTimeline = over }
                    return
                }
                if dragging == nil {
                    dragFrames = openIds.map { frames[$0] ?? .zero }
                    dragging = entry.id
                    draggedEntry = entry
                }
                // Up over the hours: the list draws it as the block it would be, and the
                // steps stay where they are (SPEC 2026-11-21).
                let over = onTimelineDrag(entry, value.location)
                if over != overTimeline { overTimeline = over }
                if over {
                    if dragSlot != nil { withAnimation(.easeOut(duration: 0.15)) { dragSlot = nil } }
                    return
                }
                let localY = value.location.y - (listSpace == nil ? 0 : origin)
                let from = openIds.firstIndex(of: entry.id) ?? 0
                let own = dragFrames.indices.contains(from) ? dragFrames[from] : .zero
                if let first = dragFrames.first, let last = dragFrames.last {
                    dragTranslation = CGFloat(Clew.clampDrag(
                        translation: Double(value.translation.height),
                        row: (minY: Double(own.minY), maxY: Double(own.maxY)),
                        list: (minY: Double(first.minY), maxY: Double(last.maxY))))
                }
                let spans = dragFrames.map { (minY: Double($0.minY), maxY: Double($0.maxY)) }
                let slot = Clew.dragSlot(pointerY: Double(localY), spans: spans)
                if slot != dragSlot { withAnimation(.easeOut(duration: 0.15)) { dragSlot = slot } }
            }
            .onEnded { _ in
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    if overTimeline, let draggedEntry, onTimelineDrop(draggedEntry) {
                        // Placed: it stays listed with its time; its task leaves once every open step is placed.
                    } else if let dragging, let from = openIds.firstIndex(of: dragging), let to = dragSlot, to != from {
                        model.moveStep(dragging, toOpenIndex: to)
                    }
                    endDrag()
                }
            }
    }

    private func stepRow(_ entry: TaskSteps.Entry) -> some View {
        let open = openIds
        let index = open.firstIndex(of: entry.id)
        return HStack(spacing: 6) {
            Button { tap(entry) } label: {
                Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(entry.isDone ? Color.accentColor : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(entry.isDone ? Text("Undo \(entry.step.title)") : Text("Mark \(entry.step.title) done"))
            .debugFrame("circle:\(entry.id)")
            if model.renamingStep == entry.id {
                // Only its own rename ends: a late save never clears another step's (review).
                StepRenameLine(model: model, step: entry.step) {
                    if model.renamingStep == entry.id { model.renamingStep = nil }
                }
            } else {
                Text(entry.step.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(entry.isDone ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(Text("\(entry.step.title), step of \(row.item.title)"))
                    .accessibilityAddTraits(entry.isDone ? .isSelected : [])
                if model.timelineShown, let start = model.timeline?.nextStart(ofStep: entry.id, now: model.now()) {
                    // Its block's start, until the block ends (SPEC 2026-11-22).
                    Text(start, format: .dateTime.hour().minute())
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        // Lined up with the task's count above it.
                        .padding(.trailing, RowView.undoWidth + 4)
                        .debugFrame("stepTime:\(entry.id)")
                        .accessibilityLabel(Text("on the timeline at \(start.formatted(date: .omitted, time: .shortened))"))
                }
            }
        }
        .padding(.leading, StepMetrics.leading)
        .padding(.trailing, 12)
        .padding(.vertical, 3)
        .background {
            // A done step never lifts in the list: only its card over the hours moves.
            if dragging == entry.id && !entry.isDone {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.12)))
                    .padding(.leading, StepMetrics.leading - 6)
                    .padding(.trailing, 6)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
        }
        .contentShape(Rectangle())
        .background(GeometryReader { g in
            Color.clear.preference(key: StepFrames.self, value: [entry.id: g.frame(in: .named(space))])
        })
        .offset(y: offset(entry.id))
        // Over the hours, the list's card stands in for it.
        .opacity(dragging == entry.id && overTimeline ? 0 : 1)
        .debugFrame("step:\(entry.id)")
        .zIndex(dragging == entry.id && !entry.isDone ? 1 : 0)
        // While renaming, clicks and drags belong to the edit line.
        .gesture(TapGesture(count: 2).onEnded(onOpen), including: model.renamingStep == entry.id ? .subviews : .all)
        .gesture(reorder(entry), including: model.renamingStep == entry.id ? .subviews : .all)
        .onHover { inside in
            if inside {
                hoveredStep = entry.id
            } else {
                if hoveredStep == entry.id { hoveredStep = nil }
                // The pointer left the ticked step: it moves to its place now.
                if held?.step == entry.id { withAnimation(.easeOut(duration: 0.2)) { held = nil } }
            }
        }
        .contextMenu {
            Button("Rename") { model.renamingStep = entry.id }
            Button("Delete", role: .destructive) { model.deleteStep(entry.step) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if let index, index > 0 {
                Button("Move Up") { model.moveStep(entry.id, toOpenIndex: index - 1) }
            }
            if let index, index < open.count - 1 {
                Button("Move Down") { model.moveStep(entry.id, toOpenIndex: index + 1) }
            }
            Button("Rename") { model.renamingStep = entry.id }
            Button("Delete") { model.deleteStep(entry.step) }
            // Nothing needs a drag (SPEC 2026-11-21): the next quarter hour, 30 minutes.
            // Not for a step already planned: its block offers Move to… (review). Done steps
            // too (user, 2026-11-22).
            if model.timelineShown, let day = model.timeline,
               day.nextStart(ofStep: entry.id, now: model.now()) == nil {
                Button("Put on timeline") { model.placeStepAtNextQuarter(entry.id) }
            }
        }
    }
}

/// A step's title as an edit line, in place (SPEC 2026-11-22): Return or a click
/// elsewhere saves, Esc keeps the old title; an empty title is not saved.
struct StepRenameLine: View {
    let model: AppModel
    let step: Step
    let done: () -> Void

    @State private var text = ""
    @State private var ended = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text, prompt: Text(verbatim: step.title)) { EmptyView() }
            .textFieldStyle(.plain)
            .focused($focused)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text("Rename \(step.title)"))
            .debugFrame("rename:\(step.id)")
            .background(OutsideClickWatcher(onOutside: save))
            // The step left the list (deleted, folded, put on the timeline): the rename ends.
            .onDisappear { if model.renamingStep == step.id { model.renamingStep = nil } }
            .onAppear {
                text = step.title
                DispatchQueue.main.async { focused = true }
            }
            .onSubmit(save)
            .onExitCommand {
                ended = true
                done()
            }
            .onChange(of: focused) { _, now in if !now { save() } }
    }

    private func save() {
        guard !ended else { return }
        ended = true
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != step.title { model.renameStep(step.id, trimmed) }
        done()
    }
}

enum StepMetrics {
    /// A step's circle sits under its task's title: the row's margin, the task's circle
    /// and the gap after it.
    static let leading: CGFloat = 12 + TaskColumns.circleWidth + 8
}

/// Add Step…'s line (SPEC 2026-11-21): Return adds the step and opens the next line;
/// Esc, Return on an empty line, a click elsewhere and the menu closing close it. With
/// AI on, ✨ at its right end suggests steps under it (SPEC "Suggest steps"); they are part
/// of the line, so clicking them never closes it.
struct NewStepLine: View {
    let model: AppModel
    let taskId: UUID
    let taskTitle: String
    var suggestOnOpen = false
    let close: () -> Void

    @State private var text = ""
    @State private var ask = SuggestionAsk()
    @FocusState private var focused: Bool

    private var canAdd: Bool { model.row(taskId).map(model.canAddStep) ?? false }
    private var typed: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Suggestions shown and nothing typed: no empty line above them (user, 2026-12-08);
    /// right-click › Add Step… types one. Text typed before keeps its line.
    private var lineHidden: Bool { ask.isShown && !typed }
    private var againAction: (() -> Void)? {
        guard lineHidden else { return nil }
        return { suggest() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !lineHidden {
                HStack(spacing: 6) {
                    Image(systemName: "circle")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    TextField(text: $text) { Text("New step") }
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(save)
                        .accessibilityLabel(Text("New step of \(taskTitle)"))
                    if model.canSuggestSteps(taskId) || ask.isThinking {
                        SuggestButton(ask: ask, title: false, start: suggest)
                    }
                }
                .padding(.leading, StepMetrics.leading)
                .padding(.trailing, 12)
                .padding(.vertical, 3)
                .debugFrame("newStepField:\(taskId)")
            }
            SuggestionList(ask: ask, leading: StepMetrics.leading, again: againAction, escDismisses: lineHidden) {
                model.addSuggestedStep(to: taskId, title: $0)
            }
        }
        // The suggestions went (all added, Dismiss) with nothing typed: the line goes too.
        .onChange(of: ask.isShown) { was, now in if was, !now, !ask.isThinking, !typed { close() } }
        // Esc anywhere in the line, the suggestions' buttons too (review).
        .onExitCommand { ask.cancel(); close() }
        .background(OutsideClickWatcher(onOutside: close))
        .debugFrame("newStep:\(taskId)")
        .onAppear {
            DispatchQueue.main.async { focused = true }
            if suggestOnOpen { suggest() }
        }
        .onDisappear { ask.cancel() }
        // The task became done or was deleted: nothing appears later.
        .onChange(of: canAdd) { _, now in if !now { ask.cancel() } }
        .onChange(of: model.row(taskId)?.isDone) { _, done in if done == true { ask.cancel() } }
    }

    private func suggest() {
        guard let ai = model.ai, model.canSuggestSteps(taskId), let input = model.suggestInput(taskId) else { return }
        ask.ask(ai, input, item: taskId)
    }

    private func save() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { ask.cancel(); return close() }
        // Refused (too long): the line keeps its text, and the notice says why.
        if model.addStep(to: taskId, title: text) {
            text = ""
            DispatchQueue.main.async { focused = true }
        }
    }
}

private struct StepFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Debug harnesses find views by key: their frames in the window's content, top-left
/// origin. Nothing in a release build.
#if DEBUG
/// One probe's frame under `key`, cleared on exit only if no newer probe took the key.
private struct DebugFrameProbe: View {
    let key: String
    @State private var owner = UUID()
    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { set(g.frame(in: .global)) }
                .onChange(of: g.frame(in: .global)) { _, now in set(now) }
                // A reused view given another key (a heatmap cell on a new date): the old
                // key goes, the new one takes the frame.
                .onChange(of: key) { old, _ in
                    if DebugFrames.owners[old] == owner { DebugFrames.frames[old] = nil; DebugFrames.owners[old] = nil }
                    set(g.frame(in: .global))
                }
                .onDisappear {
                    guard DebugFrames.owners[key] == owner else { return }
                    DebugFrames.frames[key] = nil
                    DebugFrames.owners[key] = nil
                }
        }
    }
    private func set(_ frame: CGRect) {
        DebugFrames.frames[key] = frame
        DebugFrames.owners[key] = owner
    }
}
#endif

@MainActor enum DebugFrames {
    #if DEBUG
    static var frames: [String: CGRect] = [:]
    /// Which probe set each frame: a view going away clears only its own (a row remade
    /// elsewhere keeps its new frame).
    static var owners: [String: UUID] = [:]
    /// Add Step… on a task, as its menu item does (the harness cannot open a menu).
    static var addStep: ((UUID) -> Void)?
    /// A backup in the missing-data screen's menu, as choosing it does.
    static var chooseBackup: ((URL) -> Void)?
    /// The pointer over a step, as hovering does (posted events do not move it).
    static var hoverStep: ((UUID?) -> Void)?
    /// The pointer over an open note on the Notes page, as hovering does.
    static var hoverNote: ((UUID?) -> Void)?
    /// The pointer entering (true) or leaving a timeline block, by block id, through the
    /// block's own hover handling (posted events do not move the pointer).
    static var hoverBlock: [UUID: (Bool) -> Void] = [:]
    #endif
}

extension View {
    func debugFrame(_ key: @autoclosure () -> String) -> some View {
        #if DEBUG
        return background(DebugFrameProbe(key: key()))
        #else
        return self
        #endif
    }
}
