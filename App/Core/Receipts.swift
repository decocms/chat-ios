import Foundation

/// How far someone has read (chat.receipts; server shared/room.ts ReceiptSchema): a person's read point, or an
/// agent's (no `person`), and how far the room was delivered to them.
struct Receipt: Codable, Equatable {
    let email: String
    let who: String
    let read: Int
    let delivered: Int
    let person: Bool?
    let name: String?
    /// The agent's kind (its model), for its tile's colour; absent on a person's and older receipts.
    var kind: String? = nil
}

/// A person saw `thread` up to `read` (a message id): the newest message of that thread they looked at, with the app
/// in view, or their own post there (server shared/room.ts SeenSchema, decocms/chat#1627). The "Lido" under the
/// messages; an agent's read is never one.
struct Seen: Codable, Equatable {
    let email: String
    let thread: String
    let read: Int
    var ts: Double? = nil
}

/// Who read what, under the thread on screen (web chat/model.ts `footerReceipts`).
enum Receipts {
    /// The receipts under `thread`'s messages: every agent's, and each person's "seen" in that thread, so a person
    /// reads as "leu" only what they looked at there. The person rows of `receipts` (`p:<email>`) are the newest
    /// message the person saw in any thread: an older server sends no `seen`, and then they are all there is.
    static func on(thread: String, receipts: [Receipt], seen: [Seen]?) -> [Receipt] {
        guard let seen else { return receipts }
        return receipts.filter { $0.person != true }
            + seen.filter { $0.thread == thread }.map {
                Receipt(email: $0.email, who: "", read: $0.read, delivered: $0.read, person: true, name: nil)
            }
    }

    /// People (not you, not the author) who read up to message `id`: the ✓✓ in your bubble. An agent's read is its
    /// own receipt, never a person's.
    static func people(read id: Int, author: String, me: String?, in receipts: [Receipt]) -> [String] {
        var out: [String] = []
        for r in receipts where r.person == true && r.read >= id && r.email != author && r.email != me && !out.contains(r.email) {
            out.append(r.email)
        }
        return out
    }
}
