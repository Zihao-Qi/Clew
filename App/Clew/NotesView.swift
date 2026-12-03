import ClewAI
import ClewCore
import ClewDomain
import SwiftUI

/// The Notes page (SPEC "Notes"): open notes newest first, each with Make a task, Done and
/// Delete; then Done (N), folded each time the page opens.
struct NotesView: View {
    let model: AppModel
    let onBack: () -> Void

    @State private var showsDone = false
    @State private var editing: UUID?
    /// The note under the pointer: → Today shows, and the Delete key deletes it.
    @State private var hovered: UUID?
    /// Whether that note is in the Done section (a note moving between sections leaves
    /// the row it was hovered in).
    @State private var hoveredDone = false
    @State private var draft = ""
    @State private var listHeight: CGFloat = 0
    /// Notes to tasks (SPEC "Notes to tasks"): one request at a time, and what shows.
    @State private var asks = NoteTaskAsk()
    @State private var lastAccess: AIModel.NotesAccess?
    private static let maxListHeight: CGFloat = 380

    private var canSuggest: Bool { model.ai?.canSuggestFromNotes == true }
    private var canSort: Bool { canSuggest && model.ai?.notesAccess == .all && model.openNotes.count >= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onBack) { Label("Today", systemImage: "chevron.left") }
                .buttonStyle(.borderless)
                .keyboardShortcut(editing == nil && !asks.hasAnything ? .cancelAction : nil)
                .accessibilityLabel(Text("Back"))
            HStack(alignment: .firstTextBaseline) {
                Text("Notes").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                sortControl
            }
            if let failure = asks.sortFailure {
                NoteTaskFailure(text: failure == .usageLimit ? Text("ChatGPT usage limit reached")
                                                             : Text("Couldn't sort your notes. Try again."),
                                usage: failure == .usageLimit) { asks.dismissSortFailure() }
                    .font(.callout)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if model.openNotes.isEmpty {
                        Text(emptyText).font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.openNotes) { note in
                        openRow(note)
                        NoteTaskRow(note: note, ask: asks, model: model)
                    }
                    if !model.doneNotes.isEmpty {
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) { showsDone.toggle() }
                        } label: {
                            Label {
                                Text("Done (\(model.doneNotes.count))")
                            } icon: {
                                Image(systemName: showsDone ? "chevron.down" : "chevron.right").imageScale(.small)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityValue(showsDone ? Text("Unfolded") : Text("Folded"))
                        if showsDone {
                            ForEach(model.doneNotes) { note in doneRow(note) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .frame(height: min(listHeight, Self.maxListHeight))

            if model.lastDeletedNote != nil {
                HStack(spacing: 8) {
                    Text("Deleted note")
                    Spacer(minLength: 4)
                    Button("Undo") { model.undoDeleteNote() }
                        .accessibilityLabel(Text("Undo deleting the note"))
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background {
            // The Delete key deletes the note under the pointer, as in the list.
            Button("Delete") {
                // Only a note still shown under the pointer, in its section (review).
                if let hovered, stillShown(hovered, done: hoveredDone) { model.deleteNote(hovered) }
                hovered = nil
            }
                .keyboardShortcut(.delete, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
                .disabled(hovered == nil || editing != nil)
                .accessibilityHidden(true)
            // Esc first cancels what is asking, then drops what shows; then it goes back.
            Button("Escape") { _ = asks.escape() }
                .keyboardShortcut(editing == nil && asks.hasAnything ? .cancelAction : nil)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .debugFrame("notesPage")
        // A note that left (done, deleted, made a task, folded away) is no longer under
        // the pointer or being edited (review).
        .onChange(of: model.openNotes.map(\.id)) { reconcile() }
        .onChange(of: model.openNotes.map(\.text)) { asks.update(model) }
        .onChange(of: model.ai?.canSuggestFromNotes) { asks.update(model) }
        .onChange(of: model.notesAccessChanges) { accessChanged() }
        .onChange(of: model.menuCloses) { asks.dropAll() }
        // The note being edited, from one place (review: switching or a note leaving
        // left it wrong): its request stops, what shows under it goes, Sort skips it.
        .onChange(of: editing) { _, now in
            if let now { asks.editing(now) } else { asks.doneEditing() }
        }
        .onChange(of: model.today?.day) { asks.dropAll() }
        .onAppear {
            lastAccess = model.ai?.notesAccess
            #if DEBUG
            DebugFrames.hoverNote = { hovered = $0; hoveredDone = false }
            #endif
        }
        .onChange(of: model.doneNotes.map(\.id)) { reconcile() }
        .onChange(of: showsDone) { reconcile() }
        .onDisappear {
            model.lastDeletedNote = nil
            asks.dropAll()
        }
    }

    private func stillShown(_ id: UUID, done: Bool) -> Bool {
        done ? showsDone && model.doneNotes.contains { $0.id == id } : model.openNotes.contains { $0.id == id }
    }

    /// The Notes choice changed: lowered, what it no longer allows ends at once.
    private func accessChanged() {
        let now = model.ai?.notesAccess
        let rank: (AIModel.NotesAccess?) -> Int = { [.off: 0, .one: 1, .all: 2][$0 ?? .off] ?? 0 }
        if rank(now) < rank(lastAccess) { asks.dropAll() }
        lastAccess = now
        asks.update(model)
    }

    /// Sort with ✨, or while it runs "Sorting…" and Cancel (SPEC "Notes to tasks").
    @ViewBuilder
    private var sortControl: some View {
        if asks.asking == .sort {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Sorting…").font(.caption).foregroundStyle(.secondary)
                Button("Cancel") { asks.cancel() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityLabel(Text("Cancel sorting"))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Sorting your notes"))
        } else if canSort {
            Button { asks.sort(model: model) } label: { Label("Sort with ✨", systemImage: "sparkles").labelStyle(.titleOnly) }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(asks.isBusy)
                .accessibilityLabel(Text("Suggest tasks for all open notes"))
                .debugFrame("notesSort")
        }
    }

    private func reconcile() {
        asks.update(model)
        if let h = hovered, !stillShown(h, done: hoveredDone) { hovered = nil }
        if let e = editing, !model.openNotes.contains(where: { $0.id == e }) { editing = nil }
    }

    private var emptyText: String {
        if let shortcut = model.writeNoteShortcut {
            String(localized: "No open notes. Press \(shortcut.display) any time to write one down.")
        } else {
            String(localized: "No open notes. Use ✎ Note any time to write one down.")
        }
    }

    @ViewBuilder
    private func openRow(_ note: QuickNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Like a task's circle: it marks the note done (SPEC "Notes", 2026-11-23).
            Button { model.setNoteDone(note.id, true) } label: {
                Image(systemName: "circle").foregroundStyle(Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Mark note done"))
            .debugFrame("noteCircle:\(note.id)")
            VStack(alignment: .leading, spacing: 3) {
                if editing == note.id {
                    NoteEditorField(text: $draft, placeholder: "", focusRequest: 1, maxLines: 6,
                                    onSubmit: { finishEditing(note, save: true) },
                                    onCancel: { finishEditing(note, save: false) })
                        .accessibilityLabel(Text("Edit note"))
                        .background(OutsideClickWatcher(onOutside: { finishEditing(note, save: true) }))
                        .debugFrame("noteEdit:\(note.id)")
                } else {
                    Text(verbatim: note.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { startEditing(note) }
                        .debugFrame("note:\(note.id)")
                }
                Text(verbatim: NoteTime.caption(note, now: model.now())).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            // While the pointer is on it: ✨ suggests a task (SPEC "Notes to tasks"), and one
            // click makes it a task in Today. Always laid out, shown only then: hovering never
            // narrows the text or moves the rows (user, 2026-11-26).
            let showsActions = hovered == note.id && editing == nil
            if canSuggest {
                Button { asks.ask(note, model: model) } label: { Image(systemName: "sparkles") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .disabled(asks.isBusy)
                    .help(Text("Suggest a task"))
                    .accessibilityLabel(Text("Suggest a task for this note"))
                    .hoverOnly(showsActions, key: "noteSuggest:\(note.id)")
            }
            Button { model.makeTask(fromNote: note.id, in: .today) } label: { Text("→ Today") }
                .buttonStyle(.borderless)
                .font(.caption)
                .accessibilityLabel(Text("Add to Today"))
                .hoverOnly(showsActions, key: "noteToday:\(note.id)")
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = note.id; hoveredDone = false } else if hovered == note.id { hovered = nil }
        }
        .contextMenu {
            Button("Add to Today") { model.makeTask(fromNote: note.id, in: .today) }
            Button("Add to Later") { model.makeTask(fromNote: note.id, in: .later) }
            if canSuggest, editing != note.id {
                Button("Suggest a Task") { asks.ask(note, model: model) }.disabled(asks.isBusy)
            }
            Button("Edit") { startEditing(note) }
            Divider()
            Button("Delete", role: .destructive) { model.deleteNote(note.id) }
        }
        // While editing, VoiceOver reaches the field itself (review).
        .accessibilityElement(children: editing == note.id ? .contain : .combine)
        .accessibilityLabel(editing == note.id ? Text("Edit note") : Text(verbatim: "\(note.text), \(NoteTime.caption(note, now: model.now()))"))
        .accessibilityActions {
            Button("Edit") { startEditing(note) }
            if canSuggest, !asks.isBusy, editing != note.id {
                Button("Suggest a task") { asks.ask(note, model: model) }
            }
            Button("Add to Today") { model.makeTask(fromNote: note.id, in: .today) }
            Button("Add to Later") { model.makeTask(fromNote: note.id, in: .later) }
            Button("Done") { model.setNoteDone(note.id, true) }
            Button("Delete") { model.deleteNote(note.id) }
        }
    }

    @ViewBuilder
    private func doneRow(_ note: QuickNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { model.setNoteDone(note.id, false) } label: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Not done"))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: note.text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if let made = note.madeTo {
                        Text(verbatim: "\(NoteTime.caption(note, now: model.now())) · ") + (made == .today ? Text("→ Today") : Text("→ Later"))
                    } else {
                        Text(verbatim: NoteTime.caption(note, now: model.now()))
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = note.id; hoveredDone = true } else if hovered == note.id { hovered = nil }
        }
        .contextMenu {
            Button("Not done") { model.setNoteDone(note.id, false) }
            Divider()
            Button("Delete", role: .destructive) { model.deleteNote(note.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(doneLabel(note))
        .accessibilityActions {
            Button("Not done") { model.setNoteDone(note.id, false) }
            Button("Delete") { model.deleteNote(note.id) }
        }
    }

    private func doneLabel(_ note: QuickNote) -> Text {
        let base = Text(verbatim: "\(note.text), \(NoteTime.caption(note, now: model.now()))")
        switch note.madeTo {
        case .today?: return base + Text(verbatim: ", ") + Text("made a task in Today")
        case .later?: return base + Text(verbatim: ", ") + Text("made a task in Later")
        case nil: return base
        }
    }

    private func startEditing(_ note: QuickNote) {
        guard editing != note.id else { return }
        // Another note being edited saves first, as a click elsewhere would (review).
        if let other = editing, let open = model.openNotes.first(where: { $0.id == other }) {
            finishEditing(open, save: true)
        }
        draft = note.text
        editing = note.id
    }

    /// Return or a click elsewhere saves; Esc keeps the note as it was. Nothing but
    /// spaces is not saved.
    private func finishEditing(_ note: QuickNote, save: Bool) {
        guard editing == note.id else { return }
        editing = nil
        if save, draft != note.text { model.editNote(note.id, draft) }
    }
}

/// "10:42 · during Write the intro" (SPEC "Notes"): this Mac's clock format; "Mon 10:42"
/// within the last 6 days; "Nov 12" before that (with the year if not this year).
enum NoteTime {
    static func caption(_ note: QuickNote, now: Date = Date(), calendar: Calendar = .current) -> String {
        let when = time(note.createdAt, now: now, calendar: calendar)
        guard let during = note.duringTitle else { return when }
        return String(localized: "\(when) · during \(during)")
    }

    static func time(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let clock = date.formatted(date: .omitted, time: .shortened)
        if days == 0 { return clock }
        if days > 0, days <= 6 { return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(clock)" }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

/// The Notes row, after the YouTube and X rows and in their style (SPEC "Notes",
/// 2026-11-23): resting on it opens the same peek; a click opens the Notes page.
struct NotesRowView: View {
    let count: Int
    let onOpen: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.and.pencil")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: TaskColumns.circleWidth)
            Text("Notes")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(count) to sort")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(hovering ? 0.06 : 0))
                .padding(.horizontal, 6)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .background(PeekRowAnchor(key: .notes))
        .onTapGesture {
            PeekController.shared.rowClicked()
            onOpen()
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Notes, \(count) to sort"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onOpen)
        .debugFrame("notesRow")
    }
}

/// A bottom-bar label: the icon close to its word (user, 2026-11-23).
struct BarLabel: View {
    let title: Text
    let icon: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
            title
        }
    }
}

private extension View {
    /// Shown only while `shown`, but always taking its place; hidden, it can't be clicked or
    /// reached with Tab, and VoiceOver skips it (the row's own actions cover it). Its debug
    /// frame only while shown.
    func hoverOnly(_ shown: Bool, key: String) -> some View {
        opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .disabled(!shown)
            .accessibilityHidden(!shown)
            .background { if shown { Color.clear.debugFrame(key) } }
    }
}
