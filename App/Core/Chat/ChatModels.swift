import Foundation

/// `GET /api/me` (shared/schemas.ts `MeResult`): who you are and your rooms.
struct Me: Decodable, Equatable {
    let email: String
    let name: String?
    var books: [Book]
    /// Your photo's version, for /api/avatar (nil = none).
    var avatar: Double? = nil
    var invites: [Invite]? = nil
    /// Your self-DM ("Você").
    var dm: String? = nil
    var waits: [Wait]? = nil
    /// Unread conversations addressed to you, by room and thread.
    var counts: [String: [String: Int]]? = nil
    /// Threads the app hid a moment ago ("room/thread": dismissed or marked done here, HomeModel), before /api/me says
    /// so. Never sent by the server.
    var hidden: Set<String>? = nil
    /// Message requests waiting on you, and yours to others.
    var requests: [FriendRequest]? = nil
    var sent: [SentRequest]? = nil
    /// People you share a room with (the new-message search).
    var people: [Person]? = nil
    /// Your rail's folders (navigation.folders).
    var folders: [Folder]? = nil
    /// Your notification level: "mentions" (Só menções), "activity" or "verbose" (Detalhado) (decocms/chat#1389).
    var notification_level: String? = nil
    /// The old "avisos de threads paradas" switch, on: kept until you pick a level (no notification_level yet).
    var vibe_stale_alerts: Bool? = nil
    /// Absent = "mentions", as on the web and in Settings.
    var notificationLevel: String { notification_level ?? "mentions" }
    /// "Aprovar tudo" (Settings → Conta): false only when you turned it off (users.auto_approve = 0); absent = on.
    var auto_approve: Bool? = nil

    struct Folder: Codable, Equatable, Identifiable, Hashable {
        let id: String
        var name: String? = nil
        var tint: String? = nil
        var position: Double? = nil
    }

    struct Wait: Codable, Equatable, Identifiable {
        let book_id: String
        let room: String?
        let ref: String
        let thread: String?
        let topic: String?
        let author: String?
        let author_name: String?
        let text: String?
        let ts: Double
        /// You said "Não tenho interesse" to its thread (src/rooms.ts `thread_dismissed`).
        var thread_dismissed: Int? = nil
        /// What the wait is about (MeWait `about`, a string or null): a t wait's ask as JSON (ReviewAsk), an a wait's
        /// choices; absent on older rows.
        var about: String? = nil
        var id: String { "\(book_id):\(ref)" }
    }

    struct FriendRequest: Codable, Equatable, Identifiable {
        let email: String
        let name: String?
        let avatar: Double?
        let msg: String?
        var id: String { email }
    }

    struct SentRequest: Codable, Equatable, Identifiable {
        let email: String
        let msg: String?
        let declined: Bool?
        var id: String { email }
    }

    struct Person: Codable, Equatable, Identifiable {
        let email: String
        let name: String?
        let avatar: Double?
        var id: String { email }
    }

    /// How many things wait on you in each room (inbox.wait-badges).
    func unreadCounts(in room: String) -> [String: Int] {
        if let counts { return counts[room] ?? [:] }
        var unread: [String: Int] = [:]
        for wait in waits ?? [] where wait.book_id == room && wait.ref.hasPrefix("u") {
            unread[wait.thread ?? String(wait.ref.dropFirst())] = 1
        }
        return unread
    }

    /// A thread that no list shows: dismissed or done (web shared/state/select.ts `counted`, decocms/chat#1509). It is in
    /// no number, not even its room's. A room's main always counts.
    func isHidden(_ room: String, thread: String) -> Bool {
        thread != RoomModel.main
            && (hidden?.contains("\(room)/\(thread)") == true
                || (waits ?? []).contains { $0.book_id == room && $0.thread == thread && $0.thread_dismissed == 1 })
    }

    /// A room's number (its row, tile and folder): its main and the threads a list shows (web `badge(facts, {room})`).
    func unreadForYou(in room: String) -> Int {
        unreadCounts(in: room).reduce(0) { $0 + (isHidden(room, thread: $1.key) ? 0 : $1.value) }
    }

    /// An unread mention of you in a room's thread: an `m<message>` wait (web waits/badge.ts stateBadge).
    func mentioned(in room: String, thread: String) -> Bool {
        (waits ?? []).contains { $0.book_id == room && $0.ref.hasPrefix("m") && ($0.thread ?? RoomModel.main) == thread }
    }

    private var roomsWithCounts: Set<String> { counts.map { Set($0.keys) } ?? Set((waits ?? []).map(\.book_id)) }

    /// The total (the Inbox tab, the app's icon, the switcher's Início, the back button): the tabs summed (web `"all"`).
    var unreadForYou: Int { tabCounts.inbox }

