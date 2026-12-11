import Foundation
import Observation

@MainActor
@Observable
final class HomeModel {
    enum State: Equatable {
        case loading
        case ready
        case failed(String)
    }

    /// The home's chips: the list itself, rooms with news, and what waits on you (the Inbox).
    enum Filter: String { case all, unread, waiting }
    /// "Recentes" (newest first) or "Minha ordem" (your rail, with folders).
    enum Order: String { case recent, mine }

    /// The UI tests render from samples: they test the screens, not the server,
    /// and an injected token is not a real one.
    nonisolated static let sampleDataVariable = "DECO_SAMPLE_DATA"
    nonisolated static var usesSampleData: Bool { ProcessInfo.processInfo.environment[sampleDataVariable] != nil }

    let api: ChatAPI
    private(set) var state: State = .loading
    private(set) var me: Me? { didSet { CallHub.shared.me = me?.email } }
    private(set) var inbox: Inbox?
    /// DM contacts with the app open (/ws-me presence).
    private(set) var online: Set<String> = []
    private(set) var searchResult: SearchResult?
    /// The item just resolved, until its 5 s undo window closes (inbox.resolve).
    private(set) var resolving: InboxItem?
    /// Whether one of your Claudes is connected ("Seu agent", user-center.box).
    private(set) var agentConnected: Bool?
    var filter: Filter = .all
    var order = Order(rawValue: UserDefaults.standard.string(forKey: "home.order") ?? "") ?? .recent {
        didSet { UserDefaults.standard.set(order.rawValue, forKey: "home.order") }
    }
    /// Folders you closed, on this device.
    var closedFolders = Set(UserDefaults.standard.stringArray(forKey: "home.closedFolders") ?? []) {
        didSet { UserDefaults.standard.set(Array(closedFolders), forKey: "home.closedFolders") }
    }
    var query = "" { didSet { scheduleSearch() } }
    var error: String?
    /// Why the last "Apagar sala" failed, for the home's alert (nil = nothing to say).
    var deleteError: String?

    private var live: RoomSocket?
    private var reload: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var commit: Task<Void, Never>?

    init(api: ChatAPI) { self.api = api }

    // MARK: What the list shows

