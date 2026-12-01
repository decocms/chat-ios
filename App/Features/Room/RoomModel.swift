import Foundation
import Observation

@MainActor
@Observable
final class RoomModel {
    nonisolated static let main = "main"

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
    private(set) var pending: [String] = []
    private(set) var invited: [String] = []
    private(set) var requests: [AccessRequest] = []
    private(set) var files: [Attachment] = []
    private(set) var pins: [Pin] = []
    private(set) var decisions: [Decision] = []
    private(set) var reminders: [Reminder] = []
    private(set) var suggestions: [Suggestion] = []
    private(set) var counts: [String: Int] = [:]
    /// Docs by thread ("" = the room's own doc), as last fetched.
    private(set) var docs: [String: String] = [:]
    /// Removed from the room (or never in it): the socket stops and the screen says so.
    private(set) var lost: Bool?
    /// What waits on you in this room, from /api/me (room-sidebar.thread-row).
    var waits: [Me.Wait] = []
    /// The last command error, for a toast.
    var notice: String?
    private(set) var loaded = false
    private(set) var connected = true
    /// The thread on screen: "main" or an epic id.
    private(set) var thread = RoomModel.main
    private(set) var loadingOlder = false
    var replyingTo: Message?
    var sendError: String?
    /// A send the room never answered: it may have landed. Kept with its client
    /// id so sending again can't duplicate it (the room answers a retry with the
    /// first message), and settled when that message shows up.
    var unconfirmed: (text: String, clientID: String, replyTo: Int?)?
    /// One draft per thread (composer.drafts), so switching threads keeps it.
    private var drafts: [String: String] = [:]
    var draft: String {
        get { drafts[thread] ?? "" }
        set { drafts[thread] = newValue }
    }

    private var byID: [Int: Message] = [:]
    /// Threads with nothing older to fetch (sent whole, or paged to the start).
    private var complete: Set<String> = []
    private var socket: RoomSocket?

    init(book: Book, thread: String = RoomModel.main) {
        self.book = book
        title = book.title
        self.thread = thread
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
        return String(localized: "\(message.agentName ?? message.via ?? "agent") de \(person)")
    }

    /// The phone header's subtitle (room-shell.phone-header).
    var presence: String {
        let others = online.filter { $0 != me }.count
        let people = members.count
        if others > 0 { return String(localized: "\(others + 1) online · \(people) pessoas") }
        return people == 1 ? String(localized: "só você") : String(localized: "\(people) pessoas")
    }

    // MARK: Socket

    func start(auth: AuthModel) {
        if HomeModel.usesSampleData {
            let env = ProcessInfo.processInfo.environment
            var snapshot = RoomSnapshot.sample
            // chat-ux has no threads yet, to show how a room starts.
            if book.id == "f94aedb83899" { snapshot.epics = []; snapshot.messages = [] }
            Task {
                if env["DECO_SAMPLE_SLOW"] != nil { try? await Task.sleep(nanoseconds: 2_000_000_000) }
                apply(.state(snapshot))
                if env["DECO_SAMPLE_LOST"] != nil { apply(.accessLost(removed: true)) }
            }
            return
        }
        guard socket == nil else { return }
        // Draw the last state at once; the socket's snapshot replaces it (navigation.room-cache).
        if !loaded, let data = LocalCache.read("room-\(book.id).json"),
           let cached = try? JSONDecoder().decode(RoomSnapshot.self, from: data) {
            apply(.state(cached))
        }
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
        saveCache()
    }

