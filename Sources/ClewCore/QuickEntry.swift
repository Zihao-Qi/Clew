import ClewDomain
import Foundation

/// Interprets what was typed or pasted into `+ add`: an optional title and at most
/// one web link, in any order ("ML course https://…", or a bare link).
public enum QuickEntry {
    public struct Parsed: Equatable, Sendable {
        public let title: String
        public let url: URL?
        /// True when the text was only a link. SPEC: a pasted link goes to Later.
        public let isBareLink: Bool
        public let titleOrigin: TitleOrigin
        /// `page` once a page's title was filled in, edited since or not.
        public let fromWeb: FromWeb

        public init(title: String, url: URL?, isBareLink: Bool, titleOrigin: TitleOrigin = .typed, fromWeb: FromWeb = .no) {
            self.title = title
            self.url = url
            self.isBareLink = isBareLink
            self.titleOrigin = titleOrigin
            self.fromWeb = fromWeb
        }
    }

    /// The page title a name box filled in, and for which link: the box's text shows both,
    /// and is read with them, so a link inside the page's title is never taken for the
    /// one that was pasted, nor the pasted one for a title.
    public struct Filled: Equatable, Sendable {
        public let title: String
        public let url: URL

        public init(title: String, url: URL) {
            self.title = title
            self.url = url
        }

        /// What the box shows, to edit.
        public var text: String { "\(title) \(url.absoluteString)" }
    }

    /// The box's text, after `filled` was put there (nil: nothing was). A title that holds
    /// its link's address is found where the item is made; here only what the item can't see.
    public static func parse(_ text: String, filled: Filled?) -> Parsed {
        guard let filled else { return parse(text) }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let itsWords = filled.title.split(separator: " ").map(String.init), address = filled.url.absoluteString
        if words == itsWords {   // the pasted link deleted, even where the title holds it too
            return Parsed(title: filled.title, url: nil, isBareLink: false, titleOrigin: .fetched, fromWeb: .page)
        }
        guard let link = words.lastIndex(of: address) else {
            // Everything replaced by other words: the person's own.
            let old = Set(itsWords.map { $0.lowercased() })
            if words.allSatisfy({ !old.contains($0.lowercased()) && !address.lowercased().contains($0.lowercased()) }),
               !FromWeb.holdsAddress(words.joined(separator: " "), of: filled.url) { return parse(text) }
            // Its link was edited or taken away; the words are still the page's, and may
            // hold what is left of the address.
            let p = parse(text, notLinks: Set(itsWords))
            return Parsed(title: p.title, url: p.url, isBareLink: p.isBareLink,
                          titleOrigin: p.title == filled.title ? .fetched : .typed,
                          fromWeb: FromWeb.holdsAddress(p.title, of: filled.url) ? .address : .page)
        }
        words.remove(at: link)
        guard !words.isEmpty else { return parse(text) }   // the link alone again
        let title = words.joined(separator: " ")
        return Parsed(title: title, url: filled.url, isBareLink: false,
                      titleOrigin: title == filled.title ? .fetched : .typed, fromWeb: .page)
    }

    public static func parse(_ text: String) -> Parsed { parse(text, notLinks: []) }

    /// `notLinks`: words that are never taken as the link (a page's title may hold some).
    private static func parse(_ text: String, notLinks: Set<String>) -> Parsed {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let index = words.firstIndex(where: { webURL($0) != nil && !notLinks.contains($0) }), let url = webURL(words[index]) else {
            return Parsed(title: words.joined(separator: " "), url: nil, isBareLink: false)
        }
        var rest = words
        rest.remove(at: index)
        let title = rest.joined(separator: " ")
        if title.isEmpty {
            return Parsed(title: fallbackTitle(for: url), url: url, isBareLink: true)
        }
        return Parsed(title: title, url: url, isBareLink: false)
    }

    /// A title fetched from a web page, made fit for a row: whitespace collapsed,
    /// capped at `Clew.maxTitleLength`. Nil if nothing is left.
    public static func cleanTitle(_ raw: String) -> String? {
        let words = raw.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        let title = words.joined(separator: " ")
        return title.count > Clew.maxTitleLength ? String(title.prefix(Clew.maxTitleLength - 1)) + "…" : title
    }

    static func webURL(_ word: String) -> URL? {
        guard let url = URL(string: word), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }

    /// "youtube.com/watch?v=…" from "https://www.youtube.com/watch?v=…", capped so it
    /// fits in a row. Clew has no network access, so it cannot fetch the page title.
    static func fallbackTitle(for url: URL) -> String {
        var host = url.host ?? ""
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = url.path
        if let query = url.query { path += "?" + query }
        if path == "/" { path = "" }
        let full = host + path
        return full.count > 80 ? String(full.prefix(79)) + "…" : full
    }
}