    /// Rooms and DMs, newest activity first. Your self-DM only once it has a line.
    var rooms: [Book] {
        (me?.books ?? [])
            .filter { $0.id != me?.dm || $0.lastText?.isEmpty == false }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var unreadCount: Int { rooms.filter { $0.unread != .none }.count }
    private(set) var closingThreads: Set<String> = []

    var waitingCount: Int { inboxItems.count }

    /// The search narrows by title (accents and case ignored, as the web's `fold`).
    var shown: [Book] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return rooms.filter { book in
            (filter != .unread || book.unread != .none)
                && (q.isEmpty || title(book).range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }
    }

    func title(_ book: Book) -> String {
        if book.isDM, book.id == me?.dm { return String(localized: "Você") }
        if book.isGroup, book.title.isEmpty {
            return groupFaces(book).map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
                .joined(separator: ", ")
        }
        return book.isDM ? (book.peerName ?? book.title) : book.title
    }

    /// A group conversation's other people, named and with their photo when your
    /// people list knows them (dms.group's face).
    func groupFaces(_ book: Book) -> [GroupAvatar.Face] {
        let people = Dictionary((me?.people ?? []).map { ($0.email, $0) }, uniquingKeysWith: { a, _ in a })
        return book.others(me: me?.email ?? "").map { email in
            GroupAvatar.Face(email: email, name: people[email]?.name ?? email.split(separator: "@").first.map(String.init) ?? email,
                             photoVersion: people[email]?.avatar)
        }
    }

    /// Everything waiting on you, newest first; the one being resolved is gone already.
    var inboxItems: [InboxItem] {
        guard let inbox else { return (me?.waits ?? []).map(InboxItem.wait).filter { $0.id != resolving?.id } }
        let all = inbox.waits.map(InboxItem.wait) + inbox.mentions.map(InboxItem.mention) + inbox.tasks.map(InboxItem.task)
        return all.filter { $0.id != resolving?.id }.sorted { $0.ts > $1.ts }
    }

    // MARK: Loading

    func load() async {
        if Self.usesSampleData {
            if ProcessInfo.processInfo.environment["DECO_SAMPLE_EMPTY"] != nil, me == nil {
                me = Me(email: "nova@deco.cx", name: nil, books: [])
            }
            me = me ?? .sample
            inbox = inbox ?? .sample
            agentConnected = true
            state = .ready
            return
        }
        if me == nil, let cached = LocalCache.read("me.json"), let decoded = try? JSONDecoder().decode(Me.self, from: cached) {
            me = decoded
            state = .ready
        }
        if me == nil { state = .loading }
        do {
            let (fresh, raw) = try await api.meWithData()
            me = fresh
            LocalCache.write("me.json", raw)
            state = .ready
        } catch is CancellationError {
        } catch {
            // Keep showing the last good list; say so only when there is none.
            if me == nil { state = .failed(error.localizedDescription) }
        }
        if filter == .waiting { await loadInbox() }
        if let connected = try? await api.agentsConnected() { agentConnected = connected }
    }

    /// Your agent asking you something (user-center.agent-ask): waits a / b<msg>.
    var agentAsks: [Me.Wait] { (me?.waits ?? []).filter { $0.ref.hasPrefix("a") || $0.ref.hasPrefix("b") } }

    /// "Aprovar" to a permission ask: a reply to that message, in its thread.
    func approve(_ ask: Me.Wait, auth: AuthModel) async {
        let replyTo = Int(ask.ref.dropFirst())
        await run {
            var params: [String: Any] = ["thread": ask.thread ?? RoomModel.main, "text": String(localized: "Aprovar"),
                                         "client_id": UUID().uuidString]
            if let replyTo { params["reply_to"] = replyTo }
            try await RoomSocket.once(origin: auth.origin, roomID: ask.book_id, token: auth.accessToken, "msg", params)
            try await self.api.resolveWait(ask.book_id, ref: ask.ref)
        }
        if Self.usesSampleData { me?.waits?.removeAll { $0.id == ask.id } }
    }

    func loadInbox() async {
        guard !Self.usesSampleData else { return }
        if let fresh = try? await api.inbox() { inbox = fresh }
    }

    /// The person's channel (/ws-me): `me` means /api/me changed; `presence`
    /// says which DM contacts have the app open. Refetch at most every 300 ms,
    /// and once on every (re)connect, as the desktop does.
    func goLive(auth: AuthModel) {
        guard live == nil, !Self.usesSampleData else { return }
        let socket = RoomSocket(origin: auth.origin, path: "/ws-me", token: auth.accessToken)
        socket.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .meChanged: scheduleLoad()
            case let .alert(book): Chime.ring(for: book)
            case let .ring(book, from, until, name):
                CallHub.shared.ringing(room: book, from: from, name: name, until: until)
            case let .presence(people, all):
                if all { online = [] }
                for (email, on) in people { if on { online.insert(email) } else { online.remove(email) } }
            default: break
            }
        }
        socket.onConnected = { [weak self] up in if up { self?.scheduleLoad() } }
        live = socket
        socket.start()
    }

    private func scheduleLoad() {
        guard reload == nil else { return }
        reload = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            reload = nil
            await load()
        }
    }

    // MARK: Search (navigation.search)

    private func scheduleSearch() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { searchResult = nil; return }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            if Self.usesSampleData { searchResult = .sample(q); return }
            let result = try? await api.search(q)
            if !Task.isCancelled { searchResult = result }
        }
    }

    // MARK: Inbox actions

    /// Takes the item off the list now and resolves it in 5 s unless undone.
    func resolve(_ item: InboxItem) {
        flushResolve()
        resolving = item
        commit = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            await send(item)
        }
    }

    func undoResolve() {
        commit?.cancel()
        commit = nil
        resolving = nil
    }

    /// A second resolve inside the window sends the first one now.
    private func flushResolve() {
        guard let pending = resolving, let commit else { return }
        commit.cancel()
        self.commit = nil
        Task { await send(pending) }
    }

    private func send(_ item: InboxItem) async {
        defer { if resolving?.id == item.id { resolving = nil } }
        guard !Self.usesSampleData else {
            remove(item)
            return
        }
        do {
            try await api.resolveWait(item.bookID, ref: item.ref)
            remove(item)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove(_ item: InboxItem) {
        inbox?.waits.removeAll { InboxItem.wait($0).id == item.id }
        inbox?.mentions.removeAll { InboxItem.mention($0).id == item.id }
        inbox?.tasks.removeAll { InboxItem.task($0).id == item.id }
    }

    /// Answers in the item's own thread, and resolves it with the answer when asked.
    func reply(_ item: InboxItem, text: String, resolve alsoResolve: Bool) async -> Bool {
        do {
            if !Self.usesSampleData { try await api.post(item.bookID, text: text, thread: item.thread) }
            if alsoResolve { resolve(item) }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func markThreadDone(_ item: InboxItem) async {
        guard item.isThreadToClose, closingThreads.insert(item.id).inserted else { return }
        defer { closingThreads.remove(item.id) }
        do {
            if !Self.usesSampleData {
                try await api.markThreadDone(item.bookID, thread: item.thread)
            }
            remove(item)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Aprovar / Reprovar / Concluir a task in review (inbox.task-review).
    func review(_ task: Inbox.Task, status: String, auth: AuthModel) async {
        do {
            if !Self.usesSampleData {
                try await RoomSocket.once(origin: auth.origin, roomID: task.book_id, token: auth.accessToken,
                                          "task.status", ["id": task.task_id, "status": status])
            }
            resolve(.task(task))
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Room menu (navigation.room-menu)

    func run(_ action: @escaping () async throws -> Void) async {
        do {
            if !Self.usesSampleData { try await action() }
            error = nil
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Your rail (navigation.reorder, navigation.folders)

    var railShape: [Rail.Item] { Rail.shape(Rail.entries(me)) }

    /// Draw the new rail at once and save it whole; the server's copy comes back with the reload.
    func saveRail(_ shape: [Rail.Item]) async {
        guard let current = me, shape != railShape else { return }
        me = Rail.applied(current, shape)
        await run { try await self.api.saveRail(Rail.body(shape)) }
    }

    func setFolder(_ id: String, name: String?, tint: String?) async {
        if var current = me {
            current.folders = current.folders?.map { $0.id == id ? Me.Folder(id: id, name: name, tint: tint, position: $0.position) : $0 }
            me = current
        }
        await run { try await self.api.setFolder(id, name: name, tint: tint) }
    }

    func markRead(_ books: [Book]) async {
        for book in books where book.unread != .none { await markRead(book) }
    }

    func markRead(_ book: Book) async {
        if Self.usesSampleData {
            me = me?.replacing(book.id) { $0.withRead() }
            me?.counts?.removeValue(forKey: book.id)
        }
        await run { try await self.api.markRead(book.id) }
    }

    func archive(_ book: Book) async {
        if Self.usesSampleData { me = me?.removing(book.id) }
        await run { try await self.api.setArchived(book.id, true) }
    }

    func leave(_ book: Book) async {
        if Self.usesSampleData { me = me?.removing(book.id) }
        await run { try await self.api.leave(book.id) }
    }

    /// "Apagar sala" (web RoomMenu + rooms/session.ts `remove`): deletes the room for everyone. Once the server says
    /// so, the room leaves the list, its disk cache and its drafts at once, then /api/me is read again. A refusal keeps
    /// the room and says why in a line (`deleteMessage`); a 404 reads /api/me too, since the room may be gone already.
    /// On samples, `DECO_SAMPLE_DELETE_STATUS=<status>` makes the server refuse (the UI tests' error path).
    @discardableResult
    func delete(_ book: Book) async -> Bool {
        do {
            if Self.usesSampleData {
                if let status = ProcessInfo.processInfo.environment["DECO_SAMPLE_DELETE_STATUS"].flatMap(Int.init) {
                    throw APIError(status: status, message: "HTTP \(status)")
                }
            } else {
                try await api.deleteRoom(book.id)
            }
        } catch is CancellationError {
            return false
        } catch {
            deleteError = Self.deleteMessage(error)
            if (error as? APIError)?.status == 404, !Self.usesSampleData { await load() }
            return false
        }
        deleteError = nil
        me = me?.removing(book.id)
        LocalCache.remove("room-\(book.id).json")
        Drafts.save(room: book.id, [:])
        if !Self.usesSampleData { await load() }
        return true
    }

    /// A short line for a refused "Apagar sala", in the server's words (decocms/chat src/rooms.ts deleteRoom). A bare
    /// 404 or 405 is a server without the route yet (before decocms/chat#1147 is deployed): it says so, not "gone".
    nonisolated static func deleteMessage(_ error: Error) -> String {
        guard let error = error as? APIError else { return String(localized: "Não deu pra apagar a sala. Tente de novo.") }
        switch error.status {
        case 403: return String(localized: "Só o dono da sala pode apagar a sala.")
        case 400: return String(localized: "Uma conversa não pode ser apagada, só arquivada.")
        case 404 where error.saysWhy: return String(localized: "Sala não encontrada.")
        case 404, 405: return String(localized: "Este servidor ainda não apaga salas.")
        default: return String(localized: "Não deu pra apagar a sala. Tente de novo.")
        }
    }
}

/// One thing waiting on you (inbox.global): an ask, a mention, a task in review.
enum InboxItem: Identifiable, Equatable {
    case wait(Me.Wait)
    case mention(Inbox.Mention)
    case task(Inbox.Task)

    enum Kind { case ask, review, mention }

    var id: String { "\(bookID):\(ref)" }

    /// The message it's about: a wait or mention ref is a letter and its id (m123, d45); a task has none.
    var messageID: Int? {
        guard ref.first.map({ "mabrd".contains($0) }) == true else { return nil }
        return Int(ref.dropFirst())
    }

    var kind: Kind {
        switch self {
        case let .wait(wait): wait.ref.hasPrefix("t") ? .review : .ask
        case .mention: .mention
        case .task: .review
        }
    }

    var isToDo: Bool {
        switch self {
        case .task: true
        case let .wait(wait): isThreadToClose || (wait.ref.first.map { "tab".contains($0) } ?? false)
        case .mention: false
        }
    }

    var isThreadToClose: Bool {
        if case let .wait(wait) = self {
            return wait.ref.hasPrefix("e") && !thread.isEmpty && thread != RoomModel.main
        }
        return false
    }

    var canResolveAsDone: Bool { isToDo && !isThreadToClose }

    var bookID: String {
        switch self {
        case let .wait(w): w.book_id
        case let .mention(m): m.book_id
        case let .task(t): t.book_id
        }
    }

    var ref: String {
        switch self {
        case let .wait(w): w.ref
        case let .mention(m): m.ref
        case let .task(t): t.ref
        }
    }

    var room: String {
        switch self {
        case let .wait(w): w.room ?? ""
        case let .mention(m): m.room ?? ""
        case let .task(t): t.room ?? ""
        }
    }

    var thread: String {
        switch self {
        case let .wait(w): w.thread ?? RoomModel.main
        case let .mention(m): m.thread ?? RoomModel.main
        case let .task(t): t.epic_id
        }
    }

    var author: String? {
        switch self {
        case let .wait(w): w.author_name ?? w.author
        case let .mention(m): m.author_name ?? m.author
        case .task: nil
        }
    }

    var text: String {
        switch self {
        case let .wait(w): w.text ?? w.topic ?? ""
        case let .mention(m): m.text ?? ""
        case let .task(t): t.title
        }
    }

    var ts: Double {
        switch self {
        case let .wait(w): w.ts
        case let .mention(m): m.ts
        case .task: 0
        }
    }
}

extension Me {
    func replacing(_ id: String, _ change: (Book) -> Book) -> Me {
        var copy = self
        copy.books = books.map { $0.id == id ? change($0) : $0 }
        return copy
    }

    func removing(_ id: String) -> Me {
        var copy = self
        copy.books = books.filter { $0.id != id }
        return copy
    }
}

extension Book {
    /// "Apagar sala" in the room's menu: only its owner sees it, never in a DM or a group (web RoomMenu: those are only
    /// archived, and the server answers 400).
    func deletable(by email: String?) -> Bool {
        guard !isConversation, let owner, !owner.isEmpty else { return false }
        return owner == email
    }

    func withRead() -> Book {
        var copy = self
        copy.readID = max(lastHumanID, lastAgentID)
        return copy
    }
}
