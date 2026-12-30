import CoreGraphics

/// The rules of a thread row's icon (navigation.sidebar-box, room-sidebar.thread-row; web room-sidebar/ThreadRow.svelte
/// `data-row-icon="thread"`, decocms/chat#1784): a room's thread is 50/50 on the diagonal, the room top left and the
/// person who opened it bottom right, in the room's list and in the Inbox alike. Pure.
enum ThreadIcon {
    /// Each half's side in a row's icon of `slot`: the web's phone row is 26 in 40. The rows here keep their 48.
    static func half(_ slot: CGFloat) -> CGFloat { (slot * 26 / 40).rounded() }

    /// web `ring-2`: the opener's ring, in the row's own fill.
    static let ring: CGFloat = 2

    /// Whose face it is: the thread's owner, else its first message's author. An agent's thread shows its person (an
    /// agent's `author` is the person it works for). Nil: nobody known.
    static func opener(owner: String?, first: String? = nil) -> String? {
        [owner, first].compactMap { $0 }.first { !$0.isEmpty }
    }

    /// A whole avatar only in a DM and for a message in a room's main; every other row is a room's thread.
    static func isSplit(thread: String, isDM: Bool) -> Bool { !isDM && thread != "main" }
}
