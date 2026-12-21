import Foundation

/// chat.optimistic-send, the pure half (web composer/outbox.ts, chat-android Outbox.kt): your sends the room has not
/// echoed yet, and how they join the thread's rows. A row of the outbox is a message of yours with a negative id far
/// from any room or sample id, carrying its client id; the room's copy (the same client id) takes its place.
enum Outbox {
    /// At most this many unsent messages per thread are kept: a longer one drops its oldest (web MAX_OUTBOX, written
    /// per draft key [account, room, thread] in composer/drafts.ts).
    static let max = 50
    /// Outbox rows count down from here, clear of the samples' own negative ids.
    static let firstID = -1_000_000_000

    struct Item: Codable, Equatable {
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
        /// The one automatic resend (after a relaunch or a reconnect) was used (web outbox.ts `retried`). Optional so
        /// an outbox saved before it still decodes.
        var retried: Bool? = nil
    }

    static func add(_ outbox: [Item], _ item: Item) -> [Item] { capped(outbox + [item]) }

    /// Each thread keeps its newest `max` (web: each draft key's outbox is `slice(-MAX_OUTBOX)`); order is kept.
    static func capped(_ items: [Item]) -> [Item] {
        var left: [String: Int] = [:]
        var kept: [Item] = []
        for item in items.reversed() {
            let n = left[item.thread, default: max]
            guard n > 0 else { continue }
            left[item.thread] = n - 1
            kept.append(item)
        }
        return kept.reversed()
    }

    /// The room is live again (the app reopened, the socket reconnected): what was sending, or failed on the
    /// connection, goes once more by itself, once (web drafts.ts `observeRoom`: `!retried`, not in flight, `sending`
    /// or a retryable failure). A refused send stays as "Não enviada" too, marked `retried`: only the person sends it again.
    static func resendable(_ outbox: [Item], inFlight: Set<String>) -> [Item] {
        outbox.filter { $0.retried != true && !inFlight.contains($0.clientID) }
    }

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

    /// What comes back from the disk after a restart (web drafts.ts `makeEntry`): one that was sending is sending
    /// again once the room is live (`resendable`), unless it already used its automatic resend: then it is "Não
    /// enviada", with Tentar de novo / Apagar (its send may have landed; the same client id makes the retry safe).
    static func restored(_ items: [Item]) -> [Item] {
        capped(items).map { item in
            guard !item.failed, item.retried == true else { return item }
            var failed = item
            failed.failed = true
            return failed
        }
    }
}

/// chat.optimistic-send on disk (web composer/outbox.ts `storageOutbox`, localStorage `vb:outbox:`): each room's unsent
/// messages in the app's defaults, as the drafts (Drafts.swift), so closing the app brings them back. At most
/// `Outbox.max` per thread; cleared on sign-out, so they are the account's.
enum OutboxStore {
    private static let prefix = "outbox."

    static func load(room: String) -> [Outbox.Item] {
        guard let data = UserDefaults.standard.data(forKey: prefix + room),
              let items = try? JSONDecoder().decode([Outbox.Item].self, from: data) else { return [] }
        return Outbox.restored(items)
    }

    static func save(room: String, _ items: [Outbox.Item]) {
        if items.isEmpty { return UserDefaults.standard.removeObject(forKey: prefix + room) }
        guard let data = try? JSONEncoder().encode(Outbox.capped(items)) else { return }
        UserDefaults.standard.set(data, forKey: prefix + room)
    }

    static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
