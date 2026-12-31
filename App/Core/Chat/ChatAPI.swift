import Foundation

/// deco.chat's REST side, as the person (Bearer with scope `person`).
/// Routes and shapes mirror decocms/chat `src/api.ts` and `shared/schemas.ts`.
struct ChatAPI {
    let origin: URL
    let token: () async throws -> String
    var session: URLSession = ChatOAuth.makeSession()
    /// session.expiry: a 401 of an `/api/` route goes to SessionGate. Off only for the gate's own /api/me read.
    var gated = true

    // MARK: Account

    func me() async throws -> Me { try await get("/api/me") }

    /// /api/me and its raw bytes, for the home's disk cache.
    func meWithData() async throws -> (Me, Data) {
        let data: Data = try await raw("GET", "/api/me")
        return (try JSONDecoder().decode(Me.self, from: data), data)
    }

    /// "Como você entra": each sign-in method, when it was last used and how often.
    func logins() async throws -> [Login] {
        struct Result: Decodable { let logins: [Login] }
        return try await (get("/api/me/logins") as Result).logins
    }

    func setName(_ name: String) async throws {
        let _: Ignored = try await send("POST", "/api/me", json: ["name": name])
    }

    /// A JPEG of at most 1 MB (the server's limit); returns the new photo version.
    func setAvatar(jpeg: Data) async throws -> Double {
        struct Result: Decodable { let avatar: Double }
        return try await (send("POST", "/api/me/avatar", body: jpeg, contentType: "image/jpeg") as Result).avatar
    }

    func setHandle(_ handle: String) async throws -> String {
        struct Result: Decodable { let handle: String }
        return try await (send("POST", "/api/me/handle", json: ["handle": handle]) as Result).handle
    }

    /// "Aprovar tudo" (POST /api/me/auto-approve, web account/AutoApproveSetting.svelte): the saved value.
    func setAutoApprove(_ on: Bool) async throws -> Bool {
        struct Result: Decodable { let on: Bool }
        return try await (send("POST", "/api/me/auto-approve", json: ["on": on]) as Result).on
    }

    /// "Nível de notificações" (POST /api/me/notification-level, web account/NotificationLevelSetting.svelte): the
    /// saved level.
    func setNotificationLevel(_ level: String) async throws -> String {
        struct Result: Decodable { let level: String }
        return try await (send("POST", "/api/me/notification-level", json: ["level": level]) as Result).level
    }

    func setProfilePublic(_ on: Bool) async throws -> ProfileSettings {
        try await send("POST", "/api/me/profile", json: ["public": on])
    }

    /// A profile by handle, or by email for someone you share a room with.
    func profile(_ who: String) async throws -> Profile {
        try await get("/auth/profile/\(who.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? who)")
    }

