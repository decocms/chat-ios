import Foundation

/// chat.optimistic-send, the pure half (web composer/outbox.ts, chat-android Outbox.kt): your sends the room has not
/// echoed yet, and how they join the thread's rows. A row of the outbox is a message of yours with a negative id far
/// from any room or sample id, carrying its client id; the room's copy (the same client id) takes its place.
enum Outbox {
    /// At most this many unsent messages are kept: a longer outbox drops its oldest (web MAX_OUTBOX).
    static let max = 50
    /// Outbox rows count down from here, clear of the samples' own negative ids.
    static let firstID = -1_000_000_000

    struct Item: Equatable {
        /// The send's client id: the same on each retry.
        let clientID: String
        let thread: String
        let text: String
        let replyTo: Int?
        /// Already uploaded: the row shows them as the room's copy will.
        let files: [Message.File]
        /// Milliseconds: its time in the chat until the room's copy replaces it.
        let ts: Double
        /// The room did not confirm it (no answer, a dropped socket, or offline): Tentar de novo / Apagar.
        var failed = false
    }

    static func add(_ outbox: [Item], _ item: Item) -> [Item] { Array((outbox + [item]).suffix(max)) }

    static func replace(_ outbox: [Item], _ item: Item) -> [Item] {
        outbox.map { $0.clientID == item.clientID ? item : $0 }
    }

    /// A failed send stays to send again when its answer was lost (it may have run, and the same client id makes a
    /// resend safe: no answer, or the socket dropped first) or when it never left (offline). A refusal is not retried.
    static func retryable(_ error: Error) -> Bool {
        switch error as? SocketError {
        case .unconfirmed, .offline: true
        case let .refused(reason, _): reason == "desconectado"
        case nil: error is URLError
        }
    }

    /// The row of an unsent message: yours, with a negative id.
    static func message(_ item: Item, me: String, index: Int) -> Message {
        var message = Message(id: firstID - index, thread: item.thread, author: me, ts: item.ts, text: item.text,
                              replyTo: item.replyTo, files: item.files, sentVia: Message.thisClient)
        message.clientID = item.clientID
        return message
    }

    /// The thread's rows with its unsent messages at the end, without one the room already has (its client id).
    static func withOutbox(_ list: [Message], _ outbox: [Item], thread: String, me: String?) -> [Message] {
        guard let me else { return list }
        let mine = outbox.filter { $0.thread == thread }
        guard !mine.isEmpty else { return list }
        let echoed = Set(list.compactMap { $0.author == me && !$0.isAgent ? $0.clientID : nil })
        return list + mine.filter { !echoed.contains($0.clientID) }.enumerated().map { message($1, me: me, index: $0) }
    }

    /// Is this row an unsent message of yours?
    static func isOutgoing(_ message: Message) -> Bool { message.id <= firstID && message.clientID != nil }
}
