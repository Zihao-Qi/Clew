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
    static func articleAddress(_ raw: String, limit: Int = maxArticleAddress) -> URL? {
        guard raw.utf8.count <= limit, var parts = URLComponents(string: raw),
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
