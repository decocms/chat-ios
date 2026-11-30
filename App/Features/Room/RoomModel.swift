import Foundation
import Observation

@MainActor
@Observable
final class RoomModel {
    static let main = "main"

    let book: Book
    private(set) var title: String
    private(set) var me: String?
    private(set) var names: [String: String] = [:]
    private(set) var avatars: [String: Double] = [:]
    private(set) var members: [String] = []
    private(set) var online: [String] = []
    private(set) var epics: [Epic] = []
    /// Threads with a line you haven't seen.
    private(set) var unreadThreads: Set<String> = []
    private(set) var loaded = false
    private(set) var connected = true
    /// The thread on screen: "main" or an epic id.
    private(set) var thread = RoomModel.main
    private(set) var loadingOlder = false
    var replyingTo: Message?
    var sendError: String?

    private var byID: [Int: Message] = [:]
    /// Threads with nothing older to fetch (sent whole, or paged to the start).
    private var complete: Set<String> = []
    private var socket: RoomSocket?

    init(book: Book) {
        self.book = book
        title = book.title
    }

    // MARK: Reading

    /// The thread on screen, oldest first.
    var messages: [Message] { messages(in: thread) }

    func messages(in thread: String) -> [Message] {
        byID.values.filter { $0.thread == thread }.sorted { $0.id < $1.id }
    }

    func message(_ id: Int) -> Message? { byID[id] }

    var epic: Epic? { epics.first { $0.id == thread } }
    var threadTitle: String { epic?.title ?? title }
    var hasOlder: Bool { !complete.contains(thread) }

    func displayName(_ email: String) -> String {
        names[email] ?? email.split(separator: "@").first.map(String.init) ?? email
    }

    /// "claude-2 de Gui" for an agent, the person's name otherwise.
    func name(of message: Message) -> String {
        let person = displayName(message.author)
        guard message.isAgent else { return person }
        return "\(message.agentName ?? message.via ?? "agent") de \(person)"
    }

    /// The phone header's subtitle (room-shell.phone-header).
    var presence: String {
        let others = online.filter { $0 != me }.count
        let people = members.count
        if others > 0 { return "\(others + 1) online · \(people) pessoas" }
        return people == 1 ? "só você" : "\(people) pessoas"
    }

    // MARK: Socket

    func start(auth: AuthModel) {
        if HomeModel.usesSampleData {
            apply(.state(.sample))
            return
        }
        guard socket == nil else { return }
        let socket = RoomSocket(origin: auth.origin, path: "/ws/\(book.id)", thread: Self.main, token: auth.accessToken)
        socket.onEvent = { [weak self] in self?.apply($0) }
        socket.onConnected = { [weak self] up in
            guard let self else { return }
            let reconnected = up && !connected
            connected = up
            // After a reconnect the server opens on main again: tell it where we are.
            if reconnected, thread != Self.main { Task { try? await self.socket?.send("thread.open", ["thread": self.thread]) } }
        }
        self.socket = socket
        socket.start()
    }

    func stop() {
        socket?.stop()
        socket = nil
    }

    func apply(_ event: RoomEvent) {
        switch event {
        case let .state(snapshot):
            if let title = snapshot.book?.title, !title.isEmpty { self.title = title }
            me = snapshot.me
            names = snapshot.names ?? names
            avatars = snapshot.avatars ?? avatars
            members = snapshot.members ?? members
            online = snapshot.online ?? online
            epics = snapshot.epics ?? epics
            unreadThreads = Set(snapshot.unread ?? [])
            complete = Set(snapshot.full ?? [])
            // A reconnect's snapshot is the newest page: keep older pages already loaded.
            for message in snapshot.messages { byID[message.id] = message }
            loaded = true
        case let .message(message):
            byID[message.id] = message
            if message.thread != thread, message.author != me, !message.quiet { unreadThreads.insert(message.thread) }
        case let .edited(id, text, deleted):
            byID[id]?.text = deleted ? "" : text
            byID[id]?.deleted = deleted
            byID[id]?.edited = !deleted
        case let .reactions(id, reactions):
            byID[id]?.reactions = reactions
        case let .moved(id, thread):
            byID[id]?.thread = thread
        case let .epics(epics):
            self.epics = epics
        case let .online(online):
            self.online = online
        case let .members(members, names, avatars):
            self.members = members
            self.names.merge(names) { _, new in new }
            self.avatars.merge(avatars) { _, new in new }
        case let .older(thread, messages, more):
            for message in messages { byID[message.id] = message }
            if !more { complete.insert(thread) }
            loadingOlder = false
        case .meChanged, .reply:
            break
        }
    }

