import AppKit
import ClewStore
import SwiftUI

/// The menu when the data can't be opened (SPEC 12): what failed, in plain words, and
/// the backups to bring one back. A recovery keeps the files that wouldn't open.
struct DataTroubleView: View {
    @Bindable var model: AppModel
    let trouble: DataTrouble
    @State private var backups: [Backups.Entry] = []
    @State private var confirming: Backups.Entry?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clew couldn't open your data")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.callout)
                .debugFrame("troubleExplanation")
                .fixedSize(horizontal: false, vertical: true)
            if backups.isEmpty {
                Text("No backups were found.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Or bring back a backup. The files that wouldn't open are kept in the Backups folder.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // As tall as its rows; past four, a fixed height that scrolls.
                if backups.count > 4 {
                    ScrollView { rows }.frame(height: 190)
                } else {
                    rows
                }
            }
            if let message {
                Text(message)
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Try again") {
                    message = nil
                    model.tryAgain()
                    reload()
                }
                .accessibilityLabel(Text("Try to open the data again"))
                .debugFrame("troubleTryAgain")
                if let url = trouble.databaseURL {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        .accessibilityLabel(Text("Show Clew's data in Finder"))
                }
                Spacer()
                Button("Quit Clew") { NSApp.terminate(nil) }
                    .accessibilityLabel(Text("Quit Clew"))
            }
            .padding(.top, 4)
        }
        .padding(16)
        .onAppear(perform: reload)
        .onChange(of: trouble) { _, _ in reload() }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(backups) { entry in row(entry) }
        }
    }

    private var explanation: String {
        switch trouble.reason {
        case .newerVersion:
            String(localized: "Your data was saved by a newer version of Clew, so this one can't read it. Update Clew to open it. Nothing was changed.")
        case .updateCopyFailed(let detail):
            String(localized: "This version of Clew updates your data, and saves a backup of it first. That backup failed (\(detail)), so your data wasn't changed. Free some disk space, then Try again.")
        case .cannotOpen(let detail):
            String(localized: "The data file couldn't be opened: \(detail)")
        }
    }

    @ViewBuilder private func row(_ entry: Backups.Entry) -> some View {
        let day = SettingsView.dayText(entry.day)
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: day)
                if let caption = Self.caption(entry.kind) {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if confirming == entry {
                Button("Cancel") { confirming = nil }
                    .accessibilityLabel(Text("Don't restore the backup from \(day)"))
                Button("Replace") {
                    confirming = nil
                    message = model.recover(entry)
                    reload()
                }
                .accessibilityLabel(Text("Replace the data with the backup from \(day)"))
                .debugFrame("troubleReplace:\(entry.url.lastPathComponent)")
            } else {
                Button("Restore") { confirming = entry }
                    .accessibilityLabel(Text("Restore the backup from \(day)"))
                    .debugFrame("troubleRestore:\(entry.url.lastPathComponent)")
            }
        }
    }

    /// What made a backup that isn't a daily one.
    static func caption(_ kind: Backups.Kind) -> String? {
        switch kind {
        case .daily: nil
        case .beforeRestore: String(localized: "Saved before a restore")
        case .beforeUpdate: String(localized: "Saved before an update")
        }
    }

    private func reload() { backups = model.troubleBackups() }
}