    /// The numbers of the home's bar, from the one count (decocms/chat#1503, shared/needsYou.ts `tabNeedsYou`; Gimenes,
    /// df22340d msgs 3748 and 3798; #1509): what is unread for you there, to-dos and mentions left out. Threads (Pra você),
    /// the threads unread outside a room's main that the Inbox lists (not dismissed, not done, not your Inbox's own);
    /// Salas (Conversas), the mains of your rooms; DMs, the mains of your DMs and groups; Inbox, the three summed. Your Inbox's own main is in none: it is no row of Conversas or DMs.
    struct TabCounts: Equatable {
        var threads = 0, rooms = 0, dms = 0
        var inbox: Int { threads + rooms + dms }
    }

    var tabCounts: TabCounts {
        var tabs = TabCounts()
        for room in roomsWithCounts {
            for (thread, n) in unreadCounts(in: room) where !isHidden(room, thread: thread) {
                // Threads: the threads the Inbox lists, not your Inbox's own.
                if thread != RoomModel.main { if !SmartInbox.isID(room) { tabs.threads += n } }
                else if SmartInbox.isID(room) { continue }
                else if isConversation(room) { tabs.dms += n }
                else { tabs.rooms += n }
            }
        }
        return tabs
    }

    /// A DM, a group or chat's old channel: a row of the DMs tab (web home/model.ts `isConversationRoom`).
    func isConversation(_ room: String) -> Bool {
        room.wholeMatch(of: /dm[0-9a-f]{20}/) != nil || OfficialChat.isChannel(room)
            || books.contains { $0.id == room && $0.isConversation }
    }

    struct Invite: Decodable, Equatable, Identifiable {
        let book_id: String
        let title: String
        let inviter: String
        let inviter_name: String?
        /// The room's icon version (nil = none, or an older server): `/api/books/<id>/icon?v=<icon>`, which a person
        /// with a pending invite may load (decocms/chat, deco.chat thread 13af137f).
        var icon: Double? = nil
        var id: String { book_id }
    }
}

/// The official voice is stored as "ai". This is a room classification, not a membership check.
enum OfficialChat {
    static let author = "ai"
    static let name = "chat"

    static func isChannel(_ id: String) -> Bool {
        id.wholeMatch(of: /ch[0-9a-f]{20}/) != nil
    }
}

