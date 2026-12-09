import ClewCore
import ClewDomain
import SwiftUI

/// Settings › Trash (SPEC 2026-12-08, *user*): tasks, habits, goals and notes deleted
/// in the last 30 days, the newest first, each with Restore. Nothing is erased: a
/// delete only marks it deleted, so there is no Delete Forever.
struct TrashSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var entries: [TrashEntry] = []
    @State private var failure: String?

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
                }
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Trash")
        } footer: {
            Text("What you delete stays here for 30 days. Restore puts it back as it was.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear(perform: read)
        .onChange(of: reads) { _, _ in read() }
    }

    /// Reading again drops an old failure (Gemini review).
    private func read() {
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
