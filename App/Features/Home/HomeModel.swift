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

    /// The home's chips: the list itself, rooms with news, and the threads that are for you (the Inbox).
    enum Filter: String { case all, unread, waiting }
    /// "Recentes" (newest first) or "Minha ordem" (your rail, with folders).
    enum Order: String { case recent, mine }

    /// The UI tests render from samples: they test the screens, not the server,
    /// and an injected token is not a real one.
    nonisolated static let sampleDataVariable = "DECO_SAMPLE_DATA"
    nonisolated static var usesSampleData: Bool { ProcessInfo.processInfo.environment[sampleDataVariable] != nil }

    let api: ChatAPI
    private(set) var state: State = .loading
    private(set) var me: Me? {
        didSet {
            // What the app hid a moment ago is in no number before /api/me says so (decocms/chat#1509).
            if me != nil, me?.hidden != hiddenHere { me?.hidden = hiddenHere }
            CallHub.shared.me = me?.email
            if let me { AppBadge.set(me.unreadForYou) }
            newestDrawn()
        }
    }
    /// The threads that are for you (inbox.threads), the pages read so far.
    private(set) var threads: [InboxThread] = [] { didSet { newestDrawn() } }
    private(set) var inboxNext: String?
    private(set) var inboxState: State = .loading
    /// Threads you said "Não tenho interesse" to here (web ApplicationInbox `dismissals`), with the thread's
    /// `follow_revision` when you did: gone from Pra você at once, and kept out after the room says yes until a read
    /// brings the thread back with a newer revision (a new mention restores it on the server, web `confirmFollowing`).
    private(set) var dismissals: [String: Int] = [:] { didSet { me?.hidden = hiddenHere } }
    /// Threads marked done from the Inbox's row menu (web inbox.ts `done`): out of Pra você at once, before the next
    /// read has them done too.
    private(set) var markedDone: Set<String> = [] { didSet { me?.hidden = hiddenHere } }
    /// The threads dismissed or marked done here ("room/thread"): `Me.hidden`.
    private var hiddenHere: Set<String> { markedDone.union(dismissals.keys) }
    /// Counts the reads of the first page: a page asked for before the last one is dropped.
    private var inboxRead = 0
    private var readingMore = false
    /// DM contacts with the app open (/ws-me presence).
    private(set) var online: Set<String> = []
    private(set) var searchResult: SearchResult?
    /// Whether one of your Claudes is connected ("Seu agent", user-center.box).
    private(set) var agentConnected: Bool?
    /// Rooms open to your company that you did not join (/api/org/rooms), new first: the home's notices draw the first
    /// ones as cards, and "Salas da empresa · Ver todas (N)" opens the rest (web HomePanel `companyCards`).
    private(set) var companyRooms: [CompanyRooms.Room] = []
    var filter: Filter = .all
    /// The tab bar's two lists (web `chatListOf`, decocms/chat#1489): Conversas (your rooms) or DMs (your DMs and groups).
    enum Kind { case rooms, dms }
    var kind: Kind = .rooms
    /// A folder's chip: only that folder's rooms.
    var folder: String?
    var order = Order(rawValue: UserDefaults.standard.string(forKey: "home.order") ?? "") ?? .recent {
        didSet { UserDefaults.standard.set(order.rawValue, forKey: "home.order") }
    }
    /// Folders you closed, on this device.
    var closedFolders = Set(UserDefaults.standard.stringArray(forKey: "home.closedFolders") ?? []) {
        didSet { UserDefaults.standard.set(Array(closedFolders), forKey: "home.closedFolders") }
    }
    /// The Favoritos folder open or closed, kept on the device (web PinnedRooms.svelte: open by default).
    var favoritesOpen = UserDefaults.standard.object(forKey: "home.favoritesOpen") as? Bool ?? true {
        didSet { UserDefaults.standard.set(favoritesOpen, forKey: "home.favoritesOpen") }
    }
    var query = "" { didSet { scheduleSearch() } }
    /// The last `run` that failed, in the one translator's words ("Não deu para <ação>."), for a sheet to show under
    /// its button (HomeSheets).
    var error: String?
    /// A failed action whose card or row is still on screen, by its accessibility id: the card says so under it
    /// (FailureLine), with "Tentar de novo" (`retries`). The warnings standard: next to the origin.
    private(set) var failures: [String: String] = [:]
    @ObservationIgnored private(set) var retries: [String: () -> Void] = [:]
    /// The home's snackbar (Snack.swift): a failure with no place on screen (a menu or a dialog that closed, a screen
    /// that never opened). One at a time, the newest replaces the one on screen.
    private(set) var snack: Snack?
    @ObservationIgnored private var snackTimer: Task<Void, Never>?
    /// A room menu's ask from a room's top bar (room-shell.title-menu): the home presents its sheet or confirmation.
    var menuAsk: RoomMenuAsk?
    /// A short notice of the home (NoticePill), such as "Pedido enviado ao seu agent"; it goes by itself.
    private(set) var notice: String?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    private var live: RoomSocket?
    private var reload: Task<Void, Never>?
    /// The poked /api/me read's timer (MeReads): when it is due, and when the last read started.
    private var meReadTimer: Task<Void, Never>?
    private var meDue: Date?
    private var meReadAt: Date?
    /// The person's socket connected once: the next connect is a reconnect (MeReads.connectDue).
    private var meConnected = false
    private var searchTask: Task<Void, Never>?

    init(api: ChatAPI) { self.api = api }

    /// The newest time drawn, so a send sorts above every row (SentActivity.newestDrawn).
    private func newestDrawn() {
        SentActivity.shared.newestDrawn = max((me?.books ?? []).map(\.updatedAt).max() ?? 0, threads.map(\.ts).max() ?? 0)
    }

    // MARK: What the list shows

    /// Rooms and DMs, newest activity first. Your self-DM only once it has a line. A room you just sent in is at least
    /// as new as that send (SentActivity, web personal.ts `sent`).
    var rooms: [Book] {
        SentActivity.shared.drawn(me?.books ?? [])
            .filter { $0.id != me?.dm || $0.lastText?.isEmpty == false }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Conversas: your rooms. DMs, groups and chat's channel are the DMs tab; your Inbox is the bar's Inbox, in neither.
    var roomsOnly: [Book] { rooms.filter { !$0.isConversation && !SmartInbox.isID($0.id) } }

    /// DMs: your DMs and groups (and chat's old channel, web `isConversationRoom`), newest first, as `rooms`: unread
    /// plays no part in the order, only in the bold (web `conversationOrder`, decocms/chat#1523, "igual WhatsApp").
    var conversations: [Book] { rooms.filter { $0.isConversation && !SmartInbox.isID($0.id) } }

    /// Pra você's rows (web followedThreadRows + ThreadInbox): the threads for you, the newest first, a red number or
    /// not (web `conversationOrder`, decocms/chat#1556, df22340d msg 4594: unread first is the sort button's). A thread
    /// you just sent in is the newest at once (SentActivity, web threadInbox.ts `activity`).
    var forYouRows: [InboxThread] {
        let sorted = SentActivity.shared.drawn(threads).filter { dismissals[$0.id] == nil && !markedDone.contains($0.id) }
        return heldOrder.map { Self.hold(sorted, $0) } ?? sorted
    }

    /// The order Pra você drew last, kept while its page is on its way (web ThreadInbox `holding`, decocms/chat#1516):
    /// /api/me comes first and would move a row by the page's old time, then the page would move it again. The list
    /// moves once, when the page comes. A read here (`readNow`) moves its row at once.
    private var heldOrder: [String: Int]?

    private func holdOrder() {
        guard heldOrder == nil else { return }
        heldOrder = Dictionary(forYouRows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The rows drawn last (`held`, id → place) keep their order among themselves; a row not drawn goes to its sorted
    /// place (web ThreadInbox `lines`).
    nonisolated static func hold(_ sorted: [InboxThread], _ held: [String: Int]) -> [InboxThread] {
        var kept = sorted.filter { held[$0.id] != nil }.sorted { held[$0.id]! < held[$1.id]! }.makeIterator()
        return sorted.map { held[$0.id] != nil ? kept.next()! : $0 }
    }

    /// web threadInbox.ts `threadFacts` (decocms/chat#1564): a Pra você row for the Threads tab's pills: unread when
    /// bold or with a red number, waiting on you when it asks you something, open (Pra você lists open threads only).
    func threadFacts(_ item: InboxThread) -> ListRowFacts {
        let red = me?.unreadCounts(in: item.book_id)[item.thread] ?? 0
        return ListRowFacts(at: item.ts, unread: isBold(item, red: red) || red > 0,
                            waitsOnYou: InboxRequest.best(for: item, in: me?.waits ?? []) != nil, open: true)
    }

    /// The Threads tab's rows through its pill (web HomePanel `filter={inboxFilter(threadsPill)}`), in Pra você's order.
    func forYouRows(_ pill: InboxPill) -> [InboxThread] {
        let filter = ListPills.inboxFilter(pill)
        return filter == .all ? forYouRows : forYouRows.filter { ListPills.shows(filter, threadFacts($0)) }
    }

    /// The numbers of the Threads tab's Não lidas and Esperando você (web threadInbox.ts `inboxCounts(threadRows, [])`).
    var forYouCounts: (unread: Int, waiting: Int) { ListPills.counts(forYouRows, facts: threadFacts) }

    /// The "Não lidas" chip's number in Conversas: the rooms it lists. The bar's numbers are `Me.tabCounts`.
    var unreadCount: Int { roomsOnly.filter { $0.unread != .none }.count }

    /// The "Não lidas" chip's number in DMs: the DMs and groups it lists.
    var unreadConversations: Int { conversations.filter { $0.unread != .none }.count }

    /// The bar's numbers: one count for every tab (decocms/chat#1503).
    var tabCounts: Me.TabCounts { me?.tabCounts ?? Me.TabCounts() }

    /// The search narrows by title (accents and case ignored, as the web's `fold`).
    var shown: [Book] {
        let q = query.trimmingCharacters(in: .whitespaces)
        // A pasted link is the search's one row (pastedLink): its text narrows nothing.
        if pastedLink != nil { return [] }
        return (kind == .dms ? conversations : roomsOnly).filter { book in
            (filter != .unread || book.unread != .none)
                && (folder == nil || book.railFolder == folder)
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

    // MARK: Loading

    func load() async {
        if Self.usesSampleData {
            if ProcessInfo.processInfo.environment["DECO_SAMPLE_EMPTY"] != nil, me == nil {
                me = Me(email: "nova@deco.cx", name: nil, books: [])
            }
            me = me ?? .sample
            if inboxState == .loading { await loadInbox() }
            agentConnected = true
            companyRooms = Self.newFirst(CompanyRooms.sample.rooms)
            state = .ready
            return
        }
        if me == nil { drawCopy() }
        if me == nil { state = .loading }
        let armed = singleAlert?.armed == true
        do {
            meReadAt = Date()
            let (fresh, raw) = try await api.meWithData()
            // web personal.ts: a read that a "me" poke brought after the alert and that counts it confirms the alert,
            // so the backstop does not read again; any other read drops the guess (an unrelated poke can remove it).
            if let alert = singleAlert, armed, fresh.counts?[alert.room]?[alert.thread] == 1 {
                singleAlert?.confirmed = true
            } else {
                singleAlert = nil
            }
            // Pra você reads its page right after (below): it keeps its order until the page comes.
            if filter == .waiting { holdOrder() }
            if meFromCopy, fresh.email.lowercased() != copy?.account {
                // Another account than the saved one's: its copy and its threads go (web resetIdentity).
                LocalCache.remove(Copy.file)
                copy = nil
                threads = []
                inboxNext = nil
                inboxState = .loading
            }
            me = fresh
            meFromCopy = false
            saveCopy(me: raw)
            state = .ready
        } catch is CancellationError {
        } catch {
            // Keep showing the last good list; say so only when there is none.
            if me == nil { state = .failed(ErrorText.say(error, String(localized: "Não deu para carregar suas salas."), context: "me")) }
        }
        if filter == .waiting { await loadInbox() } else { heldOrder = nil }
        if let connected = try? await api.agentsConnected() { agentConnected = connected }
        // Only a company email has company rooms (no domain: none to offer).
        if let company = try? await api.companyRooms() { companyRooms = company.domain == nil ? [] : Self.newFirst(company.rooms) }
    }

    // MARK: The account's copy on the device (AccountCopy, web state/accountCache.ts)

    typealias Copy = AccountCopy<InboxThread>
    /// What is saved now: the last /api/me bytes and Inbox threads the server sent.
    private var copy: Copy?
    /// `me` is the saved copy, not an /api/me answer yet (web personal `fromCopy`): its read points are older than the
    /// room's, so the unread line takes none from it (HomeView's `readPoint`).
    private(set) var meFromCopy = false

    /// Cold start: the saved /api/me and Inbox threads draw at once, with no loading state. Pra você keeps this order
    /// until its page comes (`holdOrder`).
    private func drawCopy() {
        LocalCache.remove("me.json")  // the copy before decocms/chat#1538: no account, version or age
        guard let saved = Copy.read(), let decoded = try? JSONDecoder().decode(Me.self, from: saved.me) else { return }
        copy = saved
        me = decoded
        meFromCopy = true
        state = .ready
        if let inbox = saved.inbox {
            threads = inbox
            inboxState = .ready
        }
    }

    /// Saves the server's copies: /api/me as it came (`me`) and the Inbox's threads as its pages listed them (`inbox`).
    private func saveCopy(me raw: Data? = nil, inbox: [InboxThread]? = nil) {
        guard let raw = raw ?? copy?.me, let account = me?.email else { return }
        let next = Copy(account: account, me: raw, inbox: inbox ?? copy?.inbox, now: Date().timeIntervalSince1970 * 1000)
        copy = next
        next.write()
    }

    nonisolated static func newFirst(_ rooms: [CompanyRooms.Room]) -> [CompanyRooms.Room] {
        rooms.enumerated().sorted { a, b in
            (a.element.new == true) != (b.element.new == true) ? a.element.new == true : a.offset < b.offset
        }.map(\.element)
    }

    /// Your Inbox room, once opened (POST /api/smart-inbox).
    private(set) var inboxID: String?

    /// Opens your Inbox (decocms/chat src/smartInbox.ts): its room, made on the first open. Every open also asks your
    /// agents for the day's review, at most once a day and only when one of yours is on there (the server decides).
    func openInbox() async throws -> String {
        let id: String
        if Self.usesSampleData { id = SmartInbox.sampleID } else { id = try await api.smartInbox() }
        inboxID = id
        return id
    }

    /// The Inbox is in no list of rooms: its row is made here, so the room opens without asking for access.
    func inboxBook(_ id: String) -> Book { Book(id: id, title: String(localized: "Inbox"), updatedAt: 0) }

    /// "Não tenho interesse" on a Pra você row (web ThreadMenu.svelte, ApplicationInbox.dismiss): the room's
    /// `thread.dismiss`, with what you saw there (`seenID`, web `inboxDismissSeenId`). The row goes at once; if the room
    /// says no it comes back, with why.
    func dismiss(_ item: InboxThread, seenID: Int, auth: AuthModel) async {
        guard dismissals[item.id] == nil else { return }
        dismissals[item.id] = item.follow_revision ?? 0
        do {
            if !Self.usesSampleData {
                let clientID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                try await RoomSocket.once(origin: auth.origin, roomID: item.book_id, token: auth.accessToken,
                                          "thread.dismiss", ["id": item.thread, "client_id": clientID, "seen_id": seenID])
            }
            await load()
        } catch {
            dismissals[item.id] = nil
            // The row's menu has closed: the snackbar.
            if case let SocketError.refused(reason, _) = error, reason == "thread changed" {
                warn(.refused(String(localized: "A thread tem mensagens novas.")))
            } else {
                warn(error, String(localized: "Não deu para dispensar as notificações."), context: "thread.dismiss") { [weak self] in
                    Task { await self?.dismiss(item, seenID: seenID, auth: auth) }
                }
            }
        }
    }

    /// "Marcar como feita" on a Pra você row (inbox.row-menu, web InboxNav.svelte `markDone`): done in its room, then
    /// out of the list; a refusal keeps the row and says so.
    func markDone(_ item: InboxThread) async {
        do {
            if !Self.usesSampleData { try await api.threadDone(item.book_id, item.thread) }
        } catch is CancellationError {
            return
        } catch {
            // The row's menu has closed: the snackbar.
            warn(error, String(localized: "Não deu para marcar como feita."), context: "thread.done") { [weak self] in
                Task { await self?.markDone(item) }
            }
            return
        }
        markedDone.insert(item.id)
        await load()
    }

    /// The web's page (INBOX_PAGE) and the server's most.
    private static let pageSize = 10, pageMax = 50

    /// The first page, as long as what the list already shows.
    func loadInbox() async {
        inboxRead += 1
        let read = inboxRead
        holdOrder()
        // The page came, failed or was dropped: the list sorts once (a later read keeps holding).
        defer { if read == inboxRead { heldOrder = nil } }
        do {
            let page = try await inboxPage(limit: min(Self.pageMax, max(Self.pageSize, threads.count)), cursor: nil)
            guard read == inboxRead else { return }
            threads = InboxThread.joined([], page.threads)
            following(page.threads)
            inboxNext = page.next
            inboxState = .ready
            saveCopy(inbox: threads)
        } catch is CancellationError {
        } catch {
            // Keep showing the last good list; say so only when there is none.
            if read == inboxRead, threads.isEmpty { inboxState = .failed(Self.inboxFailure(error)) }
        }
    }

    func loadMoreInbox() async {
        guard let cursor = inboxNext, !readingMore else { return }
        readingMore = true
        defer { readingMore = false }
        let read = inboxRead
        do {
            let page = try await inboxPage(limit: Self.pageSize, cursor: cursor)
            guard read == inboxRead else { return }
            threads = InboxThread.joined(threads, page.threads)
            following(page.threads)
            inboxNext = page.next
            saveCopy(inbox: threads)
        } catch is CancellationError {
        } catch {
            // Only Inbox-room threads so far: show the first-page retry instead of a spinner with no rows.
            guard !Task.isCancelled, read == inboxRead, threads.isEmpty else { return }
            inboxNext = nil
            inboxState = .failed(Self.inboxFailure(error))
        }
    }

    /// A thread you dismissed here that a read lists again with a newer `follow_revision` was brought back (someone
    /// mentioned you again; the server restores it, src/book.ts): it shows again (web ApplicationInbox
    /// `confirmFollowing`). The server lists only the threads you follow, so the same revision is the dismissal not
    /// yet synced, and stays hidden.
    private func following(_ rows: [InboxThread]) {
        for row in rows {
            if let at = dismissals[row.id], (row.follow_revision ?? 0) > at { dismissals[row.id] = nil }
        }
    }

    private func inboxPage(limit: Int, cursor: String?) async throws -> InboxPage {
        Self.usesSampleData ? .sample(limit: limit, cursor: cursor, empty: me?.books.isEmpty == true)
            : try await api.inboxThreads(limit: limit, cursor: cursor)
    }

    /// The person's channel (/ws-me): `me` means /api/me changed; `presence`
    /// says which DM contacts have the app open. A burst of pokes is one read, never sooner than 1.5 s after the last
    /// read started; the first connect reads, a reconnect reads after a random 0–10 s (MeReads, decocms/chat#1562,
    /// chat-desktop#379).
    func goLive(auth: AuthModel) {
        if Self.usesSampleData { sampleTraffic(); return }
        guard live == nil else { return }
        let socket = RoomSocket(origin: auth.origin, path: "/ws-me", token: auth.accessToken)
        socket.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .meChanged:
                // web personal.ts `invalidated` / `observe`: a poke after the alert arms the next read to confirm it;
                // one more poke after a confirmation brings the backstop back.
                if singleAlert?.confirmed == true { singleAlert = nil } else { singleAlert?.armed = true }
                scheduleLoad(MeReads.pokeDue(now: Date(), due: meDue, last: meReadAt))
            case let .alert(book, unread):
                // The red number and the chime come from the same notice (web personal-channel.ts onAlert).
                guard book != Chime.openRoom else { break }
                if let unread { alerted(room: book, thread: unread) }
                Chime.ring(for: book)
            case let .agents(book):
                // web personal-channel.ts `onAgents`: the open room reads its agents again, 600 ms after the last one.
                RoomAgentsReads.notice(book: book)
            case let .ring(book, from, until, name):
                CallHub.shared.ringing(room: book, from: from, name: name, until: until)
            case let .presence(people, all):
                if all { online = [] }
                for (email, on) in people { if on { online.insert(email) } else { online.remove(email) } }
            default: break
            }
        }
        socket.onConnected = { [weak self] up in
            guard let self, up else { return }
            // Pokes may have been missed while it was down. A reconnect (not the first connect) waits a random 0–10 s,
            // so the apps a deploy disconnected do not all read /api/me in the same second.
            let reconnect = meConnected
            meConnected = true
            // The network is back: pictures that failed meanwhile ask again (a 403 or 404 stays).
            if reconnect { RemoteImages.shared.retryFailed() }
            scheduleLoad(MeReads.connectDue(now: Date(), due: meDue, last: meReadAt, reconnect: reconnect))
        }
        live = socket
        socket.start()
    }

    /// A home that never sits still, for the UI tests (DECO_SAMPLE_BUSY, as in RoomModel): Rafael comes and goes, and
    /// the iOS room gets a new line each time.
    private func sampleTraffic() {
        guard let seconds = ProcessInfo.processInfo.environment["DECO_SAMPLE_BUSY"].flatMap(Double.init), reload == nil else { return }
        reload = Task {
            for tick in 1 ... Int(600 / seconds) {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                online = tick % 2 == 0 ? ["rafael@deco.cx"] : []
                me = me?.replacing("5eb8262ac56f") { var book = $0; book.lastText = "linha \(tick)"; return book }
            }
        }
    }

    /// The conversation (room, thread) is read now (web root-room/session.ts `readNow`, decocms/chat#1504): opening a
    /// room at it, or picking it in the open room, reads it on the server, so its number goes at once, before /api/me
    /// says so. Back to the list draws it read in its place on the first frame: no re-sort when /api/me comes back.
    func readNow(room: String, thread: String) {
        guard !thread.hasPrefix("pre:") else { return }  // a suggestion is no thread
        SentActivity.shared.readLocally()
        // decocms/chat#1535: plain at once in Pra você too, until the page's read_id reaches it (web intents.ts `read`).
        if let last = threads.first(where: { $0.book_id == room && $0.thread == thread })?.last?.id {
            readUpTo["\(room)/\(thread)"] = max(readUpTo["\(room)/\(thread)"] ?? 0, last)
        }
        guard let current = me else { return }
        let next = current.readingNow(room: room, thread: thread)
        if next != current { me = next }
    }

    /// The threads read here ("room/thread" → the last id read), over the page's `read_id` until it catches up.
    private var readUpTo: [String: Int] = [:]

    /// The rooms read here, over /api/me's `read_id` until it catches up (ReadPoints, decocms/chat#1537).
    @ObservationIgnored private var roomReads = ReadPoints()

    /// Your read point in a room (ReadPoints): where its unread line goes when it opens. `server`: its row's
    /// `read_id` from /api/me (nil: the account does not know the room yet).
    func readPoint(room: String, server: Int?) -> Int? { roomReads.point(room: room, server: server) }

    /// You read the room here up to `id` (the room's view as it closes).
    func read(room: String, upTo id: Int) { roomReads.read(room: room, upTo: id) }

    /// A Pra você row's bold (ThreadBold, the one rule of every list of threads, decocms/chat#1535).
    func isBold(_ item: InboxThread, red: Int) -> Bool {
        ThreadBold.bold(red: red, lastID: item.last?.id ?? 0,
                        readID: max(item.readID(account: me?.email), readUpTo[item.id] ?? 0),
                        dismissed: dismissals[item.id] != nil)
    }

    /// web personal.ts `alerted`: the backstop read when no "me" poke brings /api/me after an alert.
    nonisolated static let confirmMS: Double = 10000
    private var alertBackstop: Task<Void, Never>?
    /// The one conversation an alert drew while its backstop waits (web personal.ts `singleAlert`): `armed` once a "me"
    /// poke came after it, `confirmed` once that poke's read counted it. A second alert drops it. `readRevision`: the
    /// local reads when it came (SentActivity.readRevision); a local read since then drops the confirmation.
    private var singleAlert: (room: String, thread: String, readRevision: Int, armed: Bool, confirmed: Bool)?

    /// An alert said (room, thread) is unread for you now (web personal.ts `alerted`): it goes to the top of the DM
    /// list and Pra você at once (SentActivity, the same 30 s as a send) and its red number shows with the chime, not
    /// after the "me" poke and /api/me. The next /api/me read replaces it (the server writes the unread row before the
    /// poke); without a poke, a read after CONFIRM_MS does, unless a poke's read already counted this one alert and you
    /// read nothing here since. A server without `counts` gets no number until it reads.
    func alerted(room: String, thread: String) {
        SentActivity.shared.sent(room: room, thread: thread)
        singleAlert = nil
        guard var current = me, var counts = current.counts, counts[room]?[thread] == nil else { return }
        counts[room, default: [:]][thread] = 1
        current.counts = counts
        me = current
        guard alertBackstop == nil else { return }
        singleAlert = (room, thread, SentActivity.shared.readRevision, false, false)
        alertBackstop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.confirmMS * 1_000_000))
            guard let self, !Task.isCancelled else { return }
            alertBackstop = nil
            // A "me" poke's read already counted it (web: `confirmed`): no extra /api/me read. Unless you read
            // something here since the alert (web: `singleAlert.readRevision === overlay.readRevision()`): a local read
            // can lose its poke, so the backstop reads again.
            let confirmed = singleAlert.map { $0.confirmed && $0.readRevision == SentActivity.shared.readRevision } ?? false
            singleAlert = nil
            if confirmed { return }
            // Its read, but not sooner than 1.5 s after the last one started (MeReads.alertDue).
            scheduleLoad(MeReads.alertDue(now: Date(), due: meDue, last: meReadAt))
        }
    }

    /// The poked /api/me read, at `due` (MeReads): one timer, moved only to an earlier time.
    private func scheduleLoad(_ due: Date) {
        if let meDue, meDue <= due, meReadTimer != nil { return }
        meDue = due
        meReadTimer?.cancel()
        meReadTimer = Task { [weak self] in
            let wait = max(0, due.timeIntervalSinceNow)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard let self, !Task.isCancelled else { return }
            meReadTimer = nil
            meDue = nil
            await load()
        }
    }

    // MARK: Search (navigation.search)

    /// A pasted link to a room of this app (navigation.search-paste-link): the search's one row, over everything, that
    /// opens the room, thread, message, doc, file or app it points to. Its text is not searched.
    var pastedLink: RoomLink? { Self.linkTarget(query) }

    /// web app-navigation/search.ts `linkTarget`: text with no spaces that is a link to a room of this app (RoomLink's
    /// origins), with or without the scheme. nil for other text: that is a search.
    nonisolated static func linkTarget(_ query: String) -> RoomLink? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let href = text.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil ? text : "https://" + text
        return URL(string: href).flatMap(RoomLink.init)
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, pastedLink == nil else { searchResult = nil; return }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            if Self.usesSampleData { searchResult = .sample(q); return }
            let result = try? await api.search(q)
            if !Task.isCancelled { searchResult = result }
        }
    }

    // MARK: Room menu (navigation.room-menu)

    /// An action on the home (a notice card's, a sheet's): `failure` is its "Não deu para <ação>.". `place`: the card
    /// or row it came from (its accessibility id), which then says so under it with "Tentar de novo"; without one, a
    /// sheet reads `error` back.
    func run(_ failure: String, at place: String? = nil, _ action: @escaping () async throws -> Void) async {
        do {
            if !Self.usesSampleData { try await action() }
            error = nil
            if let place { failures[place] = nil; retries[place] = nil }
            await load()
        } catch {
            let text = ErrorText.say(error, failure, context: place ?? "home")
            self.error = text
            if let place {
                retries[place] = { [weak self] in Task { await self?.run(failure, at: place, action) } }
                failures[place] = text
            }
        }
    }

    /// A failure whose card is still on screen (`place`), without `run`: says so under the card.
    func fail(_ error: Error, _ failure: String, at place: String, retry: @escaping () -> Void) {
        retries[place] = retry
        failures[place] = ErrorText.say(error, failure, context: place)
    }

    // MARK: Snackbar (Snack.swift)

    /// A failed action with no place on screen, in the snackbar: "Muitas tentativas", a known refusal, or `failure`
    /// ("Não deu para <ação>.") with "Tentar de novo" (`retry`). The raw error goes to the log.
    func warn(_ error: Error, _ failure: String, context: String, retry: (() -> Void)? = nil) {
        let kind = Snack.actionKind(for: error, failure: failure, context: context)
        warn(kind, retry: retry)
    }

    /// A notice of the home for a moment (3 s, as the room's).
    func say(_ text: String) {
        noticeTimer?.cancel()
        notice = text
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, self.notice == text else { return }
            self.notice = nil
        }
    }

    func dismissNotice() {
        noticeTimer?.cancel()
        notice = nil
    }

    /// The snackbar's ✕.
    func dismissSnack() {
        snackTimer?.cancel()
        snack = nil
    }

    func warn(_ kind: Snack.Kind, retry: (() -> Void)? = nil) {
        snackTimer?.cancel()
        let new = Snack(kind, retry: retry)
        snack = new
        guard let life = Snack.life(kind) else { return }
        snackTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(life * 1_000_000_000))
            guard !Task.isCancelled, let self, self.snack?.id == new.id else { return }
            self.snack = nil
        }
    }

    /// C01: the Inbox did not load (its screen says so, with "Tentar de novo").
    nonisolated static func inboxFailure(_ error: Error) -> String {
        ErrorText.say(error, String(localized: "Não deu para carregar a caixa de entrada."), context: "inbox")
    }

    // MARK: Your rail (navigation.reorder, navigation.folders)

    var railShape: [Rail.Item] { Rail.shape(Rail.entries(me)) }

    /// Draw the new rail at once and save it whole; the server's copy comes back with the reload.
    func saveRail(_ shape: [Rail.Item]) async {
        guard let current = me, shape != railShape else { return }
        me = Rail.applied(current, shape)
        await railWrite { try await self.api.saveRail(Rail.body(shape)) }
    }

    func setFolder(_ id: String, name: String?, tint: String?) async {
        let clean = Rail.folderName(name)
        if var current = me {
            current.folders = current.folders?.map { $0.id == id ? Me.Folder(id: id, name: clean, tint: tint, position: $0.position) : $0 }
            me = current
        }
        await railWrite { try await self.api.setFolder(id, name: clean, tint: tint) }
    }

    /// Rail writes go one at a time, in the order they were asked, each with its reload: a new folder's create and
    /// its cancel, or a delete and its undo, never cross on the way to the server.
    @ObservationIgnored private var railQueue: Task<Void, Never>?

    private func railWrite(_ action: @escaping () async throws -> Void) async {
        let before = railQueue
        let task = Task { @MainActor in
            await before?.value
            await self.run(String(localized: "Não deu para salvar a organização das salas."), action)
        }
        railQueue = task
        await task.value
    }

    private func knownFolder(_ id: String) -> Me.Folder? { me?.folders?.first { $0.id == id } }

    private func withFolder(_ me: Me, _ folder: Me.Folder) -> Me {
        var next = me
        next.folders = me.folders?.map { $0.id == folder.id ? Me.Folder(id: folder.id, name: folder.name, tint: folder.tint, position: $0.position) : $0 }
        return next
    }

    /// A folder just made by "Nova pasta…": its name field is open, and "cancel" puts the rail back as `before`.
    struct NewFolder: Equatable {
        let id: String
        let room: String
        let roomName: String
        let before: [Rail.Item]
    }

    /// The new folder whose name is being typed (its row shows the field, empty, the room's name as the hint).
    private(set) var naming: NewFolder?

    /// "Mover para pasta › Nova pasta…": a folder with this room, open, in the next colour, named after the room
    /// from the start (never an unnamed "Pasta", even if the app goes before the name is typed); its name field
    /// opens (`naming`). Returns the folder's id.
    @discardableResult
    func newFolder(room: String) -> String {
        if naming != nil { finishNewFolder("") }
        let before = railShape
        let id = Rail.newFolderID()
        let roomName = Rail.folderName(me?.books.first { $0.id == room }?.title) ?? Rail.folderName(room) ?? room
        let tint = Rail.nextTint(me?.folders ?? [])
        let shape = Rail.newFolder(before, room: room, id: id)
        closedFolders.remove(id)
        if let current = me { me = withFolder(Rail.applied(current, shape), Me.Folder(id: id, name: roomName, tint: tint)) }
        naming = NewFolder(id: id, room: room, roomName: roomName, before: before)
        Task {
            await railWrite {
                try await self.api.saveRail(Rail.body(shape))
                try await self.api.setFolder(id, name: roomName, tint: tint)
            }
        }
        return id
    }

    /// The new folder's name typed: blank keeps the room's name.
    func finishNewFolder(_ typed: String) {
        guard let made = naming else { return }
        naming = nil
        guard let name = Rail.folderName(typed), name != made.roomName else { return }
        renameFolder(made.id, to: name)
    }

    /// The new folder's name cancelled: the folder goes, its room back where it was.
    func cancelNewFolder() {
        guard let made = naming else { return }
        naming = nil
        if let current = me { me = Rail.applied(current, made.before) }
        Task { await railWrite { try await self.api.saveRail(Rail.body(made.before)) } }
    }

    /// "Renomear pasta": a blank name changes nothing (the field just closes). Its colour stays.
    func renameFolder(_ id: String, to raw: String) {
        guard let name = Rail.folderName(raw), let folder = knownFolder(id), name != folder.name else { return }
        Task { await setFolder(id, name: name, tint: folder.tint) }
    }

    /// "Cor da pasta": its name stays.
    func setFolderTint(_ id: String, _ tint: String?) {
        guard let folder = knownFolder(id), tint != folder.tint else { return }
        Task { await setFolder(id, name: folder.name, tint: tint) }
    }

    /// A folder deleted by "Excluir pasta", while its "Desfazer" shows: what it was, and its rooms in order.
    struct DeletedFolder: Equatable, Identifiable {
        let folder: Me.Folder
        let rooms: [String]
        var id: String { folder.id }
    }

    /// "<Nome> excluída · Desfazer": the last folder deleted, while the toast shows.
    var deletedFolder: DeletedFolder?

    /// "Excluir pasta": its rooms go back on the list where it was, in the same order, and the folder goes (the
    /// server deletes a folder left out of `POST /api/rail`). No room is touched otherwise. No confirm: the toast's
    /// Desfazer (`undoDeleteFolder`).
    func deleteFolder(_ id: String) {
        guard let folder = knownFolder(id), let rooms = railShape.first(where: { $0.folder == id })?.rooms else { return }
        let shape = Rail.dissolve(railShape, folder: id)
        if let current = me { me = Rail.applied(current, shape) }
        deletedFolder = DeletedFolder(folder: folder, rooms: rooms)
        Task { await railWrite { try await self.api.saveRail(Rail.body(shape)) } }
    }

    /// "Desfazer": the folder comes back with its id, name, colour and rooms, where its first room stands now.
    func undoDeleteFolder(_ deleted: DeletedFolder) {
        if deletedFolder == deleted { deletedFolder = nil }
        let id = deleted.folder.id
        let shape = Rail.regroup(railShape, folder: id, rooms: deleted.rooms)
        guard shape.contains(where: { $0.folder == id }), let current = me else { return }
        me = withFolder(Rail.applied(current, shape), deleted.folder)
        Task {
            await railWrite {
                try await self.api.saveRail(Rail.body(shape))
                try await self.api.setFolder(id, name: deleted.folder.name, tint: deleted.folder.tint)
            }
        }
    }

    /// "Marcar como lida" is on for a room with a number or new messages in its main (web select.ts `roomUnread`,
    /// decocms/chat#1509): never with nothing to read.
    func roomUnread(_ book: Book) -> Bool { book.unread != .none || (me?.unreadForYou(in: book.id) ?? 0) > 0 }

    func markRead(_ books: [Book]) async {
        for book in books where roomUnread(book) { await markRead(book) }
    }

    func markRead(_ book: Book) async {
        SentActivity.shared.readLocally()
        if Self.usesSampleData {
            me = me?.replacing(book.id) { $0.withRead() }
            me?.counts?.removeValue(forKey: book.id)
        }
        await run(String(localized: "Não deu para marcar como lida.")) { try await self.api.markRead(book.id) }
    }

    /// "Marcar como não lida" (POST /api/books/:id/threads/main/read, read false): the room's main is unread for you
    /// (a `umain` wait, its red 1 and bold) until you open it.
    func markUnread(_ book: Book) async {
        // Drawn at once with a real account too; a refusal puts the room back as it was.
        let before = me
        if var current = me {
            if current.counts != nil {
                current.counts?[book.id, default: [:]][RoomModel.main] = 1
            } else {
                current.waits = (current.waits ?? []) + [Me.Wait(book_id: book.id, room: book.title, ref: "u\(RoomModel.main)",
                                                                 thread: RoomModel.main, topic: nil, author: nil, author_name: nil,
                                                                 text: nil, ts: Date().timeIntervalSince1970 * 1000)]
            }
            me = current
        }
        await run(String(localized: "Não deu para marcar como não lida.")) {
            try await self.api.markThreadRead(book.id, thread: RoomModel.main, read: false)
        }
        if error != nil { me = before }
    }

    /// "Favoritar sala" / "Tirar dos favoritos" (web app-navigation controller `favorite`): the star shows now; a
    /// new star goes after your last one, a repeated star keeps its place (src/favorite.ts).
    func favorite(_ book: Book, _ on: Bool) async {
        let last = Rail.favorites(me).last?.favoriteAt ?? 0
        me = me?.replacing(book.id) { room in
            var copy = room
            copy.favoriteAt = on ? (room.favoriteAt ?? max(Date().timeIntervalSince1970 * 1000, last + 1)) : nil
            return copy
        }
        let failure = on
            ? String(localized: "Não deu para favoritar a sala.")
            : String(localized: "Não deu para tirar a sala dos favoritos.")
        await run(failure) { try await self.api.setFavorite(book.id, on) }
    }

    func archive(_ book: Book) async {
        if Self.usesSampleData { me = me?.removing(book.id) }
        // web rooms/session.ts `archive`: the scope of archiveScopeOf (for everyone, or only for you).
        await run(String(localized: "Não deu para arquivar a sala.")) {
            try await self.api.setArchived(book.id, true, scope: book.archiveScope)
        }
    }

    func leave(_ book: Book) async {
        if Self.usesSampleData { me = me?.removing(book.id) }
        await run(String(localized: "Não deu para sair da sala.")) { try await self.api.leave(book.id) }
    }

    /// "Apagar sala" (web RoomMenu + rooms/session.ts `remove`): deletes the room for everyone. Once the server says
    /// so, the room leaves the list, its disk cache and its drafts at once, then /api/me is read again. A refusal keeps
    /// the room and says why (`deleteRefusal`) in the snackbar; a 404 reads /api/me too, since the room may be gone already.
    /// On samples, `DECO_SAMPLE_DELETE_STATUS=403` makes the server refuse, in its words (the UI tests' error path).
    @discardableResult
    func delete(_ book: Book) async -> Bool {
        do {
            if Self.usesSampleData {
                if let status = ProcessInfo.processInfo.environment["DECO_SAMPLE_DELETE_STATUS"].flatMap(Int.init) {
                    throw APIError(status: status, message: String(localized: "Só o dono da sala pode apagar a sala."))
                }
            } else {
                try await api.deleteRoom(book.id)
            }
        } catch is CancellationError {
            return false
        } catch {
            // The confirmation has closed: the snackbar, with why when the server said why (its status), else "Não
            // deu para apagar a sala." with "Tentar de novo".
            if let refusal = Self.deleteRefusal(error) {
                Snack.log.error("room delete refused: \(String(describing: error), privacy: .public)")
                warn(.refused(refusal))
            } else {
                warn(error, String(localized: "Não deu para apagar a sala."), context: "room.delete") { [weak self] in
                    Task { await self?.delete(book) }
                }
            }
            if (error as? APIError)?.status == 404, !Self.usesSampleData { await load() }
            return false
        }
        me = me?.removing(book.id)
        LocalCache.remove("room-\(book.id).json")
        Drafts.save(room: book.id, [:])
        if !Self.usesSampleData { await load() }
        return true
    }

    /// A refused "Apagar sala", why in one sentence (decocms/chat src/rooms.ts deleteRoom: 403 not the owner, 400 a
    /// conversation or an organization's main room, 404 gone), read from its status, never the server's text; nil when
    /// it was not a refusal.
    nonisolated static func deleteRefusal(_ error: Error) -> String? {
        guard let error = error as? APIError, error.saysWhy else { return nil }
        switch error.status {
        case 403: return String(localized: "Só o dono da sala pode apagar a sala.")
        case 400: return String(localized: "Esta sala só pode ser arquivada.")
        case 404: return String(localized: "Esta sala não existe mais.")
        default: return nil
        }
    }
}

extension InboxThread {
    /// A page after the ones already shown: each thread once, the latest first.
    static func joined(_ shown: [InboxThread], _ page: [InboxThread]) -> [InboxThread] {
        var seen = Set<String>()
        // The Inbox room has its own tab. Its threads stay there, as in web threadInboxRows.
        return (shown + page).filter {
            !SmartInbox.isID($0.book_id) && seen.insert($0.id).inserted
        }.sorted { $0.ts > $1.ts }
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

extension Me {
    /// Without the number of (room, thread) and its news (`u<thread>`, web waits/optimistic.ts `hideUnread`), and
    /// without its mentions and asks of you (`m<id>`): the room's thread read takes them (web intents.ts `read`,
    /// decocms/chat#1515). The next /api/me read replaces it.
    func readingNow(room: String, thread: String) -> Me {
        var copy = self
        copy.counts?[room]?.removeValue(forKey: thread)
        if copy.counts?[room]?.isEmpty == true { copy.counts?.removeValue(forKey: room) }
        copy.waits?.removeAll {
            $0.book_id == room && ($0.ref == "u\(thread)" || ($0.ref.hasPrefix("m") && ($0.thread ?? RoomModel.main) == thread))
        }
        return copy
    }
}