/// A room ("book" on the wire).
struct Book: Decodable, Equatable, Identifiable, Hashable {
    let id: String
    let title: String
    var updatedAt: Double
    let lastHumanID: Int
    let lastAgentID: Int
    var readID: Int
    /// Your agents' news in your own DM (`last_news_id`: a done post, a reply to your message), decocms/chat#1517.
    var lastNewsID: Int = 0
    let isDM: Bool
    /// A private group conversation (dms.group, decocms/chat#1094): `group: 1` in /api/me, only on its row.
    /// An ordinary room on the wire, listed and drawn with the DMs.
    var isGroup: Bool = false
    let busyUntil: Double?
    /// The room icon's version (nil = none): `/api/books/<id>/icon?v=<icon>`.
    var icon: Double? = nil
    /// The list's second line: who wrote last and what (web home/model.ts lastLine).
    var lastBy: String? = nil
    var lastByName: String? = nil
    var lastText: String? = nil
    var lastAgent: Bool = false
    var summary: String? = nil
    /// A DM's other person (nil in your self-DM).
    var peerName: String? = nil
    var peerAvatar: Double? = nil
    var members: String? = nil
    var tint: String? = nil
    /// Your rail (navigation.reorder, navigation.folders): the room's place and
    /// the folder it sits in, yours only.
    var position: Double? = nil
    var railFolder: String? = nil
    /// Your star on the room (navigation.favorites, per person): when it got it, nil without one. Web home/model.ts
    /// isFavorite; `POST /api/books/:id/favorite`.
    var favoriteAt: Double? = nil
    var isFavorite: Bool { (favoriteAt ?? 0) > 0 }
    var createdAt: Double = 0
    /// Who made the room.
    var owner: String? = nil
    /// Who's in the room's call right now (nil = no call): `in_call`, a JSON array of names.
    var inCall: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, dm, group, icon, summary, members, tint, position
        case railFolder = "rail_folder", favoriteAt = "favorite_at", createdAt = "created_at", owner, inCall = "in_call"
        case lastBy = "last_by", lastByName = "last_by_name", lastText = "last_text", lastAgent = "last_agent"
        case peerName = "peer_name", peerAvatar = "peer_avatar"
        case updatedAt = "updated_at"
        case lastHumanID = "last_human_id"
        case lastAgentID = "last_agent_id"
        case readID = "read_id"
        case lastNewsID = "last_news_id"
        case busyUntil = "busy_until"
    }

    init(id: String, title: String, updatedAt: Double, lastHumanID: Int = 0, lastAgentID: Int = 0,
         readID: Int = 0, isDM: Bool = false, busyUntil: Double? = nil, icon: Double? = nil) {
        self.icon = icon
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
        lastNewsID = ((try? c.decodeIfPresent(Int.self, forKey: .lastNewsID)) ?? nil) ?? 0
        // 0/1 from SQLite; tolerate a bool too.
        isDM = (try? c.decodeIfPresent(Int.self, forKey: .dm)).flatMap { $0 } == 1
            || (try? c.decodeIfPresent(Bool.self, forKey: .dm)).flatMap { $0 } == true
        // 1 in /api/me (absent elsewhere), a boolean in /api/archived.
        isGroup = !isDM && ((try? c.decodeIfPresent(Int.self, forKey: .group)).flatMap { $0 } == 1
            || (try? c.decodeIfPresent(Bool.self, forKey: .group)).flatMap { $0 } == true)
        busyUntil = try? c.decodeIfPresent(Double.self, forKey: .busyUntil)
        icon = (try? c.decodeIfPresent(Double.self, forKey: .icon)) ?? nil
        lastBy = (try? c.decodeIfPresent(String.self, forKey: .lastBy)) ?? nil
        lastByName = (try? c.decodeIfPresent(String.self, forKey: .lastByName)) ?? nil
        lastText = (try? c.decodeIfPresent(String.self, forKey: .lastText)) ?? nil
        lastAgent = ((try? c.decodeIfPresent(Int.self, forKey: .lastAgent)) ?? nil) == 1
            || ((try? c.decodeIfPresent(Bool.self, forKey: .lastAgent)) ?? nil) == true
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? nil
        peerName = (try? c.decodeIfPresent(String.self, forKey: .peerName)) ?? nil
        peerAvatar = (try? c.decodeIfPresent(Double.self, forKey: .peerAvatar)) ?? nil
        members = (try? c.decodeIfPresent(String.self, forKey: .members)) ?? nil
        tint = (try? c.decodeIfPresent(String.self, forKey: .tint)) ?? nil
        position = (try? c.decodeIfPresent(Double.self, forKey: .position)) ?? nil
        railFolder = (try? c.decodeIfPresent(String.self, forKey: .railFolder)) ?? nil
        favoriteAt = (try? c.decodeIfPresent(Double.self, forKey: .favoriteAt)) ?? nil
        createdAt = ((try? c.decodeIfPresent(Double.self, forKey: .createdAt)) ?? nil) ?? 0
        owner = (try? c.decodeIfPresent(String.self, forKey: .owner)) ?? nil
        if let raw = (try? c.decodeIfPresent(String.self, forKey: .inCall)) ?? nil, let data = raw.data(using: .utf8) {
            inCall = try? JSONDecoder().decode([String].self, from: data)
        }
    }

    /// The list's second line, as the web's lastLine(): "Claude: …", "chat: …",
    /// "você: …" or the first name. DMs and the official channel omit the other person's name.
    func preview(me: String) -> String? {
        guard let text = lastText.map(String.strippingMarkdownForPreview), !text.isEmpty else { return summary }
        if isOfficialChat || (isDM && !lastAgent) { return text }
        let who: String
        if lastBy == OfficialChat.author { who = OfficialChat.name }
        else if lastAgent { who = "Claude" }
        else if lastBy == me { who = String(localized: "Você") }
        else { who = (lastByName ?? lastBy ?? "").split(separator: " ").first.map(String.init) ?? "" }
        return who.isEmpty ? text : "\(who): \(text)"
    }

    /// The DM's other person's email, from the members list.
    func peer(me: String) -> String? {
        others(me: me).first
    }

    /// Everyone in it but you, from the members list (a group's faces).
    func others(me: String) -> [String] {
        (members ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != me }
    }

    var isChatChannel: Bool { OfficialChat.isChannel(id) }

    /// chat's own conversation in your lists: the legacy channel, or your Inbox, which `/api/me` lists as a DM with chat
    /// once it has a line (decocms/chat #1460: chat's notices are written in the Inbox; the channels are gone). Drawn
    /// with chat's mark and never a destination (web shared/dm.ts isOwnerOnlyId).
    var isOfficialChat: Bool { isChatChannel || SmartInbox.isID(id) }

    /// Private conversations are listed together and stay off the room rail.
    var isConversation: Bool { isDM || isGroup || isChatChannel }

    var iconPath: String? { icon.map { "/api/books/\(id)/icon?v=\(Int($0))" } }

    enum Unread: Equatable {
        case none
        /// A person wrote: a count pill.
        case human(Int)
        /// Only agents wrote: a bold title, no mark.
        case agent
    }

    /// Your own DM ("Você", web shared/state/facts.ts `ownDm`): a DM with you alone in it.
    var isOwnDM: Bool { isDM && Set((members ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }).count <= 1 }

    /// The web's row news (shared/state/facts.ts `bold`, select.ts `news`). Your own DM: only your agents write there, so
    /// only their news (`lastNewsID`) is new for you, not every routine line of theirs (decocms/chat#1517).
    var unread: Unread {
        if isOwnDM { return lastNewsID > readID ? .agent : .none }
        if lastHumanID > readID { return .human(max(lastHumanID, lastAgentID) - readID) }
        if lastAgentID > readID { return .agent }
        return .none
    }

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt / 1000) }
}

