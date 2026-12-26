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

    public init(id: UUID, kind: Kind, title: String, deletedAt: Date, daysDone: Int) {
        self.id = id
        self.kind = kind
        self.title = title
        self.deletedAt = deletedAt
        self.daysDone = daysDone
    }
}

/// All of Trash, read at one moment. Clew never erases by itself, so what left the list
/// after 30 days is still there until Empty Trash (SPEC 2026-12-26).
public struct TrashContents: Equatable, Sendable {
    /// Deleted in the last 30 days: what the list shows, the newest first.
    public let listed: [TrashEntry]
    /// Deleted before that, the newest first.
    public let older: [TrashEntry]
    public var all: [TrashEntry] { listed + older }

    public init(listed: [TrashEntry], older: [TrashEntry]) {
        self.listed = listed
        self.older = older
    }
}

extension Clew {
    /// How long Trash lists something after it was deleted (*user*, 2026-12-08).
    public static let trashDays = 30

    /// Tasks, habits, goals and notes deleted in the last 30 days, the newest first.
    public func trash() throws -> [TrashEntry] { try wholeTrash().listed }

    /// Every task, habit, goal and note deleted and not yet for good. Not a collection's
    /// videos and posts: their own list's sync decides those.
    public func wholeTrash() throws -> TrashContents {
        let since = clockForQueries.now().addingTimeInterval(-Double(Self.trashDays) * 86_400)
        return try storeForQueries.read { r in
            let deleted = try r.deletedItems(since: .distantPast).filter { !Self.isCollectionItem($0) && !$0.isErased }
            let days = Dictionary(grouping: try r.checkIns(itemIds: deleted.map(\.id), from: LocalDay(year: 1, month: 1, day: 1)!),
                                  by: \.itemId).mapValues { Set($0.map(\.localDay)).count }
            let items = deleted.compactMap { item in
                item.deletedAt.map { TrashEntry(id: item.id, kind: .item(item.kind), title: item.title, deletedAt: $0,
                                                daysDone: days[item.id] ?? 0) }
            }
            let notes = try r.deletedQuickNotes(since: .distantPast).filter { !$0.isErased }.compactMap { note in
                note.deletedAt.map { TrashEntry(id: note.id, kind: .note, title: Self.trashTitle(note.text), deletedAt: $0,
                                                daysDone: 0) }
            }
            let all = (items + notes).sorted { ($0.deletedAt, $0.id.uuidString) > ($1.deletedAt, $1.id.uuidString) }
            return TrashContents(listed: all.filter { $0.deletedAt >= since }, older: all.filter { $0.deletedAt < since })
        }
    }

    /// Brings it back as Undo would: an item with its reminder, a note open or done as it was.
    public func restore(_ entry: TrashEntry) throws {
        switch entry.kind {
        case .item: try undeleteItem(itemId: entry.id)
        case .note: try undeleteNote(id: entry.id)
        }
    }

    /// Whether an item was deleted for good: its row is there, with no name.
    public func isDeletedForGood(_ id: UUID) throws -> Bool {
        try storeForQueries.read { try $0.item(id: id) }?.isErased == true
    }

    /// Delete for good, one thing or all of Trash (SPEC 2026-12-26): the words go; the
    /// ticks stay and keep counting, so no fact changes. Only what is in Trash, deleted when
    /// its entry says (restored and deleted again since, it is not what was asked about): if
    /// one isn't, none goes. There is no way back. The copies on disk are the store's part
    /// (ARCHITECTURE §7).
    public func deleteForGood(_ entries: [TrashEntry]) throws {
        let now = clockForQueries.now()
        try storeForQueries.write { w in
            var items: [UUID] = [], notes: [UUID] = []
            for entry in entries {
                switch entry.kind {
                case .item:
                    guard let item = try w.item(id: entry.id), item.deletedAt == entry.deletedAt, !item.isErased,
                          !Self.isCollectionItem(item) else {
                        throw ClewError.notAllowed
                    }
                    items.append(entry.id)
                case .note:
                    guard let note = try w.quickNote(id: entry.id), note.deletedAt == entry.deletedAt, !note.isErased else {
                        throw ClewError.notAllowed
                    }
                    notes.append(entry.id)
                }
            }
            try w.erase(items: items, notes: notes, at: now)
        }
    }

    /// A note's first line, as its row in Trash shows it.
    static func trashTitle(_ text: String) -> String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return first.trimmingCharacters(in: .whitespaces)
    }
}
