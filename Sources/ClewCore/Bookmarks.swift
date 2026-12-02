import ClewDomain
import Foundation

extension Clew {
    /// The bookmark button was clicked on a post (X, in Chrome; SPEC decision
    /// 2026-11-10). Bookmarked: the post joins the collection at the top of its list, or
    /// comes back if it had left it (to read again). Unbookmarked: it leaves the list and
    /// counts as read, like a removal the import saw. A post the user deleted in Clew
    /// comes back too (the click is a fresh choice); one Clew never saw is ignored when
    /// unbookmarked.
    @discardableResult
    public func bookmarkChanged(source: Source, entry: ExternalEntry, bookmarked: Bool) throws -> ImportResult {
        guard Self.orderedSources.contains(source) else { throw ClewError.notAllowed }
        guard try !collectionsOff().contains(source) else { throw ClewError.listTurnedOff }
        var result = ImportResult()
        guard let ref = Self.validExternalRef(entry.externalRef, source: source),
              let url = Self.externalURL(ref, source: source)
        else { result.skipped = 1; return result }
        // An unbookmark needs no title; a bookmark without one is skipped.
        let title = Self.importedTitle(entry.title)
        if bookmarked && title == nil { result.skipped = 1; return result }

        let now = clockForQueries.now()
        let zone = zonesForQueries.current()
        let day = currentDay()
        return try storeForQueries.write { w in
            let all = try w.items(source: source)
            let existing = all.first { $0.externalRef == ref }
            // Only live items keep a place (the import filters the same way), so a post
            // deleted in Clew never lingers in the order.
            let live = Set(all.filter { $0.deletedAt == nil }.compactMap(\.externalRef))
            var order = try Self.listOrder(source, w).filter { $0 != ref && live.contains($0) }
            if bookmarked, let title {
                if var item = existing {
                    if item.deletedAt != nil {
                        if try !Self.restore(&item, source: source, at: now, w) {
                            // Deleted in Clew, then bookmarked again: a click is a fresh
                            // choice, so it comes back to read, with its old ticks voided
                            // (user, 2026-11-10). A scan cannot tell this apart from "still
                            // bookmarked", so only the click does it.
                            let allTime = LocalDay(year: 1, month: 1, day: 1)!
                            for tick in try w.checkIns(itemIds: [item.id], from: allTime) {
                                try w.voidCheckIn(id: tick.id, at: now, reason: "bookmarked again")
                            }
                            item.deletedAt = nil
                        }
                        item.updatedAt = now
                        try w.update(item)
                        result.restored = 1
                    } else {
                        // Bookmarked again while on the list: changed now, so a page from
                        // before this click decides nothing about it (Gemini review 2026-12-02).
                        item.updatedAt = now
                        try w.update(item)
                    }
                } else {
                    let item = Item(
                        id: newID(), kind: .link, title: title, titleOrigin: .fetched, url: url,
                        schedule: .unscheduled, progress: .none, state: .later, sortKey: (try w.maxSortKey() ?? 0) + 1,
                        source: source, externalRef: ref, createdAt: now, updatedAt: now
                    )
                    try w.insert(item)
                    result.added = 1
                }
                order.insert(ref, at: 0)   // a new bookmark is the newest
            } else if let item = existing, item.deletedAt == nil {
                result.letGo = try leaveList([item], source: source, now: now, day: day, zone: zone, w)
            }
            try Self.saveListOrder(order, source, now: now, w)
            return result
        }
    }
}