/// One message (shared/room.ts `MessageSchema`).
struct Message: Codable, Equatable, Identifiable {
    struct File: Codable, Equatable {
        let id: String
        let name: String
        let type: String
        var embed: Bool? = nil

        var isHTML: Bool { type == "text/html" || name.lowercased().hasSuffix(".html") }
    }

    let id: Int
    var thread: String
    let author: String
    let ts: Double
    var text: String
    let kind: String?
    let via: String?
    let agentName: String?
    let replyTo: Int?
    let tag: String?
    /// emoji → who reacted ("<email>#agent" = that person's Claude).
    var reactions: [String: [String]]
    var files: [File]
    var edited: Bool
    var deleted: Bool
    /// Reminders and notices from chat use a discreet line.
    let quiet: Bool
    /// The sender's id for this send: settles a send that never got its answer.
    var clientID: String? = nil
    /// An agent's question with options (JSON string), a poll id, a card (JSON string).
    var choices: String? = nil
    var poll: String? = nil
    var card: String? = nil
    /// The app it was sent from (`sent_via`: ios, web, cli…), kept only when its author shows it; nil from older servers.
    /// Not `via`, which is an agent's model.
    var sentVia: String? = nil
    /// The kind of agent that posted it ("webhook" for a thread's webhook), and its `a_` id (the hook's picture).
    var agentKind: String? = nil
    var agentID: String? = nil
    /// Who it mentions, as the server resolved them (shared/room.ts MessageRefs `people`, emails). Nil: an older message
    /// with no refs stored. Cached on disk as the plain list under the same key.
    var mentions: [String]? = nil
    /// The agents it mentions, by their `a_` ids (shared/room.ts MessageRefs `agents`): "Pedir de novo" reads a reply
    /// that names the agent as a try (RoomModel.ackStates). Nil: an older message with no refs stored.
    var agentRefs: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case id, thread, author, ts, text, kind, via, tag, reactions, files, edited, deleted, quiet
        case clientID = "client_id"
        case choices, poll, card
        case agentName = "agent_name"
        case replyTo = "reply_to"
        case sentVia = "sent_via"
        case agentKind = "agent_kind"
        case agentID = "agent_id"
        case mentions = "refs"
        case agentRefs = "refs_agents"
    }

    private struct Refs: Decodable {
        struct Person: Decodable { let email: String }
        struct Agent: Decodable { let agent_id: String }
        let people: [Person]
        var agents: [Agent]? = nil
    }

    /// This app, as `sent_via` on each message it sends.
    static let thisClient = "ios"

    /// The name of the app a `sent_via` names (decocms/chat's list). Any other value shows nothing.
    static let clientNames = [
        "web": "Decochat Web", "pwa": "Decochat Web", "ios": "Decochat for iOS",
        "android": "Decochat for Android", "android-auto": "Decochat for Android Auto", "carplay": "Decochat for CarPlay", "mac": "Decochat for Mac",
        "windows": "Decochat for Windows", "linux": "Decochat for Linux", "cli": "Decochat CLI",
        "mcp": "Decochat MCP", "studio": "Decochat Studio", "pager": "Decochat Pager",
    ]

    /// decocms/chat shared/sentVia.ts `sentViaText`: the app, and an agent's model when given ("Decochat CLI · Claude
    /// Opus 5.5"). A part of the model that already names deco.chat ("deco-chat CLI") is left out so the app is not
    /// said twice; a host app's part ("Antigravity · Gemini 3.8 Flash") stays. Nil: no app, or one this version doesn't know.
    static func sentViaText(_ sentVia: String?, model: String? = nil) -> String? {
        guard let app = sentVia.flatMap({ clientNames[$0] }) else { return nil }
        let rest = (model ?? "").components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.range(of: #"deco[\s.-]?chat"#, options: [.regularExpression, .caseInsensitive]) == nil }
        return ([app] + rest).joined(separator: " · ")
    }

    /// "via Decochat for iOS", the line under the author's name. An agent's model joins it when the name line shows its
    /// @name instead of the model, as the web's row (Message.svelte).
    var viaLine: String? {
        Self.sentViaText(sentVia, model: isAgent && agentName?.isEmpty == false ? via : nil).map { "via \($0)" }
    }

    init(id: Int, thread: String = "main", author: String, ts: Double, text: String,
         kind: String? = nil, via: String? = nil, agentName: String? = nil, replyTo: Int? = nil, tag: String? = nil,
         reactions: [String: [String]] = [:], files: [File] = [], sentVia: String? = nil) {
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
        self.reactions = reactions
        self.files = files
        self.sentVia = sentVia
        edited = false
        deleted = false
        quiet = false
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
        replyTo = try? c.decodeIfPresent(Int.self, forKey: .replyTo)
        tag = try c.decodeIfPresent(String.self, forKey: .tag)
        reactions = (try? c.decodeIfPresent([String: [String]].self, forKey: .reactions)) ?? [:]
        files = (try? c.decodeIfPresent([File].self, forKey: .files)) ?? []
        // The server sends a timestamp; the disk cache stores a Bool.
        func flag(_ key: CodingKeys) -> Bool {
            if let at = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil { return at > 0 }
            return ((try? c.decodeIfPresent(Bool.self, forKey: key)) ?? nil) == true
        }
        edited = flag(.edited)
        deleted = flag(.deleted)
        quiet = ((try? c.decodeIfPresent(Bool.self, forKey: .quiet)) ?? nil) == true
        clientID = (try? c.decodeIfPresent(String.self, forKey: .clientID)) ?? nil
        choices = (try? c.decodeIfPresent(String.self, forKey: .choices)) ?? nil
        poll = (try? c.decodeIfPresent(String.self, forKey: .poll)) ?? nil
        card = (try? c.decodeIfPresent(String.self, forKey: .card)) ?? nil
        sentVia = (try? c.decodeIfPresent(String.self, forKey: .sentVia)) ?? nil
        agentKind = (try? c.decodeIfPresent(String.self, forKey: .agentKind)) ?? nil
        agentID = (try? c.decodeIfPresent(String.self, forKey: .agentID)) ?? nil
        let refs = (try? c.decodeIfPresent(Refs.self, forKey: .mentions)) ?? nil
        mentions = refs.map { $0.people.map(\.email) }
            ?? ((try? c.decodeIfPresent([String].self, forKey: .mentions)) ?? nil)
        agentRefs = refs?.agents.map { $0.map(\.agent_id) }
            ?? ((try? c.decodeIfPresent([String].self, forKey: .agentRefs)) ?? nil)
    }

    /// The options of an agent's question (chat-interactive.choices).
    var options: Choices? {
        guard isAgent, let choices, let data = choices.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Choices.self, from: data)
    }

    /// chat-interactive.permission: "⏸ …" with Aprovar / Negar.
    var isPermissionAsk: Bool {
        guard let options else { return false }
        return text.hasPrefix("⏸") && options.options == ["Aprovar", "Negar"]
    }

    var isAgent: Bool { kind == "agent" }
    /// Posted by a thread's webhook (chat.thread-webhooks): a system with its own name and picture, not a person's agent.
    var isWebhook: Bool { agentKind == "webhook" }
    /// A channel bot's line (chat.channel-bots): an outside system talking in the room; its author is
    /// `bot-<id>@channel.invalid` (shared/channelBot.ts).
    var isChannelBot: Bool { agentKind == "channel" }
    /// A webhook or a channel bot: a system, drawn with its own name and picture and the BOT tag, no person's corner.
    var isBot: Bool { isWebhook || isChannelBot }
    /// The bot's picture (web shared/avatar.ts botAvatarUrl), nil when it has no way to have one.
    func botPicturePath(room: String) -> String? {
        if isWebhook { return agentID.map { "/api/books/\(room)/hook-avatar/\($0)" } }
        guard isChannelBot, let match = author.wholeMatch(of: /bot-([0-9a-f]{16})@channel\.invalid/) else { return nil }
        return "/api/books/\(room)/bot-avatar/\(match.1)"
    }
    var date: Date { Date(timeIntervalSince1970: ts / 1000) }
}

