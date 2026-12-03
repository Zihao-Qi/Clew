import ClewCore
import ClewDomain
import Foundation

/// Gateway `/v1` wire types. The JSON examples in `Contract/v1/` are the contract:
/// these types and the extension's TypeScript types are both tested against them.
public enum API {
    public static let version = 1

    /// `GET /v1/hello?nonce=…[&client=…]`. `proof` is `HMAC-SHA256(secret, nonce)`,
    /// present only for a known client: Clew proves itself before the client sends
    /// its token (ARCHITECTURE §6).
    public struct Hello: Codable, Hashable, Sendable {
        public var app: String
        public var api: Int
        public var proof: String?
    }

    /// `POST /v1/pair`
    public struct PairRequest: Codable, Hashable, Sendable {
        public var code: String
        public var name: String
    }

    public struct PairResponse: Codable, Hashable, Sendable {
        public var clientId: UUID
        public var token: String
        /// Base64url; the key for `hello` proofs.
        public var secret: String
        public var scopes: [Scope]
    }

    /// `POST /v1/import` (scope `import`)
    public struct ImportRequest: Codable, Hashable, Sendable {
        public var source: Source
        /// The site's own count of the list, if the page shows one.
        public var listTotal: Int?
        public var entries: [ExternalEntry]
        public var scan: ScanReport
        /// For a list without a count (X bookmarks): how many leading entries were seen
        /// as one unbroken run from the top of the list (the gap rule).
        public var fromTop: Int?
        /// For a list without a count: the scraper saw the list's end (SPEC 2026-11-13).
        public var reachedEnd: Bool?
        /// For a list without a count: when the page was loaded, in milliseconds since 1970
        /// (JavaScript's `Date.now()`, the same Mac's clock). Optional: older extensions omit it.
        public var pageLoadedAt: Int64?
    }

    public struct ImportResponse: Codable, Hashable, Sendable {
        public var result: ImportResult
        public var needsUpdate: Bool
        /// Items on this source's list now, ticked or not.
        public var listCount: Int
    }

    /// `POST /v1/bookmark` (scope `import`): the bookmark button was clicked on a post.
    public struct BookmarkRequest: Codable, Hashable, Sendable {
        public var source: Source
        public var entry: ExternalEntry
        /// True when the post was bookmarked, false when the bookmark was removed.
        public var bookmarked: Bool
    }

    public struct BookmarkResponse: Codable, Hashable, Sendable {
        public var result: ImportResult
        public var listCount: Int
    }

    /// `POST /v1/articles` (scope `import`): a page saved from Chrome. `canonical` only
    /// when the page has one it can trust (not after its address changed in place).
    public struct ArticleRequest: Codable, Hashable, Sendable {
        public var address: String
        public var canonical: String?
        public var title: String
    }

    public struct ArticleResponse: Codable, Hashable, Sendable {
        public var saved: ArticleSaved
    }

    /// `GET /v1/articles` (scope `import`): the saved articles, so Chrome matches pages
    /// itself and tells Clew only about saved ones (SPEC "What stays in Chrome").
    public struct SavedArticlesResponse: Codable, Hashable, Sendable {
        public var articles: [ChromeArticle]
    }

    /// `POST /v1/articles/progress` (scope `import`): how much of a saved article has
    /// been read in Chrome, in reading `round`.
    public struct ArticleProgressRequest: Codable, Hashable, Sendable {
        public var ref: String
        public var round: Int
        public var fraction: Double
    }

    public struct ArticleProgressResponse: Codable, Hashable, Sendable {
        public var result: ArticleProgressResult
    }

    /// `GET /v1/lists` (scope `import`): each list the extension feeds, and whether the
    /// user has it on (Settings › General › Lists).
    public struct ListsResponse: Codable, Hashable, Sendable {
        public var lists: [ListState]
    }

    public struct ListState: Codable, Hashable, Sendable {
        public var source: Source
        public var on: Bool
    }

    public struct Failure: Codable, Hashable, Sendable {
        public var error: String
    }
}

/// What a paired client may do. The agent's `agent-output` scope arrives in v1.2.
public enum Scope: String, Codable, Hashable, Sendable, CaseIterable {
    case read
    case `import`
}