    /// The newest 200 lines and the room's shape, for the next open.
    private func saveCache() {
        guard loaded, !HomeModel.usesSampleData else { return }
        var snapshot = RoomSnapshot(me: me, title: title, messages: Array(byID.values.sorted { $0.id < $1.id }.suffix(200)),
                                    names: names, epics: epics, members: members, online: [], unread: [], full: [])
        snapshot.avatars = avatars
        if let data = try? JSONEncoder().encode(snapshot) { LocalCache.write("room-\(book.id).json", data) }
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
            pending = snapshot.pending ?? pending
            invited = snapshot.invited ?? invited
            requests = snapshot.requests ?? requests
            files = snapshot.files ?? files
            pins = snapshot.pins ?? pins
            decisions = snapshot.decisions ?? decisions
            reminders = snapshot.reminders ?? reminders
            suggestions = snapshot.suggestions ?? suggestions
            counts = snapshot.counts ?? counts
            // A reconnect's snapshot is the newest page: keep older pages already loaded.
            for message in snapshot.messages { byID[message.id] = message }
            loaded = true
        case let .message(message):
            byID[message.id] = message
            if let pending = unconfirmed, message.clientID == pending.clientID {
                unconfirmed = nil
                if draft == pending.text { draft = "" }
            }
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
        case let .members(members, names, avatars, pending, invited, requests):
            // room-shell.access-lost: the member list no longer has you.
            if let me, loaded, !members.isEmpty, !members.contains(me) {
                lost = true
                socket?.stop()
            }
            self.members = members
            self.names.merge(names) { _, new in new }
            self.avatars.merge(avatars) { _, new in new }
            self.pending = pending
            self.invited = invited
            self.requests = requests
        case let .doc(text, epic):
            docs[epic ?? ""] = text
        case let .docStale(epic):
            if docs[epic ?? ""] != nil { Task { try? await socket?.send("doc.get", epic.map { ["epic": $0] } ?? [:]) } }
        case let .files(files):
            self.files = files
        case let .fileAdd(file):
            files.removeAll { $0.id == file.id }
            files.insert(file, at: 0)
        case let .pins(pins):
            self.pins = pins
        case let .decisions(decisions):
            self.decisions = decisions
        case let .reminders(reminders):
            self.reminders = reminders
        case let .suggestions(suggestions):
            self.suggestions = suggestions
        case let .meta(title):
            if let title, !title.isEmpty { self.title = title }
        case let .accessLost(removed):
            lost = removed
            loaded = true
        case let .older(thread, messages, more):
            for message in messages { byID[message.id] = message }
            if !more { complete.insert(thread) }
            loadingOlder = false
        case .meChanged, .reply, .presence:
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

    /// Sends the draft over the socket. The message comes back as a `msg` event
    /// like everyone else's, so nothing is appended here (no duplicates, no lies).
    func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard text.count <= 4000 else {
            sendError = String(localized: "Mensagem longa demais (máx. 4000 caracteres).")
            return
        }
        await post(text, clientID: UUID().uuidString, replyTo: replyingTo?.id)
    }

    /// "Enviar de novo" after no confirmation: the same client id, so the room
    /// answers with the first message if it did land.
    func resend() async {
        guard let pending = unconfirmed else { return }
        await post(pending.text, clientID: pending.clientID, replyTo: pending.replyTo)
    }

    /// "Conferi a sala": the person looked and decides; the draft stays.
    func dismissUnconfirmed() { unconfirmed = nil }

    private func post(_ text: String, clientID: String, replyTo: Int?) async {
        let thread = thread
        if HomeModel.usesSampleData {
            let id = (byID.keys.max() ?? 0) + 1
            byID[id] = Message(id: id, thread: thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000,
                               text: text, replyTo: replyTo)
            drafts[thread] = ""
            replyingTo = nil
            return
        }
        do {
            guard let socket else { throw SocketError.offline }
            var params: [String: Any] = ["thread": thread, "text": text, "client_id": clientID]
            if let replyTo { params["reply_to"] = replyTo }
            sendError = nil
            try await socket.send("msg", params)
            if drafts[thread] == text { drafts[thread] = "" }
            replyingTo = nil
            unconfirmed = nil
        } catch SocketError.unconfirmed {
            // Keep the draft: it may not have landed. Nothing claims either way.
            unconfirmed = (text, clientID, replyTo)
        } catch {
            sendError = error.localizedDescription
        }
    }

    /// Any room command, its refusal shown as a notice. The change itself comes
    /// back as events, like everyone else's.
    func command(_ method: String, _ params: [String: Any]) async {
        guard !HomeModel.usesSampleData else { return }
        do {
            guard let socket else { throw SocketError.offline }
            try await socket.send(method, params)
            notice = nil
        } catch {
            notice = error.localizedDescription
        }
    }

    func fetchDoc(epic: String?) async {
        if HomeModel.usesSampleData {
            let name = epic.flatMap { id in epics.first { $0.id == id }?.title } ?? title
            docs[epic ?? ""] = docs[epic ?? ""] ?? "# \(name)\n\nO que entrega e pra quem.\n\n- [ ] Login\n- [x] Salas"
            return
        }
        await command("doc.get", epic.map { ["epic": $0] } ?? [:])
    }

    func fetchFiles() async { await command("files.get", [:]) }