/// A thread ("epic" on the wire) with its tasks.
struct Epic: Codable, Equatable, Identifiable {
    struct Task: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let done: Bool
        let owner: String?
        var due: String? = nil
        /// Its lane: "todo", "doing", "review" or "done" (shared/room.ts TaskSchema `status`); absent on older servers.
        var status: String? = nil
        /// In doing: since when and whose (decocms/chat feat/task-doing-now); absent when not doing or not known.
        var doing: Doing? = nil

        /// shared/room.ts TaskSchema `doing`: when it went to doing (ms), the person (the agent's human, or who moved
        /// it), and the agent's @name and kind.
        struct Doing: Codable, Equatable {
            let at: Double
            var by: String? = nil
            var name: String? = nil
            var kind: String? = nil
        }

        /// An agent is on it now: the row spins the agent's mark (TasksPane) and the chat's end names it (WorkingCard).
        var isDoing: Bool { !done && status == "doing" }

        enum CodingKeys: String, CodingKey { case id, title, done, owner, due, status, doing }

        init(id: String, title: String, done: Bool, owner: String?, due: String? = nil, status: String? = nil,
             doing: Doing? = nil) {
            self.id = id
            self.title = title
            self.done = done
            self.owner = owner
            self.due = due
            self.status = status
            self.doing = doing
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            done = try c.decode(Bool.self, forKey: .done)
            owner = try c.decodeIfPresent(String.self, forKey: .owner)
            due = try c.decodeIfPresent(String.self, forKey: .due)
            // New fields: a wrong shape is no status, never a failed task.
            status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil
            doing = (try? c.decodeIfPresent(Doing.self, forKey: .doing)) ?? nil
        }
    }

    let id: String
    /// `var`: a rename is drawn at once, over the room's copy (RoomModel `renaming`).
    var title: String
    let tasks: [Task]
    let owner: String?
    /// `var`: a state change is drawn at once, over the room's copy (RoomModel `statusing`).
    var status: String?
    var done: Bool
    let created: Double
    var last: Double? = nil
    /// The message it was made from (its card shows under that message).
    var fromMsg: Int? = nil
    /// A sub-thread's parent thread.
    var parent: String? = nil
    var pinned: Bool = false
    /// chat.production: deployed / verified in production.
    var prod: Production? = nil
    /// files.thread-files: files attached in this thread, one per name.
    var files: [ThreadFile]? = nil
    /// "Deletar thread": who can kill it (emails). Absent when only its owner can (shared/threadKill.ts `wireKillers`).
    var canKill: [String]? = nil
    /// A broadcast's thread in a DM (Broadcast.swift; shared/room.ts `broadcast`): mode, due day and sender. Its
    /// recipient owns its one task. It stays once done, so the thread still says what it was.
    var broadcast: Broadcast? = nil

    struct ThreadFile: Codable, Equatable, Identifiable {
        let id: String
        let name: String
        let type: String
        let n: Int
    }

    struct Production: Codable, Equatable {
        let stage: String
        let note: String?
        let at: Double?
    }

    enum CodingKeys: String, CodingKey {
        case id, title, tasks, owner, status, done, created, last, parent, pinned, prod, files, broadcast
        case fromMsg = "from_msg"
        case canKill = "can_kill"
    }

    init(id: String, title: String, tasks: [Task] = [], owner: String? = nil, status: String? = nil, done: Bool = false,
         created: Double = 0, fromMsg: Int? = nil, parent: String? = nil) {
        self.id = id
        self.title = title
        self.tasks = tasks
        self.owner = owner
        self.status = status
        self.done = done
        self.created = created
        self.fromMsg = fromMsg
        self.parent = parent
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        tasks = (try? c.decodeIfPresent([Task].self, forKey: .tasks)) ?? []
        owner = try? c.decodeIfPresent(String.self, forKey: .owner)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        done = ((try? c.decodeIfPresent(Bool.self, forKey: .done)) ?? nil) == true
        created = ((try? c.decodeIfPresent(Double.self, forKey: .created)) ?? nil) ?? 0
        last = try? c.decodeIfPresent(Double.self, forKey: .last)
        fromMsg = (try? c.decodeIfPresent(Int.self, forKey: .fromMsg)) ?? nil
        parent = (try? c.decodeIfPresent(String.self, forKey: .parent)) ?? nil
        pinned = ((try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? nil) == true
        prod = (try? c.decodeIfPresent(Production.self, forKey: .prod)) ?? nil
        files = (try? c.decodeIfPresent([ThreadFile].self, forKey: .files)) ?? nil
        canKill = (try? c.decodeIfPresent([String].self, forKey: .canKill)) ?? nil
        // A wrong shape is no broadcast, never a failed room.
        broadcast = (try? c.decodeIfPresent(Broadcast.self, forKey: .broadcast)) ?? nil
    }

    /// Who sees "Deletar thread": shared/threadKill.ts `canKillThread`, as it is. With `can_kill`, your email (lower
    /// case) is in it; without, you are the owner; with no email of yours, nobody. The server checks the same list.
    static func canKill(_ epic: Epic, me: String?) -> Bool {
        let email = (me ?? "").lowercased()
        if email.isEmpty { return false }
        let own = person(epic.owner)
        return (epic.canKill ?? (own.map { [$0] } ?? [])).contains(email)
    }

    /// shared/threadKill.ts `person`: an email, in lower case; anything else is nobody.
    private static func person(_ email: String?) -> String? {
        guard let email, email.contains("@") else { return nil }
        return email.lowercased()
    }

    /// The four statuses a thread shows (shared/epicStatus.ts, simplified).
    var displayStatus: String {
        if let status, ["todo", "doing", "review", "done", "dismissed"].contains(status) { return status }
        if done || (!tasks.isEmpty && tasksDone == tasks.count) { return "done" }
        return tasks.contains { $0.done } ? "doing" : "todo"
    }

    /// The web's epicStatus, simplified: an explicit status wins, else done flag.
    var isDone: Bool { status == "done" || (status == nil && done) }
    var tasksDone: Int { tasks.filter(\.done).count }
}

