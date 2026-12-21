import Foundation

/// Whether "Arquivar" in a room's menu archives for everyone (`.room`, books.archived_at) or only for you (`.me`,
/// members.archived_at): a DM, a group, a smart Inbox and a chat channel are archived per person.
/// Port of decocms/chat shared/roomArchive.ts `archiveScopeOf`; the value is the `scope` of POST /api/books/:id/archive.
enum ArchiveScope: String {
    case room, me

    static func of(id: String, dm: Bool, group: Bool) -> ArchiveScope {
        dm || group || id.wholeMatch(of: /(dm|si|ch)[0-9a-f]{20}/) != nil ? .me : .room
    }
}

extension Book {
    /// web shared/roomArchive.ts `archiveScopeOf(room)`.
    var archiveScope: ArchiveScope { .of(id: id, dm: isDM, group: isGroup) }
}

/// Who archived the room for everyone, and when (web shared/roomArchive.ts `RoomArchived`): the room's meta
/// (`book.archived` in the state, and the `meta` event). An archived room is read-only until a member restores it.
struct RoomArchived: Codable, Equatable {
    let at: Double
    let by: String
}