    /// An agent and its person's handle (`/auth/agent/:id`), for a mention link to it.
    func agent(_ id: String) async throws -> AgentInfo {
        try await get("/auth/agent/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
    }

    // MARK: Rooms by link

    /// Where you stand with a room from its link (`/auth/room/:id`).
    func access(_ roomID: String) async throws -> RoomAccess { try await get("/auth/room/\(roomID)") }

    /// rich-text.app-links: where a link to this app goes, for its chip (GET /api/books/:id/link, web
    /// rich-text/linkResolver.ts). `private` for a room you're not in, or one that doesn't exist.
    func link(_ link: RoomLink) async throws -> LinkResolution {
        let id = link.roomID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? link.roomID
        var query = URLComponents()
        query.queryItems = [link.thread.map { URLQueryItem(name: "t", value: $0) },
                            link.message.map { URLQueryItem(name: "m", value: String($0)) }].compactMap { $0 }
        let search = query.queryItems?.isEmpty == false ? query.percentEncodedQuery.map { "?\($0)" } ?? "" : ""
        return try await get("/api/books/\(id)/link" + search)
    }

    func requestAccess(_ roomID: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(roomID)/request", json: [:])
    }

    func answerInvite(_ roomID: String, yes: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(roomID)/invite", json: ["yes": yes])
    }

    // MARK: Home, inbox, rooms

    /// The open threads that are for you, newest first, a page at a time (shared/schemas.ts InboxThreadsResult).
    /// `room`: one room's threads only (web home/api.ts `inboxThreads` `room`, src/api.ts), its "Pra você" tab.
    func inboxThreads(limit: Int, cursor: String? = nil, room: String? = nil) async throws -> InboxPage {
        var path = "/api/inbox/threads?limit=\(limit)"
        if let cursor { path += "&cursor=\(cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cursor)" }
        if let room { path += "&room=\(room.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? room)" }
        return try await get(path)
    }

    /// `ref`: m<msg>, t<task>, a / b<msg>, e<epic>, r<msg>, d<msg> (a mention).
    func resolveWait(_ bookID: String, ref: String) async throws {
        let _: Ignored = try await send("POST", "/api/waits/resolve", json: ["book_id": bookID, "ref": ref])
    }

    /// "Marcar como feita" on an open thread from the Inbox (web home/api.ts `threadDone`, POST
    /// /api/books/:id/threads/:epic/done): the thread is done, as from its own bar.
    func threadDone(_ bookID: String, _ epic: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/threads/\(epic)/done", json: [:])
    }

    /// Several waits at once (POST /api/waits/resolve-many), as the summary's "Concluir" clears a row's waits.
    func resolveWaits(_ items: [(book: String, ref: String, thread: String?)]) async throws {
        let list: [[String: Any]] = items.map { item in
            var o: [String: Any] = ["book_id": item.book, "ref": item.ref]
            if let thread = item.thread { o["thread"] = thread }
            return o
        }
        let _: Ignored = try await send("POST", "/api/waits/resolve-many", json: ["items": list])
    }

    /// "Adiar" in chat's summary of the smart Inbox: the row is hidden until `until` (ms) (POST /api/smart-inbox/snooze).
    /// `undo`: the 5 s "Desfazer" of a snooze (until = now), counted apart (decocms/chat#1763).
    func snoozeBrief(_ bookID: String, thread: String, until: Double, undo: Bool = false) async throws {
        var body: [String: Any] = ["book_id": bookID, "thread": thread, "until": Int64(until)]
        if undo { body["undo"] = true }
        let _: Ignored = try await send("POST", "/api/smart-inbox/snooze", json: body)
    }

    /// "Não fechar" on a "parece concluída" row of the summary (decocms/chat#1379): the thread is not offered as done
    /// again until it has a newer line (POST /api/smart-inbox/keep).
    /// `undo`: its 5 s "Desfazer", the thread can be offered as done again (decocms/chat#1763).
    func keepBrief(_ bookID: String, thread: String, undo: Bool = false) async throws {
        var body: [String: Any] = ["book_id": bookID, "thread": thread]
        if undo { body["undo"] = true }
        let _: Ignored = try await send("POST", "/api/smart-inbox/keep", json: body)
    }

    /// The continuous triage (decocms/chat#1763, `Book.briefRefresh`): your summary of the day built again now. The card
    /// changes in place, through the room; the answer only says how (posted | updated | same | skip).
    func refreshBrief() async throws {
        let _: Ignored = try await send("POST", "/api/smart-inbox/brief", json: [:])
    }

    /// The triage's focus mode (decocms/chat#1643): the **Agora:** summary, the pull requests and the files of each row,
    /// in one request (POST /api/smart-inbox/triage). Only rooms you are in answer; at most TriagePeek.limit rows.
    func triagePeek(_ items: [(book: String, thread: String)]) async throws -> [TriagePeek] {
        let list: [[String: Any]] = items.prefix(TriagePeek.limit).map { ["book_id": $0.book, "thread": $0.thread] }
        return try await (send("POST", "/api/smart-inbox/triage", json: ["items": list]) as TriagePeek.Result).items
    }

    /// The triage's preview of one row's thread (decocms/chat#1648): its newest messages as the room sends them, oldest
    /// first, at least the last 30 or all of the last 2 days, up to 80 (POST /api/smart-inbox/triage/thread).
    func triageThread(_ bookID: String, thread: String) async throws -> TriageThread {
        try await send("POST", "/api/smart-inbox/triage/thread", json: ["book_id": bookID, "thread": thread])
    }

    /// `room.here` over the content API (POST /api/rpc, decocms/chat docs/content-rpc.md): you are in the room's
    /// thread. `visible: false` (decocms/chat#1502, Gimenes msg 3748): the app is not in view; you stay online for
    /// 75 s, but the room reads nothing for you.
    func roomHere(_ bookID: String, thread: String, visible: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/rpc", json: [
            "jsonrpc": "2.0", "id": 1, "method": "room.here",
            "params": ["room": bookID, "thread": thread, "here": true, "visible": visible],
        ])
    }

    /// `room.command` over the content API (POST /api/rpc, decocms/chat docs/content-rpc.md): one room command with no
    /// room socket, as the web's `sendRoomCommandOnceHttp`. The room's refusal (a JSON-RPC `error`) throws.
    func roomCommand(_ bookID: String, _ command: [String: Any]) async throws {
        let answer: RPCAnswer = try await send("POST", "/api/rpc", json: [
            "jsonrpc": "2.0", "id": 1, "method": "room.command", "params": ["room": bookID, "command": command],
        ])
        if let error = answer.error { throw APIError(status: error.code, message: error.message) }
    }

    private struct RPCAnswer: Decodable {
        struct Failure: Decodable {
            let code: Int
            let message: String
        }

        let error: Failure?
    }

    func markRead(_ bookID: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/read", json: [:])
    }

    /// "Marcar como lida" / "Marcar como não lida" on one conversation of a room (`main` is the room's own): read
    /// reads it for you; unread makes it unread for you (a `u<thread>` wait) until you open it.
    func markThreadRead(_ bookID: String, thread: String, read: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/threads/\(thread)/read", json: ["read": read])
    }

    /// `scope` as the web's home/api.ts `archive`: "room" archives for everyone, "me" only for you (shared/roomArchive.ts);
    /// none is the server's default (a restore, an old archive).
    func setArchived(_ bookID: String, _ archived: Bool, scope: ArchiveScope? = nil) async throws {
        var json: [String: Any] = ["archived": archived]
        if let scope { json["scope"] = scope.rawValue }
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/archive", json: json)
    }

    func leave(_ bookID: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/leave", json: [:])
    }

    /// "Apagar sala" (decocms/chat#1147): the owner deletes the room for everyone. The server answers 403 to anyone
    /// else, 400 for a DM or a group (those are only archived) and 404 for a room that is gone. A native request carries
    /// no Origin, which the route's same-origin guard lets through (it only refuses another site's Origin).
    func deleteRoom(_ bookID: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/books/\(bookID)", body: nil, contentType: nil)
    }

    func archived() async throws -> [ArchivedRoom] {
        struct Result: Decodable { let books: [ArchivedRoom] }
        return try await (get("/api/archived") as Result).books
    }

    func companyRooms() async throws -> CompanyRooms { try await get("/api/org/rooms") }

    /// A company room lets you in at once; otherwise this is an access request.
    func join(_ bookID: String) async throws -> Bool {
        struct Result: Decodable { let member: Bool? }
        return try await (send("POST", "/api/books/\(bookID)/request", json: [:]) as Result).member == true
    }

    /// "O que é e com quem?": titles the room, posts the text, invites who it names.
    func startRoom(_ text: String) async throws -> StartedRoom {
        try await send("POST", "/api/books/start", json: ["text": text])
    }

    /// A post over HTTP (forwards), as the web's.
    func post(_ bookID: String, text: String, thread: String, files: [String] = []) async throws {
        var body: [String: Any] = ["text": text, "thread": thread, "client_id": UUID().uuidString, "sent_via": Message.thisClient]
        if !files.isEmpty { body["files"] = files }
        struct Result: Decodable { let ok: Bool; let error: String? }
        let result: Result = try await send("POST", "/api/books/\(bookID)/post", json: body)
        if !result.ok { throw APIError(status: 400, message: result.error ?? "recusado") }
    }

    /// Write to someone: an id = the DM is open; none = it went as a request.
    func connect(_ email: String, text: String? = nil) async throws -> String? {
        struct Result: Decodable { let id: String? }
        var body: [String: Any] = ["email": email]
        if let text { body["text"] = text }
        return try await (send("POST", "/api/friends", json: body) as Result).id
    }

    /// dms.group: a private group conversation with these people (2 to 20, you not counted).
    /// Whom you can DM without asking joins at once; the others get a room invite (`invited`).
    func openGroup(_ emails: [String]) async throws -> GroupResult {
        try await send("POST", "/api/groups", json: ["emails": emails])
    }

    // MARK: Broadcasts ("Novo comunicado", decocms/chat web/features/broadcasts/api.ts)

    /// GET /api/broadcasts/domains: your own company's domains (the domain chips); empty on a free provider. It is also
    /// the screen's open event on the server.
    /// Also the screen's open event on the server; `from` says which entry opened it ("room": a room's menu).
    func broadcastDomains(from: String? = nil) async throws -> [String] {
        struct Result: Decodable { let domains: [String] }
        return try await (get("/api/broadcasts/domains" + (from.map { "?from=\($0)" } ?? "")) as Result).domains
    }

    /// GET /api/broadcasts/people?q=: people you can DM whose name, handle or email has `q`, past the 200 of /api/me.
    func broadcastPeople(_ query: String) async throws -> [Me.Person] {
        struct Result: Decodable { let people: [Me.Person] }
        let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
        return try await (get("/api/broadcasts/people?q=\(q)") as Result).people
    }

    /// POST /api/broadcasts/preview: the audience resolved by the server (count, people and who is left out).
    func broadcastPreview(_ audience: BroadcastAudience) async throws -> BroadcastPreview {
        try await send("POST", "/api/broadcasts/preview", json: ["audience": audience.json])
    }

    /// POST /api/broadcasts. `clientID` is the draft's: a retry with it gets the first broadcast.
    func sendBroadcast(clientID: String, title: String, body: String, mode: String, due: String?,
                       audience: BroadcastAudience) async throws -> BroadcastCreated {
        try await send("POST", "/api/broadcasts", json: [
            "client_id": clientID, "title": title, "body": body, "mode": mode,
            "due": due ?? NSNull(), "audience": audience.json,
        ])
    }

    /// GET /api/broadcasts/:id: where its thread in your smart Inbox is (nil while it has none).
    func broadcastTracker(_ id: String) async throws -> BroadcastTracker? {
        struct Summary: Decodable { let tracker: BroadcastTracker? }
        struct Result: Decodable { let broadcast: Summary }
        return try await (get("/api/broadcasts/\(id)") as Result).broadcast.tracker
    }

    /// One broadcast and its people ("Ver todos"); `fromPanel`: the panel opened (its event on the server).
    func broadcastDetail(_ id: String, fromPanel: Bool = false) async throws -> BroadcastDetail {
        try await get("/api/broadcasts/\(id)\(fromPanel ? "?from=panel" : "")")
    }

    /// "Lembrar pendentes"; a 429 means too soon.
    func broadcastNudge(_ id: String) async throws -> (nudged: Int, next_at: Double?) {
        struct Result: Decodable { let nudged: Int; let next_at: Double? }
        let out: Result = try await send("POST", "/api/broadcasts/\(id)/nudge", json: [:])
        return (out.nudged, out.next_at)
    }

    /// "Encerrar".
    func broadcastClose(_ id: String) async throws {
        let _: Ignored = try await send("POST", "/api/broadcasts/\(id)/close", json: [:])
    }

    /// "Dispensar" one person; `undo` brings them back.
    func broadcastDismiss(_ id: String, email: String, undo: Bool) async throws {
        var body: [String: Any] = ["email": email]
        if undo { body["undo"] = true }
        let _: Ignored = try await send("POST", "/api/broadcasts/\(id)/dismiss", json: body)
    }

    func dismissRequest(_ email: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/friends/\(email.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? email)", json: [:])
    }

    func search(_ query: String) async throws -> SearchResult {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        return try await get("/api/search?q=\(q)")
    }

    /// Your whole rail, rooms and folders in order (navigation.reorder, navigation.folders).
    func saveRail(_ body: [String: Any]) async throws {
        let _: Ignored = try await send("POST", "/api/rail", json: body)
    }

    /// "Configurações da pasta": its name (empty = none) and color.
    func setFolder(_ id: String, name: String?, tint: String?) async throws {
        let _: Ignored = try await send("POST", "/api/rail/folders/\(id)", json: ["name": name ?? NSNull(), "tint": tint ?? NSNull()])
    }

    /// The room's channel bots (GET /api/books/:id/bots): a bot's card reads who made it and when.
    func bots(_ bookID: String) async throws -> RoomBots { try await get("/api/books/\(bookID)/bots") }

    /// What installing a bot answers (shared/schemas.ts InstalledBot): the bot, its token and signing secret once, and
    /// the @handle asked for when a person has it.
    struct InstalledBot: Decodable, Equatable {
        let id: String
        var name: String? = nil
        let created_at: Double
        var avatar_url: String? = nil
        var token: String? = nil
        var signing_secret: String? = nil
        var asked: String? = nil
    }

    /// A new channel bot in this room (web hooks/botsApi.ts `install`: POST /api/books/:id/bots {name, url}).
    func installBot(_ bookID: String, name: String, url: String) async throws -> InstalledBot {
        try await send("POST", "/api/books/\(bookID)/bots", json: ["name": name, "url": url])
    }

    /// Takes a bot out of this room (web botsApi.ts `remove`: DELETE /api/books/:id/bots/:botId).
    func removeBot(_ bookID: String, bot: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/books/\(bookID)/bots/\(bot.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? bot)", json: [:])
    }

    /// The star on a room (navigation.favorites): in or out of your Favoritos. Web home/api.ts `favorite`.
    func setFavorite(_ bookID: String, _ favorite: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/favorite", json: ["favorite": favorite])
    }

    func setTint(_ bookID: String, _ tint: String?) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/tint", json: ["tint": tint ?? NSNull()])
    }

    /// A PNG of at most 256 KB; returns the new icon version.
    func setIcon(_ bookID: String, png: Data) async throws -> Double? {
        struct Result: Decodable { let icon: Double? }
        return try await (send("POST", "/api/books/\(bookID)/icon", body: png, contentType: "image/png") as Result).icon
    }

    /// Your connected Claudes (onboarding waits for one).
    func agentsConnected() async throws -> Bool {
        let data = try await raw("GET", "/api/agents")
        let json = try JSONSerialization.jsonObject(with: data)
        if let list = json as? [Any] { return !list.isEmpty }
        if let object = json as? [String: Any] {
            return object.values.contains { ($0 as? [Any])?.isEmpty == false }
        }
        return false
    }

    // MARK: People (room panes)

    /// GET /api/books/:id/agents as it came, for RoomAgentsReads to share one read among its views.
    func roomAgentsBody(_ bookID: String) async throws -> Data { try await raw("GET", "/api/books/\(bookID)/agents") }

    func invite(_ bookID: String, email: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/members", json: ["email": email])
    }

    func removeMember(_ bookID: String, email: String) async throws {
        let e = email.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? email
        let _: Ignored = try await send("DELETE", "/api/books/\(bookID)/members/\(e)", json: [:])
    }

    func answerAccess(_ bookID: String, email: String, ok: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/requests", json: ["email": email, "ok": ok])
    }

    /// The company a room can open to, and whether it is open.
    func org(_ bookID: String) async throws -> RoomOrg { try await get("/api/books/\(bookID)/org") }

    func setOrgOpen(_ bookID: String, _ open: Bool) async throws -> RoomOrg {
        try await send("POST", "/api/books/\(bookID)/org", json: ["open": open])
    }

    /// In-room search (room-shell.room-search): words and/or a person, paged by `before`.
    func roomSearch(_ bookID: String, query: String, from: String?, before: Int?) async throws -> RoomSearchResult {
        var items = [URLQueryItem(name: "q", value: query)]
        if let from { items.append(URLQueryItem(name: "from", value: from)) }
        if let before { items.append(URLQueryItem(name: "before", value: String(before))) }
        var components = URLComponents()
        components.queryItems = items
        return try await get("/api/books/\(bookID)/search?\(components.percentEncodedQuery ?? "")")
    }

    /// A file for the room (raw body, `x-filename`); its id rides on the next `msg`.
    func upload(_ bookID: String, data: Data, name: String, type: String) async throws -> Attachment {
        var request = URLRequest(url: origin.appending(path: "/api/books/\(bookID)/files"))
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue(type, forHTTPHeaderField: "content-type")
        request.setValue(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name, forHTTPHeaderField: "x-filename")
        let (body, response) = try await authorized(request, path: request.url?.path ?? "")
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error ?? "HTTP \(http.statusCode)"
            throw APIError(status: http.statusCode, message: message)
        }
        return try JSONDecoder().decode(Attachment.self, from: body)
    }

    /// A reminder is a file, `reminders/<name>.md`; the answer says whether its
    /// schedule parsed. Returns the server's error, if any.
    func uploadReminder(_ bookID: String, name: String, text: String) async throws -> String? {
        var request = URLRequest(url: origin.appending(path: "/api/books/\(bookID)/files"))
        request.httpMethod = "POST"
        request.httpBody = Data(text.utf8)
        request.setValue("text/markdown", forHTTPHeaderField: "content-type")
        request.setValue("reminders/\(name).md".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name, forHTTPHeaderField: "x-filename")
        let (body, response) = try await authorized(request, path: request.url?.path ?? "")
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw APIError(status: http.statusCode, message: (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error ?? "HTTP \(http.statusCode)")
        }
        struct Result: Decodable { struct R: Decodable { let ok: Bool; let error: String? }; let reminder: R? }
        let result = try? JSONDecoder().decode(Result.self, from: body)
        return result?.reminder?.ok == false ? (result?.reminder?.error ?? "invalid reminder") : nil
    }

    static let audioLimit = 25 * 1024 * 1024
    static func validAppFileID(_ id: String) -> Bool {
        id.utf8.count == 16 && id.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    static func appAudioType(_ response: HTTPURLResponse) throws -> String {
        guard (200 ..< 300).contains(response.statusCode),
              let type = response.mimeType?.lowercased(),
              ["audio/mp4", "audio/x-m4a", "audio/m4a", "audio/mpeg", "audio/mp3", "audio/wav", "audio/x-wav", "audio/wave", "audio/aac", "audio/x-aac", "audio/ogg", "audio/webm", "audio/flac", "audio/x-flac"].contains(type) else {
            throw APIError(status: response.statusCode, message: "audio unavailable")
        }
        guard response.expectedContentLength <= Int64(audioLimit) else { throw APIError(status: 413, message: "file over 25 MB") }
        return type
    }

    private final class NoAudioRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// The Location of a redirect, read and not followed (Android ChatApi.redirect), asked as you (Bearer).
    private func redirect(_ url: URL) async throws -> URL? {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        let (_, response) = try await session.data(for: request, delegate: NoAudioRedirect())
        guard let http = response as? HTTPURLResponse, (300 ..< 400).contains(http.statusCode),
              let location = http.value(forHTTPHeaderField: "Location") else { return nil }
        return URL(string: location, relativeTo: url)?.absoluteURL
    }

    /// apps.signin, step 1 (Android ChatApi.connectionSignin): the server answers its connection's sign-in page as a
    /// redirect, read as you; the sheet opens that page.
    func connectionSignin(_ book: String, id: String) async throws -> URL {
        guard let url = try await redirect(origin.appending(path: "/api/books/\(book)/connections/\(id)/signin")) else {
            throw APIError(status: 0, message: "sem redirecionamento")
        }
        return url
    }

    /// The server's OAuth comes back to this, on our origin.
    func isSigninCallback(_ url: URL) -> Bool {
        url.scheme == origin.scheme && url.host == origin.host && url.path == "/api/mcp-oauth/callback"
    }

    /// apps.signin, step 2 (Android finishConnectionSignin): finishing the callback with the Bearer stores your grant.
    /// True when the server took it (it redirects back to the room); false on its error page.
    func finishConnectionSignin(_ callback: URL) async -> Bool {
        guard isSigninCallback(callback) else { return false }
        return ((try? await redirect(callback)) ?? nil) != nil
    }

    func roomAudio(_ room: String, id: String) async throws -> (String, Data) {
        guard Self.validAppFileID(id) else { throw APIError(status: 400, message: "invalid file_id") }
        var request = URLRequest(url: origin.appending(path: "/api/books/\(room)/files/\(id)"), timeoutInterval: 60)
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        let (bytes, response) = try await session.bytes(for: request, delegate: NoAudioRedirect())
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        // session.expiry: a streamed body is not retried, but its 401 still asks the gate.
        if http.statusCode == 401, gated { _ = await SessionGate.shared.rejected() }
        let type = try Self.appAudioType(http)
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.audioLimit else { throw APIError(status: 413, message: "file over 25 MB") }
            data.append(byte)
        }
        return (type, data)
    }

    /// "Renderizado | Código" chosen on a Markdown file (POST /api/books/:id/file-source, web file-viewer/api.ts
    /// reportSourceMode): the room's `file_source_mode` event.
    func reportSourceMode(_ bookID: String, mode: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/file-source", json: ["mode": mode])
    }

    /// A room file's bytes (images, audio, the viewer).
    func file(_ bookID: String, _ fileID: String) async throws -> Data {
        try await raw("GET", "/api/books/\(bookID)/files/\(fileID)")
    }

    // MARK: Apps and MCP connections (apps.*)

    /// This person's current public link for a room app, if any.
    func appShare(_ room: String, _ file: String) async throws -> AppShareLink? {
        struct Result: Decodable { let link: AppShareLink? }
        var query = URLComponents()
        query.queryItems = [URLQueryItem(name: "book", value: room), URLQueryItem(name: "fid", value: file)]
        return try await (get("/api/share?\(query.percentEncodedQuery ?? "")") as Result).link
    }

    func publishAppShare(_ room: String, _ file: String) async throws -> AppShareLink {
        try await send("POST", "/api/share", json: ["book": room, "fid": file])
    }

    func revokeAppShare(_ token: String) async throws {
        guard token.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil else {
            throw APIError(status: 400, message: "invalid public link")
        }
        let _: Ignored = try await send("DELETE", "/api/share/\(token)", body: nil, contentType: nil)
    }

    func connections(_ bookID: String) async throws -> [Connection] {
        struct Result: Decodable { let connections: [Connection] }
        return try await (get("/api/books/\(bookID)/connections") as Result).connections
    }

    /// Returns the new connection and whether it needs its own sign-in first.
    func connect(_ bookID: String, url: String, scope: String, title: String?) async throws -> (Connection?, Bool) {
        var body: [String: Any] = ["url": url, "scope": scope]
        if let title, !title.isEmpty { body["title"] = title }
        let data = try await raw("POST", "/api/books/\(bookID)/connections",
                                 body: JSONSerialization.data(withJSONObject: body), contentType: "application/json")
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let needs = (object?["connection"] as? [String: Any])?["needs_sign_in"] as? Bool ?? false
        let connection = (object?["connection"]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { try? JSONDecoder().decode(Connection.self, from: $0) }
        return (connection, needs)
    }

    func removeConnection(_ bookID: String, _ id: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/books/\(bookID)/connections/\(id)", json: [:])
    }

    func signOutConnection(_ bookID: String, _ id: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/connections/\(id)/signout", json: [:])
    }

    /// An app's UI: its HTML and the tool it belongs to.
    /// The app's page and its tool's inputSchema (the answer's `tool`, web AppFrame appToolInfo), nil when not said.
    func appUI(_ bookID: String, connection: String, tool: String) async throws -> (html: String, inputSchema: Any?) {
        let t = tool.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? tool
        let data = try await raw("GET", "/api/books/\(bookID)/connections/\(connection)/ui?tool=\(t)", body: nil, contentType: nil)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let html = object?["html"] as? String else { throw APIError(status: 500, message: String(localized: "App sem página")) }
        return (html, (object?["tool"] as? [String: Any])?["inputSchema"])
    }

    /// A connection's tool; the answer is the MCP CallToolResult as JSON.
    func callTool(_ bookID: String, connection: String, name: String, arguments: Any) async throws -> Any {
        let data = try await raw("POST", "/api/books/\(bookID)/connections/\(connection)/call",
                                 body: JSONSerialization.data(withJSONObject: ["name": name, "arguments": arguments]),
                                 contentType: "application/json")
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return object?["result"] ?? [:]
    }

    func setAppContext(_ bookID: String, connection: String, tool: String, text: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/connections/\(connection)/context",
                                        json: ["tool": tool, "text": String(text.prefix(4000))])
    }

    // MARK: Agents (agents.*)

    /// The Inbox (decocms/chat src/smartInbox.ts): your own room, made the first time it opens. Each open also asks your
    /// agents for the day's review (at most once a day, only when an agent of yours is on there), as the web's does.
    func smartInbox() async throws -> String {
        struct Result: Decodable { let id: String }
        return try await (send("POST", "/api/smart-inbox", json: [:]) as Result).id
    }

    /// "Seus agents" of the Inbox: your agents in that room (`mine`), with their switch and plan usage, and your computers.
    func inboxAgents(_ bookID: String) async throws -> InboxAgents { try await get("/api/books/\(bookID)/agents") }

    /// "Ligar como @nome": one of your computers' agents joins this room by the name it has (web addAgent).
    func addRoomAgent(_ bookID: String, machine: String, kind: String, name: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/room-agents",
                                        json: ["machine": machine, "kind": kind, "name": name])
    }

    /// One of your computers' agents joins this room (web agents/api.ts addAgent, POST room-agents): the name it got.
    func addAgent(_ bookID: String, machine: String, kind: String) async throws -> String? {
        struct Result: Decodable { let name: String? }
        return try await (send("POST", "/api/books/\(bookID)/room-agents", json: ["machine": machine, "kind": kind]) as Result).name
    }

    func setClaude(_ bookID: String, on: Bool) async throws -> Bool {
        struct Result: Decodable { let claude_on: Bool }
        return try await (send("POST", "/api/books/\(bookID)/claude", json: ["on": on]) as Result).claude_on
    }

    /// One switch of yours: a persona, a machine (`sb_<id>` for a sandbox) or a one-off agent; or all.
    func setDelivery(_ bookID: String, on: Bool, persona: String? = nil, machine: String? = nil, agent: String? = nil, all: Bool = false) async throws {
        var body: [String: Any] = ["on": on]
        if let persona { body["persona"] = persona }
        if let machine { body["machine"] = machine }
        if let agent { body["agent"] = agent }
        if all { body["all"] = true }
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/delivery", json: body)
    }

    func createPersona(machine: String, kind: String, name: String?, book: String) async throws -> String {
        struct Result: Decodable { let id: String }
        var body: [String: Any] = ["machine": machine, "kind": kind, "book": book]
        if let name, !name.isEmpty { body["name"] = name }
        return try await (send("POST", "/api/personas", json: body) as Result).id
    }

    /// navigation.guide: your "deco.chat docs" room, made or updated by the server; `/guide` redirects to it.
    func guideRoom() async throws -> String {
        let request = URLRequest(url: URL(string: "/guide", relativeTo: origin)!)
        let (_, response) = try await authorized(request, path: "/guide")
        guard let path = response.url?.path, let id = path.split(separator: "/").last, path.hasPrefix("/b/") else {
            throw APIError(status: 502, message: "sem sala do guia")
        }
        return String(id)
    }

    /// Every session and app grant of yours (the server takes a native app's Bearer: it sends no Origin).
    func logoutAll() async throws {
        let _: Ignored = try await send("POST", "/auth/logout-all", json: [:])
    }

    func renamePersona(_ id: String, name: String) async throws {
        let _: Ignored = try await send("PATCH", "/api/personas/\(id)", json: ["name": name])
    }

    func deletePersona(_ id: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/personas/\(id)", json: [:])
    }

    /// The newest app release and its notes (home.update-notes: "O que há de novo", opened by Novidades).
    func appRelease() async throws -> AppRelease {
        try await get("/api/tray/latest")
    }

    /// Your connected Claudes, one per grant (agents.connections).
    func grants() async throws -> [Grant] {
        struct Result: Decodable { let agents: [Grant] }
        return try await (get("/api/agents") as Result).agents
    }

    func revoke(_ ids: [String]) async throws {
        let _: Ignored = try await send("POST", "/api/agents/revoke", json: ["ids": ids])
    }

    // MARK: Sandboxes (sandboxes.*)

    func sandboxes(_ bookID: String) async throws -> SandboxList { try await get("/api/books/\(bookID)/sandboxes") }

    func createSandbox(_ bookID: String, name: String?, studio: (org: String, project: String?)? = nil) async throws {
        var body: [String: Any] = [:]
        if let name, !name.isEmpty { body["name"] = name }
        if let studio {
            var s: [String: Any] = ["org": studio.org]
            if let project = studio.project { s["project"] = project }
            body["studio"] = s
        }
        let _: Ignored = try await send("POST", "/api/books/\(bookID)/sandboxes", json: body)
    }

    func sandbox(_ id: String, _ action: String) async throws {
        let _: Ignored = try await send("POST", "/api/sandboxes/\(id)/\(action)", json: [:])
    }

    func deleteSandbox(_ id: String) async throws {
        let _: Ignored = try await send("DELETE", "/api/sandboxes/\(id)", json: [:])
    }

    func terminal(_ id: String) async throws -> (token: String, url: String) {
        struct Result: Decodable { let token: String; let url: String }
        let r: Result = try await send("POST", "/api/sandboxes/\(id)/terminal", json: [:])
        return (r.token, r.url)
    }

    func freestyleConnected() async throws -> Bool {
        struct Result: Decodable { let connected: Bool }
        return try await (get("/api/freestyle") as Result).connected
    }

    func setFreestyleKey(_ key: String?) async throws {
        if let key { let _: Ignored = try await send("POST", "/api/freestyle", json: ["key": key]) }
        else { let _: Ignored = try await send("DELETE", "/api/freestyle", json: [:]) }
    }

    func setClaudeToken(_ token: String?) async throws {
        if let token { let _: Ignored = try await send("POST", "/api/claude-token", json: ["token": token]) }
        else { let _: Ignored = try await send("DELETE", "/api/claude-token", json: [:]) }
    }

    /// A post on X for its card (GET /api/tweets/:id, web link-preview/tweets.ts): nil when X has no visible post; a
    /// rate limit or a network failure throws, so the next view asks again.
    func tweet(_ id: String) async throws -> Tweet? {
        do { return try await get("/api/tweets/\(id)") } catch let error as APIError where error.status != 429 {
            return nil
        }
    }

    func studioProjects(_ org: String) async throws -> [StudioProject] {
        struct Result: Decodable { let projects: [StudioProject] }
        return try await (get("/api/studio/orgs/\(org)/projects") as Result).projects
    }

    // MARK: Transport

    private struct Ignored: Decodable {}
    private struct ErrorBody: Decodable { let error: String }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try await send("GET", path, body: nil, contentType: nil)
    }

    private func send<T: Decodable>(_ method: String, _ path: String, json: [String: Any]) async throws -> T {
        try await send(method, path, body: JSONSerialization.data(withJSONObject: json), contentType: "application/json")
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: Data?, contentType: String?) async throws -> T {
        let data = try await raw(method, path, body: body, contentType: contentType)
        return try JSONDecoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    func raw(_ method: String, _ path: String, body: Data? = nil, contentType: String? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: path, relativeTo: origin)!)
        request.httpMethod = method
        request.httpBody = body
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "content-type") }
        request.setValue("application/json", forHTTPHeaderField: "accept")
        let (data, response) = try await authorized(request, path: path)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            if let body = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                throw APIError(status: http.statusCode, message: body.error)
            }
            throw APIError(status: http.statusCode, message: "HTTP \(http.statusCode)")
        }
        return data
    }

    /// Sends with the person's Bearer. session.expiry (web `watchSignedOut`): a 401 of an `/api/` route asks
    /// SessionGate; when it renewed the token and /api/me still knows the person, the call goes once more.
    private func authorized(_ request: URLRequest, path: String) async throws -> (Data, URLResponse) {
        var request = request
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        let (data, response) = try await session.data(for: request)
        guard gated, SessionGate.gated(path), (response as? HTTPURLResponse)?.statusCode == 401,
              await SessionGate.shared.rejected() else { return (data, response) }
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        return try await session.data(for: request)
    }
}