    // MARK: Actions

    /// Opens a thread: the server reads it for you, and its newest page comes in
    /// when the room's first frame only had a few of its lines.
    func open(_ thread: String) {
        self.thread = thread
        unreadThreads.remove(thread)
        replyingTo = nil
        guard let socket else { return }
        Task {
            try? await socket.send("thread.open", ["thread": thread])
            if !complete.contains(thread), messages(in: thread).count < 20 {
                try? await socket.send("older", ["thread": thread])
            }
        }
    }

    func loadOlder() {
        guard hasOlder, !loadingOlder, let socket else { return }
        loadingOlder = true
        var params: [String: Any] = ["thread": thread]
        if let first = messages.first?.id { params["before"] = first }
        Task {
            do { try await socket.send("older", params) } catch { loadingOlder = false }
        }
    }

    /// Sends over the socket; the message comes back as a `msg` event like
    /// everyone else's, so nothing is appended here (no duplicates, no lies).
    func send(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard text.count <= 4000 else {
            sendError = "Mensagem longa demais (máx. 4000 caracteres)."
            return false
        }
        let reply = replyingTo?.id
        if HomeModel.usesSampleData {
            let id = (byID.keys.max() ?? 0) + 1
            byID[id] = Message(id: id, thread: thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000,
                               text: text, replyTo: reply)
            replyingTo = nil
            return true
        }
        do {
            guard let socket else { throw SocketError.offline }
            var params: [String: Any] = ["thread": thread, "text": text, "client_id": UUID().uuidString]
            if let reply { params["reply_to"] = reply }
            try await socket.send("msg", params)
            replyingTo = nil
            sendError = nil
            return true
        } catch {
            sendError = error.localizedDescription
            return false
        }
    }

    /// Toggles your reaction; the new map comes back as a `reactions` event.
    func react(_ id: Int, _ emoji: String) {
        if HomeModel.usesSampleData, let me {
            var who = byID[id]?.reactions[emoji] ?? []
            if let index = who.firstIndex(of: me) { who.remove(at: index) } else { who.append(me) }
            byID[id]?.reactions[emoji] = who.isEmpty ? nil : who
            return
        }
        Task { try? await socket?.send("react", ["id": id, "emoji": emoji]) }
    }
}

extension RoomSnapshot {
    static var sample: RoomSnapshot {
        let now = Date().timeIntervalSince1970 * 1000
        return RoomSnapshot(
            me: "gui@deco.cx", title: "deco.chat iOS (Swift)",
            messages: [
                Message(id: 1, author: "gui@deco.cx", ts: now - 90_000_000, text: "Bora fazer o app nativo?"),
                Message(id: 2, author: "gui@deco.cx", ts: now - 600_000, text: "pode começar a implementar o app ios, pls? baseado no chat-ux"),
                Message(id: 3, author: "gui@deco.cx", ts: now - 540_000,
                        text: "Plano: começo pelo épico 1 (Base).\n- login com escopo `person`\n- salas com **não lidas**\n\n```\nmake loop\n```",
                        kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2", reactions: ["👍": ["rafael@deco.cx"]]),
                Message(id: 4, author: "rafael@deco.cx", ts: now - 300_000, text: "faz mais **simétrico** aí", replyTo: 3),
                Message(id: 5, thread: "a5671a52", author: "gui@deco.cx", ts: now - 200_000, text: "funcionou"),
            ],
            names: ["gui@deco.cx": "Gui", "rafael@deco.cx": "Rafael"],
            epics: [
                Epic(id: "a5671a52", title: "Implementar o app iOS", tasks: [
                    Epic.Task(id: "t1", title: "Login", done: true, owner: "gui@deco.cx"),
                    Epic.Task(id: "t2", title: "Salas", done: false, owner: "gui@deco.cx"),
                ], owner: "gui@deco.cx", created: now - 1000),
                Epic(id: "8fc27f3c", title: "Ícone do app", owner: "rafael@deco.cx", status: "done", created: now - 2000),
            ],
            members: ["gui@deco.cx", "rafael@deco.cx"], online: ["gui@deco.cx", "rafael@deco.cx"],
            unread: ["a5671a52"], full: ["main", "a5671a52", "8fc27f3c"]
        )
    }
}
