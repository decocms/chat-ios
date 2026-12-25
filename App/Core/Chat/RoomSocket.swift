import Foundation

/// What the room and person sockets push, the part this app applies so far
/// (shared/events.ts, shared/person.ts; notes in decocms/chat-desktop `docs/socket.md`).
enum RoomEvent: Equatable {
    case state(RoomSnapshot)
    case message(Message)
    case edited(id: Int, text: String, deleted: Bool)
    case reactions(id: Int, reactions: [String: [String]])
    case moved(id: Int, thread: String)
    case epics([Epic], roomTasks: [Epic.Task]? = nil)
    /// What changed in the thread list since the last one (Book.broadcastEpics): `changed` replaces those threads,
    /// `order` is the whole list's order; a thread not in it is gone (deleted, or killed).
    case epicsPatch(changed: [Epic], order: [String], roomTasks: [Epic.Task]? = nil)
    case online([String])
    /// Your follows changed (shared/events.ts threadFollow): the threads you dismissed, and one a new mention
    /// brought back as unread.
    case threadFollow(dismissed: [String], unread: String?)
    case members(members: [String], names: [String: String], avatars: [String: Double],
                 pending: [String], invited: [String], requests: [AccessRequest], uids: [String: String]?)
    case doc(text: String, epic: String?)
    case docStale(epic: String?)
    /// An agent opened a doc for you (MCP open_doc, open_canvas): its thread ("main": the room's) and which tab.
    case openDoc(thread: String, canvas: Bool)
    case files([Attachment])
    case fileAdd(Attachment)
    case pins([Pin])
    case decisions([Decision])
    case reminders([Reminder])
    case suggestions([Suggestion])
    case meta(title: String?)
    /// The room refused this socket: removed from it, or never had access.
    case accessLost(removed: Bool)
    case poll(Poll)
    case acks([Ack], merge: Bool)
    case receipts([Receipt])
    case typing(id: Int, mode: String?, note: String?)
    /// chat.typing-indicator: a person started or stopped typing in a thread.
    case typer(by: String, thread: String, start: Bool)
    case delta(id: Int, text: String)
    case closed(id: Int, choices: String)
    case card(id: Int, card: String)
    case history(id: Int, versions: [MessageVersion])
    case docVersions(epic: String?, versions: [DocVersion])
    case docVersion(OldDoc)
    /// The room's MCP connections changed.
    case connections
    case older(thread: String, messages: [Message], more: Bool)
    /// /ws-me: something in /api/me changed.
    case meChanged
    /// /ws-me: the agents of a room of yours changed (`book`, or "*" for all of them): the open one reads them again
    /// (web web/features/home/connection.ts `agents`, personal-channel.ts `onAgents`).
    case agents(book: String)
    /// /ws-me: something in a room you don't have open is for you (the chime). `unread`: the conversation that became
    /// unread for you with it (thread, "main" when absent; src/book.ts pingUnread), nil when the alert doesn't say so.
    case alert(book: String, unread: String?)
    /// /ws-me: which DM contacts have the app open; `all` = the full list.
    case presence([String: Bool], all: Bool)
    /// The answer to a command sent with an id: nil = ok, else the refusal (and its JSON-RPC code, when it had one).
    case reply(id: String, error: String?, code: Int? = nil)
    /// The room's call changed (call.*): who's in it, its thread, a DM ring.
    case call(peers: [CallPeer], thread: String?, ring: CallRing?)
    /// On /ws-me: someone rings you (`from` set) or the ring stopped (`from` nil).
    case ring(book: String, from: String?, until: Double, name: String?)