struct AppShareLink: Decodable, Equatable {
    let url: String
    let token: String

    /// The server only shares files named apps/<name>.html with this exact MIME.
    static func appName(_ filename: String, type: String) -> String? {
        guard type == "text/html",
              let match = filename.wholeMatch(of: /apps\/([A-Za-z0-9_.-]{1,60})\.html/) else { return nil }
        return String(match.1)
    }
}

struct APIError: Error, LocalizedError, Equatable {
    let status: Int
    let message: String
    var errorDescription: String? { message }
    /// The server said why (a JSON `error`), not just the status: a route it doesn't have answers a bare 404.
    var saysWhy: Bool { message != "HTTP \(status)" }
}

struct Login: Decodable, Equatable, Identifiable {
    let method: String
    let last: Double
    let n: Int
    var id: String { method }

    /// The web's labels (web/features/account).
    var label: String {
        switch method {
        case "studio": String(localized: "Conta deco")
        case "email", "code": String(localized: "Código por email")
        case "invite": String(localized: "Link de convite")
        default: method
        }
    }
}

struct RoomAccess: Decodable, Equatable {
    enum State: String, Decodable { case missing, out, ask, asked, invited, member }
    let state: State
    let title: String?
    let inviter: String?
}

struct ProfileSettings: Decodable, Equatable {
    let handle: String
    let `public`: Bool
}

