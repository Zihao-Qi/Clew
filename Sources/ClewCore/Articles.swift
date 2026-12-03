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

extension Clew {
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
        let canonical = canonical.flatMap(Self.articleAddress).flatMap { c in
            Self.articleSite(c) == Self.articleSite(own) && !Self.isHomePage(c) ? c : nil
        }
        let saved = canonical ?? own
        let keys = Set([own, saved].map(Self.articleKey))
        let ref = Self.articleKey(saved)
        // A title that is the page's own address (Chrome's tab title for a page without
        // one) could carry its user name and password: the clean address stands in
        // (GPT review 2026-12-03).
        let given = Self.importedTitle(title).flatMap { Self.isAddress($0, of: own) ? nil : $0 }
        let title = given ?? Self.importedTitle(ref) ?? ref

        let now = clockForQueries.now()
        return try storeForQueries.write { w in
            let all = try w.items(source: .extensionArticles)
            // Both addresses a page was saved under find it again, even when it comes back
            // without its canonical one (GPT review 2026-12-03).
            var aliases = try Self.articleAliases(w)
            let known = keys.union(keys.compactMap { aliases[$0] })
            let matches = all.filter { $0.externalRef.map(known.contains) ?? false }
            func remember(_ itemRef: String?) throws {
                guard let itemRef else { return }
                let before = aliases
                for key in keys where key != itemRef { aliases[key] = itemRef }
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
            } else if var item = matches.max(by: { $0.updatedAt < $1.updatedAt }) {
                // Deleted in Clew: saving it again is a fresh choice, as a bookmark
                // click is for X; it comes back to read.
                for tick in try w.checkIns(itemIds: [item.id], from: allTime) {
                    try w.voidCheckIn(id: tick.id, at: now, reason: "saved again")
                }
                item.deletedAt = nil
                item.updatedAt = now
                try w.update(item)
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

    /// The address as saved: http or https only, without its `#` part, its user name
    /// and password, or tracking parameters (`utm_*`, `fbclid`, `gclid`).
    static func articleAddress(_ raw: String) -> URL? {
        guard raw.utf8.count <= maxArticleAddress, var parts = URLComponents(string: raw),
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

    /// Other addresses saved pages were saved under, by key: alias → the item's own key.
    static let articleAliasesKey = "articleAliases"

    static func articleAliases(_ r: any StoreReader) throws -> [String: String] {
        guard let json = try r.setting(articleAliasesKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
    }

    /// Whether `title` is `own`'s address itself (with or without `https://`); a site's
    /// name ("Example.org") is a title.
    static func isAddress(_ title: String, of own: URL) -> Bool {
        let url = articleAddress(title) ?? articleAddress("https://" + title)
        return url.map { articleKey($0) == articleKey(own) } ?? false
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