/// The room socket's first frame (shared/room.ts `RoomSnapshotSchema`), the
/// fields this app draws so far.
/// One triage row's thread (POST /api/smart-inbox/triage/thread, decocms/chat `shared/schemas.ts`
/// TriageThreadResult): its newest messages as the room sends them, oldest first, the names of who wrote them (by
/// email), you, and whether the thread has older messages than these.
struct TriageThread: Decodable, Equatable {
    var messages: [Message]
    var names: [String: String] = [:]
    var me: String = ""
    var more = false

    enum CodingKeys: String, CodingKey { case messages, names, me, more }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = try c.decode([Message].self, forKey: .messages)
        names = (try? c.decodeIfPresent([String: String].self, forKey: .names)) ?? nil ?? [:]
        me = (try? c.decodeIfPresent(String.self, forKey: .me)) ?? nil ?? ""
        more = (try? c.decodeIfPresent(Bool.self, forKey: .more)) ?? nil ?? false
    }

    init(messages: [Message], names: [String: String] = [:], me: String = "", more: Bool = false) {
        self.messages = messages; self.names = names; self.me = me; self.more = more
    }
}

struct RoomSnapshot: Codable, Equatable {
    struct BookInfo: Codable, Equatable { let title: String? }
    var me: String?
    /// The room's call (nil = calls off on the server: no call button).
    var call: [CallPeer]?
    var callThread: String?
    var ring: CallRing?
    /// This room's calls are recorded (CALL_RECORD_ROOMS): ⋮ offers "Call sem gravar".
    var callRecorded: Bool?
    var book: BookInfo?
    var messages: [Message]
    var names: [String: String]?
    var epics: [Epic]?
    /// The main thread's own tasks (epic_id "main"; shared/room.ts `roomTasks`).
    var roomTasks: [Epic.Task]?
    var members: [String]?
    var online: [String]?
    var avatars: [String: Double]?
    /// Threads with a line you haven't seen.
    var unread: [String]?
    /// Threads you said "Não tenho interesse" to (Book.dismissedThreads): no unread, and no "Não tenho interesse".
    var dismissedThreads: [String]?
    /// Why open threads are relevant to the viewer, including unloaded messages.
    var forYou: [String: [String]]?
    /// Threads sent whole: no older page to ask for.
    var full: [String]?
    var pending: [String]?
    var invited: [String]?
    var declined: [String]?
    var requests: [AccessRequest]?
    var files: [Attachment]?
    var pins: [Pin]?
    var decisions: [Decision]?
    var reminders: [Reminder]?
    var suggestions: [Suggestion]?
    /// Real message count per thread.
    var counts: [String: Int]?
    var polls: [String: Poll]?
    var acks: [Ack]?
    var receipts: [Receipt]?
    var handles: [String: String]?
    var uids: [String: String]?
    /// The newest message `counts` knows (shared/room.ts `countsAt`): `full` is checked against it on a resume.
    var countsAt: Int?
    /// The resume point (navigation.room-cache, chat src/book.ts `resumeOf`): when this state was built, the hash of
    /// its threads and the room's change-log position. Sent back on the next open so the room sends only what changed.
    /// A copy saved before these existed has none of them and reads the room whole.
    var at: Double?
    var eh: String?
    var rev: Int?
    /// This state is a resume: only what changed since the app's rev (merged, not replaced).
    var resume: Bool?
    /// A resume whose threads did not change: `epics` came empty, keep the room's.
    var epicsSame: Bool?