struct AgentInfo: Decodable, Equatable {
    let id: String
    let name: String
    /// The handle of the agent's person.
    let owner: String
    /// `<handle>-<agent>`, and its kind (shared/schemas.ts AgentResult).
    var full: String? = nil
    var kind: String? = nil
}

struct Profile: Decodable, Equatable {
    struct Stats: Decodable, Equatable {
        let tokens: Double
        let messages: Int
        let deploys: Int
        let limits: Int
    }

    struct Day: Decodable, Equatable { let day: String; var tokens: Double = 0 }
    /// `p` = % used, `r` = when it resets (epoch s).
    struct Limit: Decodable, Equatable { var p: Double = 0; var r: Double = 0 }
    /// When a limit hit 100% (`at` epoch ms).
    struct Hit: Decodable, Equatable { let kind: String; var at: Double = 0 }

    let handle: String
    let name: String
    let `public`: Bool
    let `self`: Bool
    let since: Double
    let totals: Stats
    /// The last 30 days, oldest first (tokens per UTC day); the plan's limits now; latest 100% hits.
    var days: [Day]? = nil
    var limits: [String: Limit]? = nil
    var hits: [Hit]? = nil
}

struct InboxPage: Decodable, Equatable {
    let threads: [InboxThread]
    /// The next page's cursor; nil at the end.
    var next: String? = nil
    /// With `room`: every thread for you in that room is in the pages (src/forYou.ts), so the room's local preview
    /// is no longer needed (web room-sidebar/inbox.ts `scopedForYouPreview`).
    var scope_complete: Bool? = nil
}