    /// Thread status (room-sidebar.status, thread-menu): todo, doing, review, done.
    func setStatus(_ epic: String, _ status: String) async {
        if HomeModel.usesSampleData, let i = epics.firstIndex(where: { $0.id == epic }) {
            let e = epics[i]
            epics[i] = Epic(id: e.id, title: e.title, tasks: e.tasks, owner: e.owner, status: status, done: status == "done",
                            created: e.created, fromMsg: e.fromMsg, parent: e.parent)
            return
        }
        await command("epic.status", ["id": epic, "status": status, "via": "menu"])
    }

    /// room-sidebar.reorder: the room's thread order.
    func reorder(_ ids: [String]) async {
        if HomeModel.usesSampleData {
            epics = ids.compactMap { id in epics.first { $0.id == id } } + epics.filter { !ids.contains($0.id) }
            notice = String(localized: "Ordem das threads atualizada")
            return
        }
        await command("epic.order", ["ids": ids])
        if notice == nil { notice = String(localized: "Ordem das threads atualizada") }
    }

    /// Accept (your agent is asked to make it) or dismiss a @vibe suggestion.
    func answer(_ suggestion: Suggestion, accept: Bool) async {
        guard let index = suggestions.firstIndex(of: suggestion) else { return }
        if HomeModel.usesSampleData { suggestions.remove(at: index); return }
        let expected: [String: Any] = ["title": suggestion.title, "tasks": suggestion.tasks, "why": suggestion.why as Any]
        await command("suggestion", ["i": index, "expected": expected.compactMapValues { $0 is NSNull ? nil : $0 }, "accept": accept])
    }

    func unpin(_ pin: Pin) async {
        if HomeModel.usesSampleData { pins.removeAll { $0.id == pin.id }; return }
        await command("pin.del", ["id": pin.id])
    }

    func deleteDecision(_ decision: Decision) async {
        if HomeModel.usesSampleData { decisions.removeAll { $0.id == decision.id }; return }
        await command("decision.del", ["id": decision.id])
    }

    func setReminder(_ reminder: Reminder, on: Bool) async { await command("reminder.enable", ["id": reminder.id, "on": on]) }
    func deleteReminder(_ reminder: Reminder) async {
        if HomeModel.usesSampleData { reminders.removeAll { $0.id == reminder.id }; return }
        await command("reminder.delete", ["id": reminder.id])
    }

    /// Threads as the drawer shows them: parents, each followed by its sub-threads.
    func nested(_ list: [Epic]) -> [(epic: Epic, depth: Int)] {
        let ids = Set(list.map(\.id))
        func children(of id: String?, depth: Int) -> [(Epic, Int)] {
            list.filter { ($0.parent.flatMap { ids.contains($0) ? $0 : nil }) == id }
                .flatMap { [($0, depth)] + children(of: $0.id, depth: depth + 1) }
        }
        return children(of: nil, depth: 0).map { (epic: $0.0, depth: $0.1) }
    }

    func waitCount(thread: String) -> Int { waits.filter { ($0.thread ?? RoomModel.main) == thread }.count }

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
                ], owner: "gui@deco.cx", created: now - 1000, fromMsg: 2),
                Epic(id: "b1b1b1b1", title: "Ícone novo", owner: "gui@deco.cx", created: now - 900, parent: "a5671a52"),
                Epic(id: "8fc27f3c", title: "Ícone do app", owner: "rafael@deco.cx", status: "done", created: now - 2000),
            ],
            members: ["gui@deco.cx", "rafael@deco.cx"], online: ["gui@deco.cx", "rafael@deco.cx"],
            unread: ["a5671a52"], full: ["main", "a5671a52", "8fc27f3c", "b1b1b1b1"],
            pending: ["ana@cliente.com"],
            requests: [AccessRequest(email: "joao@parceiro.com", name: "João", ts: now - 60000)],
            files: [Attachment(id: "f1", name: "briefing.pdf", type: "application/pdf", size: 240_000, author: "rafael@deco.cx", ts: now - 50000)],
            pins: [Pin(id: "p1", kind: "link", ref: "https://chat.decocms.com", title: "deco.chat")],
            decisions: [Decision(id: 1, text: "Repo renomeado deco-ios → chat-ios", who: "Gui", ts: now - 80_000_000)],
            reminders: [Reminder(id: "r1", name: "daily", text: "Status do app", owner: "gui@deco.cx", enabled: true,
                                 every: "dias úteis às 9h", cron: nil, next_at: nil)],
            suggestions: [Suggestion(title: "Push nativo", tasks: ["APNs", "Avisos por sala"], why: "Motivo nº 1 de ter um app")],
            counts: ["a5671a52": 1]
        )
    }
}
