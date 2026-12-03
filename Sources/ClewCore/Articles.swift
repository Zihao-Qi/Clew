import ClewDomain
import Foundation

/// What saving a page did (SPEC "Articles", 2026-12-02).
public enum ArticleSaved: String, Codable, Hashable, Sendable {
    /// New in To read.
    case added
    /// Already saved and not read: nothing changed.
    case already
    /// Already saved and in Done: nothing changed.
    case alreadyRead
    /// Deleted in Clew before: back in To read, its old ticks voided.
    case restored
}

/// A saved article as Chrome needs it to match pages and count reading (SPEC "What
/// stays in Chrome"): never anything about pages that are not saved.
public struct ChromeArticle: Codable, Hashable, Sendable {
    /// Its key, as Clew matches it.
    public let ref: String
    /// Every key that is this article: its own and the other addresses it was saved under.
    public let keys: [String]
    /// In Done: nothing more to count.
    public let read: Bool
    /// 0–1, as last counted.
    public let progress: Double
    /// Bumped by "Not read" and by saving it again after a delete: reading counted in an
    /// earlier round is not counted (SPEC "Read by reading").
    public let round: Int

    public init(ref: String, keys: [String], read: Bool, progress: Double, round: Int) {
        self.ref = ref
        self.keys = keys
        self.read = read
        self.progress = progress
        self.round = round
    }
}

/// What a progress report did.
public enum ArticleProgressResult: String, Codable, Hashable, Sendable {
    /// Kept (progress only grows).
    case counted
    /// 90% or more: it is read (a tick dated today), or it already was.
    case read
    /// From an earlier round: not counted.
    case stale
    /// Not a saved article (deleted, or never saved).
    case gone
}

extension Clew {
    /// Reading this much of an article marks it read (SPEC "Read by reading").
    public static let articleReadAt = 0.9

    /// The saved articles (not deleted), for Chrome.
    public func savedArticles() throws -> [ChromeArticle] {
        guard try !collectionsOff().contains(.extensionArticles) else { throw ClewError.listTurnedOff }
        return try storeForQueries.read { r in
            let live = try r.items(source: .extensionArticles).filter { $0.deletedAt == nil && $0.externalRef != nil }
            let ids = live.map(\.id)
            let ticked = Set(try r.checkIns(itemIds: ids, from: LocalDay(year: 1, month: 1, day: 1)!).map(\.itemId))
            let progress = try r.watchProgress(itemIds: ids)
            let rounds = try Self.articleRounds(r)
            let aliases = Dictionary(grouping: try Self.articleAliases(r), by: \.value).mapValues { $0.map(\.key) }
            return live.compactMap { item in
                guard let ref = item.externalRef else { return nil }
                return ChromeArticle(ref: ref, keys: [ref] + (aliases[ref] ?? []).sorted(), read: ticked.contains(item.id),
                                     progress: progress[item.id]?.fraction ?? 0, round: rounds[ref] ?? 0)
            }.sorted { $0.ref < $1.ref }
        }
    }

    /// Reading counted in Chrome (SPEC "Progress"): `fraction` of the article's text read
    /// in reading `round`. Progress only grows; at 90% the article is read, with a tick
    /// dated today.
    @discardableResult
    public func articleProgress(ref: String, round: Int, fraction: Double) throws -> ArticleProgressResult {
        guard try !collectionsOff().contains(.extensionArticles) else { throw ClewError.listTurnedOff }
        guard fraction.isFinite, (0...1).contains(fraction), round >= 0 else { throw ClewError.notAllowed }
        // Steps of 0.01, as video progress; 0.29 stays 0.29 (not 0.28: Gemini review).
        let fraction = (fraction * 100 + 1e-6).rounded(.down) / 100
        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let day = LocalDay(of: now, in: zone, rolloverHour: rolloverHour)
        return try storeForQueries.write { w in
            guard let item = try w.items(source: .extensionArticles).first(where: { $0.externalRef == ref && $0.deletedAt == nil })
            else { return .gone }
            guard (try Self.articleRounds(w)[ref] ?? 0) == round else { return .stale }
            guard try w.checkIns(itemIds: [item.id], from: LocalDay(year: 1, month: 1, day: 1)!).isEmpty else { return .read }
            let kept = try w.watchProgress(itemIds: [item.id])[item.id]
            let before = kept?.fraction ?? 0
            if fraction > before {
                // Never dated before what it replaces, or the store keeps the old one
                // (the clock set back after a reset: Gemini review).
                let at = max(now, kept?.observedAt ?? now)
                try w.save(WatchProgress(itemId: item.id, fraction: fraction, observedAt: at, source: .extensionArticles))
            }
            guard max(before, fraction) >= Self.articleReadAt else { return .counted }
            try w.insert(CheckIn(id: newID(), itemId: item.id, localDay: day, at: now, timeZoneId: zone.identifier,
                                 amount: 1, source: .extensionArticles))
            return .read
        }
    }