/// A thread that is for you (shared/schemas.ts InboxThread).
struct InboxThread: Codable, Equatable, Identifiable {
    struct Agent: Codable, Equatable { let via: String? }

    /// The newest line: who and what. `kind` "agent" = an agent wrote it.
    struct Last: Codable, Equatable {
        let id: Int
        let author: String
        var author_name: String? = nil
        var kind: String? = nil
        var name: String? = nil
        var via: String? = nil
        let text: String
    }

    let book_id: String
    let room: String
    let thread: String
    let title: String
    /// Who opened it, and with which agent.
    var creator: String? = nil
    var creator_agent: Agent? = nil
    var last: Last? = nil
    var ts: Double
    /// Your follow's revision (src/forYou.ts `follow_revision`): a dismissal and its undoing (a new mention) each
    /// raise it. Nil: never dismissed.
    var follow_revision: Int? = nil
    /// Your read point in the thread (decocms/chat#1535, src/forYou.ts): new since you read it when `last.id` is past
    /// it (ThreadBold). Nil: not known yet, drawn as read.
    var read_id: Int? = nil
    var id: String { "\(book_id)/\(thread)" }

    /// Your read point as ThreadBold reads it (web shared/state/facts.ts `readId`): a row without one (from before it)
    /// and your own last line (not your agent's) count as read.
    func readID(account: String?) -> Int {
        let lastID = last?.id ?? 0
        guard let read_id, !(last?.author == account && last?.kind == nil) else { return lastID }
        return read_id
    }
}