    /// One JSON-RPC 2.0 text frame → an event, or nil for what the app ignores.
    static func parse(_ data: Data) -> RoomEvent? {
        guard let frame = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let id = frame["id"] as? String, frame["method"] == nil {
            let error = (frame["error"] as? [String: Any])?["message"] as? String
            let code = (frame["error"] as? [String: Any])?["code"] as? Int
            return .reply(id: id, error: frame["error"] == nil ? nil : (error ?? "recusado"), code: code)
        }
        guard let method = frame["method"] as? String else { return nil }
        let params = frame["params"] as? [String: Any] ?? [:]
        func decode<T: Decodable>(_ type: T.Type, _ value: Any?) -> T? {
            guard let value, let json = try? JSONSerialization.data(withJSONObject: value) else { return nil }
            return try? JSONDecoder().decode(type, from: json)
        }
        switch method {
        case "state":
            return decode(RoomSnapshot.self, params).map(RoomEvent.state)
        case "msg":
            return decode(Message.self, params["m"]).map(RoomEvent.message)
        case "msgEdit":
            guard let id = params["id"] as? Int else { return nil }
            return .edited(id: id, text: params["text"] as? String ?? "", deleted: params["deleted"] != nil && !(params["deleted"] is NSNull))
        case "reactions":
            guard let id = params["id"] as? Int else { return nil }
            return .reactions(id: id, reactions: decode([String: [String]].self, params["reactions"]) ?? [:])
        case "moved":
            guard let id = params["id"] as? Int, let thread = params["thread"] as? String else { return nil }
            return .moved(id: id, thread: thread)
        case "epics":
            return decode([Epic].self, params["epics"]).map { .epics($0, roomTasks: decode([Epic.Task].self, params["roomTasks"])) }
        case "epicsPatch":
            guard let order = decode([String].self, params["order"]) else { return nil }
            return .epicsPatch(changed: decode([Epic].self, params["changed"]) ?? [], order: order,
                               roomTasks: decode([Epic.Task].self, params["roomTasks"]))
        case "online":
            return decode([String].self, params["online"]).map(RoomEvent.online)
        case "threadFollow":
            return .threadFollow(dismissed: decode([String].self, params["dismissed"]) ?? [],
                                 unread: params["unread"] as? String)
        case "members":
            return .members(members: decode([String].self, params["members"]) ?? [],
                            names: decode([String: String].self, params["names"]) ?? [:],
                            avatars: decode([String: Double].self, params["avatars"]) ?? [:],
                            pending: decode([String].self, params["pending"]) ?? [],
                            invited: decode([String].self, params["invited"]) ?? [],
                            requests: decode([AccessRequest].self, params["requests"]) ?? [],
                            uids: decode([String: String].self, params["uids"]))
        case "doc":
            let epic = params["epic"] as? String
            if params["stale"] as? Bool == true { return .docStale(epic: epic) }
            return .doc(text: params["text"] as? String ?? "", epic: epic)
        case "openDoc":
            return CanvasPage.openDoc(params).map { .openDoc(thread: $0.thread, canvas: $0.canvas) }
        case "files":
            return decode([Attachment].self, params["files"]).map(RoomEvent.files)
        case "fileAdd":
            return decode(Attachment.self, params["file"]).map(RoomEvent.fileAdd)
        case "pins":
            return decode([Pin].self, params["pins"]).map(RoomEvent.pins)
        case "decisions":
            return decode([Decision].self, params["decisions"]).map(RoomEvent.decisions)
        case "reminders":
            return decode([Reminder].self, params["reminders"]).map(RoomEvent.reminders)
        case "suggestions":
            return decode([Suggestion].self, params["suggestions"]).map(RoomEvent.suggestions)
        case "meta":
            return .meta(title: params["title"] as? String)
        case "poll":
            return decode(Poll.self, params["poll"]).map(RoomEvent.poll)
        case "acks", "ackRows":
            return decode([Ack].self, params["acks"]).map { .acks($0, merge: method == "ackRows") }
        case "receipts":
            return decode([Receipt].self, params["receipts"]).map(RoomEvent.receipts)
        case "typing":
            guard let id = params["id"] as? Int else { return nil }
            return .typing(id: id, mode: params["mode"] as? String, note: params["note"] as? String)
        case "typingStart", "typingEnd":
            guard let by = params["by"] as? String, let thread = params["thread"] as? String else { return nil }
            return .typer(by: by, thread: thread, start: method == "typingStart")
        case "delta":
            guard let id = params["id"] as? Int else { return nil }
            return .delta(id: id, text: params["text"] as? String ?? "")
        case "closed":
            guard let id = params["id"] as? Int, let choices = params["choices"] as? String else { return nil }
            return .closed(id: id, choices: choices)
        case "msgCard":
            guard let id = params["id"] as? Int, let card = params["card"] as? String else { return nil }
            return .card(id: id, card: card)
        case "docVersions":
            return .docVersions(epic: params["epic"] as? String, versions: decode([DocVersion].self, params["versions"]) ?? [])
        case "conns":
            return .connections
        case "docVersion":
            guard let id = params["id"] as? Int else { return nil }
            return .docVersion(OldDoc(id: id, epic: params["epic"] as? String ?? "", text: params["text"] as? String ?? "",
                                      by: params["by"] as? [String] ?? [], msgID: params["msg_id"] as? Int,
                                      ts: (params["ts"] as? NSNumber)?.doubleValue ?? 0))
        case "history":
            guard let id = params["id"] as? Int else { return nil }
            return .history(id: id, versions: decode([MessageVersion].self, params["versions"]) ?? [])
        case "older":
            guard let thread = params["thread"] as? String else { return nil }
            return .older(thread: thread, messages: decode([Message].self, params["messages"]) ?? [],
                          more: params["more"] as? Bool ?? false)
        case "call":
            return .call(peers: decode([CallPeer].self, params["call"]) ?? [], thread: params["thread"] as? String,
                         ring: decode(CallRing.self, params["ring"]))
        case "ring":
            guard let book = params["book"] as? String else { return nil }
            return .ring(book: book, from: params["from"] as? String, until: (params["until"] as? NSNumber)?.doubleValue ?? 0,
                         name: params["name"] as? String)
        case "me":
            return .meChanged
        case "agents":
            guard let book = params["book"] as? String else { return nil }
            return .agents(book: book)
        case "alert":
            guard let book = params["book"] as? String else { return nil }
            let unread = params["unread"] as? Bool == true ? (params["thread"] as? String ?? RoomModel.main) : nil
            return .alert(book: book, unread: unread)
        case "presence":
            let people = (params["people"] as? [[String: Any]] ?? []).reduce(into: [String: Bool]()) { map, row in
                if let email = row["email"] as? String { map[email] = row["online"] as? Bool ?? false }
            }
            return .presence(people, all: params["all"] != nil && !(params["all"] is NSNull))
        default:
            return nil
        }
    }
}

