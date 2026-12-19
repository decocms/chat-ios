import Foundation
import Observation

/// A message you send moves its conversation to the top of the DM list and Pra você at once (web home/personal.ts
/// `sent` → `bump`, called from RoomShell.svelte's composer `onsent`, decocms/chat#1262): before the room answers and
/// before /api/me or the Inbox's next read have it. The thread counts as at least this new for `holdMS`; a read that
/// has it by then keeps it there, and a send that fails keeps the place until then too, as the web. Unread rows stay
/// above (ConversationOrder); no red number, it is yours.
@MainActor
@Observable
final class SentActivity {
    static let shared = SentActivity()
    /// web ACTIVITY_MS.
    nonisolated static let holdMS: Double = 30000

    /// `room/thread` (InboxThread.id) → when, in ms.
    private(set) var at: [String: Double] = [:]
    /// The newest time the lists have drawn (HomeModel keeps it): a send is newer than every row even when this
    /// device's clock is behind the server's (web `bump`'s max over `updated_at + 1`).
    var newestDrawn: Double = 0

    nonisolated static func key(room: String, thread: String) -> String { "\(room)/\(thread)" }

    func sent(room: String, thread: String, now: Double = Date().timeIntervalSince1970 * 1000) {
        let key = Self.key(room: room, thread: thread)
        let when = max(now, newestDrawn + 1, (at.values.max() ?? 0) + 1)
        at[key] = when
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.holdMS * 1_000_000))
            if self?.at[key] == when { self?.at[key] = nil }
        }
    }

    /// A room's newest send (any of its threads): the DM list sorts rooms by `updated_at`.
    func room(_ id: String) -> Double? {
        let prefix = id + "/"
        return at.filter { $0.key.hasPrefix(prefix) }.values.max()
    }

    func thread(_ id: String) -> Double? { at[id] }

    /// Bumped by each local read (web waits/optimistic.ts `readRevision`, from `hideUnread`): a thread opened in a room,
    /// a room marked as read. An alert's backstop that a local read crossed reads /api/me again (HomeModel.alerted).
    @ObservationIgnored private(set) var readRevision = 0

    func readLocally() { readRevision += 1 }
}

extension SentActivity {
    /// The rooms as drawn: one you just sent in is at least as new as that send. Max, never min: a read that does not
    /// have it yet cannot move it back down (web personal.ts `withActivity`).
    func drawn(_ books: [Book]) -> [Book] {
        guard !at.isEmpty else { return books }
        return books.map { book in
            guard let when = room(book.id), when > book.updatedAt else { return book }
            var copy = book
            copy.updatedAt = when
            return copy
        }
    }

    /// Pra você's threads, newest first again with the sends drawn in (web threadInbox.ts `threadInboxRows`'s
    /// `activity`): its time too ("agora"), not only its place.
    func drawn(_ threads: [InboxThread]) -> [InboxThread] {
        guard !at.isEmpty else { return threads }
        var changed = false
        let next = threads.map { item -> InboxThread in
            guard let when = thread(item.id), when > item.ts else { return item }
            changed = true
            var copy = item
            copy.ts = when
            return copy
        }
        return changed ? next.sorted { $0.ts > $1.ts } : threads
    }
}