    /// Starts an article's reading again from 0, in a new round: Chrome's reading from
    /// the round before is no longer counted.
    static func startReadingAgain(_ item: Item, now: Date, _ w: any StoreWriter) throws {
        guard let ref = item.externalRef else { return }
        var rounds = try articleRounds(w)
        rounds[ref, default: 0] += 1
        let json = String(decoding: try JSONEncoder().encode(rounds), as: UTF8.self)
        try w.saveSetting(articleRoundsKey, json: json, updatedAt: now)
        if let kept = try w.watchProgress(itemIds: [item.id])[item.id], kept.fraction > 0 {
            // Never dated before the progress it replaces (the clock may have gone back), or
            // the store keeps the old one (Gemini review).
            try w.save(WatchProgress(itemId: item.id, fraction: 0, observedAt: max(now, kept.observedAt), source: .extensionArticles))
        }
    }

    static let articleRoundsKey = "articleRounds"

    static func articleRounds(_ r: any StoreReader) throws -> [String: Int] {
        guard let json = try r.setting(articleRoundsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Int].self, from: Data(json.utf8))) ?? [:]
    }

    /// Longer addresses are refused (no real article needs more).
    public static let maxArticleAddress = 2_048

    /// Saves a page from Chrome to Articles (SPEC "Articles": Saving). `address` is the
    /// page's own; `canonical` its canonical one, when the extension found one it can
    /// trust. Clew applies the address rules itself: the extension's word is not trusted.
    @discardableResult
    public func saveArticle(address: String, canonical: String?, title: String) throws -> ArticleSaved {
        guard try !collectionsOff().contains(.extensionArticles) else { throw ClewError.listTurnedOff }
        guard let own = Self.articleAddress(address) else { throw ClewError.invalidURL }
        // The canonical address only on the same site, and never the site's home page.
        let canonical = canonical.flatMap { Self.articleAddress($0) }.flatMap { c in
            Self.articleSite(c) == Self.articleSite(own) && !Self.isHomePage(c) ? c : nil
        }
        let saved = canonical ?? own
        let keys = Set([own, saved].map(Self.articleKey))
        let ref = Self.articleKey(saved)
        let ownKey = Self.articleKey(own)
        // A title that is the page's own address (Chrome's tab title for a page without
        // one) could carry its user name and password: the clean address stands in
        // (GPT review 2026-12-03). Checked before a long title is shortened (Gemini review).
        // Without control characters, which the title would lose anyway (Gemini review).
        let raw = String(String.UnicodeScalarView(title.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let given = Self.isAddress(raw, of: own) ? nil : Self.importedTitle(title)
        let title = given ?? Self.importedTitle(ref) ?? ref

        let now = clockForQueries.now()
        return try storeForQueries.write { w in
            let all = try w.items(source: .extensionArticles)
            // A page saved beside a canonical address is found again by its own address
            // when it comes back without one (GPT review 2026-12-03). Only then: a canonical
            // given now is the page's word for itself, and a reused address such as
            // `/latest` moves on to the next page (Gemini review).
            var aliases = try Self.articleAliases(w)
            let known = canonical == nil ? keys.union([aliases[ownKey]].compactMap { $0 }) : keys
            // The page it calls itself first, then its own address, then an alias.
            func rank(_ item: Item) -> Int { item.externalRef == ref ? 0 : item.externalRef == ownKey ? 1 : 2 }
            let matches = all.filter { $0.externalRef.map(known.contains) ?? false }.sorted { rank($0) < rank($1) }
            func remember(_ itemRef: String?) throws {
                guard let itemRef else { return }
                let before = aliases
                aliases[itemRef] = nil   // a page's own address is never another's alias
                // Its own address beside the canonical one, unless that is another saved page.
                if canonical != nil, ownKey != itemRef, !all.contains(where: { $0.externalRef == ownKey }) {
                    aliases[ownKey] = itemRef
                }
                guard aliases != before else { return }
                let json = String(decoding: try JSONEncoder().encode(aliases), as: UTF8.self)
                try w.saveSetting(Self.articleAliasesKey, json: json, updatedAt: now)
            }
            let live = Set(all.filter { $0.deletedAt == nil }.compactMap(\.externalRef))
            var order = try Self.listOrder(.extensionArticles, w).filter { live.contains($0) }
            let allTime = LocalDay(year: 1, month: 1, day: 1)!
            let outcome: ArticleSaved
            if let item = matches.first(where: { $0.deletedAt == nil }) {
                // Saved before: nothing changes.
                let ticked = try !w.checkIns(itemIds: [item.id], from: allTime).isEmpty
                try remember(item.externalRef)
                return ticked ? .alreadyRead : .already
            } else if var item = matches.filter({ rank($0) == matches.map(rank).min() })
                        .max(by: { $0.updatedAt < $1.updatedAt }) {
                // Deleted in Clew: saving it again is a fresh choice, as a bookmark
                // click is for X; it comes back to read.
                for tick in try w.checkIns(itemIds: [item.id], from: allTime) {
                    try w.voidCheckIn(id: tick.id, at: now, reason: "saved again")
                }
                item.deletedAt = nil
                item.updatedAt = now
                try w.update(item)
                try Self.startReadingAgain(item, now: now, w)
                order.removeAll { $0 == item.externalRef }
                if let back = item.externalRef { order.insert(back, at: 0) }
                try remember(item.externalRef)
                outcome = .restored
            } else {
                try w.insert(Item(
                    id: newID(), kind: .link, title: title, titleOrigin: .fetched, url: saved,
                    schedule: .unscheduled, progress: .none, state: .later, sortKey: (try w.maxSortKey() ?? 0) + 1,
                    source: .extensionArticles, externalRef: ref, createdAt: now, updatedAt: now
                ))
                order.insert(ref, at: 0)   // newest saved first
                try remember(ref)
                outcome = .added
            }
            try Self.saveListOrder(order, .extensionArticles, now: now, w)
            return outcome
        }
    }

    /// The key `address` is matched by, as the extension computes it too
    /// (Contract/v1/article-keys.json); nil when it is not saveable.
    public static func articleKey(of address: String) -> String? { articleAddress(address).map(articleKey) }

    /// The address as saved: http or https only, without its `#` part, its user name
    /// and password, or tracking parameters (`utm_*`, `fbclid`, `gclid`).
    static func articleAddress(_ raw: String, limit: Int = maxArticleAddress) -> URL? {
        guard raw.utf8.count <= limit, var parts = URLComponents(string: encodedAsChrome(raw)),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host?.lowercased(), !host.isEmpty
        else { return nil }
        parts.scheme = scheme
        parts.host = host
        parts.fragment = nil
        parts.user = nil
        parts.password = nil
        if let query = parts.percentEncodedQueryItems {
            // An empty part (a stray `&`) goes too, so `?utm_source=x&` leaves no `?`
            // (Gemini review).
            let kept = query.filter { item in
                let name = item.name.lowercased()
                return !name.hasPrefix("utm_") && name != "fbclid" && name != "gclid" && !(name.isEmpty && item.value == nil)
            }
            parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        }
        if parts.percentEncodedQuery?.isEmpty == true { parts.percentEncodedQuery = nil }
        // The scheme's own port is no port (`:443` on https).
        if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
        return parts.url
    }

    /// The own address a page was last saved under beside its canonical one, by key:
    /// alias → the item's key. One entry per distinct address saved that way, so it grows
    /// only with the user's own clicks.
    static let articleAliasesKey = "articleAliases"

    static func articleAliases(_ r: any StoreReader) throws -> [String: String] {
        guard let json = try r.setting(articleAliasesKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
    }

    /// Whether `title` is `own`'s address itself, with or without its scheme, at any
    /// length. Only text with a `/`, `@`, `?` or `#` (what could carry a password or
    /// tracking): a site's name ("Example.org") on its home page is a title.
    static func isAddress(_ title: String, of own: URL) -> Bool {
        guard title.contains(where: { "/@?#".contains($0) }) else { return false }
        // Ignoring case: `%c3%a9` and `%C3%A9` are one address (Gemini review).
        let key = articleKey(own).lowercased()
        return [title, "https://" + title, "http://" + title].contains { articleAddress($0, limit: .max).map(articleKey)?.lowercased() == key }
    }

    /// After the host, the characters Chrome leaves as they are and URLComponents would
    /// encode written encoded first (`[ ] { } | ^` backtick, backslash, a `%` that starts
    /// no escape): URLComponents then encodes nothing again (it would turn every `%20` of
    /// such an address into `%2520`: Gemini review). The extension writes them alike.
    static func encodedAsChrome(_ raw: String) -> String {
        guard let scheme = raw.range(of: "://") else { return raw }
        let rest = raw[scheme.upperBound...]
        guard let cut = rest.firstIndex(where: { "/?#".contains($0) }) else { return raw }
        var out = String(raw[..<cut])
        let tail = Array(raw[cut...])
        for (i, c) in tail.enumerated() {
            if "[]{}|^`\\".contains(c) {
                out += String(format: "%%%02X", c.asciiValue ?? 0)
            } else if c == "%", !(i + 2 < tail.count && tail[i + 1].isHexDigit && tail[i + 2].isHexDigit) {
                out += "%25"
            } else {
                out.append(c)
            }
        }
        return out
    }

    /// A site is its host with and without `www.` (another subdomain is another site).
    static func articleSite(_ url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func isHomePage(_ url: URL) -> Bool {
        // Only slashes, as the key sees it (`//` too; Gemini review).
        let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        return path.allSatisfy { $0 == "/" } && url.query == nil
    }

    /// How saved articles are matched: `http` as `https`, `www.` and a trailing `/`
    /// ignored (the address is otherwise kept as it is).
    static func articleKey(_ url: URL) -> String {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var path = parts?.percentEncodedPath ?? ""
        while path.hasSuffix("/") { path.removeLast() }
        let port = parts?.port.map { ":\($0)" } ?? ""
        let query = parts?.percentEncodedQuery.map { "?\($0)" } ?? ""
        return articleSite(url) + port + path + query
    }
}
