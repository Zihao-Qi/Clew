import ClewDomain
import Foundation

/// The Daruma already celebrated (SPEC "Daruma", "Celebrated once"; ARCHITECTURE §9): their
/// keys, a Settings value that only ever grows (two Macs would merge it as a set).
public struct DarumaNews: Sendable, Equatable {
    /// Earned today and not celebrated yet, in the shelf's order (the table's, for one day).
    public var toCelebrate: [Daruma]
    /// The key of every Daruma earned now, so one that is no longer earned can be dropped.
    public var earned: Set<String>

    public init(toCelebrate: [Daruma] = [], earned: Set<String> = []) {
        (self.toCelebrate, self.earned) = (toCelebrate, earned)
    }
}

extension Clew {
    static let celebratedDarumaKey = "celebratedAwards"

    /// What the menu has to celebrate. On the first launch with Daruma every earned one is
    /// added quietly; after that a newly earned one dated before today (a late tick, a
    /// made-up day, or one not shown before the rollover) is added quietly, and one dated
    /// today is handed out to be shown, and added when it starts showing
    /// (`markDarumaCelebrated`).
    public func darumaNews() throws -> DarumaNews {
        let shelf = try darumaShelf()
        let today = currentDay()
        let now = clockForQueries.now()
        return try storeForQueries.write { w in
            guard let celebrated = try Self.celebratedDaruma(w) else {
                try Self.saveCelebrated(w, Set(shelf.map(\.id)), at: now)
                return DarumaNews(toCelebrate: [], earned: Set(shelf.map(\.id)))
            }
            let new = shelf.filter { !celebrated.contains($0.id) }
            let quiet = new.filter { $0.day < today }
            if !quiet.isEmpty { try Self.saveCelebrated(w, celebrated.union(quiet.map(\.id)), at: now) }
            return DarumaNews(toCelebrate: new.filter { $0.day == today }, earned: Set(shelf.map(\.id)))
        }
    }

    /// Adds a Daruma to the celebrated ones as it starts showing: it is never celebrated
    /// again, even undone and earned again.
    public func markDarumaCelebrated(_ key: String) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            let celebrated = try Self.celebratedDaruma(w) ?? []
            guard !celebrated.contains(key) else { return }
            try Self.saveCelebrated(w, celebrated.union([key]), at: now)
        }
    }

    /// Nil before the first launch with Daruma (or if the value cannot be read: then
    /// every earned one is added quietly, never celebrated all at once).
    private static func celebratedDaruma(_ r: any StoreReader) throws -> Set<String>? {
        guard let json = try r.setting(celebratedDarumaKey),
              let keys = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) else { return nil }
        return Set(keys)
    }

    private static func saveCelebrated(_ w: any StoreWriter, _ keys: Set<String>, at now: Date) throws {
        let json = String(decoding: try JSONEncoder().encode(keys.sorted()), as: UTF8.self)
        try w.saveSetting(celebratedDarumaKey, json: json, updatedAt: now)
    }
}
