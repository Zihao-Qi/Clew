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
}