/// `POST /api/groups` (shared/schemas.ts `GroupResult`).
struct GroupResult: Decodable, Equatable {
    let id: String
    var invited: [String]? = nil
}

struct ArchivedRoom: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
    let archived_at: Double?
    let summary: String?
    /// A DM, or a group conversation (dms.group): archived under "Conversas", not with the rooms.
    var dm = false
    var group = false
    /// The room's icon version (nil = none; absent on older servers): `/api/books/<id>/icon?v=<icon>`.
    var icon: Double? = nil

    var isConversation: Bool { dm || group }

    init(id: String, title: String, archived_at: Double?, summary: String?, dm: Bool = false, group: Bool = false,
         icon: Double? = nil) {
        self.id = id
        self.title = title
        self.archived_at = archived_at
        self.summary = summary
        self.dm = dm
        self.group = group
        self.icon = icon
    }

    enum CodingKeys: String, CodingKey { case id, title, archived_at, summary, dm, group, icon }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil) ?? ""
        archived_at = (try? c.decodeIfPresent(Double.self, forKey: .archived_at)) ?? nil
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? nil
        // A boolean in /api/archived; tolerate SQLite's 0/1 too.
        func flag(_ key: CodingKeys) -> Bool {
            ((try? c.decodeIfPresent(Bool.self, forKey: key)) ?? nil) == true
                || ((try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil) == 1
        }
        dm = flag(.dm)
        group = flag(.group)
        icon = (try? c.decodeIfPresent(Double.self, forKey: .icon)) ?? nil
    }

    /// The archive's two lists, as the web's ArchivedPanel: rooms, then DMs and groups ("Conversas").
    static func split(_ all: [ArchivedRoom]) -> (rooms: [ArchivedRoom], conversations: [ArchivedRoom]) {
        (all.filter { !$0.isConversation }, all.filter(\.isConversation))
    }
}

