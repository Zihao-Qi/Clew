#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_ARTICLES_TEST=1`: Articles in the app (SPEC 2026-12-02; reading 2026-12-03): pages saved as from
    /// Chrome make a third collection, "Articles  2 to read", whose page lists them
    /// newest first under "To read"; it has its switch in Settings › General › Lists and
    /// leaves the menu when off. In-memory data; its own check so a change here runs only
    /// these (user, 2026-12-02).
    static func startArticlesTest() {
        Task { @MainActor in
            var failures = 0
            @MainActor func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name)
                fflush(stdout)
            }
            struct Missing: Error { let what: String }
            func need<T>(_ value: T?, _ what: String) throws -> T {
                guard let value else { throw Missing(what: what) }
                return value
            }
            do {
                // A clock that can be set back, to read an article on an earlier day.
                final class ShiftClock: Clock, @unchecked Sendable {
                    var by: TimeInterval = 0
                    func now() -> Date { Date().addingTimeInterval(by) }
                }
                let clock = ShiftClock()
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.saveArticle(address: "https://example.com/first", canonical: nil, title: "First")
                try await Task.sleep(for: .milliseconds(20))
                try clew.saveArticle(address: "https://example.com/second", canonical: nil, title: "Second")
                let model = AppModel(clew: clew, notify: false)
                model.refresh()

                let row = model.collections.first { $0.source == .extensionArticles }
                report("saved pages make an Articles row", row?.toWatch == 2)
                report("it reads \"Articles\" and \"2 to read\" with a page icon",
                       row.map { CollectionStyle.name($0.source) == "Articles"
                           && CollectionStyle.left($0.toWatch, $0.source) == "2 to read"
                           && CollectionStyle.icon($0.source) == "doc.text" } == true)
                report("articles are read, videos watched",
                       CollectionStyle.reads(.extensionArticles) && CollectionStyle.reads(.extensionX)
                           && !CollectionStyle.reads(.extensionYouTube)
                           && CollectionStyle.left(1, .extensionYouTube) == "1 to watch"
                           && CollectionStyle.notDone(.extensionArticles) == "Not read")
                let page = model.collection(.extensionArticles)
                report("its page lists them newest first", page?.notStarted.map(\.item.title) == ["Second", "First"])
                // No circle (SPEC 2026-12-03): the rendered row's circle, and its menu's choices.
                @MainActor func hasCircle(_ entry: CollectionEntry) async throws -> Bool {
                    try await rendered(entry)["collectionCircle:\(entry.id)"] != nil
                }
                /// The row's recorded frames, drawn in a window of its own.
                @MainActor func rendered(_ entry: CollectionEntry) async throws -> [String: CGRect] {
                    DebugFrames.frames = DebugFrames.frames.filter { !$0.key.hasSuffix(":\(entry.id)") }
                    let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 320, height: 40),
                                          styleMask: [.titled], backing: .buffered, defer: false)
                    window.contentView = NSHostingView(rootView: CollectionEntryRow(entry: entry, model: model).frame(width: 320))
                    window.orderFront(nil)
                    try await Task.sleep(for: .milliseconds(300))
                    window.orderOut(nil)
                    return DebugFrames.frames
                }
                let article = try need(page?.notStarted.first, "a saved article")
                report("an article's row has no circle", try await !hasCircle(article))
                report("it offers Mark as read and Delete", CollectionEntryRow.choices(article) == [.markRead, .delete])
                try clew.importExternal(ImportBatch(source: .extensionX, entries: [ExternalEntry(externalRef: "1850000000000000001", title: "A post")],
                                                    listTotal: nil, scan: ScanReport(found: 1, parsed: 1, selectorVersion: "t"), fromTop: 1))
                model.refresh()
                let post = try need(model.collection(.extensionX)?.notStarted.first, "a post")
                report("a post keeps its circle, and Delete", try await hasCircle(post) && CollectionEntryRow.choices(post) == [.delete])
                try clew.importExternal(ImportBatch(source: .extensionYouTube, entries: [ExternalEntry(externalRef: "aaaaaaaaaaa", title: "A video")],
                                                    listTotal: 1, scan: ScanReport(found: 1, parsed: 1, selectorVersion: "t")))
                model.refresh()
                let video = try need(model.collection(.extensionYouTube)?.notStarted.first, "a video")
                report("a video keeps its circle", try await hasCircle(video))
                // Read two days ago (Gemini review: Not read must undo an older day's tick too).
                clock.by = -2 * 86_400
                model.refresh()
                CollectionEntryRow.perform(.markRead, on: article, model)
                clock.by = 0
                model.refresh()
                let read = try need(model.collection(.extensionArticles)?.done.first, "a read article")
                report("Mark as read moves it to Done", read.id == article.id && !read.doneToday)
                let readCircle = try await hasCircle(read)
                report("there it offers Not read and Delete, still no circle",
                       CollectionEntryRow.choices(read) == [.notRead, .delete] && !readCircle)
                CollectionEntryRow.perform(.notRead, on: read, model)
                report("Not read brings it back", model.collection(.extensionArticles)?.done.isEmpty == true
                       && model.collection(.extensionArticles)?.finishedAllTime == 0)
                let second = try need(model.collection(.extensionArticles)?.notStarted.first { $0.item.title == "Second" }, "Second")
                CollectionEntryRow.perform(.delete, on: second, model)
                report("Delete takes it out", model.collection(.extensionArticles)?.notStarted.map(\.item.title) == ["First"])
                report("Articles is among the lists with a switch (Settings › Lists lists them)", Clew.collectionSources.contains(.extensionArticles))
                model.setCollection(.extensionArticles, on: false)
                model.refresh()
                report("turned off, it leaves the menu",
                       !model.collections.contains { $0.source == .extensionArticles }
                           && model.collections.allSatisfy { $0.source != .extensionArticles })
                model.setCollection(.extensionArticles, on: true)
                model.refresh()
                report("turned on again, it is back with what it held",
                       model.collections.first { $0.source == .extensionArticles }?.toWatch == 1)
                // Reading counted in Chrome (SPEC "Progress"): shown as a video's watch
                // progress is, said as "read", its line under the title from the row's start.
                try clew.articleProgress(ref: "example.com/first", round: 0, fraction: 0.4)
                model.setBarStyle(.underTitle)
                model.refresh()
                let reading = try need(model.collection(.extensionArticles)?.inProgress.first, "an article being read")
                report("reading shows as progress, said as read",
                       reading.watched == 0.4 && CollectionStyle.progress(0.4, .extensionArticles) == "40 percent read"
                           && CollectionStyle.progress(0.4, .extensionYouTube) == "40 percent watched")
                let line = try await rendered(reading)["collectionProgress:\(reading.id)"]
                report("its line starts where the title does (no circle before it)", line.map { $0.minX < 10 && $0.width > 200 } == true)
                // A burst of imports, each its own write: one refresh for them all (review).
                try await Task.sleep(for: .milliseconds(400))
                let before = model.refreshes
                for n in 0..<10 {
                    try clew.importExternal(ImportBatch(source: .extensionYouTube,
                                                        entries: [ExternalEntry(externalRef: "burst\(n)aaaaa", title: "Burst \(n)")],
                                                        listTotal: nil))
                }
                // What the menu shows (the refreshed rows), not a fresh read (review).
                @MainActor func shownVideos() -> Int? { model.collections.first { $0.source == .extensionYouTube }?.toWatch }
                for _ in 0..<30 where shownVideos() != 11 {
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await Task.sleep(for: .milliseconds(400))   // waited: any refresh still to come
                report("a burst of imports refreshes once, and shows them all",
                       model.refreshes - before == 1 && shownVideos() == 11)
                // XARTICLES_PNG=1: the rows as the page shows them, for a look (not a check).
                if ProcessInfo.processInfo.environment["XARTICLES_PNG"] != nil {
                    try clew.saveArticle(address: "https://example.com/third", canonical: nil,
                                         title: "A longer article title that runs past the edge of the page")
                    model.refresh()
                    let articles = model.collection(.extensionArticles)
                    let rows = VStack(alignment: .leading, spacing: 2) {
                        ForEach((articles?.inProgress ?? []) + (articles?.notStarted ?? []) + (model.collection(.extensionX)?.notStarted ?? [])) {
                            CollectionEntryRow(entry: $0, model: model)
                        }
                    }.padding(12).frame(width: 320)
                    for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                        // The app's sandbox keeps the file in its container: printed for the developer.
                        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("articles-\(name).png")
                        Snapshot.render(rows, appearance: look, to: file)
                        if let png = try? Data(contentsOf: file) { print("PNG articles-\(name).png \(png.base64EncodedString())") }
                    }
                }
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("articles test failed:", error)
                exit(1)
            }
        }
    }
}
#endif
