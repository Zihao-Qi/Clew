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
        case .running: Text("Removing deleted words from your backups…").debugFrame("erasing")
        case .left(let files):
            Text("Some deleted words may still be in \(files) of Clew's files. Clew will try again.").debugFrame("eraseLeft")
        case .failed:
            Text("Some deleted words may still be in Clew's files. Clew will try again.").debugFrame("eraseFailed")
        }
    }
}

/// The question before Delete for good, about what Trash showed when it was asked: one
/// thing, or all of it (SPEC 2026-12-26).
enum TrashQuestion {
    case one(TrashEntry)
    case all(TrashContents)

    /// Empty Trash. With one thing left in it, that is what it asks about, by name: it may
    /// be an older one, which the list doesn't show.
    static func empty(_ trash: TrashContents) -> TrashQuestion {
        trash.all.count == 1 ? .one(trash.all[0]) : .all(trash)
    }

    var entries: [TrashEntry] {
        switch self {
        case .one(let entry): [entry]
        case .all(let trash): trash.all
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .one(let entry): "Delete “\(entry.title)” for good?"
        case .all: "Empty Trash?"
        }
    }

    var button: LocalizedStringResource {
        switch self {
        case .one: "Delete for Good"
        case .all: "Empty Trash"
        }
    }

    /// What goes and what stays, before it is too late to change your mind.
    var warning: String {
        switch self {
        case .one(let entry):
            return switch entry.daysDone {
            case 0: String(localized: "It's removed from Clew and its backups on this Mac. You can't undo this.")
            case 1: String(localized: "Its name is removed from Clew and its backups on this Mac. The day you did it still counts in your history. You can't undo this.")
            default: String(localized: "Its name is removed from Clew and its backups on this Mac. The \(entry.daysDone) days you did it still count in your history. You can't undo this.")
            }
        case .all(let trash):
            let count = trash.all.count, older = trash.older.count
            let goes = switch older {
            case 0: String(localized: "\(count) things are removed from Clew and its backups on this Mac.")
            case count: String(localized: "\(count) things are removed from Clew and its backups on this Mac, all deleted more than 30 days ago.")
            default: String(localized: "\(count) things are removed from Clew and its backups on this Mac, \(older) of them deleted more than 30 days ago.")
            }
            let stays = trash.all.contains { $0.daysDone > 0 }
                ? [String(localized: "What you did still counts in your history, without the names.")] : []
            return ([goes] + stays + [String(localized: "You can't undo this.")]).joined(separator: " ")
        }
    }
}

/// Settings › Trash (SPEC 2026-12-08, *user*): tasks, habits, goals and notes deleted
/// in the last 30 days, the newest first, each with Restore, and a trash button that
/// deletes it for good after asking (SPEC 2026-12-26). Under it, Empty Trash: all of
/// those, and what left the list since.
struct TrashSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var trash = TrashContents(listed: [], older: [])
    @State private var failure: String?
    @State private var asking: TrashQuestion?
    /// An answer just failed. As the question closes, Settings comes forward and reads
    /// again: that reading keeps `failure`, the next one drops it (Gemini review).
    @State private var justFailed = false
    /// Read with the pane, not at every redraw (it looks at the disk).
    @State private var unopened: URL?

    var body: some View {
        Section {
            if trash.listed.isEmpty && failure == nil {
                Text("Nothing deleted in the last 30 days.")
                    .foregroundStyle(.secondary)
                    .debugFrame("trashEmpty")
            }
            ForEach(trash.listed) { entry in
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
                    Button { asking = .one(entry) } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                        .help(Text("Delete for good…"))
                        .accessibilityLabel(Text("Delete \(entry.title) for good"))
                        .debugFrame("deleteForGood:\(entry.id)")
                }
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red).debugFrame("trashFailure")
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
        .onChange(of: reads) { _, _ in
            let kept = justFailed ? failure : nil
            justFailed = false
            read()
            failure = failure ?? kept
        }
        .alert(asking.map { Text($0.title) } ?? Text(verbatim: ""), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { asked in
            Button(role: .destructive) { deleteForGood(asked.entries) } label: { Text(asked.button) }
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            Text(verbatim: asked.warning)
        }

        if !trash.all.isEmpty {
            Section {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(trash.all.count) deleted in all")
                        Text(Self.summary(trash)).font(.caption).foregroundStyle(.secondary)
                            .debugFrame("trashWhich:\(String(localized: Self.summary(trash)))")
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Empty Trash…") { asking = .empty(trash) }
                        .debugFrame("emptyTrash:\(trash.all.count)")
                }
            } footer: {
                Text("Deletes them for good, from Clew and its backups on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Reading again drops an old failure (Gemini review).
    private func read() {
        unopened = model.unopenedFiles
        if let read = model.wholeTrash() {
            trash = read
            failure = nil
        } else {
            trash = TrashContents(listed: [], older: [])
            failure = String(localized: "Couldn't read Trash. Try again.")
        }
    }

    private func restore(_ entry: TrashEntry) {
        let failed = model.restore(entry)
        read()
        failure = failed ?? failure
    }

    private func deleteForGood(_ entries: [TrashEntry]) {
        let failed = model.deleteForGood(entries)
        read()
        failure = failed ?? failure
        justFailed = failed != nil
    }

    /// Which ones Empty Trash is about: those listed, and those that left the list.
    static func summary(_ trash: TrashContents) -> LocalizedStringResource {
        switch (trash.listed.count, trash.older.count) {
        case (_, 0): "Listed above"
        case (0, _): "Deleted more than 30 days ago"
        case (let listed, 1): "\(listed) listed above and 1 older one"
        case (let listed, let older): "\(listed) listed above and \(older) older ones"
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