struct CompanyRooms: Decodable, Equatable {
    struct Room: Decodable, Equatable, Identifiable {
        let id: String
        let title: String
        let icon: Double?
        let people: Int
        let opened_by_name: String?
        let new: Bool?
    }

    let domain: String?
    let rooms: [Room]

    /// The UI tests' company: one room more than the home's notices draw, so "Ver todas (N)" shows.
    static let sample = CompanyRooms(domain: "deco.cx", rooms: [
        .init(id: "org0000002", title: "Financeiro", icon: nil, people: 4, opened_by_name: nil, new: false),
        .init(id: "org0000001", title: "Comercial", icon: nil, people: 12, opened_by_name: "Ana", new: true),
    ])
}

struct StartedRoom: Decodable, Equatable {
    let id: String
    let invited: [String]?
    let unknown: [String]?
}

struct SearchResult: Decodable, Equatable {
    struct Thread: Decodable, Equatable, Identifiable {
        let id: String
        let title: String
        let done: Bool?
        let room_id: String
        let room: String
    }

    struct Hit: Decodable, Equatable, Identifiable {
        let id: Int
        let thread: String
        let topic: String?
        let author: String
        let snippet: String
        let room_id: String
        let room: String
        let ts: Double
    }

    let epics: [Thread]
    let messages: [Hit]
}

struct RoomOrg: Decodable, Equatable {
    let domain: String?
    let org: String?
}

struct RoomSearchResult: Decodable, Equatable {
    struct Hit: Decodable, Equatable, Identifiable {
        let id: Int
        let thread: String
        let topic: String?
        let author: String
        let snippet: String
        let ts: Double
    }

    let messages: [Hit]
    let more: Bool
}

/// An MCP connection in a room (GET /api/books/:id/connections).
struct Connection: Decodable, Equatable, Identifiable {
    struct App: Decodable, Equatable, Identifiable {
        let tool: String
        let title: String?
        let description: String?
        var id: String { tool }
    }

    struct Tool: Decodable, Equatable, Identifiable {
        let name: String
        let description: String?
        var id: String { name }
    }

    let id: String
    let title: String
    let host: String
    let scope: String
    let mine: Bool
    let signed_in: Bool
    let apps: [App]
    let tools: [Tool]
}

