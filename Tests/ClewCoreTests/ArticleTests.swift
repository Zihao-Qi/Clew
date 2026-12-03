import ClewCore
import ClewDomain
import Foundation
import Testing

/// SPEC "Articles" (2026-12-02): pages saved from Chrome, matched by their address.
@Suite struct ArticleTests {
    let store = FakeStore()
    let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
    var clew: Clew { Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }

    @discardableResult
    private func save(_ address: String, canonical: String? = nil, _ title: String = "An article") throws -> ArticleSaved {
        try clew.saveArticle(address: address, canonical: canonical, title: title)
    }
    private var articles: [Item] { store.state.items.values.filter { $0.source == .extensionArticles } }
    private func page() throws -> CollectionDetails { try #require(try clew.collection(.extensionArticles)) }
    private func later(_ seconds: TimeInterval) { clock.set(clock.now().addingTimeInterval(seconds)) }

    @Test func aSavedPageIsInToReadWithItsTitleAndAddress() throws {
        #expect(try save("https://example.com/post?id=3&utm_source=x&fbclid=1#comments", "  A  good\n post ") == .added)
        let item = try #require(articles.first)
        #expect(item.title == "A good post")
        #expect(item.url?.absoluteString == "https://example.com/post?id=3")
        #expect(item.kind == .link && item.deletedAt == nil)
        #expect(try page().notStarted.map(\.item.id) == [item.id])
        #expect(try clew.collections().first { $0.source == .extensionArticles }?.toWatch == 1)
    }

    @Test func savingAgainChangesNothing() throws {
        try save("https://example.com/post")
        // http as https, www., a trailing /, a #place and tracking parameters are ignored.
        for again in ["http://www.example.com/post/", "https://example.com/post#top", "https://example.com/post?utm_medium=a",
                      "https://example.com/post?gclid=1", "https://example.com/post?utm_source=x&", "https://example.com:443/post",
                      "http://example.com:80/post"] {
            #expect(try save(again, "Another title") == .already)
        }
        #expect(articles.count == 1 && articles[0].title == "An article")
        // Another path or query is another article.
        #expect(try save("https://example.com/post?page=2") == .added)
        #expect(try save("https://example.com/post?page=2&") == .already)   // a stray & is nothing
        #expect(try save("https://blog.example.com/post") == .added)
        // Another port is another address.
        #expect(try save("https://example.com:8443/post") == .added)
        #expect(try save("http://example.com:443/post") == .added)
    }

    @Test func aReadArticleSaysSo() throws {
        try save("https://example.com/post")
        _ = try clew.checkIn(itemId: try #require(articles.first).id)
        #expect(try save("https://example.com/post") == .alreadyRead)
    }

    @Test func theCanonicalAddressIsSavedWhenOnTheSameSite() throws {
        try save("https://www.example.com/amp/post?ref=feed", canonical: "https://example.com/post")
        #expect(articles.first?.url?.absoluteString == "https://example.com/post")
        // Either address matches it.
        #expect(try save("https://example.com/post") == .already)
        #expect(try save("https://www.example.com/amp/post?ref=feed", canonical: "https://example.com/post") == .already)
        #expect(try save("https://example.com/other", canonical: "https://example.com/post") == .already)
        // Saved by its own address, then found with a canonical one: still the same page.
        try save("https://example.com/a")
        #expect(try save("https://example.com/a", canonical: "https://example.com/a-canonical") == .already)
    }

    @Test func aCanonicalOnAnotherSiteOrTheHomePageIsIgnored() throws {
        try save("https://example.com/a", canonical: "https://other.com/a")
        try save("https://example.com/b", canonical: "https://example.com/")
        try save("https://example.com/b2", canonical: "https://example.com//?utm_source=x&")
        try save("https://example.com/c", canonical: "https://sub.example.com/c")
        try save("https://example.com/d", canonical: "javascript:alert(1)")
        #expect(Set(articles.compactMap { $0.url?.absoluteString })
                == ["https://example.com/a", "https://example.com/b", "https://example.com/b2", "https://example.com/c",
                   "https://example.com/d"])
    }

    @Test func onlyWebAddressesAreSaved() throws {
        for bad in ["file:///Users/me/a.html", "chrome://settings", "ftp://example.com/a", "not an address", "https://",
                    "https://example.com/" + String(repeating: "a", count: Clew.maxArticleAddress)] {
            #expect(throws: ClewError.invalidURL) { try save(bad) }
        }
        #expect(articles.isEmpty)
    }

    @Test func aUserNameAndPasswordAreNeverKept() throws {
        try save("https://me:secret@example.com/a")
        #expect(articles.first?.url?.absoluteString == "https://example.com/a")
    }

    @Test func noTitleFallsBackToTheAddress() throws {
        try save("https://example.com/post", "   ")
        #expect(articles.first?.title == "example.com/post")
    }

    /// GPT review 2026-12-03: Chrome's title for a page without one is its address, which
    /// can hold a user name and password.
    @Test func aTitleThatIsTheAddressIsReplacedByTheCleanOne() throws {
        let raw = "https://me:secret@example.org/untitled?utm_source=feed#chapter"
        try save(raw, raw)
        try save("https://example.org/two", "me:secret@www.example.org/two")
        #expect(Set(articles.map(\.title)) == ["example.org/untitled", "example.org/two"])
        // Not an address on this site: kept as it is.
        try save("https://example.org/three", "other.com/page")
        try save("https://example.org/four", "Example.org")
        #expect(articles.filter { ["other.com/page", "Example.org"].contains($0.title) }.count == 2)
        // Gemini review: a long address (past the title's length), plain http's port, and a
        // site's name on its home page.
        let long = "https://me:secret@example.org/" + String(repeating: "a", count: 250)
        try save(long, long)
        try save("http://example.org/five", "me:secret@example.org:80/five")
        try save("https://example.org/", "Example.org")
        // Round 2: near the address limit, with control characters, a home page's query.
        let longest = "https://me:secret@www.example.org/" + String(repeating: "b", count: 2_000)
        try save(longest, longest + "?utm_source=feed&utm_medium=x#top")   // the title is past the limit
        try save("https://example.org/six", "\u{1}https://me:secret@exa\u{7}mple.org/six")
        try save("https://example.org/?id=1", "example.org?id=1&utm_source=feed")
        try save("https://example.net/", "example.net#top")
        try save("https://example.org/caf%c3%a9", "https://me:secret@example.org/caf%C3%A9")
        #expect(articles.allSatisfy { !$0.title.contains("secret") && !$0.title.contains("utm") && !$0.title.contains("#") })
        #expect(articles.contains { $0.url?.path == "/" && $0.url?.query == nil && $0.title == "Example.org" })
    }

    /// GPT review 2026-12-03: saved with its canonical address, then found again without it.
    @Test func bothAddressesFindTheSamePage() throws {
        #expect(try save("https://example.com/amp/story", canonical: "https://example.com/story") == .added)
        #expect(try save("https://example.com/amp/story") == .already)
        #expect(articles.count == 1)
        // Deleted, then saved by that address: it comes back rather than a second one.
        try clew.deleteItem(itemId: try #require(articles.first).id)
        later(60)
        #expect(try save("https://www.example.com/amp/story/") == .restored)
        #expect(articles.count == 1 && articles.first?.deletedAt == nil)
        // Saved by its own address first, then found with a canonical one: remembered too.
        try save("https://example.com/p")
        #expect(try save("https://example.com/amp/p", canonical: "https://example.com/p") == .already)
        #expect(try save("https://example.com/amp/p") == .already)
        // Deleted, then brought back with a canonical one: remembered too.
        try save("https://example.com/q")
        try clew.deleteItem(itemId: try #require(articles.first { $0.url?.path == "/q" }).id)
        later(60)
        #expect(try save("https://example.com/amp/q", canonical: "https://example.com/q") == .restored)
        #expect(try save("https://example.com/amp/q") == .already)
        #expect(articles.count == 3 && articles.allSatisfy { $0.deletedAt == nil })
        // Read before it was found with a canonical one: remembered then too.
        try save("https://example.com/r")
        _ = try clew.checkIn(itemId: try #require(articles.first { $0.url?.path == "/r" }).id)
        #expect(try save("https://example.com/amp/r", canonical: "https://example.com/r") == .alreadyRead)
        #expect(try save("https://example.com/amp/r") == .alreadyRead)
        // Read: found again as read.
        _ = try clew.checkIn(itemId: try #require(articles.first { $0.url?.path == "/q" }).id)
        #expect(try save("https://example.com/amp/q") == .alreadyRead)
    }

    /// Gemini review: an address reused for the next page (`/latest`) follows its canonical.
    @Test func aReusedAddressFollowsItsCanonical() throws {
        #expect(try save("https://example.com/latest", canonical: "https://example.com/p1") == .added)
        #expect(try save("https://example.com/latest", canonical: "https://example.com/p2") == .added)
        #expect(try save("https://example.com/p2") == .already)
        #expect(try save("https://example.com/p1") == .already)
        #expect(articles.count == 2)
        // Without a canonical, it is the page it was last saved as (/p2, not read /p1).
        _ = try clew.checkIn(itemId: try #require(articles.first { $0.url?.path == "/p1" }).id)
        #expect(try save("https://example.com/latest") == .already)
        #expect(articles.count == 2)
        // Once it names itself, it is its own page, and no longer stands for /p2.
        #expect(try save("https://example.com/latest", canonical: "https://example.com/latest") == .added)
        try clew.deleteItem(itemId: try #require(articles.first { $0.url?.path == "/latest" }).id)
        later(60)
        #expect(try save("https://example.com/latest") == .restored)
    }

    /// Gemini review: of two deleted pages, the one the page calls itself comes back,
    /// even when the other was deleted later.
    @Test func theCanonicalPageIsTheOneRestored() throws {
        try save("https://example.com/y"); later(60)
        try save("https://example.com/x"); later(60)
        try clew.deleteItem(itemId: try #require(articles.first { $0.url?.path == "/y" }).id); later(60)
        try clew.deleteItem(itemId: try #require(articles.first { $0.url?.path == "/x" }).id); later(60)
        #expect(try save("https://example.com/x", canonical: "https://example.com/y") == .restored)
        #expect(articles.filter { $0.deletedAt == nil }.map { $0.url?.path } == ["/y"])
    }

    /// Gemini review: two saved pages are never joined by an alias.
    @Test func twoSavedPagesStayTwo() throws {
        try save("https://example.com/a"); later(60)
        try save("https://example.com/b"); later(60)
        #expect(try save("https://example.com/a", canonical: "https://example.com/b") == .already)
        let b = try #require(articles.first { $0.url?.path == "/b" })
        _ = try clew.checkIn(itemId: b.id)
        // The page calls itself /b: that is the one it is.
        #expect(try save("https://example.com/a", canonical: "https://example.com/b") == .alreadyRead)
        try clew.deleteItem(itemId: try #require(articles.first { $0.url?.path == "/a" }).id)
        later(60)
        #expect(try save("https://example.com/a") == .restored)  // /a back, not /b found read
        #expect(try save("https://example.com/a") == .already)
        #expect(articles.count == 2)
    }

    @Test func newestSavedFirst() throws {
        try save("https://example.com/1"); later(60)
        try save("https://example.com/2"); later(60)
        try save("https://example.com/3")
        #expect(try page().notStarted.map { $0.item.url!.lastPathComponent } == ["3", "2", "1"])
    }

    @Test func savingADeletedArticleBringsItBackToRead() throws {
        try save("https://example.com/1"); later(60)
        try save("https://example.com/2"); later(60)
        let first = try #require(articles.first { $0.url?.lastPathComponent == "1" })
        _ = try clew.checkIn(itemId: first.id)
        try clew.deleteItem(itemId: first.id)
        later(60)
        #expect(try save("http://www.example.com/1/") == .restored)
        let back = try page()
        #expect(back.notStarted.map { $0.item.url!.lastPathComponent } == ["1", "2"])
        #expect(back.done.isEmpty && back.finishedAllTime == 0)
        #expect(articles.count == 2)
    }

    /// SPEC 2026-12-03: no circle; right-click "Mark as read", and "Not read" from Done.
    @Test func markAsReadAndNotRead() throws {
        try save("https://example.com/1")
        let id = try #require(articles.first).id
        _ = try clew.checkIn(itemId: id)
        #expect(try page().done.map(\.item.id) == [id] && page().finishedAllTime == 1)
        try clew.markNotFinished(itemId: id)
        let back = try page()
        #expect(back.done.isEmpty && back.notStarted.map(\.item.id) == [id] && back.finishedAllTime == 0)
        // Read on an earlier day: Not read still takes it out of Done.
        _ = try clew.checkIn(itemId: id)
        later(3 * 86_400)
        try clew.markNotFinished(itemId: id)
        #expect(try page().done.isEmpty && page().finishedAllTime == 0)
        // A deleted article is not undone this way (it is gone).
        _ = try clew.checkIn(itemId: id)
        try clew.deleteItem(itemId: id)
        #expect(throws: ClewError.notAllowed) { try clew.markNotFinished(itemId: id) }
    }

    @Test func aListThatIsOffSavesNothing() throws {
        try clew.setCollection(.extensionArticles, on: false)
        #expect(throws: ClewError.listTurnedOff) { try save("https://example.com/post") }
        #expect(articles.isEmpty)
        #expect(try clew.collections().allSatisfy { $0.source != .extensionArticles })
    }

    @Test func articlesAreNotImportedOrClicked() throws {
        #expect(throws: ClewError.notAllowed) {
            try clew.importExternal(ImportBatch(source: .extensionArticles, entries: [], listTotal: nil,
                                                scan: ScanReport(found: 0, parsed: 0, selectorVersion: "t")))
        }
        #expect(throws: ClewError.notAllowed) {
            try clew.bookmarkChanged(source: .extensionArticles, entry: ExternalEntry(externalRef: "a", title: "a"), bookmarked: true)
        }
    }

    // MARK: Reading (SPEC "Progress", "Read by reading")

    private func chrome(_ ref: String) throws -> ChromeArticle { try #require(try clew.savedArticles().first { $0.ref == ref }) }

    @Test func progressOnlyGrowsAndNinetyPercentIsRead() throws {
        try save("https://example.com/post")
        #expect(try chrome("example.com/post") == ChromeArticle(ref: "example.com/post", keys: ["example.com/post"], read: false, progress: 0, round: 0))
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.5) == .counted)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.3) == .counted)
        #expect(try page().inProgress.map(\.watched) == [0.5])
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.57) == .counted)
        #expect(try page().inProgress.map(\.watched) == [0.57])   // not 0.56
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.899) == .counted)   // 0.89
        #expect(try page().done.isEmpty)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.9) == .read)
        #expect(try page().done.first?.doneToday == true && chrome("example.com/post").read)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 1) == .read)
        #expect(try page().finishedAllTime == 1)   // one tick, not two
    }

    @Test func notReadStartsTheReadingAgain() throws {
        try save("https://example.com/post")
        try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.95)
        try clew.markNotFinished(itemId: try #require(articles.first).id)
        #expect(try chrome("example.com/post") == ChromeArticle(ref: "example.com/post", keys: ["example.com/post"], read: false, progress: 0, round: 1))
        #expect(try page().notStarted.count == 1)
        // An older sitting's reading still on its way is not counted.
        #expect(throws: ClewError.notAllowed) { try clew.articleProgress(ref: "example.com/post", round: -1, fraction: 0.5) }
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.95) == .stale)
        #expect(try page().done.isEmpty && page().inProgress.isEmpty)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 1, fraction: 0.95) == .read)
    }

    /// Gemini review: with the clock set back, "Not read" still starts again from 0.
    @Test func notReadStartsAgainWhenTheClockWentBack() throws {
        try save("https://example.com/post")
        try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.95)
        later(-86_400)
        try clew.markNotFinished(itemId: try #require(articles.first).id)
        #expect(try chrome("example.com/post").progress == 0)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 1, fraction: 0.01) == .counted)
        #expect(try chrome("example.com/post").progress == 0.01)
    }

    @Test func savingADeletedArticleAgainStartsItsReadingAgain() throws {
        try save("https://example.com/post")
        try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.5)
        try clew.deleteItem(itemId: try #require(articles.first).id)
        #expect(try clew.savedArticles().isEmpty)
        #expect(try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.6) == .gone)
        #expect(try clew.articleProgress(ref: "example.com/other", round: 0, fraction: 0.6) == .gone)
        later(60)
        try save("https://example.com/post")
        #expect(try chrome("example.com/post").round == 1 && chrome("example.com/post").progress == 0)
    }

    @Test func chromeGetsEveryAddressOfAnArticle() throws {
        try save("https://example.com/amp/story", canonical: "https://example.com/story")
        #expect(try chrome("example.com/story").keys == ["example.com/story", "example.com/amp/story"])
    }

    @Test func readingIsRefusedWhenOffOrOutOfRange() throws {
        try save("https://example.com/post")
        for bad in [Double.nan, -0.1, 1.5] {
            #expect(throws: ClewError.notAllowed) { try clew.articleProgress(ref: "example.com/post", round: 0, fraction: bad) }
        }
        try clew.setCollection(.extensionArticles, on: false)
        #expect(throws: ClewError.listTurnedOff) { try clew.savedArticles() }
        #expect(throws: ClewError.listTurnedOff) { try clew.articleProgress(ref: "example.com/post", round: 0, fraction: 0.5) }
    }

    /// The extension matches pages by the same rule (Contract/v1/article-keys.json).
    @Test func keysMatchTheSharedCases() throws {
        struct Case: Decodable { let address: String; let key: String? }
        struct Cases: Decodable { let keys: [Case] }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Contract/v1/article-keys.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).keys
        #expect(cases.count >= 10)
        for c in cases {
            #expect(Clew.articleKey(of: c.address) == c.key, "\(c.address) → \(Clew.articleKey(of: c.address) ?? "nil")")
        }
    }
}
