import AppKit
import ClewStore
import SwiftUI

/// The menu when the data can't be opened (SPEC 12): what failed, in plain words, and
/// the backups to bring one back. A recovery keeps the files that wouldn't open.
/// A missing or empty data file has a screen of its own: one choice and one main button.
struct DataTroubleView: View {
    @Bindable var model: AppModel
    let trouble: DataTrouble
    @State private var backups: [Backups.Entry] = []
    @State private var confirming: Backups.Entry?
    @State private var message: String?
    /// The missing-data screen: the backup its menu shows, and Start fresh's question.
    @State private var chosen: Backups.Entry?
    @State private var asksFresh = false

    var body: some View {
        Group {
            if trouble.reason == .missing { missing } else { couldNotOpen }
        }
        .onAppear(perform: reload)
        .onChange(of: trouble) { _, _ in reload() }
    }

    // MARK: The file is missing or empty

    /// Restore doesn't ask first: there is no data to replace.
    private var missing: some View {
        VStack(alignment: .leading, spacing: 0) {
            if asksFresh { freshQuestion } else { chooseBackup }
            if let message {
                Text(message)
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .debugFrame("missingFailure")
                    .padding(.top, 12)
            }
        }
        .controlSize(.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    @ViewBuilder private var chooseBackup: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Clew can't find your data")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            missingMenu
        }
        Text(explanation)
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .debugFrame("missingExplanation:" + explanation)
            .padding(.top, 5)
        if !backups.isEmpty {
            backupPicker
                .debugFrame("missingBackup:" + (chosen.map(Self.name) ?? ""))
                .padding(.top, 16)
        }
        HStack {
            Button { (asksFresh, message) = (true, nil) } label: {
                Text("Start fresh instead").font(.callout).foregroundStyle(.secondary).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Start fresh instead"))
            .debugFrame("missingFresh")
            Spacer()
            if let chosen {
                Button("Restore") {
                    message = model.recover(chosen)
                    reload()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(Text("Restore the backup from \(SettingsView.dayText(chosen.day))"))
                .debugFrame("missingRestore")
            }
        }
        .padding(.top, 12)
    }

    /// The width of the text above and the buttons below.
    @ViewBuilder private var backupPicker: some View {
        let picker = Picker(selection: Binding(get: { chosen }, set: { choose($0) })) {
            ForEach(backups) { entry in Text(verbatim: Self.name(entry)).tag(Optional(entry)) }
        } label: { Text("Backup") }
        .labelsHidden()
        .pickerStyle(.menu)
        .accessibilityLabel(Text("Backup"))
        if #available(macOS 26, *) { picker.buttonSizing(.flexible) } else { picker.frame(maxWidth: .infinity) }
    }

    /// What failed was about the backup chosen before.
    private func choose(_ entry: Backups.Entry?) {
        chosen = entry
        message = nil
    }

    private var missingMenu: some View {
        Menu {
            // No file worth showing: its folder, with the backups marked.
            Button("Show in Finder") {
                if let url = trouble.databaseURL {
                    NSWorkspace.shared.activateFileViewerSelecting([Backups(databaseURL: url).directory])
                }
            }
            .accessibilityLabel(Text("Show Clew's data in Finder"))
            Button("Quit Clew") { NSApp.terminate(nil) }
                .accessibilityLabel(Text("Quit Clew"))
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 20, height: 16).contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text("More"))
        .debugFrame("missingMenu")
    }

    @ViewBuilder private var freshQuestion: some View {
        Text("Start with no tasks?")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
        if !backups.isEmpty {
            Text("You can still restore a backup later.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.top, 5)
        }
        HStack(spacing: 8) {
            Spacer()
            Button("Cancel") { asksFresh = false }
                .accessibilityLabel(Text("Don't start fresh"))
                .debugFrame("missingFreshCancel")
            Button("Start fresh") {
                asksFresh = false
                model.startFresh()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(Text("Start fresh"))
            .debugFrame("missingFreshStart")
        }
        .padding(.top, 18)
    }

    /// "Fri, Dec 25 · Saved before an update"; a daily one is only its day.
    static func name(_ entry: Backups.Entry) -> String {
        [SettingsView.dayText(entry.day), caption(entry.kind)].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: The data won't open

    private var couldNotOpen: some View {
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
        case .missing:
            // None are listed only if the Backups folder can't be read: with none, Clew starts.
            if trouble.databaseURL.map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
                backups.isEmpty ? String(localized: "The file is empty, and Clew can't read its backups.")
                    : String(localized: "The file is empty. Choose a backup to restore.")
            } else {
                backups.isEmpty ? String(localized: "The file is missing, and Clew can't read its backups.")
                    : String(localized: "The file is missing. Choose a backup to restore.")
            }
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

    private func reload() {
        backups = model.troubleBackups()
        if !backups.contains(where: { $0 == chosen }) { chosen = backups.first }   // the newest
        #if DEBUG
        DebugFrames.chooseBackup = { url in choose(backups.first { $0.url == url }) }
        #endif
    }
}