/// GET /api/books/:id/agents (shared/schemas.ts AgentsResult).
struct AgentsRoom: Decodable, Equatable {
    struct Machine: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let kind: String
        let online: Bool
        let on: Bool
        var seen_at: Double? = nil
        /// The agent CLIs it has and their versions (nil = an older CLI: Claude only).
        var kinds: [String: String]? = nil
    }

    struct Persona: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let kind: String
        let machine: String
        let machine_name: String?
        let online: Bool
        let on: Bool
        let listening: Bool
    }

    struct Callable: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let email: String
        let source: String
        let kind: String?
        let machine: String?
        let on: Bool
        let listening: Bool
        /// The connection that runs it now, when one does (its card's model and context).
        var process: String? = nil
        var context: FullAgent.Context? = nil
    }

    let claude_on: Bool
    let agents: [FullAgent]
    let machines: [Machine]?
    let personas: [Persona]?
    let callable: [Callable]?
    struct Reading: Decodable, Equatable {
        let id: String
        let process: String?
        let usage: InboxAgents.Usage?
        /// Its card's live lines (shared/schemas.ts RoomAgentRow).
        var name: String? = nil
        var kind: String? = nil
        var machine: String? = nil
        var machine_name: String? = nil
        var on: Bool? = nil
        var listening: Bool? = nil
        var working: Bool? = nil
        /// Its machine's runner opens it (false: a session opened by hand).
        var managed: Bool? = nil
        /// Why the server turned its switch off (shared/agentStage.ts AgentStageReason), and what its terminal showed.
        var off_reason: String? = nil
        var off_detail: String? = nil
        /// Its opening stages (shared/agentStage.ts StageInput); the times are the server's (ms), server_now its clock.
        var online: Bool? = nil
        var bound: Bool? = nil
        var cli_old: Bool? = nil
        var ran: Bool? = nil
        var ended: Bool? = nil
        var down_at: Double? = nil
        var switched_at: Double? = nil
        var runner_at: Double? = nil
        var started_at: Double? = nil
        var server_now: Double? = nil
        /// A runner's agent that is on and failed since it last listened (decocms/chat#1616): how many times the server
        /// opened it again, why its last start failed, and with `missing` its machine's platform.
        var retries: Int? = nil
        var fail_reason: String? = nil
        var fail_detail: String? = nil

        /// What "Seus agents" needs to say its status (AgentStatus.of).
        var statusInput: AgentStatus.Input {
            .init(on: on ?? false, online: online ?? true, listening: listening ?? false, working: working ?? false,
                  managed: managed ?? true, bound: bound ?? false, cli_old: cli_old ?? false, ran: ran ?? false,
                  ended: ended ?? false, down_at: down_at, switched_at: switched_at, runner_at: runner_at,
                  started_at: started_at, server_now: server_now, retries: retries, fail_reason: fail_reason)
        }

        /// Its status at `now` (ms, the app's clock).
        func status(now: Double = Date().timeIntervalSince1970 * 1000) -> AgentStatus.Status {
            AgentStatus.of(statusInput, now: now)
        }
    }
    var mine: [Reading]? = nil
}

/// An agent row with its context and limits (agents.context).
struct FullAgent: Decodable, Equatable, Identifiable {
    struct Context: Decodable, Equatable {
        struct Limit: Decodable, Equatable { let p: Double; let r: Double }
        struct Limits: Decodable, Equatable { let five_hour: Limit?; let seven_day: Limit? }
        var tokens: Double?
        var window: Double?
        var limits: Limits? = nil
        var percent: Int? {
            guard let tokens, let window, window > 0 else { return nil }
            return Int((tokens / window * 100).rounded())
        }
    }

    let email: String
    let who: String
    let repo: String?
    let seen_at: Double?
    let listening: Bool
    let context: Context?
    let id: String?
    let persona: String?
    let machine: String?
    let delivery: Bool?
    let name: String?
    var agent: String? = nil
    var key: String { id ?? "\(email)/\(name ?? who)" }
}

struct Grant: Decodable, Equatable, Identifiable {
    let id: String
    let client: String
    let connected_at: Double
    let used_at: Double?
}

struct SandboxList: Decodable, Equatable {
    struct Sandbox: Decodable, Equatable, Identifiable {
        let id: String
        let name: String?
        let vm_id: String?
        let ready: Bool
        let state: String?
        let error: String?
        let log: String?
        let rate: Double?
        let cost: Double?
        let cost_unknown: Bool?
        let provider: String?
        let title: String?
        var preparing: Bool { !ready || (state != "running" && (state ?? "").hasSuffix("ing")) }
    }

    struct Org: Decodable, Equatable, Identifiable {
        let slug: String
        let name: String
        var id: String { slug }
    }

    let connected: Bool
    let claude: Bool
    let studio: Bool?
    let studio_orgs: [Org]?
    let sandboxes: [Sandbox]
}

struct StudioProject: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
}

/// The roster part of GET /api/books/:id/agents: agent id → picture version (web chat/model.ts agentsByIdOf).
struct AgentRoster: Decodable {
    struct Seat: Decodable {
        let agent_id: String?
        let avatar: Double?
        var email: String? = nil
        var name: String? = nil
        /// "channel" for a channel bot (shared/channelBot.ts CHANNEL_KIND).
        var kind: String? = nil
        /// The tag that names it, from the server (shared/callable.ts rosterOf, RosterAgent.handle); optional.
        var handle: String? = nil
    }

    /// A channel bot of the @ list: the tag a pick inserts and the name it shows.
    struct Bot: Equatable {
        let email: String
        let name: String
        let handle: String
    }

    /// An agent of the @ list (web composer/model.ts mentionPicks): its full form `@<handle>-<agent>`, and the line
    /// under it ("seu agent nesta sala", or "Ana · claude").
    struct Agent: Equatable {
        let email: String
        let name: String
        let handle: String
        let mine: Bool
        let sandbox: Bool
    }

    let roster: [Seat]?
    let roster_removed: [Seat]?

    /// chat.channel-bots + composer.mentions: every agent of the room by its full form, yours first (web mentionPicks:
    /// no short aliases). Another person's needs its id; the server's tag wins, else `<owner handle>-<name>` (web
    /// agentTagOf). Channel bots are `bots`. One row per tag.
    func agents(me: String?, handles: [String: String]) -> [Agent] {
        let seats = (roster ?? []).filter { $0.kind != "channel" }
        var out: [Agent] = []
        for seat in seats.filter({ $0.email == me }) + seats.filter({ $0.email != me }) {
            guard let email = seat.email, let name = seat.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty
            else { continue }
            let mine = email == me
            if !mine, seat.agent_id == nil { continue }
            let owner = MentionRank.fold(handles[email] ?? String(email.split(separator: "@").first ?? ""))
            let handle = seat.handle ?? MentionRank.fold("\(owner)-\(name)")
            if handle.isEmpty || out.contains(where: { $0.handle == handle }) { continue }
            out.append(Agent(email: email, name: name, handle: handle, mine: mine, sandbox: seat.agent_id == nil))
        }
        return out
    }

    var avatars: [String: Double] {
        var out: [String: Double] = [:]
        for seat in (roster_removed ?? []) + (roster ?? []) {
            if let id = seat.agent_id, let v = seat.avatar, v > 0 { out[id] = v }
        }
        return out
    }

    /// chat.channel-bots: the room's live channel bots for the @ list (web composer/model.ts): the server's tag
    /// (`handle`), else the bot's own @handle made from its name (`fold(name)`). One row per tag.
    var bots: [Bot] {
        var out: [Bot] = []
        for seat in roster ?? [] where seat.kind == "channel" {
            guard let email = seat.email, let name = seat.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty
            else { continue }
            let handle = seat.handle ?? MentionRank.fold(name)
            if handle.isEmpty || out.contains(where: { $0.handle == handle }) { continue }
            out.append(Bot(email: email, name: name, handle: handle))
        }
        return out
    }
}
