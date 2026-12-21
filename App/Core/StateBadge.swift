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

/// A list of threads with your notifications on top (web shared/state/select.ts `notifiedFirst`, decocms/chat#1545):
/// the rows with a red number (`red`: a mention, a reply to you, a task in review) first, then the others, each part in
/// the order it came (newest first). Only the red number moves a row, not bold (thread 000df478).
/// No list uses it: every list is newest first (Gimenes, deco.chat df22340d msg 4594, decocms/chat#1556). It is kept
/// for the sort button being designed (thread df22340d), which turns this order on.
func notifiedFirst<T>(_ rows: [T], red: (T) -> Int) -> [T] {
    var top: [T] = [], rest: [T] = []
    for row in rows { if red(row) > 0 { top.append(row) } else { rest.append(row) } }
    return top + rest
}
