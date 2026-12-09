#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_LABELS_TEST=1`: what VoiceOver reads for Settings › Notifications' two
    /// summary times (AGENTS rule 8): each its own name, not both "Time" (review
    /// 2026-12-08). Read off the NSDatePickers, as VoiceOver reads them. SwiftUI's own
    /// accessibility tree is empty in an off-screen check window, so labels on SwiftUI
    /// controls cannot be checked here, nor a SwiftUI label overriding the picker's
    /// own (TimePicker's `label` says not to add one). In-memory data.
    static func startLabelsTest() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: MiddayClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                let model = AppModel(clew: clew, notify: false)
                let window = NSWindow(contentRect: NSRect(x: -10_000, y: -6_000, width: 720, height: 900),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: SettingsView(model: model, pane: .notifications))
                window.orderFront(nil)
                func pickers(_ v: NSView) -> [NSDatePicker] {
                    (v as? NSDatePicker).map { [$0] } ?? v.subviews.flatMap(pickers)
                }
                for _ in 0..<20 where (window.contentView.map(pickers) ?? []).count < 2 {
                    try await Task.sleep(for: .milliseconds(100))
                }
                let labels = window.contentView.map(pickers)?.map { $0.accessibilityLabel() ?? "" } ?? []
                report("the summary times are told apart: \(labels)",
                       labels == ["Morning summary time", "Evening summary time"])
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("labels test failed:", error)
                exit(1)
            }
        }
    }
}
#endif