/// One of the person's WebSockets (`/ws/<room>?t=<thread>` or `/ws-me`).
///
/// Reconnects on its own, backing off 1 s doubling to 30 s (each wait jittered ×0.5–1.5) and reset by any
/// frame, as the desktop and the web do; pings every 25 s.
@MainActor
final class RoomSocket {
    private let url: URL
    private let token: () async throws -> String
    private let session = URLSession(configuration: .ephemeral)
    private var task: URLSessionWebSocketTask?
    /// Whether `onConnected(true)` was said for the current connection.
    private var up = false
    private var loop: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<Void, Error>] = [:]
    private var nextID = 0
    private var lastClose = 0

    /// Every event, and `connected(false)` while the socket is down.
    var onEvent: (RoomEvent) -> Void = { _ in }
    var onConnected: (Bool) -> Void = { _ in }
    /// navigation.room-cache: the resume point of the room this socket already has (a reconnect, a copy from the
    /// device), sent on each upgrade (since/at/eh/rev, chat shared/replica/sync.ts `resumeOf`); empty = read it whole.
    var resume: (() -> [(String, String)])?

    /// `path`: `/ws/<room>` (with `thread`) or `/ws-me`.
    /// `call`: the call-only socket (`?call=1`), held while you're in a call, wherever you are in the app.
    init(origin: URL, path: String, thread: String? = nil, call: Bool = false, token: @escaping () async throws -> String) {
        var components = URLComponents(url: origin.appending(path: path), resolvingAgainstBaseURL: false)!
        components.scheme = origin.scheme == "http" ? "ws" : "wss"
        var query: [URLQueryItem] = []
        if let thread { query.append(URLQueryItem(name: "t", value: thread)) }
        if call { query.append(URLQueryItem(name: "call", value: "1")) }
        if !query.isEmpty { components.queryItems = query }
        url = components.url!
        self.token = token
    }

    /// One command on a room the app doesn't have open (an inbox task, a
    /// rename): connect, wait for the room's first frame, send, close.
    static func once(origin: URL, roomID: String, token: @escaping () async throws -> String,
                     _ method: String, _ params: [String: Any]) async throws {
        let socket = RoomSocket(origin: origin, path: "/ws/\(roomID)", token: token)
        defer { socket.stop() }
        var ready: CheckedContinuation<Void, Error>?
        socket.onEvent = { event in
            if case .state = event { ready?.resume(); ready = nil }
        }
        socket.start()
        // The room's first frame, or give up after 8 s.
        try await withCheckedThrowingContinuation { continuation in
            ready = continuation
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                ready?.resume(throwing: SocketError.offline)
                ready = nil
            }
        }
        try await socket.send(method, params)
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in await self?.run() }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failPending("desconectado")
    }

    /// Sends a command and waits for the server's answer (`result` or a refusal).
    /// No answer in `timeout` seconds is `.unconfirmed`: it may or may not have
    /// landed (system.unconfirmed), so the caller must not assume either.
    func send(_ method: String, _ params: [String: Any], timeout: Double = 10) async throws {
        guard let task else { throw SocketError.offline }
        nextID += 1
        let id = "c-\(nextID)"
        let frame: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": Self.stamped(method, params)]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: frame), as: UTF8.self)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            self?.expire(id)
        }
        try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            task.send(.string(text)) { error in
                guard let error else { return }
                Task { @MainActor in self.resolve(id, error: error.localizedDescription) }
            }
        }
    }

    /// Every `msg` this app sends (posts, replies, answers, an app's post) says it came from here: `sent_via`. The
    /// server keeps it only when its author shows where they send from; a server before it ignores the key.
    nonisolated static func stamped(_ method: String, _ params: [String: Any]) -> [String: Any] {
        guard method == "msg" else { return params }
        var params = params
        params["sent_via"] = Message.thisClient
        return params
    }

    private func run() async {
        var backoff: UInt64 = 1
        while !Task.isCancelled {
            do {
                var target = lastClose == 0 ? url : url.appendingQuery("rc", "\(lastClose)")
                for (name, value) in resume?() ?? [] { target = target.appendingQuery(name, value) }
                var request = URLRequest(url: target)
                request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
                let task = session.webSocketTask(with: request)
                self.task = task
                task.resume()
                let ping = Task { [weak task] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 25_000_000_000)
                        task?.sendPing { _ in }
                    }
                }
                defer { ping.cancel() }
                while !Task.isCancelled {
                    let frame = try await task.receive()
                    backoff = 1
                    // Only when it changes: every frame used to say "connected" again, which redrew
                    // the room and, on /ws-me, reloaded /api/me on every presence ping.
                    if !up { up = true; wake = false; onConnected(true) }
                    let data: Data = switch frame {
                    case let .string(text): Data(text.utf8)
                    case let .data(bytes): bytes
                    @unknown default: Data()
                    }
                    // Parsed off the main thread: a room's state is a big JSON.
                    guard let event = await Task.detached(priority: .userInitiated, operation: { RoomEvent.parse(data) }).value else { continue }
                    if case let .reply(id, error, code) = event { resolve(id, error: error, code: code) }
                    onEvent(event)
                }
            } catch {
                // Refused at the door: not a member (403). Retrying can't fix that.
                if let status = (task?.response as? HTTPURLResponse)?.statusCode, status == 403 || status == 404 {
                    onEvent(.accessLost(removed: false))
                    onConnected(true)
                    task = nil
                    return
                }
                lastClose = task?.closeCode.rawValue ?? 1006
                if lastClose == URLSessionWebSocketTask.CloseCode.invalid.rawValue { lastClose = 1006 }
                // session.expiry (web personal socket `onRefused`): an upgrade refused with 401, or a close with
                // SESSION_ENDED (4401, shared/sessionEnd.ts), only asks SessionGate; the next try takes its new token.
                let refusedStatus = (task?.response as? HTTPURLResponse)?.statusCode
                if Self.sessionSuspect(status: refusedStatus, close: lastClose) { _ = await SessionGate.shared.rejected() }
            }
            task = nil
            failPending("desconectado")
            up = false
            onConnected(false)
            guard !Task.isCancelled else { return }
            // The backoff, jittered ×0.5–1.5 as the web's: a deploy closes every socket at once, and they must not all
            // come back in the same second (MeReads.jittered, decocms/chat-desktop#379). Cut short by `retryNow` (the
            // snackbar's "Tentar de novo").
            let until = Date().addingTimeInterval(MeReads.jittered(TimeInterval(backoff)))
            while !Task.isCancelled, !wake, Date() < until { try? await Task.sleep(nanoseconds: 200_000_000) }
            if wake { wake = false; backoff = 1 } else { backoff = min(backoff * 2, 30) }
        }
    }

    private var wake = false

    /// The connection chip's "Tentar de novo" ("Sem conexão · Tentar de novo"): the next try goes now instead of after the backoff.
    func retryNow() {
        guard !up else { return }
        wake = true
    }

    /// web shared/sessionEnd.ts SESSION_ENDED.
    nonisolated static let sessionEndedClose = 4401

    /// A socket that ended in a way that may mean the session is gone: refused at the upgrade with 401, or closed with
    /// 4401. Anything else (a network drop, a deploy) just reconnects.
    nonisolated static func sessionSuspect(status: Int?, close: Int) -> Bool {
        status == 401 || close == sessionEndedClose
    }

    private func resolve(_ id: String, error: String?, code: Int? = nil) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        if let error { continuation.resume(throwing: SocketError.refused(error, code: code)) } else { continuation.resume() }
    }

    private func expire(_ id: String) {
        pending.removeValue(forKey: id)?.resume(throwing: SocketError.unconfirmed)
    }

    private func failPending(_ reason: String) {
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: SocketError.refused(reason)) }
    }
}

