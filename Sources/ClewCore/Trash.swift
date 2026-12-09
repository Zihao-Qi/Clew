import ClewDomain
import Foundation

/// Something deleted that Settings › Trash can bring back (SPEC 2026-12-08): a task,
/// habit or goal, or a note. Nothing in Clew is erased (deletes are tombstones), so
/// Restore is the same as the Undo shown right after a delete.
public struct TrashEntry: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case item(ItemKind)
        case note
    }

    public let id: UUID
    public let kind: Kind
    public let title: String
    public let deletedAt: Date
}

extension Clew {
    /// How long Trash lists something after it was deleted (*user*, 2026-12-08).
    public static let trashDays = 30

    /// Tasks, habits, goals and notes deleted in the last 30 days, the newest first. Not
    /// a collection's videos and posts: their own list's sync decides those.
    public func trash() throws -> [TrashEntry] {
        let since = clockForQueries.now().addingTimeInterval(-Double(Self.trashDays) * 86_400)
        return try storeForQueries.read { r in
            let items = try r.deletedItems(since: since).filter { !Self.isCollectionItem($0) }.compactMap { item in
                item.deletedAt.map { TrashEntry(id: item.id, kind: .item(item.kind), title: item.title, deletedAt: $0) }
            }
            let notes = try r.deletedQuickNotes(since: since).compactMap { note in
                note.deletedAt.map { TrashEntry(id: note.id, kind: .note, title: Self.trashTitle(note.text), deletedAt: $0) }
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

    /// A note's first line, as its row in Trash shows it.
    static func trashTitle(_ text: String) -> String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return first.trimmingCharacters(in: .whitespaces)
    }
}
