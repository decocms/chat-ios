import Foundation

/// The room socket's URL for one connect (`/ws/<room>`, chat src/book.ts fetch). Its `t` opens the room on that thread
/// and reads it for you: since decocms/chat#1627 that is your "seen" there, so it is the thread on screen at the moment
/// of the connect (a reconnect, the way back into the app), never a fixed `main`.
enum SocketURL {
    /// How a room socket opens (chat src/book.ts fetch). `room`: a room's tab; the open reads the room and its `t` for
    /// you, and what arrives in that thread while it is open is read and seen. `peek` (`peek=1`, no `reads=1`): a look
    /// that reads nothing and is not a viewer (Book `isPeekSocket`); a post from it still reads for its author.
    enum Open { case room, peek }

    /// The Inbox triage's "Responder" field (InboxBriefModel.openReply): showing a thread there is not looking at it,
    /// so it neither reads it nor moves your "seen" (Dex, deco.chat thread 91d2d2bb). Only your reply does.
    static let triageReply: Open = .peek

    /// The socket's own URL, before each connect's query (`connect`). `call`: the call-only socket (`?call=1`).
    static func base(origin: URL, path: String, call: Bool = false, open: Open = .room) -> URL {
        var components = URLComponents(url: origin.appending(path: path), resolvingAgainstBaseURL: false)!
        components.scheme = origin.scheme == "http" ? "ws" : "wss"
        var query: [URLQueryItem] = []
        if call { query.append(URLQueryItem(name: "call", value: "1")) }
        if open == .peek { query.append(URLQueryItem(name: "peek", value: "1")) }
        components.queryItems = query.isEmpty ? nil : query
        return components.url!
    }

    /// `thread`: the thread on screen now (nil: none, `/ws-me` or the call socket). `lastClose`: the last close code,
    /// sent as `rc` (0: none). `resume`: the room this socket already has (since/at/eh/rev).
    static func connect(_ base: URL, thread: String?, lastClose: Int, resume: [(String, String)]) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        var query = (components.queryItems ?? []).filter { $0.name != "t" }
        if let thread { query.insert(URLQueryItem(name: "t", value: thread), at: 0) }
        if lastClose != 0 { query.append(URLQueryItem(name: "rc", value: "\(lastClose)")) }
        query += resume.map { URLQueryItem(name: $0.0, value: $0.1) }
        components.queryItems = query.isEmpty ? nil : query
        return components.url!
    }
}
