import Foundation

/// The room socket's URL for one connect (`/ws/<room>`, chat src/book.ts fetch). Its `t` opens the room on that thread
/// and reads it for you: since decocms/chat#1627 that is your "seen" there, so it is the thread on screen at the moment
/// of the connect (a reconnect, the way back into the app), never a fixed `main`.
enum SocketURL {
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
