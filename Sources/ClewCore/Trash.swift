import ClewDomain
import Foundation

/// Something deleted that Settings › Trash can bring back (SPEC 2026-12-08): a task,
/// habit or goal, or a note. A delete is a tombstone, so Restore is the same as the Undo
/// shown right after it. Delete for good (SPEC 2026-12-26) clears the words and leaves
/// the tombstone and the facts.
public struct TrashEntry: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case item(ItemKind)
        case note
    }

    public let id: UUID
    public let kind: Kind
    public let title: String
    public let deletedAt: Date
    /// The days it was done, which still count after Delete for good (a note: 0).
    public let daysDone: Int
}

extension Clew {
    /// How long Trash lists something after it was deleted (*user*, 2026-12-08).
    public static let trashDays = 30

    /// Tasks, habits, goals and notes deleted in the last 30 days, the newest first. Not
    /// a collection's videos and posts: their own list's sync decides those.
    public func trash() throws -> [TrashEntry] {
        let since = clockForQueries.now().addingTimeInterval(-Double(Self.trashDays) * 86_400)
        return try storeForQueries.read { r in
            let deleted = try r.deletedItems(since: since).filter { !Self.isCollectionItem($0) && !$0.isErased }
            let days = Dictionary(grouping: try r.checkIns(itemIds: deleted.map(\.id), from: LocalDay(year: 1, month: 1, day: 1)!),
                                  by: \.itemId).mapValues { Set($0.map(\.localDay)).count }
            let items = deleted.compactMap { item in
                item.deletedAt.map { TrashEntry(id: item.id, kind: .item(item.kind), title: item.title, deletedAt: $0,
                                                daysDone: days[item.id] ?? 0) }
            }
            let notes = try r.deletedQuickNotes(since: since).filter { !$0.isErased }.compactMap { note in
                note.deletedAt.map { TrashEntry(id: note.id, kind: .note, title: Self.trashTitle(note.text), deletedAt: $0,
                                                daysDone: 0) }
            }
            return (items + notes).sorted { ($0.deletedAt, $0.id.uuidString) > ($1.deletedAt, $1.id.uuidString) }
        }
    }

    /// Brings it back as Undo would: an item with its reminder, a note open or done as it was.
    public func restore(_ entry: TrashEntry) throws {
        switch entry.kind {
        case .item: try undeleteItem(itemId: entry.id)
        case .note: try undeleteNote(id: entry.id)
        }
    }

    /// Delete for good (SPEC 2026-12-26): its words go; its ticks stay and keep counting,
    /// so no fact changes. Only something in Trash, and there is no way back. The copies
    /// on disk are the store's part (ARCHITECTURE §7).
    public func deleteForGood(_ entry: TrashEntry) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            switch entry.kind {
            case .item:
                guard let item = try w.item(id: entry.id), item.deletedAt != nil, !Self.isCollectionItem(item) else {
                    throw ClewError.notAllowed
                }
                try w.erase(items: [entry.id], notes: [], at: now)
            case .note:
                guard try w.quickNote(id: entry.id)?.deletedAt != nil else { throw ClewError.notAllowed }
                try w.erase(items: [], notes: [entry.id], at: now)
            }
        }
    }

    /// Alerts already shown that name this item: its reminders, its blocks' starts and
    /// questions, and the focus timer's, which has one id for every task.
    public func shownAlerts(ofItem id: UUID, among delivered: [String]) throws -> [String] {
        let blocks = try storeForQueries.read { try $0.timeBlocks(from: LocalDay(year: 1, month: 1, day: 1)!) }
            .filter { $0.itemId == id }.map(\.id)
        return NotificationPlanner.naming(item: id, blocks: Set(blocks), among: delivered)
    }

    /// A note's first line, as its row in Trash shows it.
    static func trashTitle(_ text: String) -> String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return first.trimmingCharacters(in: .whitespaces)
    }
}