    init(me: String? = nil, title: String? = nil, messages: [Message] = [], names: [String: String] = [:],
         epics: [Epic] = [], members: [String] = [], online: [String] = [], unread: [String] = [], full: [String] = [],
         pending: [String]? = nil, requests: [AccessRequest]? = nil, files: [Attachment]? = nil, pins: [Pin]? = nil,
         decisions: [Decision]? = nil, reminders: [Reminder]? = nil, suggestions: [Suggestion]? = nil, counts: [String: Int]? = nil) {
        self.pending = pending
        self.requests = requests
        self.files = files
        self.pins = pins
        self.decisions = decisions
        self.reminders = reminders
        self.suggestions = suggestions
        self.counts = counts
        self.me = me
        book = BookInfo(title: title)
        self.messages = messages
        self.names = names
        self.epics = epics
        self.members = members
        self.online = online
        self.unread = unread
        self.full = full
    }
}

/// A file in a room (shared/room.ts AttachmentSchema).
struct Attachment: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let type: String
    let size: Double
    let author: String
    let ts: Double
}

struct Pin: Codable, Equatable, Identifiable {
    let id: String
    let kind: String
    let ref: String
    let title: String?
}

struct Decision: Codable, Equatable, Identifiable, DecisionRow {
    let id: Int
    let text: String
    let who: String
    let ts: Double
    var via: String? = nil
    /// "decision" or "approval" (anything else reads as a decision, as the web's decisionKind).
    var kind: String? = nil
    /// The message it was decided in, when the agent that logged it said so.
    var msg: Int? = nil
    /// Whose decision it is (their name).
    var email: String? = nil
}

