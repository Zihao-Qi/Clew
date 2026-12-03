#if DEBUG
import AppKit
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

extension Snapshot {
    /// `CLEW_ARTICLES_TEST=1`: Articles in the app (SPEC 2026-12-02): pages saved as from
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
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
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
                report("Articles is among the lists with a switch (Settings › Lists lists them)", Clew.collectionSources.contains(.extensionArticles))
                model.setCollection(.extensionArticles, on: false)
                model.refresh()
                report("turned off, it leaves the menu",
                       !model.collections.contains { $0.source == .extensionArticles }
                           && model.collections.allSatisfy { $0.source != .extensionArticles })
                model.setCollection(.extensionArticles, on: true)
                model.refresh()
                report("turned on again, it is back with what it held",
                       model.collections.first { $0.source == .extensionArticles }?.toWatch == 2)
                exit(failures == 0 ? 0 : 1)
            } catch {
                print("articles test failed:", error)
                exit(1)
            }
        }
    }
}
#endif
