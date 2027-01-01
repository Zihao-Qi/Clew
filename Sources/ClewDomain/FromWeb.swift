import Foundation

/// Whether an item's words came from the web (docs/AGENT.md §4): set when it is made,
/// before or after any edit in the box, and only ever raised. Not `titleOrigin`, which
/// says whether a rescan may replace the title and turns `typed` once it is edited.
public enum FromWeb: String, Codable, Sendable, CaseIterable, Comparable {
    /// The person's own words.
    case no
    /// The title began as a page's: a stranger's words, edited or not. AI gets it only
    /// marked untrusted, and nothing kept is made from it.
    case page
    /// The title holds its link's address, or any whole web address: AI never gets it (SPEC "Suggest steps").
    case address

    private var rank: Int { switch self { case .no: 0; case .page: 1; case .address: 2 } }
    public static func < (a: FromWeb, b: FromWeb) -> Bool { a.rank < b.rank }

    /// The least an item with this title and link is.
    public static func least(title: String, titleOrigin: TitleOrigin, url: URL?) -> FromWeb {
        if holdsAddress(title, of: url) { return .address }
        return titleOrigin == .fetched ? .page : .no
    }

    /// An item made before this was recorded (migration v20, and exports without it): what
    /// can't be told is taken as from the web. Never change what this answers: data was
    /// classified with it. A link removed earlier, with a title of plain words, can't be seen.
    public static func ofOldItem(title: String, titleOrigin: TitleOrigin, source: Source, url: URL?) -> FromWeb {
        if title.contains(where: { "/?:.".contains($0) }) { return .address }
        if holdsAddress(title, of: url) { return .address }   // a host without a dot
        if titleOrigin == .fetched || url != nil { return .page }
        switch source {
        case .extensionYouTube, .extensionX, .extensionArticles, .dayflow, .import: return .page
        case .user, .notification, .timeline, .addedLater: return .no
        }
    }

    /// Whether `title` shows `url`'s address, alone or among other words: any web address,
    /// or the link's host and path (the host alone for a site's first page), whatever the
    /// case, escaped or not, also when the title was cut short inside it.
    public static func holdsAddress(_ title: String, of url: URL?) -> Bool {
        func plain(_ s: String) -> String { s.lowercased().filter { $0 != "[" && $0 != "]" } }   // IPv6 with or without its brackets
        let title = plain(title)
        if title.contains("http://") || title.contains("https://") { return true }
        guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return false }
        // As the title wrote it, and as it is sent (a name not in ASCII has two forms).
        let hosts = Set([url.host, parts.host, parts.encodedHost].compactMap { $0.map(plain) }.filter { !$0.isEmpty })
        let port = parts.port.map { ":\($0)" } ?? ""
        let query = parts.percentEncodedQuery.map { "?" + $0.lowercased() } ?? ""
        for var host in hosts { for path in [parts.path, parts.percentEncodedPath].map(plain) {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            var short = path
            while short.hasSuffix("/") { short.removeLast() }
            if title.contains(host + short) || title.contains(host + port + short) { return true }
            // Cut short: it ends with the beginning of the address (4 characters or more).
            if title.hasSuffix("…") {
                let end = title.dropLast()
                for whole in [host + path + query, host + port + path + query] {
                    if (4...max(4, whole.count)).contains(where: { end.hasSuffix(whole.prefix($0)) }) { return true }
                }
            }
        } }
        return false
    }
}
