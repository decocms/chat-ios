import Foundation

/// Which icon version a room's face draws (`/api/books/<id>/icon?v=<version>`), decocms/chat-ios, deco.chat thread
/// 13af137f, bugs 1, 2 and 6. A room keeps the row it opened with, so it read the icon from there: a new icon only
/// showed after leaving and coming back, and a room opened by a link before /api/me came had none at all. The lists are
/// read on each update instead: your rooms (/api/me `books[].icon`, read again on the "me" poke a new icon sends), then
/// the company's rooms (a room outside your list, `OrgRoom.icon`), and only when neither has the room, the version it
/// opened with.
enum RoomIconVersion {
    /// `mine`: the room's icon in /api/me's books, `.none` when the list does not have the room (`.some(nil)`: listed
    /// with no icon, so a removed icon goes). `company`: the same in the company's rooms.
    static func pick(opened: Double?, mine: Double??, company: Double?? = nil) -> Double? {
        if let mine { return mine }
        if let company { return company }
        return opened
    }
}
