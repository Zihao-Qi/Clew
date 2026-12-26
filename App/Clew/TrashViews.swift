import AppKit
import ClewCore
import ClewDomain
import SwiftUI

/// Clearing the copies of what was deleted for good, as Trash shows it.
enum ErasingState: Equatable {
    case done, running
    /// This many of Clew's files couldn't be cleared; tried again later.
    case left(Int)
    /// None could be looked at.
    case failed
}

extension Item {
    /// The title as the lists show it: one deleted for good has none left (SPEC "Trash").
    var shownTitle: String {
        guard isErased else { return title }
        return switch kind {
        case .once: String(localized: "Deleted task")
        case .habit: String(localized: "Deleted habit")
        case .goal: String(localized: "Deleted goal")
        case .link: String(localized: "Deleted link")
        }
    }
}

/// How far the clearing is, under Trash's list; nothing when it is done.
struct ErasingLine: View {
    let state: ErasingState

    var body: some View {
        switch state {
        case .done: EmptyView()
        case .running: Text("Removing it from your backups…").debugFrame("erasing")
        case .left(let files):
            Text("Some deleted words may still be in \(files) of Clew's files. Clew will try again.").debugFrame("eraseLeft")
        case .failed:
            Text("Some deleted words may still be in Clew's files. Clew will try again.").debugFrame("eraseFailed")
        }
    }
}

/// Settings › Trash (SPEC 2026-12-08, *user*): tasks, habits, goals and notes deleted
/// in the last 30 days, the newest first, each with Restore, and a trash button that
/// deletes it for good after asking (SPEC 2026-12-26).
struct TrashSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var entries: [TrashEntry] = []
    @State private var failure: String?
    @State private var asking: TrashEntry?
    /// Read with the pane, not at every redraw (it looks at the disk).
    @State private var unopened: URL?

    var body: some View {
        Section {
            if entries.isEmpty && failure == nil {
                Text("Nothing deleted in the last 30 days.")
                    .foregroundStyle(.secondary)
                    .debugFrame("trashEmpty")
            }
            ForEach(entries) { entry in
                HStack(spacing: 8) {
                    Image(systemName: Self.icon(entry.kind))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: entry.title).lineLimit(1)
                        Text("\(Self.kind(entry.kind)) · Deleted \(entry.deletedAt.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Restore") { restore(entry) }
                        .accessibilityLabel(Text("Restore \(entry.title)"))
                        .debugFrame("restore:\(entry.id)")
                    Button { asking = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                        .help(Text("Delete for good…"))
                        .accessibilityLabel(Text("Delete \(entry.title) for good"))
                        .debugFrame("deleteForGood:\(entry.id)")
                }
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Trash")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("What you delete stays here for 30 days. Restore puts it back as it was.")
                ErasingLine(state: model.erasing)
                if let unopened {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Clew also keeps data it once couldn't open. Delete for good doesn't change it.")
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([unopened]) }
                            .buttonStyle(.link)
                    }
                    .debugFrame("trashUnopened")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .onAppear(perform: read)
        .onChange(of: reads) { _, _ in read() }
        .alert(Text("Delete “\(asking?.title ?? "")” for good?"),
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { entry in
            Button("Delete for Good", role: .destructive) { deleteForGood(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text(Self.warning(daysDone: entry.daysDone))
        }
    }

    /// Reading again drops an old failure (Gemini review).
    private func read() {
        unopened = model.unopenedFiles
        if let read = model.trash() {
            entries = read
            failure = nil
        } else {
            entries = []
            failure = String(localized: "Couldn't read Trash. Try again.")
        }
    }

    private func restore(_ entry: TrashEntry) {
        let failed = model.restore(entry)
        read()
        failure = failed ?? failure
    }

    private func deleteForGood(_ entry: TrashEntry) {
        let failed = model.deleteForGood(entry)
        read()
        failure = failed ?? failure
    }

    /// What goes and what stays, before it is too late to change your mind.
    static func warning(daysDone: Int) -> LocalizedStringResource {
        switch daysDone {
        case 0: "It's removed from Clew and its backups on this Mac. You can't undo this."
        case 1: "Its name is removed from Clew and its backups on this Mac. The day you did it still counts in your history. You can't undo this."
        default: "Its name is removed from Clew and its backups on this Mac. The \(daysDone) days you did it still count in your history. You can't undo this."
        }
    }

    static func icon(_ kind: TrashEntry.Kind) -> String {
        switch kind {
        case .item(.once): "checkmark.circle"
        case .item(.habit): "repeat"
        case .item(.goal): "target"
        case .item(.link): "link"
        case .note: "note.text"
        }
    }

    static func kind(_ kind: TrashEntry.Kind) -> LocalizedStringResource {
        switch kind {
        case .item(.once): "Task"
        case .item(.habit): "Habit"
        case .item(.goal): "Goal"
        case .item(.link): "Link"
        case .note: "Note"
        }
    }
}
