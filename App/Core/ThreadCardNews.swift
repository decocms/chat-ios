import Foundation

/// room-sidebar.thread-card-news (decocms/chat#1615, web ThreadCards.svelte): a thread card's "N novas" pill. Only for
/// a person who follows the thread (web room-sidebar/inbox.ts `followsThread`), and N is the number that the thread's
/// "N mensagens não lidas" line would show if it opened now (web chat-viewport/controller.ts `unreadIn`). The pure part,
/// so the unit test (UITests/ThreadCardNewsTests.swift) calls it directly.
enum ThreadCardNews {
    /// A line of the thread as the rules read it.
    struct Line: Equatable {
        let id: Int
        let author: String
        /// An agent wrote it (web `kind === "agent"`): in your name it is your agent's, not yours.
        var agent = false
        /// It @mentions you (its refs, a link to your uid or your @handle: RowAttention.mentions).
        var mentionsYou = false
        var deleted = false
    }

    /// web inbox.ts `followsThread`: the thread is open (not done) and you did not dismiss it, and you made it, the
    /// room's snapshot says it is for you (`forYou`), or among its lines (its first line, the message it came from,
    /// too) you wrote, your agent wrote or you were mentioned: the For-you rule without the waits (web
    /// shared/threadForYou.ts `threadReasons`).
    static func follows(me: String, done: Bool, dismissed: Bool, owner: String?, listed: Bool, lines: [Line]) -> Bool {
        guard !done, !dismissed else { return false }
        if owner == me || listed { return true }
        // wrote (yours) and agentWrote (your agent's) both have your email as author.
        return lines.contains { !$0.deleted && ($0.author == me || $0.mentionsYou) }
    }

    /// web controller.ts `unreadIn`: the thread's lines after your read point that are not yours (your agent's count),
    /// as the "N mensagens não lidas" line counts them (NewMessages `firstUnread` + `unreadCount`). 0 unless the room says
    /// the thread is new for you (`unread`), or with no read point (the thread would open at its newest line).
    static func count(_ lines: [Line], after point: Int?, me: String?, unread: Bool) -> Int {
        guard unread, let point else { return 0 }
        return lines.filter { $0.id > point && !($0.author == me && !$0.agent) }.count
    }

    /// web ThreadCards.svelte: "1 nova" / "N novas" (en "1 new" / "N new").
    static func label(_ count: Int) -> String {
        count == 1 ? String(localized: "1 nova") : String(localized: "\(count) novas")
    }
}