struct Reminder: Codable, Equatable, Identifiable {
    let id: String
    let name: String?
    let text: String
    let owner: String
    let enabled: Bool
    let every: String?
    let cron: String?
    let next_at: Double?
    var error: String? = nil
}

/// A saved version of a doc (documents.versions).
struct DocVersion: Codable, Equatable, Identifiable {
    let id: Int
    let by: [String]
    let ts: Double
    let size: Int?
    /// The doc thread's message at that moment ("Ver na conversa").
    var msg_id: Int? = nil
}

/// One old version of a doc, opened read-only above the live one (`docVersion`).
struct OldDoc: Equatable {
    let id: Int
    /// The doc's thread ("" = the room's doc).
    let epic: String
    let text: String
    let by: [String]
    let msgID: Int?
    let ts: Double
}

/// A thread chat suggests (room-sidebar.suggestions).
struct Suggestion: Codable, Equatable {
    let title: String
    let tasks: [String]
    let why: String?
}

struct AccessRequest: Codable, Equatable, Identifiable {
    let email: String
    let name: String?
    let ts: Double?
    var id: String { email }
}

/// An agent in a room (GET /api/books/:id/agents).
struct RoomAgent: Decodable, Equatable, Identifiable {
    /// Context use and the plan's limits (room-sidebar.agent-presence), as the Agents pane reads them.
    typealias Context = FullAgent.Context

    let email: String
    let who: String
    let repo: String?
    let seen_at: Double?
    let listening: Bool
    let context: Context?
    let name: String?
    var id: String { "\(email)/\(name ?? who)" }
}

extension RoomAgent {
    /// One of the room's agents as its shared read has it (RoomModel.agentsRoom).
    init(_ agent: FullAgent) {
        self.init(email: agent.email, who: agent.who, repo: agent.repo, seen_at: agent.seen_at, listening: agent.listening,
                  context: agent.context, name: agent.name)
    }
}

struct Choices: Codable, Equatable {
    let options: [String]
    let multi: Bool?
    /// true, or "terminal" when the ask went to the terminal, "auto" when "Aprovar tudo" approved it on the server,
    /// "dismissed" when its person closed it (web chat-interactive/eligibility.ts choicesOf).
    let closed: Closed?

    enum Closed: Codable, Equatable {
        case yes, terminal, auto, dismissed
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            switch try? c.decode(String.self) {
            case "terminal": self = .terminal
            case "auto": self = .auto
            case "dismissed": self = .dismissed
            default: self = .yes
            }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .yes: try c.encode(true)
            case .terminal: try c.encode("terminal")
            case .auto: try c.encode("auto")
            case .dismissed: try c.encode("dismissed")
            }
        }
    }
}

struct Poll: Codable, Equatable, Identifiable {
    let id: String
    let question: String
    let options: [String]
    let multi: Bool
    var closed: Bool
    let author: String
    var votes: [[String]]
}

/// An agent on a message (chat.acks): doing, done, idle, blocked, dismissed.
struct Ack: Codable, Equatable {
    let msg_id: Int
    let email: String
    let who: String
    let status: String
    let ts: Double
    let note: String?
    let name: String?
    /// The agent's kind (its model) when it acked (server shared/room.ts AckSchema); absent on older acks.
    var kind: String? = nil
    /// The agent's `a_` id (shared/room.ts AckSchema `agent_id`); absent on older acks.
    var agent_id: String? = nil

    /// The same ack at another time ("Pedir de novo": your try's time stands for the agent's last sign).
    func at(_ ts: Double) -> Ack {
        Ack(msg_id: msg_id, email: email, who: who, status: status, ts: ts, note: note, name: name, kind: kind, agent_id: agent_id)
    }
}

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

/// One version of a message, for the room owner (chat.history).
struct MessageVersion: Codable, Equatable {
    let kind: String
    let text: String
    let by: String
    let ts: Double
}