enum SocketError: Error, LocalizedError {
    case offline
    /// The room said no: its reason, and the JSON-RPC code when the answer had one.
    case refused(String, code: Int? = nil)
    case unconfirmed

    var errorDescription: String? {
        switch self {
        // The warnings standard: the catalogue's words, never the room's raw reason (that one is for the log). The
        // screens say the action's own failure (ErrorText.say); this is only a last resort.
        case .offline: Snack.text(.connection)
        case .unconfirmed: String(localized: "Ainda sem confirmação")
        case let .refused(reason, _): ErrorText.text(reason: reason, failure: String(localized: "Não deu para concluir a ação."))
        }
    }
}

/// A message delete or edit, or a thread delete, that the room refused (chat#1446): a person deletes only their own
/// messages and their own agents' (stored with their email as author), and edits only their own. `/api/rpc` answers
/// FORBIDDEN (-32001) / NOT_FOUND (-32002); the room socket answers REFUSED with the reason, so both are read.
enum MessageRefusal {
    nonisolated static func text(_ method: String, code: Int?, reason: String) -> String? {
        let forbidden = code == -32001 || ["you can delete only", "only its author", "other people wrote in this thread"]
            .contains { reason.hasPrefix($0) }
        let missing = code == -32002 || reason == "no such message in this room" || reason == "this message was deleted"
        switch method {
        case "msg.delete" where forbidden: return String(localized: "Você só pode apagar suas mensagens.")
        case "msg.edit" where forbidden: return String(localized: "Você só pode editar suas mensagens.")
        case "epic.del" where forbidden: return String(localized: "Essa thread já tem respostas de outros.")
        case "msg.delete" where missing, "msg.edit" where missing: return String(localized: "Essa mensagem não existe mais.")
        default: return nil
        }
    }
}

private extension URL {
    func appendingQuery(_ name: String, _ value: String) -> URL {
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: name, value: value)]
        return components.url!
    }
}
