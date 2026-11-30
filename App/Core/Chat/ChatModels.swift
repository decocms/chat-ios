import Foundation

/// `GET /api/me` (shared/schemas.ts `MeResult`): who you are and your rooms.
struct Me: Decodable, Equatable {
    let email: String
    let name: String?
    let books: [Book]
}

/// A room ("book" on the wire).
struct Book: Decodable, Equatable, Identifiable, Hashable {
    let id: String
    let title: String
    let updatedAt: Double
    let lastHumanID: Int
    let lastAgentID: Int
    let readID: Int
    let isDM: Bool
    let busyUntil: Double?

    enum CodingKeys: String, CodingKey {
        case id, title, dm
        case updatedAt = "updated_at"
        case lastHumanID = "last_human_id"
        case lastAgentID = "last_agent_id"
        case readID = "read_id"
        case busyUntil = "busy_until"
    }

    init(id: String, title: String, updatedAt: Double, lastHumanID: Int = 0, lastAgentID: Int = 0,
         readID: Int = 0, isDM: Bool = false, busyUntil: Double? = nil) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.lastHumanID = lastHumanID
        self.lastAgentID = lastAgentID
        self.readID = readID
        self.isDM = isDM
        self.busyUntil = busyUntil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt) ?? 0
        lastHumanID = try c.decodeIfPresent(Int.self, forKey: .lastHumanID) ?? 0
        lastAgentID = try c.decodeIfPresent(Int.self, forKey: .lastAgentID) ?? 0
        readID = try c.decodeIfPresent(Int.self, forKey: .readID) ?? 0
        // 0/1 from SQLite; tolerate a bool too.
        isDM = (try? c.decodeIfPresent(Int.self, forKey: .dm)).flatMap { $0 } == 1
            || (try? c.decodeIfPresent(Bool.self, forKey: .dm)).flatMap { $0 } == true
        busyUntil = try? c.decodeIfPresent(Double.self, forKey: .busyUntil)
    }

    enum Unread: Equatable {
        case none
        /// A person wrote: a count pill.
        case human(Int)
        /// Only agents wrote: a dot.
        case agent
    }

    /// The web's `unread()` (web/features/home/model.ts).
    var unread: Unread {
        if lastHumanID > readID { return .human(max(lastHumanID, lastAgentID) - readID) }
        if lastAgentID > readID { return .agent }
        return .none
    }

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt / 1000) }
}

/// One message (shared/room.ts `MessageSchema`).
struct Message: Decodable, Equatable, Identifiable {
    let id: Int
    let thread: String
    let author: String
    let ts: Double
    var text: String
    let kind: String?
    let via: String?
    let agentName: String?
    let replyTo: Int?
    let tag: String?

    enum CodingKeys: String, CodingKey {
        case id, thread, author, ts, text, kind, via, tag
        case agentName = "agent_name"
        case replyTo = "reply_to"
    }

    init(id: Int, thread: String = "main", author: String, ts: Double, text: String,
         kind: String? = nil, via: String? = nil, agentName: String? = nil, replyTo: Int? = nil, tag: String? = nil) {
        self.id = id
        self.thread = thread
        self.author = author
        self.ts = ts
        self.text = text
        self.kind = kind
        self.via = via
        self.agentName = agentName
        self.replyTo = replyTo
        self.tag = tag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        thread = try c.decodeIfPresent(String.self, forKey: .thread) ?? "main"
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        ts = try c.decodeIfPresent(Double.self, forKey: .ts) ?? 0
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        via = try c.decodeIfPresent(String.self, forKey: .via)
        agentName = try c.decodeIfPresent(String.self, forKey: .agentName)
        replyTo = try c.decodeIfPresent(Int.self, forKey: .replyTo)
        tag = try c.decodeIfPresent(String.self, forKey: .tag)
    }

    var isAgent: Bool { kind == "agent" }
    var date: Date { Date(timeIntervalSince1970: ts / 1000) }
}

/// The room socket's first frame (shared/room.ts `RoomSnapshotSchema`), the
/// fields this app draws so far.
struct RoomSnapshot: Decodable {
    struct BookInfo: Decodable { let title: String? }
    let me: String?
    let book: BookInfo?
    let messages: [Message]
    let names: [String: String]?
}
