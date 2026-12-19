import Foundation

/// GET /api/books/:id/agents for one open room, read once and shared by everything that shows it: the agents' pictures,
/// the "N agentes" of the main thread's subtitle, the Inbox composer and the Agents pane (web web/features/agents/room.ts
/// `refresh`: a read in flight is shared through `readPromise`; Android core/chat/RoomAgentsReads.kt).
///
/// It reads again only when asked to: after your own agent actions (`refresh()`), and on the server's /ws-me `agents`
/// notice for this room or "*", 600 ms after the last one (web web/features/application/personal-channel.ts
/// `onAgents`). Never on presence, a thread switch or the way back from a pane.
@MainActor
final class RoomAgentsReads {
    /// web personal-channel.ts `onAgents`: the notices of a burst bring one read.
    nonisolated static let noticeDelayMS: UInt64 = 600

    let bookID: String
    /// Set when the room opens (RoomModel.start); nil reads nothing (sample data).
    var fetch: ((String) async throws -> Data)?
    /// Each read the room got, in order (a read that a newer one replaced while in flight is not told).
    var onRead: ((Data) -> Void)?
    /// The last read body.
    private(set) var last: Data?

    private var inFlight: Task<Data, Error>?
    private var ticket = 0
    private var noticeTask: Task<Void, Never>?

    init(bookID: String) {
        self.bookID = bookID
        Self.live.add(self)
    }

    /// The open's read: what was read already, the read in flight, or a new one (a failed read is tried at the next ask).
    @discardableResult
    func open() async throws -> Data {
        if let last { return last }
        return try await read(force: false)
    }

    /// A new read (after your own agent actions): it replaces one in flight, whose answer is then dropped.
    @discardableResult
    func refresh() async throws -> Data { try await read(force: true) }

    private func read(force: Bool) async throws -> Data {
        if let inFlight, !force { return try await inFlight.value }
        guard let fetch else { throw CancellationError() }
        ticket += 1
        let mine = ticket, book = bookID
        let job = Task { @MainActor [weak self] () throws -> Data in
            defer { if self?.ticket == mine { self?.inFlight = nil } }
            let data = try await fetch(book)
            guard let self, self.ticket == mine else { return data }
            self.last = data
            self.onRead?(data)
            return data
        }
        inFlight = job
        return try await job.value
    }

    /// The /ws-me `agents` notice (book id, or "*" for every room of yours).
    func notice(book: String) {
        guard book == "*" || book == bookID else { return }
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.noticeDelayMS * 1_000_000)
            guard !Task.isCancelled, let self else { return }
            self.noticeTask = nil
            _ = try? await self.refresh()
        }
    }

    /// The rooms open now (a room and its pane on an iPad can both be), told of each /ws-me `agents` notice.
    private static let live = NSHashTable<RoomAgentsReads>.weakObjects()

    static func notice(book: String) {
        for reads in live.allObjects { reads.notice(book: book) }
    }
}
