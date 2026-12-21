import Foundation

/// web waits/badge.ts `stateBadge` (decocms/chat#1545): what a row's red badge slot shows. A thread's row passes
/// `mention` (an m wait: an @mention of you or a reply to you) and your notification `level`: the `@`, else the number,
/// at every level, since the level decides which messages make a u wait on the server and a row never hides a number
/// its room's tile and the Inbox count. Left out (`level` nil: a room, a folder, the tray): the number.
enum StateBadge {
    static func slot(count: Int, mention: Bool, level: String?) -> String? {
        if level != nil, mention { return "@" }
        if count <= 0 { return nil }
        return count > 99 ? "99+" : "\(count)"
    }
}
