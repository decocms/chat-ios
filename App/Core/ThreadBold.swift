import Foundation

/// A thread row is bold when the thread has anything new since you read it, in every list (web shared/state/select.ts
/// `threadBold`, Gimenes' decision B, decocms/chat#1535): its newest message is past your read point, for you or not,
/// or it has a red number. A thread you dismissed is plain. The one rule of Pra você (InboxList) and a room's threads
/// panel. DMs keep their own rule (decocms/chat#1517).
enum ThreadBold {
    static func bold(red: Int, lastID: Int, readID: Int, dismissed: Bool = false) -> Bool {
        !dismissed && (red > 0 || lastID > readID)
    }
}
