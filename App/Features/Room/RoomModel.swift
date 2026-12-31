import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class RoomModel {
    nonisolated static let main = "main"

    let book: Book
    /// The room's icon version and colour as the lists have them now (RoomIconVersion; RoomView passes them in on each
    /// /api/me): `book` is the row the room opened with, so a new icon would wait for the next open, and a room opened
    /// by a link before /api/me came would have none (deco.chat thread 13af137f).
    private(set) var listedIcon: Double?
    private(set) var listedTint: String?
    /// The room's face (RoomIcon in the header and the threads panel): `book` with the icon and colour of now.
    var roomFace: Book {
        var face = book
        face.icon = listedIcon
        face.tint = listedTint
        return face
    }
    let appShares = RoomAppShares()
    private(set) var title: String
    private(set) var me: String?
    private(set) var names: [String: String] = [:]
    private(set) var avatars: [String: Double] = [:]
    /// Agent id → its own picture's version (the room's roster); none: the agent's tile with ✻.
    var agentAvatars: [String: Double] = [:]
    /// chat.channel-bots: the room's channel bots the @ list offers, by the roster's tag.
    var mentionBots: [AgentRoster.Bot] = []
    /// The roster's agents for the @ list (AgentRoster.agents), with the room's handles applied as it draws.
    var mentionRoster: AgentRoster?
    /// GET /api/books/:id/agents, once per open and shared (RoomAgentsReads): the pictures above, the "N agentes" below
    /// and the Inbox composer's agents are all read from it.
    @ObservationIgnored private(set) lazy var agentsReads: RoomAgentsReads = {
        let reads = RoomAgentsReads(bookID: book.id)
        reads.onRead = { [weak self] in self?.agentsRead($0) }
        return reads
    }()
    /// The room's agents as last read (the Agents pane); nil until read.
    var agentsRoom: AgentsRoom?
    /// The room's agents listening ("N agentes" in the main thread's subtitle); nil until read.
    var agentsListening: Int? { agentsRoom?.agents.filter(\.listening).count }
    /// inbox.agent-off-composer: your agents in your Inbox ("Seus agents"), when this room is it; nil until read.
    var inboxAgents: InboxAgents?
    private(set) var members: [String] = []
    private(set) var online: [String] = []
    /// The threads as drawn: the room's copy (`roomEpics`) with this phone's kills and renames still in flight over it.
    private(set) var epics: [Epic] = [] { didSet { ackStatesCache = nil } }
    /// The room's copy of its threads (state, epics, epicsPatch).
    private var roomEpics: [Epic] = [] { didSet { settle(); redraw() } }
    /// The main thread's own tasks (shared/room.ts `roomTasks`), for the chat's "está fazendo" in main.
    private(set) var roomTasks: [Epic.Task] = []
    /// Threads killed here, hidden until the room's copy drops them (or "Desfazer" / a refusal brings them back).
    private var killing: Set<String> = [] { didSet { redraw() } }
    /// Titles renamed here, drawn until the room's copy shows them (or a refusal rolls them back).
    private var renaming: [String: String] = [:] { didSet { redraw() } }
    /// Thread states changed here (web session.ts `edit` of `epic.status`), drawn until the room's copy shows them.
    private var statusing: [String: String] = [:] { didSet { redraw() } }
    /// Threads with a line you haven't seen.
    private(set) var unreadThreads: Set<String> = []
    /// Threads you said "Não tenho interesse" to (web room.dismissedThreads): a new line doesn't make them unread, and
    /// their menu has no "Não tenho interesse". A new mention brings one back (threadFollow).
    /// Drawn: the room's copy (threadFollow) and the ones sent from here that the room hasn't refused (`dismissing`).
    private(set) var dismissedThreads: Set<String> = []
    /// "Não tenho interesse" sent from here (a row of Threads or the card under its message: one path, web
    /// state/threads.ts `dismissThread`, decocms/chat#1534): out of the room's list at once, before the room answers.
    private var dismissing: Set<String> = []
    private var serverThreadsForYou: [String: [String]]?
    private(set) var pending: [String] = []
    private(set) var invited: [String] = []
    private(set) var requests: [AccessRequest] = []
    private(set) var files: [Attachment] = []
    private(set) var pins: [Pin] = []
    /// A pin change in flight ("Aguardando confirmação…") and what the last one that did not go says (web pins/session.ts).
    private(set) var pinsPending = false
    private(set) var pinIssue: String?
    /// "Tentar de novo" beside `pinIssue`, when the pin change can be sent again.
    @ObservationIgnored private(set) var pinRetry: (() -> Void)?
    /// Your reactions drawn over the room's copy (system.unconfirmed, web optimisticReactions.ts) and the chips that
    /// shake because the room refused their toggle.
    @ObservationIgnored private var reactionOverlay = ReactionOverlay()
    private(set) var shakingReactions: [ReactionOverlay.Key: UUID] = [:]
    private(set) var decisions: [Decision] = []
    private(set) var reminders: [Reminder] = []
    /// @vibe's suggestions as drawn: the room's copy without those answered here and not confirmed yet
    /// (system.unconfirmed, web room-sidebar/session.ts `suggestion` draw).
    private(set) var suggestions: [Suggestion] = []
    /// The room's copy of its suggestions (state, suggestions).
    private var roomSuggestions: [Suggestion] = [] { didSet { settleSuggestions() } }
    /// Suggestions accepted or dismissed here: hidden at once, until the room's copy drops them (web `confirmedBy`), a
    /// refusal brings them back, or `Optimistic.confirmSeconds` pass.
    private var answering: [Suggestion] = [] { didSet { drawSuggestions() } }
    private(set) var counts: [String: Int] = [:]
    private(set) var polls: [String: Poll] = [:]
    private(set) var acks: [Ack] = [] { didSet { acksByMessage = nil; ackStatesCache = nil; confirmDismiss() } }
    /// "Tirar da fila" (web agents/room.ts `dismissing`, a `createAction` with review): the message taken out, and
    /// where its dismiss is. Pending or unconfirmed keeps every × busy; unconfirmed until "Conferi o estado atual".
    private(set) var dismissID: Int?
    private(set) var dismissPhase: Optimistic.Phase = .idle
    @ObservationIgnored private var dismissRun: UUID?
    /// Each message's acks, grouped once per change (every row asks for its own).
    @ObservationIgnored private var acksByMessage: [Int: [Ack]]?
    /// What every message's acks mean now (ackStates), computed once a second at most and on each change.
    @ObservationIgnored private var ackStatesCache: (at: Double, value: [Int: [AckState]])?
    private(set) var receipts: [Receipt] = []
    /// Per person and thread, what they saw (decocms/chat#1627); nil from an older server (then `receipts` alone).
    private(set) var seen: [Seen]?
    private(set) var handles: [String: String] = [:] { didSet { ackStatesCache = nil } }
    /// email → users.uid (shared/room.ts `uids`): a person mention link (`/u/<uid>`) names the member with it.
    private(set) var uids: [String: String] = [:]
    /// Agent placeholders still thinking: message id → note.
    private(set) var typing: [Int: String] = [:]
    /// A message's earlier versions, once asked for (chat.history).
    var history: (id: Int, versions: [MessageVersion])?
    private(set) var docVersions: [DocVersion] = []
    /// Bumped on `conns`, so the Apps pane reads its list again.
    private(set) var connectionsVersion = 0
    private(set) var oldDoc: OldDoc?
    /// Docs by thread ("" = the room's own doc), as last fetched.
    private(set) var docs: [String: String] = [:]
    /// Removed from the room (or never in it): the socket stops and the screen says so.
    private(set) var lost: Bool?
    /// The room's call (call.*): who's in it; nil-from-server = calls off.
    var callPeers: [CallPeer] = []
    var callsOn = false
    /// This room's calls are recorded (shared/room.ts `callRecorded`).
    var callRecorded = false
    var callThread: String?
    var callRing: CallRing?

    /// What waits on you in this room, from /api/me (room-sidebar.thread-row).
    var waits: [Me.Wait] = []
    /// Your notification level from /api/me (absent = "mentions"): a thread row's badge is an @ or the number.
    var notificationLevel = "mentions"
    /// An unread mention of you in this thread: an `m<message>` wait (web waits/badge.ts).
    func mentioned(in thread: String) -> Bool {
        thread != self.thread && waits.contains { $0.ref.hasPrefix("m") && ($0.thread ?? Self.main) == thread }
    }
    /// The last command error, for a toast.
    var notice: String? { didSet { noticeUndo = nil; noticeOfKill = false } }
    /// The broadcast thread whose "Marcar como feito" / "Ciente" the room refused: its button says so beside it.
    var broadcastFailed: String?
    /// The notice's "Desfazer" (after "Deletar thread"): the thread it brings back, until `undoWindow` ends.
    private(set) var noticeUndo: NoticeUndo?
    /// The notice is about "Deletar thread" (the undo, or what came of it): the thread sheet shows it too.
    private(set) var noticeOfKill = false
    private(set) var loaded = false
    private(set) var connected = true
    /// The room's snackbar (Snack.swift, the warnings standard): one at a time, the newest replaces the one on screen.
    private(set) var snack: Snack?
    @ObservationIgnored private var snackTimer: Task<Void, Never>?
    @ObservationIgnored private var offlineTimer: Task<Void, Never>?
    /// The connection's status chip (ds-aviso, ConnectionChip): down 2 s "Reconectando…", down 15 s (or an action
    /// that failed offline) "Sem conexão · Tentar de novo", back after that "Conectado" for 2 s; nil says nothing.
    enum LinkState: Equatable { case reconnecting, offline, back }
    private(set) var link: LinkState?
    /// The thread on screen: "main" or an epic id.
    private(set) var thread = RoomModel.main {
        // Another doc on screen: the last one's versions go (web `$docVersionList.epic === key`), not shown until its
        // own list comes.
        didSet { if thread != oldValue { docVersions = []; oldDoc = nil } }
    }
    private(set) var loadingOlder = false
    var replyingTo: Message?
    /// Your message being edited in the composer (chat.edit).
    var editing: Message?
    /// Files uploaded for the next message (composer.attachments).
    private(set) var attachments: [Attachment] = []
    private(set) var uploading = 0
    /// Messages picked in selection mode (forward.select).
    var selected: Set<Int> = []
    var selecting = false
    /// A thread just made from a message, undoable for 5 s (chat.create-thread).
    private(set) var madeThread: String?
    /// A message to scroll to and highlight (chat.scroll-anchor).
    var focus: Int?
    /// chat.optimistic-send (web composer/outbox.ts, chat-android Outbox.kt): your sends the room has not echoed
    /// yet, shown at once at the end of their thread, dimmed. A failed one stays as "Não enviada" with Tentar de
    /// novo (the same client id: the room never stores it twice) and Apagar. Only on this device.
    /// Kept on the device (OutboxStore, web localStorage): a restart brings them back, and what was sending goes
    /// once more by itself when the room is live (`resendOnce`).
    private(set) var outbox: [Outbox.Item] = [] {
        didSet { if !HomeModel.usesSampleData, outbox != oldValue { OutboxStore.save(room: book.id, outbox) } }
    }
    /// When I last sent in each thread (ms), before the room echoes it (web room-sidebar/inbox.ts `sending`,
    /// composer/drafts.ts): the row goes to the top of the read ones at once. Dropped when the send fails.
    var sendingAt: [String: Double] = [:]
    /// One draft per thread (composer.drafts), so switching threads keeps it;
    /// kept on the device, so leaving the room or the app brings it back.
    private var drafts: [String: String] = [:] {
        // The UI tests start clean: samples keep drafts in memory only.
        didSet { if !HomeModel.usesSampleData { Drafts.save(room: book.id, drafts) } }
    }
    var draft: String {
        get { drafts[thread] ?? "" }
        set {
            drafts[thread] = newValue
            typingEdited(newValue)
        }
    }
    /// composer.app-reference: what an app quoted, as chips over the field; sent before the text.
    struct Quote: Identifiable, Equatable {
        let id = UUID()
        let label: String
        let text: String
    }
    var quotes: [String: [Quote]] = [:]
    var threadQuotes: [Quote] {
        get { quotes[thread] ?? [] }
        set { quotes[thread] = newValue }
    }

    /// composer.drafts: drafts of threads that are gone, to review, copy or discard.
    var orphanDrafts: [(thread: String, text: String)] {
        guard loaded else { return [] }
        let known = Set(epics.map(\.id)).union([RoomModel.main])
        return drafts.filter { !known.contains($0.key) && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { ($0.key, $0.value) }.sorted { $0.thread < $1.thread }
    }

    func discardDraft(_ thread: String) { drafts[thread] = nil }

    /// room-sidebar.draft-row: a thread's unsent draft as its row shows it; none for the open thread (web InboxList).
    func draftLine(_ thread: String) -> String? {
        thread == self.thread ? nil : Drafts.line(drafts[thread])
    }

    /// room-sidebar.draft-row (web RoomBarTitle `mainDraft`): main has an unsent draft while another thread is open;
    /// the bar's room name carries a pencil.
    var mainDraft: Bool { draftLine(RoomModel.main) != nil }

    private var byID: [Int: Message] = [:] { didSet { sorted = [:]; ackStatesCache = nil } }
    /// Each thread's messages, sorted once per change: rows read them many times per redraw.
    @ObservationIgnored private var sorted: [String: [Message]] = [:]
    /// Threads with nothing older to fetch (sent whole, or paged to the start).
    private var complete: Set<String> = []
    /// navigation.room-cache: the last state's resume point (RoomSnapshot `at`/`eh`/`rev`), saved with the copy.
    private var resumeAt: Double?
    private var resumeEh: String?
    private var resumeRev: Int?
    private var countsAt: Int?
    /// Drawn from the device's copy and not yet confirmed by the room: a whole (not resumed) state replaces its messages.
    private var fromCache = false
    private var socket: RoomSocket?
    /// The app is out of view (decocms/chat#1502): the room's socket is closed and `room.here visible:false` keeps you
    /// online every 30 s. Nil while in view.
    private var hiddenBeat: Task<Void, Never>?
    /// The socket was closed while out of view: its next open tells the room the thread you are in.
    private var reopening = false
    /// The moment iOS lends to say `visible:false` and close the socket before it suspends the app.
    private var grace = UIBackgroundTaskIdentifier.invalid

    /// The lists' icon and colour for this room (RoomView, on each /api/me and company list).
    func listed(icon: Double?, tint: String?) {
        if icon != listedIcon { listedIcon = icon }
        if tint != listedTint { listedTint = tint }
    }

    init(book: Book, thread: String = RoomModel.main) {
        self.book = book
        listedIcon = book.icon
        listedTint = book.tint
        title = book.title
        self.thread = thread
        if !HomeModel.usesSampleData {
            drafts = Drafts.load(room: book.id)
            outbox = OutboxStore.load(room: book.id)
        }
    }

    // MARK: Reading

    /// The thread on screen, oldest first.
    var messages: [Message] { messages(in: thread) }

    func messages(in thread: String) -> [Message] {
        // Read byID even on a hit: that's what makes a view redraw when it changes (Observation).
        guard !byID.isEmpty else { return [] }
        if let hit = sorted[thread] { return hit }
        let list = byID.values.filter { $0.thread == thread }.sorted { $0.id < $1.id }
        sorted[thread] = list
        return list
    }

    func message(_ id: Int) -> Message? { byID[id] }

    var epic: Epic? { epics.first { $0.id == thread } }
    var threadTitle: String { epic?.title ?? title }
    var hasOlder: Bool { !complete.contains(thread) }

    func displayName(_ email: String) -> String {
        if email == OfficialChat.author { return OfficialChat.name }
        return names[email] ?? email.split(separator: "@").first.map(String.init) ?? email
    }

    /// "claude-2 de Gui" for an agent, the person's name otherwise.
    func name(of message: Message) -> String {
        let person = displayName(message.author)
        if message.author == OfficialChat.author { return person }
        if message.isWebhook { return message.agentName ?? String(localized: "Webhook") }
        if message.isChannelBot { return message.agentName ?? "Bot" }
        guard message.isAgent else { return person }
        return agentLabel(message.agentName ?? message.via ?? "agent", of: message.author)
    }

    /// An agent's own picture (GET /api/books/:id/agent-avatar/:agent), versioned so a new one isn't cached; nil when
    /// the roster gives it none.
    func agentPicturePath(_ message: Message) -> String? {
        guard message.isAgent, !message.isBot, let id = message.agentID, let v = agentAvatars[id] else { return nil }
        return "/api/books/\(book.id)/agent-avatar/\(id)?v=\(Int(v))"
    }

    /// "claude-2 de Gui" / "Gui's claude-2": always through the catalog, so a sentence around it stays in one language.
    func agentLabel(_ agent: String, of email: String) -> String {
        String(localized: "\(agent) de \(displayName(email))")
    }

    /// A group conversation's other people: the room's members once the socket says,
    /// else the list's members (dms.group).
    var groupPeople: [String] {
        let all = members.isEmpty ? book.others(me: me ?? "") : members
        return all.filter { $0 != me }
    }

    /// The phone bar's subtitle in a room's or a group's main thread, like a WhatsApp group's (web RoomHeader
    /// mainSubtitle): "3 online · 2 agentes" with others online, "2 agentes trabalhando" with only agents listening,
    /// else the others' first names (five, then "e mais N"); "" in a room of one.
    func mainSubtitle(agents: Int) -> String {
        let people = groupPeople
        let here = online.filter { $0 != me && people.contains($0) }.count
        let agentCount = agents == 1 ? String(localized: "1 agente") : String(localized: "\(agents) agentes")
        if here > 0 { return [String(localized: "\(here) online"), agents > 0 ? agentCount : nil].compactMap { $0 }.joined(separator: " · ") }
        if agents > 0 { return agents == 1 ? String(localized: "1 agente trabalhando") : String(localized: "\(agents) agentes trabalhando") }
        let names = people.map { displayName($0).split(separator: " ").first.map(String.init) ?? $0 }
        let shown = names.prefix(5).joined(separator: ", ")
        return names.count > 5 ? String(localized: "\(shown) e mais \(names.count - 5)") : shown
    }

    // MARK: Socket

    func start(auth: AuthModel) { start(origin: auth.origin, token: auth.accessToken) }

    /// The room's socket and reads with a Bearer (`token`), as `start(auth:)`; the Inbox triage's reply binds a room
    /// with the summary's own ChatAPI (InboxBriefModel.reply). `open`: `.peek` opens the room without reading it
    /// (SocketURL.triageReply).
    func start(origin: URL, token: @escaping () async throws -> String, open: SocketURL.Open = .room) {
        readAPI = ChatAPI(origin: origin, token: token)
        if HomeModel.usesSampleData {
            let env = ProcessInfo.processInfo.environment
            var snapshot = RoomSnapshot.sample
            snapshot.call = []  // calls on, nobody in one
            if env["DECO_SAMPLE_HEAVY"] != nil { snapshot = RoomSnapshot.heavy(snapshot) }
            if let mode = env["DECO_SAMPLE_RECEIPTS"] { snapshot = RoomSnapshot.receipts(snapshot, mode) }
            // Seconds "Thread deletada · Desfazer" stays, for the UI test: a slow CI runner takes longer than 5 to read it.
            if let seconds = env["DECO_SAMPLE_UNDO"].flatMap(Double.init) { undoWindow = seconds }
            // Seconds any other notice stays ("Thread de volta"), for the same test: the runner can leave the app
            // unanswering for longer than 3 s, and the notice is gone before a query sees it.
            if let seconds = env["DECO_SAMPLE_NOTICE"].flatMap(Double.init) { noticeLife = seconds }
            // A draft whose thread is gone, for the composer's "Rascunhos de conversas removidas".
            if env["DECO_SAMPLE_ORPHAN"] != nil { drafts["0rphan00"] = "O que eu ia dizer na thread que sumiu" }
            snapshot.book = .init(title: book.title)  // every sample room shares one snapshot; keep its own name
            // chat-ux has no threads yet, to show how a room starts.
            if book.id == "f94aedb83899" { snapshot.epics = []; snapshot.messages = [] }
            // Your Inbox, the conversation "chat": a room of one, with chat's official notice and your summary of the day.
            if SmartInbox.isID(book.id) {
                snapshot.epics = []
                let now = Date().timeIntervalSince1970 * 1000
                var notice = Message(id: 1, author: OfficialChat.author, ts: now - 3_600_000,
                                     text: "O deco.chat agora tem Inbox = chat: avisos e resumo num lugar só.")
                notice.clientID = SmartInbox.noticePrefix + "k-sample"
                // dms.broadcasts: a broadcast you sent, its tracking card.
                var track = Message(id: 3, author: OfficialChat.author, ts: now - 2_000_000, text: "")
                track.card = #"{"root":"r","elements":{"r":{"type":"Text","props":{"text":"Comunicado"}}},"state":{"broadcast_track":{"v":1,"id":"bsample","title":"Atualizar o cadastro","mode":"done","due":null,"total":3,"created_at":\#(Int(now - 2_000_000)),"sent_at":null,"closed_at":null,"nudged_at":null,"counts":{"queued":0,"failed":0,"pending":2,"done":1,"read":2,"replied":1,"dismissed":0},"pending":[{"email":"rafael@deco.cx","name":"Rafael","avatar":null}],"rev":1}}}"#
                snapshot.messages = [notice, Message(id: 2, author: OfficialChat.author, ts: now - 3_000_000,
                                                     text: "Bom dia! 2 threads esperam você hoje."), track]
                if let card = BriefSample.card(now: now) {
                    var summary = Message(id: 4, author: OfficialChat.author, ts: now - 600_000, text: "Resumo do dia")
                    summary.card = card
                    snapshot.messages = [summary]
                }
            }
            if book.isChatChannel {
                let file = Message.File(id: "f2", name: "apps/placar.html", type: "text/html")
                snapshot.messages = [Message(id: 1, author: OfficialChat.author, ts: book.updatedAt,
                                             text: "Seu app chegou.", files: [file])]
                snapshot.epics = []
                snapshot.members = [snapshot.me ?? ""]
                snapshot.files = snapshot.files?.filter { $0.id == file.id }
            }
            // chat.channel-bots: a channel bot in the roster, whose server tag differs from its name (the UI test).
            if !book.isGroup, !book.isChatChannel {
                // And Rafael's agent, which the @ list names by its full form (rafael-claude).
                let roster = AgentRoster(roster: [.init(agent_id: nil, avatar: nil, email: "bot-0123456789abcdef@channel.invalid",
                                                        name: "Deploy", kind: "channel", handle: "deploy-bot"),
                                                  .init(agent_id: "a_rafael1", avatar: nil, email: "rafael@deco.cx", name: "claude",
                                                        kind: "claude")],
                                         roster_removed: nil)
                mentionBots = roster.bots
                mentionRoster = roster
            }
            // A sample group conversation: its own people, nobody else online.
            if book.isGroup, let people = book.members {
                snapshot.members = people.split(separator: ",").map(String.init)
                snapshot.online = [snapshot.me ?? ""]
                snapshot.names?["valls@deco.cx"] = "Valls"
            }
            Task {
                if let seconds = env["DECO_SAMPLE_SLOW"].flatMap(Int.init) {
                    try? await Task.sleep(for: .seconds(seconds))
                }
                apply(.state(snapshot))
                // chat.typing-indicator: Rafael typing in main, for the UI test.
                if env["DECO_SAMPLE_TYPING"] != nil { apply(.typer(by: "rafael@deco.cx", thread: Self.main, start: true)) }
                if let seconds = env["DECO_SAMPLE_BUSY"].flatMap(Double.init) { await sampleTraffic(every: seconds) }
                if env["DECO_SAMPLE_LOST"] != nil { apply(.accessLost(removed: true)) }
            }
            return
        }
        guard socket == nil else { return }
        // Draw the last state at once; the socket resumes from it and the room sends only what changed (navigation.room-cache).
        if !loaded, let data = LocalCache.read("room-\(book.id).json"),
           let cached = try? JSONDecoder().decode(RoomSnapshot.self, from: data) {
            apply(.state(cached))
            fromCache = true
        }
        // The thread on screen at each connect, not main: the open reads it, and that is your "seen" there
        // (decocms/chat#1627). A reconnect or the way back into the app on a thread opened main, and read it.
        let socket = RoomSocket(origin: origin, path: "/ws/\(book.id)", thread: { [weak self] in self?.thread ?? Self.main },
                                open: open, token: token)
        socket.onEvent = { [weak self] in self?.apply($0) }
        // A socket that already has the room (a copy from the device, a reconnect) asks only for what changed.
        socket.resume = { [weak self] in self?.resumeQuery() ?? [] }
        socket.onConnected = { [weak self] up in
            guard let self else { return }
            let reconnected = up && (!connected || reopening)
            if up != connected { connectionChanged(up) }
            connected = up
            if up { reopening = false }
            // After a reconnect the server opens on main again: tell it where we are.
            if reconnected, thread != Self.main { Task { try? await self.socket?.send("thread.open", ["thread": self.thread]) } }
        }
        self.socket = socket
        socket.start()
        // One read per open (the way back from a pane reuses it): only agents with a version get their picture fetched.
        let api = ChatAPI(origin: origin, token: token)
        agentsReads.fetch = { try await api.roomAgentsBody($0) }
        Task { [agentsReads] in _ = try? await agentsReads.open() }
    }

    /// One read of the room's agents, for every view of it. A part that doesn't decode keeps what was there.
    private func agentsRead(_ data: Data) {
        let decoder = JSONDecoder()
        if let roster = try? decoder.decode(AgentRoster.self, from: data) {
            agentAvatars = roster.avatars
            mentionBots = roster.bots
            mentionRoster = roster
        }
        if let room = try? decoder.decode(AgentsRoom.self, from: data) { agentsRoom = room }
        if SmartInbox.isID(book.id), let mine = try? decoder.decode(InboxAgents.self, from: data) { inboxAgents = mine }
    }

    /// A room that never sits still, for the UI tests (DECO_SAMPLE_BUSY = seconds between changes): Rafael types on
    /// and off, comes and goes, reads, an agent's answer streams in, and every two seconds there's a new message.
    private func sampleTraffic(every seconds: Double) async {
        let rafael = "rafael@deco.cx"
        var wrote = Date()
        apply(.message(Message(id: 999, author: "gui@deco.cx", ts: wrote.timeIntervalSince1970 * 1000, text: "resposta",
                               kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2")))
        for tick in 1 ... Int(600 / seconds) {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            let on = tick % 2 == 0
            apply(.typer(by: rafael, thread: Self.main, start: on))
            apply(.online(on ? [me ?? "", rafael] : [me ?? ""]))
            apply(.receipts([Receipt(email: rafael, who: "Rafael", read: on ? 4 : 1, delivered: 4, person: true, name: nil)]))
            apply(.delta(id: 999, text: String(repeating: "resposta ", count: tick % 40 + 1)))
            if Date().timeIntervalSince(wrote) > 2 {
                wrote = Date()
                apply(.message(Message(id: 1000 + tick, author: rafael, ts: wrote.timeIntervalSince1970 * 1000, text: "mais uma \(tick)")))
            }
        }
    }

    func stop() {
        offlineTimer?.cancel()
        snackTimer?.cancel()
        snack = nil
        link = nil
        hiddenBeat?.cancel()
        hiddenBeat = nil
        endGrace()
        typingStopped()
        socket?.stop()
        socket = nil
        saveCache()
    }

    /// One open rule (decocms/chat#1502, Gimenes msg 3748): an app out of view reads nothing. The server reads the room
    /// for every open room socket, so out of view (scene not active) the app first says `room.here visible:false` over
    /// HTTP (you stay online, the room reads nothing), then closes the socket, and says it again every 30 s while it
    /// runs. Back in view the socket opens again: that open reads the room, as any open does.
    func setVisible(_ visible: Bool, auth: AuthModel) {
        if visible {
            guard let beat = hiddenBeat else { return }
            beat.cancel()
            hiddenBeat = nil
            start(auth: auth)
            return
        }
        guard hiddenBeat == nil, socket != nil else { return }
        let api = ChatAPI(origin: auth.origin, token: auth.accessToken)
        let room = book.id, thread = self.thread
        // iOS may suspend the app right after it leaves the screen: the hidden beat and the close go first.
        endGrace()
        grace = UIApplication.shared.beginBackgroundTask(withName: "room.here") { [weak self] in
            MainActor.assumeIsolated { self?.endGrace() }
        }
        hiddenBeat = Task { [weak self] in
            // At most 2 s: the open socket still reads the thread on screen (the person's "seen", decocms/chat#1627),
            // so a slow answer must not keep it open for an app out of view. The beat below says it again.
            let hidden = Task { try? await api.roomHere(room, thread: thread, visible: false) }
            let deadline = Task { try? await Task.sleep(for: .seconds(2)); hidden.cancel() }
            await hidden.value
            deadline.cancel()
            if !Task.isCancelled, let self {
                typingStopped()
                socket?.stop()
                socket = nil
                reopening = true
            }
            self?.endGrace()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { return }
                try? await api.roomHere(room, thread: thread, visible: false)
            }
        }
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }

    /// The room's server state with its resume point and the newest 400 lines, for the next open (web
    /// shared/replica/storage.ts `savedRoom`, REPLICA_MAX_MESSAGES). Threads sent whole are not kept: the cut may
    /// have taken their oldest lines, and a resume checks them again against `counts` (wholeThreads).
    private func saveCache() {
        guard loaded, !HomeModel.usesSampleData else { return }
        var snapshot = RoomSnapshot(me: me, title: title, messages: Array(byID.values.sorted { $0.id < $1.id }.suffix(Self.cachedLines)),
                                    names: names, epics: roomEpics, members: members, online: [], unread: [], full: [],
                                    pending: pending, requests: requests, files: files, pins: pins, decisions: decisions,
                                    reminders: reminders, suggestions: roomSuggestions, counts: counts)
        snapshot.avatars = avatars
        snapshot.forYou = serverThreadsForYou
        snapshot.invited = invited
        snapshot.dismissedThreads = Array(dismissedThreads)
        snapshot.polls = polls
        snapshot.acks = acks
        snapshot.receipts = receipts
        snapshot.seen = seen
        snapshot.handles = handles
        snapshot.uids = uids
        snapshot.countsAt = countsAt
        snapshot.at = resumeAt
        snapshot.eh = resumeEh
        snapshot.rev = resumeRev
        let name = "room-\(book.id).json"
        // Encoded and written off the main thread: it runs on every state and was a visible stall.
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) { LocalCache.write(name, data) }
        }
    }

    static let cachedLines = 400

    /// The upgrade's resume parameters (chat shared/replica/sync.ts `resumeOf`, src/book.ts `resumeOf`): the newest
    /// message this copy has, when its state was built, its threads' hash and its change-log position. Empty when
    /// there is nothing to resume from (no `rev`: the room resumes only from its log) and the room sends everything.
    func resumeQuery() -> [(String, String)] {
        Self.resumeQuery(since: byID.keys.max(), at: resumeAt, eh: resumeEh, rev: resumeRev)
    }

    nonisolated static func resumeQuery(since: Int?, at: Double?, eh: String?, rev: Int?) -> [(String, String)] {
        guard let since, since > 0, let at, at > 0, let rev, rev >= 0 else { return [] }
        var query = [("since", "\(since)"), ("at", "\(Int64(at))")]
        if let eh, !eh.isEmpty { query.append(("eh", eh)) }
        query.append(("rev", "\(rev)"))
        return query
    }

    /// The threads of `full` the room really holds whole (web shared/replica/reduce.ts `wholeThreads`): as many of
    /// the thread's lines as `counts` says, up to `countsAt`. A resume does not send the window `full` is about.
    nonisolated static func wholeThreads(_ full: [String], messages: some Sequence<Message>, counts: [String: Int],
                                         countsAt: Int?) -> Set<String> {
        guard !full.isEmpty else { return [] }
        let upTo = countsAt ?? .max
        var held: [String: Int] = [:]
        for message in messages where message.id <= upTo { held[message.thread, default: 0] += 1 }
        return Set(full.filter { thread in counts[thread].map { (held[thread] ?? 0) >= $0 } ?? false })
    }

    func apply(_ event: RoomEvent) {
        switch event {
        case let .state(snapshot):
            // web shared/replica/reduce.ts reduceRoom: a resume merges into the room it has; a whole state replaces
            // a copy from the device (the server is the truth), and only adds to a room this socket already read.
            let resumed = snapshot.resume == true
            if !resumed, fromCache { byID = [:] }
            fromCache = false
            resumeAt = snapshot.at ?? resumeAt
            resumeEh = snapshot.eh ?? resumeEh
            resumeRev = snapshot.rev ?? resumeRev
            countsAt = snapshot.countsAt ?? countsAt
            if let title = snapshot.book?.title, !title.isEmpty { self.title = title }
            callsOn = snapshot.call != nil
            callPeers = snapshot.call ?? []
            callRecorded = snapshot.callRecorded ?? false
            callThread = snapshot.callThread
            callRing = snapshot.ring
            me = snapshot.me
            names = snapshot.names ?? names
            avatars = snapshot.avatars ?? avatars
            members = snapshot.members ?? members
            online = snapshot.online ?? online
            // A resume with the same threads hash sends no threads: keep the room's.
            if snapshot.epicsSame != true { roomEpics = snapshot.epics ?? roomEpics }
            roomTasks = snapshot.roomTasks ?? roomTasks
            unreadThreads = Set(snapshot.unread ?? [])
            dismissedThreads = Set(snapshot.dismissedThreads ?? [])
            serverThreadsForYou = snapshot.forYou
            if !resumed { complete = Set(snapshot.full ?? []) }
            pending = snapshot.pending ?? pending
            invited = snapshot.invited ?? invited
            requests = snapshot.requests ?? requests
            files = snapshot.files ?? files
            pins = snapshot.pins ?? pins
            decisions = snapshot.decisions ?? decisions
            reminders = snapshot.reminders ?? reminders
            roomSuggestions = snapshot.suggestions ?? roomSuggestions
            counts = snapshot.counts ?? counts
            polls = snapshot.polls ?? polls
            // A resume's acks are only the changed lines': they replace those lines' acks, the rest stay.
            if resumed, let fresh = snapshot.acks {
                let ids = Set(fresh.map(\.msg_id))
                acks = acks.filter { !ids.contains($0.msg_id) } + fresh
            } else {
                acks = snapshot.acks ?? acks
            }
            receipts = snapshot.receipts ?? receipts
            seen = snapshot.seen ?? seen
            handles = snapshot.handles ?? handles
            uids = snapshot.uids ?? uids
            // A reconnect's snapshot is the newest page: keep older pages already loaded.
            for message in snapshot.messages { byID[message.id] = message }
            if resumed {
                complete = Self.wholeThreads(snapshot.full ?? [], messages: byID.values, counts: counts, countsAt: countsAt)
            }
            // An unsent message from before a restart that the room has after all: its copy takes its place.
            let echoed = Set(snapshot.messages.compactMap(\.clientID))
            if outbox.contains(where: { echoed.contains($0.clientID) }) { outbox.removeAll { echoed.contains($0.clientID) } }
            loaded = true
            // The room's copy from the socket (not the device's): the room is live.
            if socket != nil { resendOnce() }
        case .ring:
            break  // rings arrive on /ws-me (CallHub)
        case let .call(peers, thread, ring):
            callsOn = true
            callPeers = peers
            callThread = thread
            callRing = ring
        case let .message(message):
            byID[message.id] = message
            // A person's new message ends their typing (web root-room/typers.ts).
            if !message.isAgent, typers[message.author]?.thread == message.thread { typers[message.author] = nil }
            // The room's copy of a send of yours: its outbox row goes, the copy takes its place.
            if let id = message.clientID, outbox.contains(where: { $0.clientID == id }) { drop(id) }
            if message.thread != thread, message.author != me, !message.quiet, !dismissedThreads.contains(message.thread) {
                unreadThreads.insert(message.thread)
            }
        case let .threadFollow(dismissed, unread):
            // web shared/replica/reduce.ts threadFollow: the dismissed ones are not unread; the one brought back is.
            dismissedThreads = Set(dismissed).union(dismissing)
            unreadThreads.subtract(dismissedThreads)
            if let unread, unread != thread { unreadThreads.insert(unread) }
            // web application/inbox.ts `followingProjected`: a follow here changed, the server's list may have too.
            readForYouSoon()
        case let .edited(id, text, deleted):
            byID[id]?.text = deleted ? "" : text
            byID[id]?.deleted = deleted
            byID[id]?.edited = !deleted
        case let .reactions(id, reactions):
            byID[id]?.reactions = me.map { reactionOverlay.sync(id, reactions, me: $0) } ?? reactions
        case let .moved(id, thread):
            byID[id]?.thread = thread
        case let .epics(epics, tasks):
            roomTasks = tasks ?? roomTasks
            roomEpics = epics
        case let .epicsPatch(changed, order, tasks):
            roomTasks = tasks ?? roomTasks
            roomEpics = Self.patched(roomEpics, changed: changed, order: order)
        case let .online(online):
            self.online = online
        case let .members(members, names, avatars, pending, invited, requests, uids):
            // room-shell.access-lost: the member list no longer has you.
            if let me, loaded, !members.isEmpty, !members.contains(me) {
                lost = true
                socket?.stop()
            }
            self.members = members
            self.names.merge(names) { _, new in new }
            self.avatars.merge(avatars) { _, new in new }
            if let uids { self.uids.merge(uids) { _, new in new } }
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
            roomSuggestions = suggestions
        case let .meta(title):
            if let title, !title.isEmpty { self.title = title }
        case let .accessLost(removed):
            lost = removed
            loaded = true
        case let .poll(poll):
            polls[poll.id] = poll
        case let .acks(rows, merge):
            if merge {
                for row in rows {
                    acks.removeAll { $0.msg_id == row.msg_id && $0.email == row.email && $0.name == row.name }
                    acks.append(row)
                }
            } else {
                acks = rows
            }
        case let .receipts(rows, seen):
            receipts = rows
            // web replica reduce.ts: an event without `seen` keeps the room's.
            if let seen { self.seen = seen }
        case let .typing(id, mode, note):
            typing[id] = note ?? mode.map(Self.thinking) ?? String(localized: "pensando…")
        case let .typer(by, thread, start):
            typers[by] = start ? Typer(thread: thread, until: Date().addingTimeInterval(Self.typingTTL)) : nil
            if start { expireTypers() }
        case let .delta(id, text):
            typing[id] = nil
            byID[id]?.text = text
        case let .closed(id, choices):
            byID[id]?.choices = choices
        case let .card(id, card):
            byID[id]?.card = card
        case let .history(id, versions):
            history = (id, versions)
        case let .docVersions(epic, versions):
            // Only the doc on screen's list (web DocumentVersions: `$docVersionList.epic === key`).
            guard (epic ?? "") == docKey else { break }
            docVersions = versions.sorted { $0.ts > $1.ts }
        case let .docVersion(old):
            guard old.epic == docKey else { break }
            oldDoc = old
        case .connections:
            connectionsVersion += 1
        case let .older(thread, messages, more):
            for message in messages { byID[message.id] = message }
            if !more { complete.insert(thread) }
            loadingOlder = false
        case .meChanged, .agents, .reply, .presence, .alert:
            break
        }
    }

    // MARK: Typing (chat.typing-indicator)

    struct Typer: Equatable {
        let thread: String
        let until: Date
    }

    /// A typingStart counts this long; the sender repeats it every `typingRefresh` while it types (web typers.ts).
    static let typingTTL: TimeInterval = 5
    static let typingRefresh: TimeInterval = 3
    /// Who types now, by email, and where.
    private(set) var typers: [String: Typer] = [:]
    @ObservationIgnored private var typingSent: (thread: String, at: Date)?
    /// Sends typing.start / typing.end for a thread; the tests swap it.
    @ObservationIgnored lazy var sendTyping: (_ method: String, _ thread: String) -> Void = { [weak self] method, thread in
        guard let socket = self?.socket else { return }
        Task { try? await socket.send(method, ["thread": thread], timeout: 3) }
    }

    /// "Ana está digitando…" for the thread on screen, never you; nil when nobody types.
    var typingLine: String? {
        let now = Date()
        let names = typers.filter { $0.key != me && $0.value.thread == thread && $0.value.until > now }
            .keys.sorted().map(displayName)
        switch names.count {
        case 0: return nil
        case 1: return String(localized: "\(names[0]) está digitando…")
        case 2: return String(localized: "\(names[0]) e \(names[1]) estão digitando…")
        default: return String(localized: "Várias pessoas estão digitando…")
        }
    }

    /// Drops the typers whose time ran out, once it has: a lost typingEnd leaves nobody typing for more than 5 s.
    private func expireTypers() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((Self.typingTTL + 0.1) * 1_000_000_000))
            guard let self else { return }
            let now = Date()
            if typers.values.contains(where: { $0.until <= now }) { typers = typers.filter { $0.value.until > now } }
        }
    }

    /// After a typing.end, the next typing.start in that thread waits this long: the others drop a start that soon
    /// (web root-room/typers.ts TYPING_QUIET_MS, composer/typing.ts).
    static let typingQuiet: TimeInterval = 1.5
    @ObservationIgnored private var typingEnded: (thread: String, at: Date)?
    @ObservationIgnored private var typingWait: Task<Void, Never>?

    /// The composer's text changed: typing.start at most every 3 s, and not within 1.5 s of a typing.end (it waits
    /// for that time to end); an empty text is a stop.
    func typingEdited(_ text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return typingStopped() }
        let now = Date()
        if typingWait != nil { return }
        if let sent = typingSent, sent.thread == thread, now.timeIntervalSince(sent.at) < Self.typingRefresh { return }
        let thread = thread
        let wait = typingEnded.map { $0.thread == thread ? Self.typingQuiet - now.timeIntervalSince($0.at) : 0 } ?? 0
        guard wait > 0 else { return typingStart(thread) }
        typingWait = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            typingWait = nil
            typingStart(thread)
        }
    }

    private func typingStart(_ thread: String) {
        typingSent = (thread, Date())
        sendTyping("typing.start", thread)
    }

    /// Sent, emptied, left the field, the thread or the room: typing.end, unless the others already forgot the start.
    func typingStopped() {
        typingWait?.cancel()
        typingWait = nil
        guard let sent = typingSent else { return }
        typingSent = nil
        guard Date().timeIntervalSince(sent.at) < Self.typingTTL else { return }
        typingEnded = (sent.thread, Date())
        sendTyping("typing.end", sent.thread)
    }

    // MARK: Actions

    /// navigation.history: the threads opened before this one in this room (web router.ts, Android RoomModel `history`).
    private(set) var threadHistory = ThreadHistory()
    /// The threads panel's open row and its place (HeldRow, decocms/chat#1523).
    var heldRow: HeldRow?

    /// Opens a thread: the server reads it for you, and its newest page comes in
    /// when the room's first frame only had a few of its lines. `record` = it enters the history, so ← returns to the
    /// thread on screen now; false forgets the history (Android `open(record = false)`).
    /// `fromList`: opened from the room's threads list on main, where ← comes back to (decocms/chat#1522).
    func open(_ thread: String, record: Bool = true, fromList: Bool = false) {
        if record { threadHistory.push(from: self.thread, to: thread, fromList: fromList) } else { threadHistory = ThreadHistory() }
        show(thread)
    }

    /// navigation.history: back to the thread before; false when there is none.
    func back() -> Bool {
        guard let thread = threadHistory.pop() else { return false }
        show(thread)
        return true
    }

    private func show(_ thread: String) {
        typingStopped()
        // decocms/chat#1515: the thread on screen is read, its mentions of you with it (web intents.ts `read`); the
        // next /api/me agrees (the room's thread read deletes them).
        waits.removeAll { $0.ref.hasPrefix("m") && [self.thread, thread].contains($0.thread ?? Self.main) }
        self.thread = thread
        unreadThreads.remove(thread)
        unreadCounts.removeValue(forKey: thread)
        replyingTo = nil
        // web root-room/session.ts: opening a thread reads it here (optimisticWaits.hideUnread).
        SentActivity.shared.readLocally()
        guard let socket else { return }
        Task {
            try? await socket.send("thread.open", ["thread": thread])
            if !complete.contains(thread), messages(in: thread).count < 20 {
                try? await socket.send("older", ["thread": thread])
            }
        }
    }

    func loadOlder() {
        if HomeModel.usesSampleData, hasOlder {
            guard thread == RoomModel.main else { complete.insert(thread); return }
            // Samples: pages of 10 older lines in main, five pages deep.
            // From -1001 down: clear of the interactive samples' own negative ids.
            let first = min(messages.first?.id ?? 1, -1000)
            let page = (0 ..< 10).map { i in
                Message(id: first - 1 - i, thread: thread, author: "rafael@deco.cx",
                        ts: (messages.first?.ts ?? 0) - Double(i + 1) * 60000, text: "mensagem antiga \(first - 1 - i)")
            }
            apply(.older(thread: thread, messages: page, more: first - 10 > -1050))
            return
        }
        guard hasOlder, !loadingOlder, let socket else { return }
        loadingOlder = true
        var params: [String: Any] = ["thread": thread]
        if let first = messages.first?.id { params["before"] = first }
        Task {
            do { try await socket.send("older", params) } catch { loadingOlder = false }
        }
    }

    /// Pages back until a linked message is here: ten pages at most, and none when it can't be further up.
    func reach(_ id: Int) async {
        for _ in 0 ..< 10 {
            // A thread just opened may have no message here yet: its newest page comes first.
            guard message(id) == nil, hasOlder, messages.first.map({ $0.id > id }) ?? true else { return }
            loadOlder()
            for _ in 0 ..< 100 where loadingOlder { try? await Task.sleep(nanoseconds: 50_000_000) }
        }
    }

    /// A file by its id: the room's, or one on a message already here.
    func file(_ id: String) -> Message.File? {
        files.first { $0.id == id }.map { Message.File(id: $0.id, name: $0.name, type: $0.type) }
            ?? byID.values.lazy.flatMap(\.files).first { $0.id == id }
    }

    /// Sends the draft (chat.optimistic-send, web composer/outbox.ts): the message shows at once at the end of its
    /// thread, dimmed, and the composer empties; the room's copy (the same client id) takes its place.
    func send() async {
        guard !book.isChatChannel else { return }
        if editing != nil { return await saveEdit() }
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // The app's quotes go first, each its own paragraph (web Composer, chat-android ComposerInbox). A typed reply to your
        // Claude's permission or plan goes as "Negar: …" (composer.agent-ask, web asks.ts askReplyText).
        let answer = ComposerAsks.replyText(parent: replyingTo, text: typed, me: me)
        let text = (threadQuotes.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } + [answer])
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        // web drafts.ts `submit`: uploads first, then the reply, then the length.
        guard uploading == 0 else {
            warn(.limit(ComposerError.text("attachments-pending")))
            return
        }
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard attachments.count <= Self.maxFiles else {
            warn(.limit(ComposerError.text("attachments-limit")))
            return
        }
        // The replied message is gone (deleted since): the draft stays until the reply is cancelled. One not loaded
        // here (an older page) is the room's to judge, as on chat-desktop.
        if let reply = replyingTo, message(reply.id)?.deleted ?? reply.deleted {
            warn(.limit(ComposerError.text("reply-missing")))
            return
        }
        guard text.count <= 4000 else {
            warn(.limit(String(localized: "Mensagem longa demais (máx. 4000).")))
            return
        }
        // The conversation goes to the top of the DM list and Pra você at once (web RoomShell `onsent` → personal `sent`).
        SentActivity.shared.sent(room: book.id, thread: thread)
        if HomeModel.usesSampleData { return await post(text, clientID: UUID().uuidString, replyTo: replyingTo?.id, typed: typed) }
        let item = Outbox.Item(clientID: UUID().uuidString, thread: thread, text: text, replyTo: replyingTo?.id,
                               files: attachments.map { Message.File(id: $0.id, name: $0.name, type: $0.type) },
                               ts: Date().timeIntervalSince1970 * 1000)
        outbox = Outbox.add(outbox, item)
        drafts[thread] = ""
        quotes[thread] = nil
        replyingTo = nil
        attachments = []
        // Not awaited: the composer is free for the next message while this one waits for the room.
        Task { await deliver(item) }
    }

    /// Empty the thread's draft unless the person already typed something new.
    /// `text` is trimmed; the draft usually isn't (the iOS keyboard leaves a
    /// space after autocorrect), so compare trimmed.
    private func clearDraft(thread: String, ifStill text: String) {
        if drafts[thread]?.trimmingCharacters(in: .whitespacesAndNewlines) == text { drafts[thread] = "" }
    }

    /// "Tentar de novo" on a message that did not go: the same client id, so the room keeps one if the first landed.
    func retry(_ clientID: String) async {
        guard var item = outbox.first(where: { $0.clientID == clientID && $0.failed }) else { return }
        item.failed = false
        outbox = Outbox.replace(outbox, item)
        await deliver(item)
    }

    /// "Apagar" on a message that did not go: it leaves this device's outbox (nobody else ever saw it).
    func discard(_ clientID: String) { drop(clientID) }

    private func drop(_ clientID: String) { outbox.removeAll { $0.clientID == clientID } }

    /// The sends in flight (web drafts.ts `sends`): the automatic resend skips them.
    private var delivering: Set<String> = []

    /// Live again (a relaunch, a reconnect): what was sending, or failed on the connection, goes once more by itself
    /// (web drafts.ts `observeRoom`, one automatic retry per message: `retried`).
    private func resendOnce() {
        for item in Outbox.resendable(outbox, inFlight: delivering) {
            var again = item
            again.retried = true
            again.failed = false
            outbox = Outbox.replace(outbox, again)
            Task { await deliver(again) }
        }
    }

    /// The outbox row a timeline row is, if it is one.
    func outgoing(_ message: Message) -> Outbox.Item? {
        guard Outbox.isOutgoing(message), let id = message.clientID else { return nil }
        return outbox.first { $0.clientID == id }
    }

    /// The thread on screen with its unsent messages at the end (chat.optimistic-send).
    var timelineMessages: [Message] { Outbox.withOutbox(messages, outbox, thread: thread, me: me) }

    /// How long a confirmed send waits for its `msg` echo before its row goes anyway (chat-android CONFIRMED_GRACE_MS).
    static let confirmedGrace: TimeInterval = 5

    /// Sends an outbox item. Confirmed: the room's copy replaces it. Not confirmed (no answer, a dropped socket,
    /// offline) or refused: "Não enviada" on its row, with Tentar de novo and Apagar (the warnings standard).
    private func deliver(_ item: Outbox.Item) async {
        delivering.insert(item.clientID)
        defer { delivering.remove(item.clientID) }
        typingStopped()
        let before = sendingAt[item.thread]
        sendingAt[item.thread] = Date().timeIntervalSince1970 * 1000
        do {
            guard let socket else { throw SocketError.offline }
            var params: [String: Any] = ["thread": item.thread, "text": item.text, "client_id": item.clientID]
            if let replyTo = item.replyTo { params["reply_to"] = replyTo }
            if !item.files.isEmpty { params["files"] = item.files.map(\.id) }
            try await socket.send("msg", params)
            if byID.values.contains(where: { $0.clientID == item.clientID }) { return drop(item.clientID) }
            try? await Task.sleep(nanoseconds: UInt64(Self.confirmedGrace * 1_000_000_000))
            drop(item.clientID)
        } catch {
            sendingAt[item.thread] = before
            guard outbox.contains(where: { $0.clientID == item.clientID }) else { return }
            // The warnings standard: every send error stays on its row, "Não enviada · Tentar de novo · Apagar";
            // nothing red under the composer, and the room's reason goes to the log. A refusal is not resent by
            // itself (`retried`); too many calls also says so in the snackbar.
            var failed = item
            failed.failed = true
            if !Outbox.retryable(error) {
                failed.retried = true
                if Snack.rateLimited(error) { warn(.rateLimited) }
            }
            outbox = Outbox.replace(outbox, failed)
        }
    }

    /// Samples only (UI tests): the message lands at once, as the room's copy would. `typed`: the field's part of
    /// `text`, what clears the draft.
    private func post(_ text: String, clientID: String, replyTo: Int?, typed: String? = nil) async {
        typingStopped()
        let thread = thread
        let id = (byID.keys.max() ?? 0) + 1
        byID[id] = Message(id: id, thread: thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000,
                           text: text, replyTo: replyTo,
                           files: attachments.map { Message.File(id: $0.id, name: $0.name, type: $0.type) })
        clearDraft(thread: thread, ifStill: typed ?? text)
        quotes[thread] = nil
        replyingTo = nil
        attachments = []
    }

    /// Any room command; a failure is the snackbar's (the menu or bar it came from has closed). The change itself
    /// comes back as events, like everyone else's. `commandFailed`: it did not go (edit and new thread stay open).
    func command(_ method: String, _ params: [String: Any]) async {
        guard !HomeModel.usesSampleData else { return }
        commandFailed = false
        do {
            guard let socket else { throw SocketError.offline }
            try await socket.send(method, params)
        } catch let SocketError.refused(reason, code) where MessageRefusal.text(method, code: code, reason: reason) != nil {
            // A known refusal says why, in its own sentence, and has nothing to repeat.
            commandFailed = true
            Snack.log.error("\(method, privacy: .public) refused: \(reason, privacy: .public)")
            warn(.refused(MessageRefusal.text(method, code: code, reason: reason) ?? ""))
        } catch {
            // The warnings standard: "Não deu para <ação>." in the snackbar, the raw reason to the log; the same
            // command again on retry.
            commandFailed = true
            warn(error, Self.failure(method), context: method) { [weak self] in
                Task { await self?.command(method, params) }
            }
        }
    }

    /// The last `command` did not go (its failure is in the snackbar).
    @ObservationIgnored private(set) var commandFailed = false

    /// The action of a room command, in the words of a failure: "Não deu para <ação>." (the warnings standard: every
    /// failure names its action).
    nonisolated static func failure(_ method: String) -> String {
        switch method {
        case "msg": String(localized: "Não deu para enviar a mensagem.")
        case "msg.edit": String(localized: "Não deu para editar a mensagem.")
        case "msg.delete": String(localized: "Não deu para apagar a mensagem.")
        case "msg.history": String(localized: "Não deu para abrir o histórico.")
        case "epic": String(localized: "Não deu para criar a thread.")
        case "epic.del", "epic.kill": String(localized: "Não deu para apagar a thread.")
        case "epic.restore": String(localized: "Não deu para desfazer.")
        case "epic.rename": String(localized: "Não deu para renomear a thread.")
        case "epic.status": String(localized: "Não deu para mudar a thread.")
        case "suggestion": String(localized: "Não deu para responder à sugestão.")
        case "pin.add": String(localized: "Não deu para fixar.")
        case "task.toggle", "task.status": String(localized: "Não deu para mudar a tarefa.")
        case "task.add": String(localized: "Não deu para criar a tarefa.")
        case "task.rename", "task.assign": String(localized: "Não deu para salvar a tarefa.")
        case "task.del": String(localized: "Não deu para apagar a tarefa.")
        case "decision.del": String(localized: "Não deu para apagar a decisão.")
        case "reminder.enable": String(localized: "Não deu para mudar o lembrete.")
        case "reminder.delete": String(localized: "Não deu para apagar o lembrete.")
        case "vote": String(localized: "Não deu para votar.")
        case "poll.close": String(localized: "Não deu para encerrar a votação.")
        case "poll.create": String(localized: "Não deu para criar a votação.")
        case "doc": String(localized: "Não deu para salvar o doc.")
        case "doc.get", "doc.versions", "doc.version": String(localized: "Não deu para abrir o doc.")
        case "files.get": String(localized: "Não deu para carregar os arquivos.")
        default: String(localized: "Não deu para concluir a ação.")
        }
    }

    // MARK: Snackbar (Snack.swift)

    /// Shows a snackbar, replacing the one on screen. `retry`: "Tentar de novo", where the kind carries it.
    func warn(_ kind: Snack.Kind, retry: (() -> Void)? = nil) {
        guard kind == .connection else { return show(Snack(kind, retry: retry)) }
        // An action that failed offline: the chip says "Sem conexão" now, not a snackbar.
        guard !connected else { return }
        offlineTimer?.cancel()
        link = .offline
    }

    /// The snackbar's ✕.
    func dismissSnack() {
        snackTimer?.cancel()
        snack = nil
    }

    /// A failed action in the snackbar (the one translator, ErrorText): "Muitas tentativas", a known refusal, or
    /// `failure` ("Não deu para <ação>."). Offline is the connection's line while the socket is down; with the socket
    /// up it is the action's own failure. The raw error goes to the log with `context`.
    func warn(_ error: Error, _ failure: String, context: String, retry: (() -> Void)? = nil) {
        let kind = Snack.kind(for: error, fallback: .failed(failure), context: context)
        warn(kind == .connection && connected ? .failed(failure) : kind, retry: retry)
    }

    private func show(_ new: Snack) {
        snackTimer?.cancel()
        snack = new
        guard let life = Snack.life(new.kind) else { return }
        let id = new.id
        snackTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(life * 1_000_000_000))
            guard !Task.isCancelled, let self, self.snack?.id == id else { return }
            self.snack = nil
        }
    }

    /// The chip's "Tentar de novo": reconnects now instead of after the socket's backoff, and says "Reconectando…"
    /// again until it is back or another 15 s pass.
    func reconnect() {
        socket?.retryNow()
        watchDrop(after: 0)
    }

    /// The room's socket went down or came back (ds-aviso's chip): down for `Snack.connectionDelay` says
    /// "Reconectando…", for `Snack.offlineAfter` "Sem conexão · Tentar de novo"; back says "Conectado" for 2 s only
    /// when "Sem conexão" showed, else the chip just goes.
    private func connectionChanged(_ up: Bool) {
        offlineTimer?.cancel()
        if up {
            guard link == .offline else { link = nil; return }
            link = .back
            offlineTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self, self.link == .back else { return }
                self.link = nil
            }
            return
        }
        watchDrop(after: Snack.connectionDelay)
    }

    private func watchDrop(after delay: TimeInterval) {
        offlineTimer?.cancel()
        offlineTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, !self.connected else { return }
            self.link = .reconnecting
            try? await Task.sleep(nanoseconds: UInt64((Snack.offlineAfter - Snack.connectionDelay) * 1_000_000_000))
            guard !Task.isCancelled, !self.connected else { return }
            self.link = .offline
        }
    }

    func fetchDoc(epic: String?) async {
        if HomeModel.usesSampleData {
            let name = epic.flatMap { id in epics.first { $0.id == id }?.title } ?? title
            let card = #"{"root":"c","elements":{"c":{"type":"Card","props":{"title":"Placar"},"children":["t"]},"t":{"type":"Text","props":{"content":"75 ok"}}}}"#
            docs[epic ?? ""] = docs[epic ?? ""] ?? "# \(name)\n\nO que entrega e pra quem.\n\n- Login\n- Salas\n  - [x] lista\n  - [ ] não lidas\n\n## Placar\n\n| Épico | iOS |\n|---|---|\n| Base | ✅ |\n| Home | 🟡 |\n\n> Medido contra o web.\n\n---\n\n```mermaid\ngraph TD; Login-->Salas\n```\n\n```card\n\(card)\n```\n\n[[app:room/placar]]"
            return
        }
        await command("doc.get", epic.map { ["epic": $0] } ?? [:])
    }

    func fetchFiles() async { await command("files.get", [:]) }

    // MARK: Docs (documents.*)

    /// The doc key for the open thread: "" is the room's own doc.
    var docKey: String { thread == RoomModel.main ? "" : thread }

    /// Saves the whole text; the server doesn't echo it to us, so read it back.
    func saveDoc(_ text: String) async {
        let epic = docKey.isEmpty ? nil : docKey
        if HomeModel.usesSampleData { docs[docKey] = text; return }
        var params: [String: Any] = ["text": text]
        if let epic { params["epic"] = epic }
        await command("doc", params)
        await command("doc.get", epic.map { ["epic": $0] } ?? [:])
    }

    func fetchDocVersions() async {
        if HomeModel.usesSampleData {
            let now = Date().timeIntervalSince1970 * 1000
            docVersions = [DocVersion(id: 7, by: ["agent"], ts: now - 600_000, size: 300, msg_id: 3),
                           DocVersion(id: 1, by: ["gui@deco.cx"], ts: now - 3_600_000, size: 120, msg_id: 2)]
            return
        }
        await command("doc.versions", docKey.isEmpty ? [:] : ["epic": docKey])
    }

    func openDocVersion(_ version: DocVersion) async {
        if HomeModel.usesSampleData {
            oldDoc = OldDoc(id: version.id, epic: docKey, text: "# Versão antiga\n\nO texto de antes.", by: version.by,
                            msgID: version.msg_id, ts: version.ts)
            return
        }
        await command("doc.version", ["id": version.id])
    }

    func closeOldDoc() { oldDoc = nil }

    /// Restaurar (web DocumentVersions.restore): the old text becomes the live doc, itself a new version.
    func restoreOldDoc() async {
        guard let old = oldDoc, old.epic == docKey else { return }
        oldDoc = nil
        await saveDoc(old.text)
        await fetchDocVersions()
    }

    // MARK: Files (pins.add-remove from Arquivos)

    /// The pin of a room file, if it is pinned.
    func pin(ofFile id: String) -> Pin? { pins.first { $0.kind == "file" && $0.ref == id } }

    /// "Fixar na lateral" / "Desafixar" (web Files.svelte): the file in Fixados, or out of it.
    func togglePin(file: Attachment) async {
        if let pin = pin(ofFile: file.id) { await unpin(pin); return }
        let title = String((file.name as NSString).lastPathComponent.prefix(80))
        if HomeModel.usesSampleData {
            pins.append(Pin(id: UUID().uuidString, kind: "file", ref: file.id, title: title))
            return
        }
        await command("pin.add", ["kind": "file", "ref": file.id, "title": title])
    }

    // MARK: Tasks (tasks.*)

    private func changeTask(_ id: String, in epic: String, _ change: (inout [Epic.Task]) -> Void) {
        guard let i = roomEpics.firstIndex(where: { $0.id == epic }) else { return }
        var tasks = roomEpics[i].tasks
        change(&tasks)
        let e = roomEpics[i]
        var updated = Epic(id: e.id, title: e.title, tasks: tasks, owner: e.owner, status: e.status, done: e.done,
                           created: e.created, fromMsg: e.fromMsg, parent: e.parent)
        updated.last = e.last
        updated.prod = e.prod
        updated.broadcast = e.broadcast
        roomEpics[i] = updated
    }

    func toggle(_ task: Epic.Task, in epic: String) async {
        if HomeModel.usesSampleData {
            changeTask(task.id, in: epic) { list in
                if let j = list.firstIndex(where: { $0.id == task.id }) {
                    list[j] = Epic.Task(id: task.id, title: task.title, done: !task.done, owner: task.owner, due: task.due)
                }
            }
            return
        }
        await command("task.toggle", ["id": task.id])
    }

    func addTask(_ title: String, to epic: String) async {
        if HomeModel.usesSampleData {
            changeTask("", in: epic) { $0.append(Epic.Task(id: UUID().uuidString, title: title, done: false, owner: nil)) }
            return
        }
        await command("task.add", ["epic": epic, "title": title])
    }

    func updateTask(_ task: Epic.Task, in epic: String, title: String, owner: String?, due: String?) async {
        if HomeModel.usesSampleData {
            changeTask(task.id, in: epic) { list in
                if let j = list.firstIndex(where: { $0.id == task.id }) {
                    list[j] = Epic.Task(id: task.id, title: title, done: task.done, owner: owner, due: due)
                }
            }
            return
        }
        if title != task.title { await command("task.rename", ["id": task.id, "title": title]) }
        if owner != task.owner || due != task.due {
            var params: [String: Any] = ["id": task.id]
            params["owner"] = owner ?? NSNull()
            params["due"] = due ?? NSNull()
            await command("task.assign", params)
        }
    }

    func deleteTask(_ task: Epic.Task, in epic: String) async {
        if HomeModel.usesSampleData { changeTask(task.id, in: epic) { $0.removeAll { $0.id == task.id } }; return }
        await command("task.del", ["id": task.id])
    }

    // MARK: Reminders (reminders.edit)

    /// Saves `reminders/<name>.md`; the server parses its schedule from the text.
    func saveReminder(name: String, text: String, api: ChatAPI) async -> String? {
        let file = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".md", with: "")
            .replacingOccurrences(of: "/", with: "-")
        guard !file.isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            return String(localized: "Dê um nome e um texto ao lembrete.")
        }
        if HomeModel.usesSampleData {
            if let i = reminders.firstIndex(where: { $0.name == file }) {
                let r = reminders[i]
                reminders[i] = Reminder(id: r.id, name: file, text: text, owner: r.owner, enabled: r.enabled, every: r.every,
                                        cron: r.cron, next_at: r.next_at)
                return nil
            }
            reminders.append(Reminder(id: UUID().uuidString, name: file, text: text, owner: me ?? "", enabled: true,
                                      every: nil, cron: nil, next_at: Date().timeIntervalSince1970 * 1000 + 86_400_000))
            return nil
        }
        do {
            // The server's reading of the schedule ("runs too often…") is for the log; the form says it in one rule.
            guard let refusal = try await api.uploadReminder(book.id, name: file, text: text) else { return nil }
            Snack.log.error("reminder refused: \(refusal, privacy: .public)")
            return String(localized: "Não deu para entender quando lembrar. Reescreva o texto.")
        } catch {
            return ErrorText.say(error, String(localized: "Não deu para salvar o lembrete."), context: "reminder")
        }
    }

    /// Thread status (room-sidebar.status, thread-menu): todo, doing, review, done.
    func setStatus(_ epic: String, _ status: String) async {
        if HomeModel.usesSampleData, let i = roomEpics.firstIndex(where: { $0.id == epic }) {
            let e = roomEpics[i]
            var updated = Epic(id: e.id, title: e.title, tasks: e.tasks, owner: e.owner, status: status, done: status == "done",
                               created: e.created, fromMsg: e.fromMsg, parent: e.parent)
            updated.broadcast = e.broadcast
            roomEpics[i] = updated
            return
        }
        // Drawn at once (web room-sidebar/session.ts `edit`): refused rolls back with its error; answered (or lost)
        // stays until the room's copy shows it, or `Optimistic.confirmSeconds`.
        statusing[epic] = status
        // The menu has closed: a refusal is the snackbar's, with the action's words (web threadActions.ts
        // `toggleThreadDone`), and "Tentar de novo" sets it again.
        let failure = switch status {
        case "done": String(localized: "Não deu para marcar como feita.")
        case "todo": String(localized: "Não deu para reabrir a thread.")
        default: Self.failure("epic.status")
        }
        if await mutate("epic.status", ["id": epic, "status": status, "via": "menu"], failure: failure,
                        retry: { [weak self] in Task { await self?.setStatus(epic, status) } }) {
            backstop { if $0.statusing[epic] == status { $0.statusing[epic] = nil } }
        } else {
            if statusing[epic] == status { statusing[epic] = nil }
        }
    }

    /// A broadcast's "Marcar como feito" / "Ciente" (Broadcast.swift): the thread done, as its recipient
    /// (`via: "broadcast"`). Shown done at once; a refusal brings the button back with the room's notice.
    func markBroadcastDone(_ epic: String) async {
        guard let i = roomEpics.firstIndex(where: { $0.id == epic }) else { return }
        let before = roomEpics[i]
        var updated = Epic(id: before.id, title: before.title, tasks: before.tasks, owner: before.owner, status: "done",
                           done: true, created: before.created, fromMsg: before.fromMsg, parent: before.parent)
        updated.last = before.last
        updated.prod = before.prod
        updated.files = before.files
        updated.canKill = before.canKill
        updated.pinned = before.pinned
        updated.broadcast = before.broadcast
        roomEpics[i] = updated
        if await !taken("epic.status", ["id": epic, "status": "done", "via": "broadcast"]) {
            if let j = roomEpics.firstIndex(where: { $0.id == epic }) { roomEpics[j] = before }
            // The button is back on screen: the failure shows next to it (BroadcastBar, `broadcastFailed`).
            broadcastFailed = epic
        } else if broadcastFailed == epic {
            broadcastFailed = nil
        }
    }

    /// Accept (your agent is asked to make it) or dismiss a suggestion from chat (web room-sidebar/session.ts
    /// `suggestion`): it leaves the list at once; a refused one comes back and says so in the snackbar (its sheet has
    /// closed); an answered or lost one stays hidden until the room's copy drops it, or `Optimistic.confirmSeconds`.
    /// False when the room refused it.
    @discardableResult func answer(_ suggestion: Suggestion, accept: Bool) async -> Bool {
        guard let index = roomSuggestions.firstIndex(of: suggestion), !answering.contains(suggestion) else { return false }
        if HomeModel.usesSampleData { roomSuggestions.remove(at: index); return true }
        answering.append(suggestion)
        let expected: [String: Any] = ["title": suggestion.title, "tasks": suggestion.tasks, "why": suggestion.why as Any]
        let taken = await mutate("suggestion", ["i": index, "expected": expected.compactMapValues { $0 is NSNull ? nil : $0 },
                                                "accept": accept], failure: Self.failure("suggestion"),
                                 retry: { [weak self] in Task { await self?.answer(suggestion, accept: accept) } })
        if taken {
            backstop { $0.answering.removeAll { $0 == suggestion } }
        } else {
            answering.removeAll { $0 == suggestion }
        }
        return taken
    }

    /// The room's copy confirms an answered suggestion once it no longer has it.
    private func settleSuggestions() {
        let still = answering.filter(roomSuggestions.contains)
        if still != answering { answering = still } else { drawSuggestions() }
    }

    private func drawSuggestions() {
        let drawn = roomSuggestions.filter { !answering.contains($0) }
        if drawn != suggestions { suggestions = drawn }
    }

    /// A link that can be pinned: http(s). The form says so under its field (PinsPane).
    nonisolated static func pinnable(_ url: String) -> Bool {
        URL(string: url.trimmingCharacters(in: .whitespaces))?.scheme?.hasPrefix("http") == true
    }

    /// pins.add-remove: a link, with an optional name.
    func pin(url: String, title: String) async {
        let ref = url.trimmingCharacters(in: .whitespaces)
        guard Self.pinnable(ref) else { return }
        let name = title.trimmingCharacters(in: .whitespaces)
        if HomeModel.usesSampleData {
            pins.append(Pin(id: UUID().uuidString, kind: "link", ref: ref, title: name.isEmpty ? nil : name))
            return
        }
        var params: [String: Any] = ["kind": "link", "ref": ref]
        if !name.isEmpty { params["title"] = String(name.prefix(80)) }
        await pinCommand("pin.add", params)
    }

    func unpin(_ pin: Pin) async {
        if HomeModel.usesSampleData { pins.removeAll { $0.id == pin.id }; return }
        await pinCommand("pin.del", ["id": pin.id])
    }

    /// A pin change (web pins/session.ts `sendPinCommand`): one at a time, "Aguardando confirmação…" while it goes; one
    /// that did not go says why, with "Confira os fixados" when its answer was lost (it may have run).
    private func pinCommand(_ method: String, _ params: [String: Any]) async {
        guard !pinsPending else { return }
        pinsPending = true
        defer { pinsPending = false }
        do {
            try await request(method, params)
            pinIssue = nil
        } catch {
            let issue = Optimistic.pinIssue(error, method: method)
            pinRetry = issue.retry ? { [weak self] in Task { await self?.pinCommand(method, params) } } : nil
            pinIssue = issue.text
        }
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

    // MARK: Pra você from the server (web room-shell/RoomScene.svelte `createApplicationInbox(services, undefined,
    // roomId)`, application/inbox.ts, room-sidebar/inbox.ts `scopedForYou`)

    /// The room's "Pra você" as the server reads it (`GET /api/inbox/threads?room=`, src/forYou.ts): the thread ids in
    /// the pages read so far, whether they hold every one (`scope_complete`) and the next page's cursor.
    struct ForYouScope: Equatable {
        var ids: Set<String> = []
        var complete = false
        var next: String?
        /// Pages of the local preview drawn past the first (web InboxList `localPages`).
        var previewPages = 0
        var paging = false
    }

    /// nil: no server read (sample data, a conversation): the local rule alone, as the web's list without a scope.
    private(set) var forYouScope: ForYouScope?
    @ObservationIgnored private var forYouAPI: ChatAPI?
    @ObservationIgnored private var forYouTicket = 0
    @ObservationIgnored private var forYouAgain: Task<Void, Never>?
    /// web application/inbox.ts INBOX_PAGE: a page of the server's list, and of the local preview.
    static let forYouPage = 10
    /// web application/inbox.ts THREADS_AGAIN_MS: a change that may move a thread in or out reads the list again
    /// this long after, once per burst.
    static let forYouAgainNanos: UInt64 = 2_000_000_000

    /// A row's bold in the panel: ThreadBold, as every list of threads (web room-scope `boldIn`). The room knows whether
    /// you saw a thread's newest line (`unreadThreads`), so its read point is just before or at that line (web facts.ts).
    func isBold(_ thread: String) -> Bool {
        ThreadBold.bold(red: unreadForYou(in: thread), lastID: 1, readID: unreadThreads.contains(thread) ? 0 : 1,
                        dismissed: dismissedThreads.contains(thread))
    }

    /// The threads this phone sees as for you (web room-sidebar/inbox.ts row `forYou`): you wrote in it or your agent
    /// was asked there, or the room's snapshot says it follows you (else you own it or a task in it). Open and not
    /// dismissed. What waits on you (`need`) is apart: `waitingForYou`.
    private func locallyForYou(_ me: String) -> Set<String> {
        let agent = "\(me)#agent"
        let active = Set(byID.values.lazy.filter { message in
            !message.deleted && (message.author == me || message.reactions.values.contains { $0.contains(agent) })
        }.map(\.thread))
        return Set(epics.filter { epic in
            if active.contains(epic.id) { return true }
            if let serverThreadsForYou { return serverThreadsForYou[epic.id]?.isEmpty == false }
            return epic.owner == me || epic.tasks.contains { !$0.done && $0.owner == me }
        }.map(\.id))
    }

    private var waitingForYou: Set<String> { Set(waits.map { $0.thread ?? Self.main }) }

    /// web room-sidebar/inbox.ts `scopedForYouPreview`: while the server's pages may miss some (scope not complete,
    /// its first read not back, a failed read), the newest threads for you here, a page (or as many as scrolled to)
    /// in the list's order; nothing once the scope is complete.
    private func forYouPreview(_ open: [Epic], local: Set<String>, waiting: Set<String>,
                               scope: ForYouScope) -> (ids: Set<String>, more: Bool) {
        guard !scope.complete else { return ([], false) }
        let candidates = threadsByLatestActivity(open.filter {
            local.contains($0.id) && !waiting.contains($0.id)
        })
        let limit = Self.forYouPage * (1 + scope.previewPages)
        return (Set(candidates.prefix(limit).map(\.id)), candidates.count > limit)
    }

    /// The room's "Pra você" (web room-sidebar/inbox.ts `scopedForYou`): open, not dismissed (a "Não tenho interesse"
    /// hides it at once, before the server agrees), and the server lists it, or it waits on you, or it is in the
    /// local preview. Without a server scope, the local rule alone.
    var threadsForYou: [Epic] {
        guard let me else { return [] }
        let waiting = waitingForYou
        let local = locallyForYou(me)
        let open = epics.filter { !$0.isDone && !dismissedThreads.contains($0.id) }
        guard let scope = forYouScope else {
            return threadsByLatestActivity(open.filter { waiting.contains($0.id) || local.contains($0.id) })
        }
        let preview = forYouPreview(open, local: local, waiting: waiting, scope: scope).ids
        return threadsByLatestActivity(open.filter {
            scope.ids.contains($0.id) || waiting.contains($0.id) || preview.contains($0.id)
        })
    }

    /// The list's foot can bring more: the local preview has more rows to draw, or the server another page.
    var forYouHasMore: Bool {
        guard let me, let scope = forYouScope, !scope.paging else { return false }
        if scope.next != nil { return true }
        let open = epics.filter { !$0.isDone && !dismissedThreads.contains($0.id) }
        return forYouPreview(open, local: locallyForYou(me), waiting: waitingForYou, scope: scope).more
    }

    /// Reads the room's "Pra você" from the server (web application/inbox.ts `refresh`): as many as already read (a
    /// page at least, 50 at most), so a read after a change keeps the pages you scrolled to. A failed read keeps what
    /// was there, and the preview fills in.
    func readForYou(_ api: ChatAPI? = nil) async {
        if let api { forYouAPI = api }
        guard !HomeModel.usesSampleData, !book.isConversation, let api = forYouAPI else { return }
        forYouAgain?.cancel()
        forYouAgain = nil
        forYouTicket += 1
        let ticket = forYouTicket
        if forYouScope == nil { forYouScope = ForYouScope() }
        let shown = forYouScope?.ids.count ?? 0
        guard let page = try? await api.inboxThreads(limit: min(50, max(Self.forYouPage, shown)), room: book.id),
              ticket == forYouTicket else {
            if ticket == forYouTicket { forYouScope?.paging = false }
            return
        }
        let rows = page.threads.filter { $0.book_id == book.id }
        let matches = rows.count == page.threads.count
        forYouScope?.ids = Set(rows.map(\.thread))
        forYouScope?.next = matches ? page.next : nil
        forYouScope?.complete = matches && page.scope_complete == true
        forYouScope?.paging = false
    }

    /// web application/inbox.ts `refreshSoon`: what waits on you changed, or your follow of a thread here did.
    func readForYouSoon() {
        guard forYouScope != nil else { return }
        forYouAgain?.cancel()
        forYouAgain = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.forYouAgainNanos)
            guard !Task.isCancelled, let self else { return }
            forYouAgain = nil // readForYou cancels a pending read: not this one
            await readForYou()
        }
    }

    /// The list's foot came into view (web InboxList: first more of the local preview, then the server's next page,
    /// application/inbox.ts `loadMore`, whose rows join the list once each).
    func moreForYou() async {
        guard let me, let scope = forYouScope, !scope.paging else { return }
        let open = epics.filter { !$0.isDone && !dismissedThreads.contains($0.id) }
        if forYouPreview(open, local: locallyForYou(me), waiting: waitingForYou, scope: scope).more {
            forYouScope?.previewPages += 1
            return
        }
        guard let cursor = scope.next, let api = forYouAPI else { return }
        let ticket = forYouTicket
        forYouScope?.paging = true
        let page = try? await api.inboxThreads(limit: Self.forYouPage, cursor: cursor, room: book.id)
        guard ticket == forYouTicket else { return }
        forYouScope?.paging = false
        guard let page else { return }
        let rows = page.threads.filter { $0.book_id == book.id }
        let matches = rows.count == page.threads.count
        forYouScope?.ids.formUnion(rows.map(\.thread))
        forYouScope?.next = matches ? page.next : nil
        forYouScope?.complete = matches && page.scope_complete == true
    }

    /// Each thread's last line (not deleted, not a quiet notice), for the threads panel's rows.
    func lastByThread() -> [String: Message] {
        var last: [String: Message] = [:]
        for message in byID.values where !message.deleted && !message.quiet {
            if let seen = last[message.thread], seen.ts >= message.ts { continue }
            last[message.thread] = message
        }
        return last
    }

    /// A thread's facts for the panel's pills (web InboxList `facts`, list-pills/model.ts): unread when bold or with a
    /// red number, waiting on you when it asks you (`need`, not done, not dismissed), open when not done.
    func pillFacts(_ epic: Epic) -> ListRowFacts {
        ListRowFacts(at: epic.last ?? epic.created, unread: isBold(epic.id) || unreadForYou(in: epic.id) > 0,
                     waitsOnYou: waitingForYou.contains(epic.id) && !epic.isDone && !dismissedThreads.contains(epic.id),
                     open: !epic.isDone)
    }

    func threadsByLatestActivity(_ threads: [Epic]) -> [Epic] {
        var latestMessage: [String: Double] = [:]
        for message in byID.values {
            latestMessage[message.thread] = max(latestMessage[message.thread] ?? 0, message.ts)
        }
        return threads.map { epic in
            let created = epic.created < 1e12 ? epic.created * 1000 : epic.created
            let last = epic.last ?? 0
            let serverActivity = last < 1e12 ? last * 1000 : last
            return (epic: epic, activity: max(created, serverActivity, latestMessage[epic.id] ?? 0,
                                              sendingAt[epic.id] ?? 0))
        }.sorted { $0.activity > $1.activity }.map(\.epic)
    }

    func nested(_ list: [Epic]) -> [(epic: Epic, depth: Int)] {
        let ids = Set(list.map(\.id))
        func children(of id: String?, depth: Int) -> [(Epic, Int)] {
            list.filter { ($0.parent.flatMap { ids.contains($0) ? $0 : nil }) == id }
                .flatMap { [($0, depth)] + children(of: $0.id, depth: depth + 1) }
        }
        return children(of: nil, depth: 0).map { (epic: $0.0, depth: $0.1) }
    }

    var unreadCounts: [String: Int] = [:]

    func unreadForYou(in thread: String) -> Int { thread == self.thread ? 0 : unreadCounts[thread, default: 0] }

    // MARK: Message actions (epic 4)

    func isMine(_ message: Message) -> Bool { message.author == me && !message.isAgent }

    /// You wrote in this room (a line of yours, not your agent's, among the ones loaded).
    var wroteHere: Bool { byID.values.contains { isMine($0) } }

    /// Delete: yours, and your own agents' messages (stored with your email as author), never another person's, owner
    /// or not; not the message a thread started from (web Message.svelte `canDelete`, chat#1446).
    func canDelete(_ message: Message) -> Bool {
        !book.isChatChannel && me != nil && message.author == me && !message.deleted && threadStarted(by: message) == nil
    }

    /// The thread a message started, if any: "Abrir thread" in its menu (web model.ts threadFrom).
    func threadStarted(by message: Message) -> Epic? { epics.first { $0.fromMsg == message.id } }

    /// Histórico: only the room's owner, on an edited or deleted message (web Message.svelte `history`); the server
    /// refuses anyone else ("only the room owner sees a message's history").
    func canSeeHistory(_ message: Message) -> Bool { me != nil && book.owner == me && (message.edited || message.deleted) }

    func startEditing(_ message: Message) {
        editing = message
        replyingTo = nil
        draft = message.text
    }

    func cancelEditing() {
        editing = nil
        draft = ""
    }

    /// Saves the edit; the room answers with `msgEdit` and the line shows (editada).
    func saveEdit() async {
        guard let message = editing else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if HomeModel.usesSampleData {
            apply(.edited(id: message.id, text: text, deleted: false))
        } else {
            await command("msg.edit", ["id": message.id, "text": text])
            guard !commandFailed else { return }
        }
        editing = nil
        draft = ""
    }

    func delete(_ message: Message) async {
        if HomeModel.usesSampleData { apply(.edited(id: message.id, text: "", deleted: true)); return }
        await command("msg.delete", ["id": message.id])
    }

    /// Makes a thread from the message and opens it at once; Desfazer for 5 s.
    func createThread(from message: Message) async {
        let id = String(format: "%08x", UInt32.random(in: 0 ... UInt32.max))
        let title = String(String.strippingMarkdownForPreview(message.text).prefix(60))
        let thread = title.isEmpty ? String(localized: "Nova thread") : title
        if HomeModel.usesSampleData {
            roomEpics.append(Epic(id: id, title: thread, owner: me, created: Date().timeIntervalSince1970 * 1000, fromMsg: message.id))
        } else {
            await command("epic", ["title": thread, "from": message.id, "id": id])
            guard !commandFailed else { return }
        }
        madeThread = id
        open(id)
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if madeThread == id { madeThread = nil }
        }
    }

    /// The threads panel's + (web room-sidebar/RoomNewThread.svelte, decocms/chat#1564, msg 4765): Nova thread in this
    /// room from its first message. It sends the room's own commands, as "Criar thread" does: `epic` (its title is the
    /// start of the text), then `msg` in that thread. The new thread's id, or nil when the room refused (the caller
    /// says "Não deu para criar a thread.").
    func newThread(_ text: String) async -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // One id per try: a retry of a lost answer does not make a second thread.
        let id = String(format: "%08x", UInt32.random(in: 0 ... UInt32.max))
        let title = String(String.strippingMarkdownForPreview(text).prefix(60))
        let name = title.isEmpty ? String(localized: "Nova thread") : title
        if HomeModel.usesSampleData {
            roomEpics.append(Epic(id: id, title: name, owner: me, created: Date().timeIntervalSince1970 * 1000))
            let message = (byID.keys.max() ?? 0) + 1
            byID[message] = Message(id: message, thread: id, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000, text: text)
            return id
        }
        guard let socket else { return nil }
        do {
            try await socket.send("epic", ["title": name, "id": id])
            try await socket.send("msg", ["thread": id, "text": text, "client_id": UUID().uuidString])
        } catch {
            return nil
        }
        SentActivity.shared.sent(room: book.id, thread: id)
        return id
    }

    /// Only a member makes a thread here (web Sidebar `room.members.includes(room.me)`).
    var canMakeThread: Bool { me.map(members.contains) ?? false }

    func undoThread() async {
        guard let id = madeThread else { return }
        madeThread = nil
        open(RoomModel.main)
        threadHistory.forget(id)
        if HomeModel.usesSampleData { roomEpics.removeAll { $0.id == id }; return }
        await command("epic.del", ["id": id])
    }

    // MARK: Delete and rename a thread (room-sidebar.kill-thread, room-shell.rename-thread)

    /// The room's call chat (shared/call.ts `CALL_THREAD`): it has no title to rename.
    nonisolated static let callChat = "call"
    /// The longest thread title: the web's field takes 200 (UTF-16 units); the server cuts at 200 after trimming.
    nonisolated static let titleLimit = 200
    /// How long "Thread deletada · Desfazer" stays (web `THREAD_KILL_UNDO_MS`); the tests shorten it.
    @ObservationIgnored var undoWindow: TimeInterval = 5
    /// How long a notice without "Desfazer" stays (RoomNotice); the sample room's UI test lengthens it.
    @ObservationIgnored var noticeLife: TimeInterval = 3

    struct NoticeUndo: Equatable {
        let thread: String
        let token = UUID()
    }

    /// Sends one room command and throws its refusal; the tests swap it. With samples, the sample room answers.
    @ObservationIgnored lazy var request: (_ method: String, _ params: [String: Any]) async throws -> Void = { [weak self] method, params in
        guard let self else { throw SocketError.offline }
        if HomeModel.usesSampleData { return try self.sampleAnswer(method, params) }
        guard let socket = self.socket else { throw SocketError.offline }
        try await socket.send(method, params)
    }

    /// Who sees "Deletar thread" on this thread (shared/threadKill.ts `canKillThread`).
    func canKill(_ epic: Epic) -> Bool { Epic.canKill(epic, me: me) }

    /// Who can rename the open thread (web threadActions.ts `canRenameThread`): a member of the room, in a thread of its
    /// list; not the main conversation nor the call's chat.
    var canRenameThread: Bool { Self.canRename(thread: thread, me: me, members: members, epics: epics) }

    nonisolated static func canRename(thread: String, me: String?, members: [String], epics: [Epic]) -> Bool {
        thread != main && thread != callChat && members.contains(me ?? "") && epics.contains { $0.id == thread }
    }

    /// The title to send, or nil when there is nothing to save (web threadActions.ts `renamedTitle`): empty, only
    /// spaces, or the title shown now (also trimmed).
    nonisolated static func renamedTitle(_ draft: String, shown: String) -> String? {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty || title == shown.trimmingCharacters(in: .whitespacesAndNewlines) ? nil : title
    }

    /// What the rename field keeps: at most `titleLimit` UTF-16 units (the web's `maxlength`), whole characters.
    nonisolated static func clamped(_ draft: String) -> String {
        var text = draft
        while text.utf16.count > titleLimit { text.removeLast() }
        return text
    }

    /// An epicsPatch over the room's copy (as the desktop's live.rs): `changed` replaces those threads, and the list
    /// is rebuilt in `order`; a thread not in it is gone.
    nonisolated static func patched(_ epics: [Epic], changed: [Epic], order: [String]) -> [Epic] {
        var have = Dictionary(epics.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for epic in changed { have[epic.id] = epic }
        return order.compactMap { have[$0] }
    }

    /// "Deletar thread" (web threadActions.ts `killThread`): no confirmation. The row goes at once and `epic.kill`
    /// goes to the room; the open thread leaves for main; "Thread deletada · Desfazer" for `undoWindow`. A refused one
    /// comes back and says so. `via`: "menu" (the row's long press), "card" (the
    /// thread card's, web ThreadCards) or "header" (the open thread's ⋮).
    func killThread(_ id: String, via: String) async {
        guard let epic = epics.first(where: { $0.id == id }), canKill(epic) else { return }
        killing.insert(id)
        if thread == id { open(Self.main) }
        threadHistory.forget(id)
        sayKill(String(localized: "Thread deletada"), undo: id)
        // The menu has closed: a refusal is the snackbar's ("Não deu para apagar a thread." · Tentar de novo), and the
        // "Thread deletada" notice goes.
        if await !mutate("epic.kill", ["id": id, "via": via], failure: Self.failure("epic.kill"),
                         retry: { [weak self] in Task { await self?.killThread(id, via: via) } }) {
            killing.remove(id)
            if noticeOfKill { notice = nil }
        } else {
            backstop { $0.killing.remove(id) }
        }
    }

    /// "Desfazer": the notice goes and `epic.restore` is sent. The thread comes back with the room's next list; it
    /// isn't opened again.
    func undoKill() async {
        guard let undo = noticeUndo else { return }
        notice = nil
        killing.remove(undo.thread)
        do {
            try await request("epic.restore", ["id": undo.thread])
            sayKill(String(localized: "Thread de volta"))
        } catch where Optimistic.classify(error) != .refused {
            sayKill(String(localized: "Thread de volta"))
        } catch {
            // "Desfazer" has gone with its notice: the snackbar says so ("Tentar de novo" sends the restore again).
            let thread = undo.thread
            warn(error, Self.failure("epic.restore"), context: "epic.restore") { [weak self] in
                Task { await self?.restore(thread) }
            }
        }
    }

    /// "Tentar de novo" after a "Desfazer" that did not go.
    private func restore(_ thread: String) async {
        noticeUndo = NoticeUndo(thread: thread)
        await undoKill()
    }

    /// "Não tenho interesse" is in a thread's menu (web Sidebar.svelte ThreadMenu `ondismiss`): an open thread, you a
    /// member, not dismissed already.
    /// room-sidebar.thread-card-news (web room-sidebar/inbox.ts `followsThread`): you follow the thread, so its card
    /// shows "N novas" (ThreadCardNews.follows). Its first line, the message it came from, counts too.
    func follows(_ epic: Epic, origin: URL?) -> Bool {
        guard let me else { return false }
        var lines = messages(in: epic.id)
        if let from = epic.fromMsg, let first = byID[from], first.thread != epic.id { lines.insert(first, at: 0) }
        let handle = handles[me], uid = uids[me]
        return ThreadCardNews.follows(
            me: me, done: epic.isDone, dismissed: dismissedThreads.contains(epic.id), owner: epic.owner,
            listed: serverThreadsForYou?[epic.id]?.isEmpty == false,
            lines: lines.map { line in
                ThreadCardNews.Line(id: line.id, author: line.author, agent: line.isAgent,
                                    mentionsYou: RowAttention.mentions(line, reader: me, handle: handle, uid: uid, origin: origin),
                                    deleted: line.deleted)
            })
    }

    func canDismiss(_ epic: Epic) -> Bool {
        !epic.isDone && members.contains(me ?? "") && !dismissedThreads.contains(epic.id)
    }

    /// What you had seen of a thread (web InboxList `row.lastId`): its newest line here; 0 with a draft in it.
    func seenID(in thread: String) -> Int {
        if drafts[thread]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false { return 0 }
        return byID.values.lazy.filter { $0.thread == thread }.map(\.id).max() ?? 0
    }

    /// "Não tenho interesse" (web threadActions.ts `dismissThreadNotification`): the room's `thread.dismiss` with what
    /// you had seen; the room answers with its threadFollow. Says how it went, in web's words.
    func dismissThread(_ id: String) async {
        let clientID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let seen = seenID(in: id)
        dismissing.insert(id)
        dismissedThreads.insert(id)
        do {
            try await request("thread.dismiss", ["id": id, "seen_id": seen, "client_id": clientID])
            notice = String(localized: "Notificações dispensadas")
        } catch SocketError.unconfirmed {
            notice = String(localized: "Notificações dispensadas")
        } catch let SocketError.refused(reason, _) where reason == "thread changed" {
            undismiss(id)
            warn(.refused(String(localized: "A thread tem mensagens novas.")))
            return
        } catch {
            // The menu has closed: the snackbar, with "Tentar de novo".
            undismiss(id)
            warn(error, String(localized: "Não deu para dispensar as notificações."), context: "thread.dismiss") { [weak self] in
                Task { await self?.dismissThread(id) }
            }
            return
        }
        // Taken: the room's threadFollow has it by now, or after the backstop it is the room's copy that draws.
        backstop { $0.dismissing.remove(id) }
    }

    /// A dismissal the room didn't take: the row comes back at once.
    private func undismiss(_ id: String) {
        dismissing.remove(id)
        dismissedThreads.remove(id)
    }

    /// Who sees "Renomear thread" in a thread's long press (a row, a card): as the ⋮ (`canRenameThread`), for that thread.
    func canRename(_ epic: Epic) -> Bool { Self.canRename(thread: epic.id, me: me, members: members, epics: epics) }

    /// A thread's menus ask the room's view to open "Renomear thread" on this thread (the dialog lives there).
    var renameAsked: String?

    /// The REST client for the read routes; set when the room starts.
    @ObservationIgnored private var readAPI: ChatAPI?

    /// "Marcar como lida" / "Marcar como não lida" (POST /api/books/:id/threads/:thread/read): drawn at once, the
    /// red 1 and the bold of an unread one (its `u<thread>` wait) or neither; a refusal rolls back and says so. Marking
    /// the open thread unread goes back to the room's main first: the open view would read it again.
    func setThreadRead(_ id: String, read: Bool) async {
        let wasCount = unreadCounts[id]
        let wasUnread = unreadThreads.contains(id)
        // The @ waits a read takes away, so a refusal puts them back with the count.
        let isMention: (Me.Wait) -> Bool = { $0.ref.hasPrefix("m") && ($0.thread ?? Self.main) == id }
        let removedWaits = read ? waits.filter(isMention) : []
        if !read, id == thread { open(Self.main, record: false) }
        if read {
            unreadCounts.removeValue(forKey: id)
            unreadThreads.remove(id)
            waits.removeAll(where: isMention)
        } else {
            unreadCounts[id] = max(1, wasCount ?? 0)
        }
        SentActivity.shared.readLocally()
        guard !HomeModel.usesSampleData, let api = readAPI else { return }
        do {
            try await api.markThreadRead(book.id, thread: id, read: read)
        } catch {
            unreadCounts[id] = wasCount
            if wasUnread { unreadThreads.insert(id) }
            waits.append(contentsOf: removedWaits.filter { w in !waits.contains { $0.ref == w.ref } })
            warn(error, read ? String(localized: "Não deu para marcar como lida.") : String(localized: "Não deu para marcar como não lida."),
                 context: "thread.read") { [weak self] in Task { await self?.setThreadRead(id, read: read) } }
        }
    }

    /// "Renomear thread" (web threadActions.ts `renameThread`): the new title is drawn at once, in the bar and the
    /// list; a refused one rolls back and says so. Nothing is sent when there is nothing to save.
    func renameThread(_ id: String, to draft: String) async {
        guard let epic = epics.first(where: { $0.id == id }),
              let title = Self.renamedTitle(Self.clamped(draft), shown: epic.title) else { return }
        renaming[id] = title
        if await !mutate("epic.rename", ["id": id, "title": title], failure: Self.failure("epic.rename"),
                         retry: { [weak self] in Task { await self?.renameThread(id, to: title) } }) {
            if renaming[id] == title { renaming[id] = nil }
        } else {
            backstop { if $0.renaming[id] == title { $0.renaming[id] = nil } }
        }
    }

    /// An answered (or lost) change the room's copy never showed stops being drawn after `Optimistic.confirmSeconds`
    /// (web optimistic/index.ts CONFIRM_MS): the room's copy is drawn again.
    private func backstop(_ undraw: @escaping (RoomModel) -> Void) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Optimistic.confirmSeconds * 1_000_000_000))
            if let self { undraw(self) }
        }
    }

    /// A command already drawn (optimistic): false only when the room refused it or there's no room. No answer in
    /// time, or a socket that dropped with it in flight, may have landed, so the change stands (the web's optimistic
    /// `attempt`: only "refused" rolls back, Optimistic.classify).
    private func taken(_ method: String, _ params: [String: Any]) async -> Bool {
        do {
            try await request(method, params)
            return true
        } catch {
            return Optimistic.classify(error) != .refused
        }
    }

    /// A thread or suggestion change (web room-sidebar/session.ts `send`): false only when the room refused it, and
    /// then the snackbar says so (the menu or sheet it came from has closed): a known refusal's sentence, or
    /// `failure` ("Não deu para <ação>.") with "Tentar de novo" (`retry`).
    private func mutate(_ method: String, _ params: [String: Any], failure: String,
                        retry: @escaping () -> Void) async -> Bool {
        do {
            try await request(method, params)
            return true
        } catch {
            guard Optimistic.classify(error) == .refused else { return true }
            warn(error, failure, context: method, retry: retry)
            return false
        }
    }

    private func sayKill(_ text: String, undo thread: String? = nil) {
        notice = text
        noticeOfKill = true
        guard let thread else { return }
        let undo = NoticeUndo(thread: thread)
        noticeUndo = undo
        let window = undoWindow
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(window * 1_000_000_000))
            guard let self, self.noticeUndo == undo else { return }
            self.notice = nil
        }
    }

    /// The room's copy confirms a change once it shows it (web room-sidebar/session.ts `confirmedBy`): the killed
    /// thread gone, the new title there.
    private func settle() {
        let killed = killing.filter { id in roomEpics.contains { $0.id == id } }
        if killed != killing { killing = killed }
        let renamed = renaming.filter { id, title in roomEpics.first { $0.id == id }.map { $0.title != title } ?? false }
        if renamed != renaming { renaming = renamed }
        let stated = statusing.filter { id, status in roomEpics.first { $0.id == id }.map { $0.status != status } ?? false }
        if stated != statusing { statusing = stated }
    }

    private func redraw() {
        let drawn = roomEpics.compactMap { epic -> Epic? in
            if killing.contains(epic.id) { return nil }
            var drawn = epic
            if let title = renaming[epic.id] { drawn.title = title }
            if let status = statusing[epic.id] {
                drawn.status = status
                drawn.done = status == "done"
            }
            return drawn
        }
        if drawn != epics { epics = drawn }
    }

    /// Threads the sample room killed, with where they were, so "Desfazer" can bring them back.
    @ObservationIgnored private var sampleKilled: [String: (epic: Epic, at: Int)] = [:]

    /// The sample room's answer to a thread's kill, restore and rename: the epicsPatch the server would broadcast.
    private func sampleAnswer(_ method: String, _ params: [String: Any]) throws {
        guard let id = params["id"] as? String else { return }
        var order = roomEpics.map(\.id)
        switch method {
        case "epic.kill":
            guard let i = order.firstIndex(of: id) else { throw SocketError.refused("unknown epic") }
            sampleKilled[id] = (roomEpics[i], i)
            order.remove(at: i)
            apply(.epicsPatch(changed: [], order: order))
        case "epic.restore":
            guard let killed = sampleKilled.removeValue(forKey: id) else { throw SocketError.refused("unknown epic") }
            order.insert(id, at: min(killed.at, order.count))
            apply(.epicsPatch(changed: [killed.epic], order: order))
        case "thread.dismiss":
            apply(.threadFollow(dismissed: Array(dismissedThreads) + [id], unread: nil))
        case "epic.rename":
            guard var epic = roomEpics.first(where: { $0.id == id }), let title = params["title"] as? String else {
                throw SocketError.refused("unknown epic")
            }
            epic.title = title
            apply(.epicsPatch(changed: [epic], order: order))
        default:
            break
        }
    }

    // MARK: Attachments (composer.attachments)

    static let maxFiles = ComposerError.maxFiles

    /// Uploads one file to the room now; it rides on the next message. The web's checks (drafts.ts `addFiles`):
    /// 10 files per message, then the file's size (10MB, 50MB for audio) and an empty file, each said under the
    /// composer with web model.ts `composerError`'s words.
    func attach(data: Data, name: String, type: String, api: ChatAPI) async {
        guard attachments.count + uploading < Self.maxFiles else {
            warn(.limit(ComposerError.text("attachments-limit")))
            return
        }
        if let issue = ComposerError.fileIssue(name: name, type: type, size: data.count) {
            warn(.limit(ComposerError.text(issue)))
            return
        }
        uploading += 1
        defer { uploading -= 1 }
        do {
            let file = HomeModel.usesSampleData
                ? Attachment(id: "up\(attachments.count + 1)", name: name, type: type, size: Double(data.count), author: me ?? "", ts: 0)
                : try await api.upload(book.id, data: data, name: name, type: type)
            attachments.append(file)
        } catch {
            // The warnings standard: an upload that did not go (offline too) is a background action, in the snackbar;
            // what was typed stays in the composer and "Tentar de novo" uploads the file again.
            warn(Snack.actionKind(for: error, failure: String(localized: "Não deu para enviar o arquivo."), context: "upload")) { [weak self] in
                Task { await self?.attach(data: data, name: name, type: type, api: api) }
            }
        }
    }

    func detach(_ file: Attachment) { attachments.removeAll { $0.id == file.id } }

    /// forward.copy: the picked messages as text, oldest first.
    func copySelection() {
        let text = messages.filter { selected.contains($0.id) }
            .map { "\(name(of: $0)): \($0.text)" }.joined(separator: "\n\n")
        UIPasteboard.general.string = text
        notice = String(localized: "Copiado")
    }

    static func thinking(_ mode: String) -> String {
        switch mode {
        case "route": String(localized: "pensando (escolhendo o modelo)…")
        case "fast": String(localized: "pensando (rápido)…")
        case "smart": String(localized: "pensando (com calma)…")
        default: String(localized: "pensando…")
        }
    }

    // MARK: Interactive (chat-interactive.*)

    /// Only the agent's own human answers its question, and only once.
    func canAnswer(_ message: Message) -> Bool {
        message.isAgent && message.author == me && answer(to: message) == nil && message.options?.closed == nil
    }

    /// The person's reply to an ask: the first non-agent message replying to it.
    func answer(to message: Message) -> Message? {
        byID.values.filter { $0.replyTo == message.id && $0.author == message.author && !$0.isAgent }.min { $0.id < $1.id }
    }

    /// Picking an option fills the reply; the person still sends it.
    func pick(_ option: String, on message: Message) {
        replyingTo = message
        if message.options?.multi == true, replyingTo?.id == message.id, !draft.isEmpty {
            var picked = draft.components(separatedBy: " · ")
            if let i = picked.firstIndex(of: option) { picked.remove(at: i) } else { picked.append(option) }
            draft = picked.joined(separator: " · ")
        } else {
            draft = option
        }
    }

    /// A permission answer or a card button: sent at once, as a reply.
    func answerNow(_ text: String, to message: Message) async {
        if HomeModel.usesSampleData {
            let id = (byID.keys.max() ?? 0) + 1
            byID[id] = Message(id: id, thread: message.thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000,
                               text: text, replyTo: message.id)
            return
        }
        await sendAnswer(["thread": message.thread, "text": text, "files": [String](), "reply_to": message.id,
                          "client_id": UUID().uuidString])
    }

    /// A card or permission answer in flight or that did not go, by the asking message's id: the card says so under
    /// its buttons (AnswerStatusLine), "Enviando…" or "Não enviada · Tentar de novo" (the warnings standard: next to
    /// its origin, never the snackbar).
    enum AnswerState: Equatable { case sending, notSent }
    private(set) var answerStates: [Int: AnswerState] = [:]
    @ObservationIgnored private var answerRetries: [Int: [String: Any]] = [:]

    /// "Tentar de novo" under a card: the same answer again, with the same client id (the room keeps one if the
    /// first landed).
    func retryAnswer(to id: Int) async {
        guard let params = answerRetries[id] else { return }
        await sendAnswer(params)
    }

    private func sendAnswer(_ params: [String: Any]) async {
        let id = params["reply_to"] as? Int ?? 0
        answerStates[id] = .sending
        do {
            try await request("msg", params)
            answerStates[id] = nil
            answerRetries[id] = nil
        } catch {
            Snack.log.error("answer failed: \(String(describing: error), privacy: .public)")
            answerRetries[id] = params
            answerStates[id] = .notSent
        }
    }

    func vote(_ poll: Poll, option: Int) async {
        if HomeModel.usesSampleData, let me {
            var p = poll
            if !p.multi { for i in p.votes.indices where i != option { p.votes[i].removeAll { $0 == me } } }
            if p.votes[option].contains(me) { p.votes[option].removeAll { $0 == me } } else { p.votes[option].append(me) }
            polls[p.id] = p
            return
        }
        await command("vote", ["id": poll.id, "opt": option])
    }

    func closePoll(_ poll: Poll) async {
        if HomeModel.usesSampleData { polls[poll.id]?.closed = true; return }
        await command("poll.close", ["id": poll.id])
    }

    /// composer.poll-create
    func createPoll(question: String, options: [String], multi: Bool) async {
        if HomeModel.usesSampleData {
            let id = "poll\(polls.count + 1)"
            polls[id] = Poll(id: id, question: question, options: options, multi: multi, closed: false, author: me ?? "",
                             votes: options.map { _ in [] })
            let mid = (byID.keys.max() ?? 0) + 1
            var message = Message(id: mid, thread: thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000, text: "")
            message.poll = id
            byID[mid] = message
            return
        }
        await command("poll.create", ["thread": thread, "question": question, "options": options, "multi": multi])
    }

    func askHistory(_ message: Message) async {
        if HomeModel.usesSampleData {
            history = (message.id, [MessageVersion(kind: "edit", text: "primeira versão", by: me ?? "", ts: message.ts)])
            return
        }
        await command("msg.history", ["id": message.id])
    }

    // MARK: Footers (chat.acks, chat.receipts, chat.thinking)

    private static let fresh: Double = 20 * 60 * 1000

    /// The latest ack per agent on a message.
    func acks(for message: Message) -> [Ack] {
        // Read `acks` itself so the row still redraws when they change (Observation).
        guard !acks.isEmpty else { return [] }
        if acksByMessage == nil { acksByMessage = Dictionary(grouping: acks, by: \.msg_id) }
        let rows = acksByMessage?[message.id] ?? []
        var latest: [String: Ack] = [:]
        for row in rows { let key = "\(row.email)/\(row.name ?? row.who)"; if (latest[key]?.ts ?? 0) <= row.ts { latest[key] = row } }
        return latest.values.sorted { $0.ts < $1.ts }
    }

    func isFresh(_ ack: Ack, now: Date = Date()) -> Bool { now.timeIntervalSince1970 * 1000 - ack.ts < Self.fresh }

    // MARK: Pedir de novo (web chat/model.ts ackStatuses + resumeStatuses, decocms/chat feat/pedir-de-novo)

    /// What an agent's latest ack on a message means now (web `MessageStatus`).
    struct AckState: Equatable {
        enum Kind { case blocked, doing, done, waiting, idle }
        /// "Pedir de novo": the agent's full @form for the reply, and how many times you asked again since its last sign.
        struct Resume: Equatable {
            let tag: String
            let tries: Int
        }

        var ack: Ack
        var kind: Kind
        var resume: Resume? = nil

        /// A line under the message (blocked, at work, or stopped on your request); else a face beside the receipts.
        var drawnAsLine: Bool { kind == .blocked || kind == .doing || resume != nil }
    }

    /// How long a "Pedir de novo" reads as "está fazendo isso" while the agent has not acked it yet (web RESUME_WAIT).
    nonisolated static let resumeWait: Double = 5 * 60 * 1000
    /// After this many tries with no answer the line says "sem resposta"; the button stays (web RESUME_TRIES).
    nonisolated static let resumeTries = 2

    /// An agent's full @form (web shared/refs/format.ts agentTagOf): `<owner handle>-<agent>`, folded.
    nonisolated static func agentTag(_ agent: String, email: String, handles: [String: String]) -> String {
        let handle = handles[email].flatMap { $0.isEmpty ? nil : $0 } ?? String(email.split(separator: "@").first ?? "")
        return MentionRank.fold("\(MentionRank.fold(handle))-\(agent)")
    }

    /// The lines under one message (MessageFooter): blocked, at work, or stopped on your request.
    func footerStates(for message: Message, now: Date = Date()) -> [AckState] {
        (ackStates(now: now)[message.id] ?? []).filter(\.drawnAsLine)
    }

    /// Each message's latest ack per agent (dismissed ones left out) and what it means now: blocked, doing (under 20
    /// minutes), done, waiting (on the open tasks of a thread it started) or idle (web `ackStatuses`). Then, on a
    /// request of yours that an agent took ("doing") and went quiet on with no message of it since, a "– X parou" line
    /// with "Pedir de novo", only for you (web `resumeStatuses`). Your replies to the request that mention that agent
    /// are its tries: the agent's acks on them count for the request (the try shows no line of its own), and a try it
    /// did not ack yet reads as "doing" for `resumeWait`. Other people see the agent's face, as before.
    func ackStates(now: Date = Date()) -> [Int: [AckState]] {
        // Read what it depends on, so a row redraws when any of it changes (Observation), cached or not.
        guard !acks.isEmpty else { return [:] }
        let messages = byID, threads = self.epics, tags = self.handles
        let at = now.timeIntervalSince1970 * 1000
        if let cache = ackStatesCache, abs(cache.at - at) < 1000 { return cache.value }
        var latest: [String: Ack] = [:]
        for ack in acks {
            let key = "\(ack.msg_id)|\(Self.agentOf(ack))|\(ack.email)"
            if (latest[key]?.ts ?? -1) <= ack.ts { latest[key] = ack }
        }
        // A thread made from the message with open tasks that have owners: the agent waits on them.
        let waiting = Set(threads.filter { !$0.done && $0.tasks.contains { !$0.done && $0.owner != nil } }.compactMap(\.fromMsg))
        var out: [Int: [AckState]] = [:]
        for ack in latest.values.sorted(by: { $0.ts < $1.ts }) where ack.status != "dismissed" {
            let kind: AckState.Kind = ack.status == "blocked" ? .blocked
                : ack.status == "doing" && at - ack.ts < Self.fresh ? .doing
                : ack.status == "done" ? .done
                : waiting.contains(ack.msg_id) ? .waiting : .idle
            out[ack.msg_id, default: []].append(AckState(ack: ack, kind: kind))
        }
        if let me {
            func mine(_ m: Message?) -> Bool { m.map { $0.author == me && !$0.isAgent && !$0.deleted } ?? false }
            var replies: [Int: [Message]] = [:]
            for m in messages.values.sorted(by: { $0.id < $1.id }) where mine(m) {
                if let to = m.replyTo { replies[to, default: []].append(m) }
            }
            for id in out.keys.sorted() where mine(messages[id]) {
                // A try handled before it keeps what its request took from it.
                var next: [AckState] = []
                for state in out[id] ?? [] {
                    next.append(Self.resumed(state, tries: replies[id] ?? [], states: &out, messages: messages,
                                             handles: tags, at: at))
                }
                out[id] = next
            }
        }
        ackStatesCache = (at, out)
        return out
    }

    nonisolated private static func agentOf(_ ack: Ack) -> String { ack.name ?? ack.who }

    /// One agent's state on your request (web `resumeStatuses`' inner map): `replies` are your replies to the request;
    /// the ones that mention the agent are its tries, and their acks of that agent move from `states` to the request.
    nonisolated private static func resumed(_ state: AckState, tries replies: [Message], states: inout [Int: [AckState]],
                                            messages: [Int: Message], handles: [String: String], at: Double) -> AckState {
        guard state.ack.status == "doing" else { return state }
        let agent = agentOf(state.ack), email = state.ack.email, agentID = state.ack.agent_id
        let tag = agentTag(agent, email: email, handles: handles)
        let tries = replies.filter { m in
            (agentID.map { m.agentRefs?.contains($0) == true } ?? false) || m.text.lowercased().contains("@" + tag)
        }
        // The tries' acks are the request's: the try itself shows no line of its own.
        var last = state
        for m in tries {
            guard let on = states[m.id] else { continue }
            var kept: [AckState] = []
            for other in on {
                if agentOf(other.ack) == agent && other.ack.email == email {
                    if other.ack.ts > last.ack.ts { last = other }
                } else {
                    kept.append(other)
                }
            }
            states[m.id] = kept
        }
        let asked = tries.last?.ts ?? 0
        let since = max(last.ack.ts, asked)
        // It answered after its last sign: it did not stop, it just never said done.
        let answered = messages.values.contains { m in
            guard m.isAgent, m.author == email, m.ts > since else { return false }
            if let agentID, let posted = m.agentID { return posted == agentID }
            return (m.agentName ?? m.via) == agent
        }
        if answered { return last }
        let resume = AckState.Resume(tag: tag, tries: tries.count)
        if asked > last.ack.ts {
            return at - asked < resumeWait
                ? AckState(ack: last.ack.at(asked), kind: .doing)
                : AckState(ack: last.ack.at(asked), kind: .idle, resume: resume)
        }
        // Quiet since its last ack (a "doing" over 20 minutes old, or the router passing on a try): it stopped.
        if last.kind == .idle { last.resume = resume }
        return last
    }

    /// Your agent's row here that acked (web room-scope `ownAgentRow`): by its id, else its @name. Nil: not yours.
    func ownAgentRow(_ ack: Ack) -> AgentsRoom.Callable? {
        guard let me, ack.email == me else { return nil }
        return agentsRoom?.callable?.first { row in
            guard row.email == me else { return false }
            if let id = ack.agent_id, row.source == "agent" { return row.id == id }
            return row.name == (ack.name ?? ack.who)
        }
    }

    /// "Ligar <agent>" in place of "Pedir de novo": the agent is yours and its switch here is off.
    func agentOff(_ ack: Ack) -> Bool { ownAgentRow(ack).map { !$0.on } ?? false }

    /// "Pedir de novo": a reply to your request that mentions the agent that stopped on it (web Message.svelte
    /// `askAgain`). A reply to your own agent wakes it (decocms/chat#969); `ackStates` reads the room's copy as a try.
    /// False when it did not go (the snackbar says "Não deu para enviar a mensagem.", with Tentar de novo).
    @discardableResult
    func askAgain(_ state: AckState, on message: Message) async -> Bool {
        guard let resume = state.resume else { return false }
        let text = String(localized: "@\(resume.tag) retoma isto?")
        if HomeModel.usesSampleData {
            let id = (byID.keys.max() ?? 0) + 1
            byID[id] = Message(id: id, thread: message.thread, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000,
                               text: text, replyTo: message.id)
            return true
        }
        return await sendAskAgain(["thread": message.thread, "text": text, "reply_to": message.id,
                                   "client_id": UUID().uuidString])
    }

    /// Tentar de novo sends the same reply with the same client id: the room keeps one if the first landed.
    private func sendAskAgain(_ params: [String: Any]) async -> Bool {
        do {
            try await request("msg", params)
            return true
        } catch {
            warn(error, Self.failure("msg"), context: "msg") { [weak self] in
                Task { _ = await self?.sendAskAgain(params) }
            }
            return false
        }
    }

    /// The receipts under `thread`'s messages (web `footerReceipts`): the agents', and each person's "seen" there
    /// (decocms/chat#1627), not the room's `p:` point, which a look at another thread moves.
    func receipts(on thread: String) -> [Receipt] {
        Receipts.on(thread: thread, receipts: receipts, seen: seen)
    }

    /// People (not you, not the author) who saw this message in its thread.
    func readerEmails(of message: Message) -> [String] {
        Receipts.people(read: message.id, author: message.author, me: me, in: receipts(on: message.thread))
    }

    /// One face of the row under a message (web chat/model.ts `footerFaces`): a person, or an agent of a person.
    struct SeenFace: Hashable {
        let email: String
        /// web `agentOf`: the agent's @name, else its model; nil for a person.
        let agent: String?
        /// The agent's kind (its model), for its tile's colour.
        let kind: String?
        /// Read up to here (true), only delivered (false), or an agent that looked and passed or finished (nil).
        let read: Bool?
        var person: Bool { agent == nil }
        var key: String { "\(agent ?? "")|\(email)" }
    }

    /// chat.under-row (web chat/model.ts `messageFooters` + `footerFaces`): each person's face (not yours) sits once,
    /// on the last message of the thread they read or got that is not theirs and not a system line; each agent's on the
    /// last one it read or got that is not an agent reply of its person, unless it acked that message (then the ack
    /// says it). An agent that acked and passed or finished (the ack's latest is done, or not at work and not blocked)
    /// is a face there too. Then all move to the last message of the run (one "seen" per run of the same author).
    /// Read before delivered, people before agents, then the agents that passed. Faces by message id.
    func seenFaces(in list: [Message], now: Date = Date()) -> [Int: [SeenFace]] {
        let lines = list.filter { $0.id > 0 && $0.tag != "fire" }
        func system(_ m: Message) -> Bool { m.quiet || m.tag == "presence" || m.tag == "reminder" }
        // web `ackStatuses` + `resumeStatuses`: the latest ack per message and agent; dismissed ones say nothing. One
        // that is not at work is a face here, unless it stopped on your request ("Pedir de novo": a line, MessageFooter).
        var acked = Set<String>()
        var passed: [Int: [SeenFace]] = [:]
        for (id, states) in ackStates(now: now).sorted(by: { $0.key < $1.key }) {
            for state in states {
                let ack = state.ack
                acked.insert("\(id)|\(ack.name ?? ack.who)|\(ack.email)")
                if !state.drawnAsLine {
                    passed[id, default: []].append(
                        SeenFace(email: ack.email, agent: ack.name ?? ack.who, kind: ack.kind ?? ack.who, read: nil))
                }
            }
        }
        // One read point per person or agent: the furthest it read, the furthest it got.
        var points: [String: Receipt] = [:]
        for r in receipts(on: thread) {
            let key = r.person == true ? "|\(r.email)" : "\(r.name ?? r.who)|\(r.email)"
            if let p = points[key] {
                points[key] = Receipt(email: r.email, who: r.who, read: max(p.read, r.read), delivered: max(p.delivered, r.delivered),
                                      person: r.person, name: r.name, kind: r.kind ?? p.kind)
            } else {
                points[key] = r
            }
        }
        var readers: [Int: [(receipt: Receipt, face: SeenFace)]] = [:]
        for (_, r) in points.sorted(by: { $0.key < $1.key }) {
            let person = r.person == true
            if person && r.email == me { continue }
            let upTo = max(r.read, r.delivered)
            guard let m = lines.last(where: { m in
                m.id <= upTo && !(person ? (m.author == r.email && !m.isAgent) || system(m) : m.isAgent && m.author == r.email)
            }) else { continue }
            let agent = person ? nil : (r.name ?? r.who)
            if !person, acked.contains("\(m.id)|\(agent!)|\(r.email)") { continue }
            readers[m.id, default: []].append(
                (r, SeenFace(email: r.email, agent: agent, kind: person ? nil : (r.kind ?? r.who), read: r.read >= m.id)))
        }
        // web `continues`: same author, kind, tag and agent, no reply, within 5 min. Readers and the agents that passed
        // move to the run's last message; a reader's read is measured there again.
        for (i, line) in lines.enumerated().dropLast() {
            let next = lines[i + 1]
            guard readers[line.id] != nil || passed[line.id] != nil, next.replyTo == nil, next.author == line.author,
                  next.kind == line.kind, next.tag == line.tag, next.agentName == line.agentName,
                  next.ts - line.ts < 5 * 60 * 1000 else { continue }
            var toReaders = readers[next.id] ?? [], toPassed = passed[next.id] ?? []
            func has(_ key: String) -> Bool { toReaders.contains { $0.face.key == key } || toPassed.contains { $0.key == key } }
            for (r, f) in readers[line.id] ?? [] where !has(f.key) {
                toReaders.append((r, SeenFace(email: f.email, agent: f.agent, kind: f.kind, read: r.read >= next.id)))
            }
            for f in passed[line.id] ?? [] where !has(f.key) { toPassed.append(f) }
            readers[next.id] = toReaders
            passed[next.id] = toPassed
            readers[line.id] = nil
            passed[line.id] = nil
        }
        var out: [Int: [SeenFace]] = [:]
        for id in Set(readers.keys).union(passed.keys) {
            // Read before delivered; people before agents ("Visto por Ana, Bia e Claude de Ana").
            let found: [SeenFace] = (readers[id] ?? []).map(\.face)
            func rank(_ face: SeenFace) -> Int { (face.read == true ? 0 : 2) + (face.person ? 0 : 1) }
            var faces: [SeenFace] = found.indices.sorted { a, b in
                rank(found[a]) != rank(found[b]) ? rank(found[a]) < rank(found[b]) : a < b
            }.map { found[$0] }
            for f in passed[id] ?? [] where !faces.contains(where: { $0.key == f.key }) { faces.append(f) }
            if !faces.isEmpty { out[id] = faces }
        }
        return out
    }

    func readers(of message: Message) -> [String] {
        readerEmails(of: message).map { displayName($0) }
    }

    /// Agents working in the thread on screen (chat.thinking).
    var workers: [String] { Array(Set(workingAcks.map { agentLabel($0.name ?? $0.who, of: $0.email) })).sorted() }

    /// The task in doing that the chat's working card names, with its place in the thread's list (k of n; web
    /// features/tasks/doing.ts `doingTask`). Two in doing: the one that went to doing last (no time counts as oldest; a
    /// tie goes to the later one). The main thread reads the room's own tasks.
    var doingTask: (task: Epic.Task, k: Int, n: Int)? {
        let tasks = thread == Self.main ? roomTasks : (epic?.tasks ?? [])
        var best: Int?
        for (i, task) in tasks.enumerated() where task.isDoing {
            if best == nil || (task.doing?.at ?? 0) >= (tasks[best!].doing?.at ?? 0) { best = i }
        }
        return best.map { (task: tasks[$0], k: $0 + 1, n: tasks.count) }
    }

    var workingAcks: [Ack] {
        let ids = Set(messages.map(\.id))
        return acks.filter { ids.contains($0.msg_id) && $0.status == "doing" && isFresh($0) }
    }

    /// chat.notices: consecutive reminder runs with the same first line fold into one.
    func reminderRuns(before index: Int, in list: [Message]) -> Int {
        let message = list[index]
        guard message.tag == "reminder" else { return 0 }
        let head = message.text.split(separator: "\n").first ?? ""
        var count = 1
        var i = index + 1
        while i < list.count, list[i].tag == "reminder", list[i].text.split(separator: "\n").first ?? "" == head {
            count += 1
            i += 1
        }
        return count
    }

    /// Routine lines from chat stay out of the timeline (as on the web).
    func isHidden(_ message: Message) -> Bool {
        if message.author == "ai", message.tag == "notice" || message.tag == "done" || message.text.hasPrefix("↩ Reabri") { return true }
        if message.tag == "fire", message.author != me { return true }
        return false
    }

    // MARK: Your agent's queue (agents.queue)

    enum QueueState: String { case queued, doing, blocked }

    /// Your messages of the last 48 h no agent of yours finished: na fila,
    /// fazendo, or esperando você no terminal (as the web's agentQueue). The one being dismissed leaves at once and
    /// comes back only when the room refused it (web AgentQueue.svelte).
    var queue: [(message: Message, state: QueueState)] {
        roomQueue.filter { $0.message.id != dismissID || dismissPhase == .error }
    }

    private var roomQueue: [(message: Message, state: QueueState)] {
        guard let me else { return [] }
        let since = Date().timeIntervalSince1970 * 1000 - 48 * 3_600_000
        return byID.values.filter { $0.author == me && !$0.isAgent && !$0.text.isEmpty && $0.ts > since && $0.tag == nil }
            .sorted { $0.id < $1.id }
            .compactMap { message in
                let mine = acks.filter { $0.msg_id == message.id && $0.email == me }
                if mine.contains(where: { ["done", "idle", "dismissed"].contains($0.status) }) { return nil }
                if mine.contains(where: { $0.status == "blocked" }) { return (message, .blocked) }
                if mine.contains(where: { $0.status == "doing" }) { return (message, .doing) }
                return (message, .queued)
            }
    }

    /// "Tirar da fila (já resolvido)" (web agents/room.ts `dismiss`): one at a time. The row leaves at once; refused
    /// brings it back with "Não foi possível concluir."; lost, or answered without the room's acks showing it in
    /// `Optimistic.confirmSeconds`, is unconfirmed and stays busy until `reviewDismiss()`.
    func dismissFromQueue(_ message: Message) async {
        guard dismissPhase != .pending, dismissPhase != .unconfirmed else { return }
        if HomeModel.usesSampleData {
            acks.append(Ack(msg_id: message.id, email: me ?? "", who: "", status: "dismissed", ts: Date().timeIntervalSince1970 * 1000,
                            note: nil, name: nil))
            return
        }
        let run = UUID()
        dismissRun = run
        dismissID = message.id
        dismissPhase = .pending
        var failure: Error?
        do { try await request("ack.dismiss", ["id": message.id]) } catch { failure = error }
        guard dismissRun == run else { return }
        switch Optimistic.classify(failure) {
        case .refused: endDismiss(.error)
        case .lost: dismissPhase = .unconfirmed
        case .ok:
            if !roomQueue.contains(where: { $0.message.id == message.id }) { endDismiss(.idle); return }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Optimistic.confirmSeconds * 1_000_000_000))
                guard let self, self.dismissRun == run else { return }
                self.dismissPhase = .unconfirmed
            }
        }
    }

    /// "Conferi o estado atual" (web `reviewDismiss`): the unconfirmed dismiss is over; the room's copy is drawn.
    func reviewDismiss() {
        if dismissPhase == .unconfirmed { endDismiss(.idle) }
    }

    /// The room's acks show the dismissed message out of the queue (web `dismissing.confirm()`).
    private func confirmDismiss() {
        guard dismissRun != nil, let id = dismissID, !roomQueue.contains(where: { $0.message.id == id }) else { return }
        endDismiss(.idle)
    }

    private func endDismiss(_ phase: Optimistic.Phase) {
        dismissRun = nil
        dismissPhase = phase
        if phase == .idle { dismissID = nil }
    }

    /// Toggles your reaction at once (web optimisticReactions.ts): the chip, and the row's purple mention or orange
    /// wait goes (RowAttention.unanswered). One toggle in flight per chip, the last tap wins; the room's `reactions`
    /// event confirms it. A refused one rolls back and the chip shakes; a lost one stays drawn until the room's copy
    /// shows it or `Optimistic.confirmSeconds` (ReactionOverlay).
    func react(_ id: Int, _ emoji: String) {
        guard let me, let drawn = byID[id]?.reactions else { return }
        if HomeModel.usesSampleData {
            var who = drawn[emoji] ?? []
            if let index = who.firstIndex(of: me) { who.remove(at: index) } else { who.append(me) }
            byID[id]?.reactions[emoji] = who.isEmpty ? nil : who
            return
        }
        guard socket != nil else { return }
        let key = ReactionOverlay.Key(id: id, emoji: emoji)
        let seq = reactionOverlay.toggle(key, drawn: drawn, me: me)
        byID[id]?.reactions = reactionOverlay.drawn(id, me: me)
        if let seq { sendReaction(key, seq: seq, me: me) }
    }

    private func sendReaction(_ key: ReactionOverlay.Key, seq: Int, me: String) {
        // Adding your reaction answers what waits on you for it (web optimisticReactions.ts `send`, waits.hide(answers),
        // src/book.ts reactedHere): it goes at once, in the same transaction as the chip, and counts as a local read.
        let hidden = reactionOverlay.adds(seq) ? hideWaits(Self.answers(room: book.id, id: key.id,
                                                                        thread: byID[key.id]?.thread)) : []
        Task { [weak self] in
            guard let self else { return }
            var failure: Error?
            do { try await self.request("react", ["id": key.id, "emoji": key.emoji]) } catch { failure = error }
            let outcome = Optimistic.classify(failure)
            // A refused toggle rolls back both: the chip and the waits it answered.
            if outcome == .refused, !hidden.isEmpty {
                let back = hidden.filter { wait in !self.waits.contains { $0.id == wait.id } }
                self.waits.append(contentsOf: back)
            }
            let answer = self.reactionOverlay.answer(key, seq: seq, outcome: outcome, me: me)
            if let draw = answer.draw { self.byID[key.id]?.reactions = draw }
            if let resend = answer.resend { self.sendReaction(key, seq: resend, me: me) }
            if answer.shake {
                // web REACTION_SHAKE_MS: the refused chip shakes for 600 ms.
                let token = UUID()
                self.shakingReactions[key] = token
                try? await Task.sleep(nanoseconds: 600_000_000)
                if self.shakingReactions[key] == token { self.shakingReactions[key] = nil }
            } else {
                self.backstop { model in
                    if let undraw = model.reactionOverlay.expire(seq, me: me) { model.byID[undraw.id]?.reactions = undraw.draw }
                }
            }
        }
    }
}

extension RoomModel {
    /// What a reaction to message `id` in `thread` answers on the server (web waits/optimistic.ts `answers`, src/book.ts
    /// reactedHere): its own ask (`m<id>`) and the thread's ready-to-close (`e<thread>`, a `review|…` wait).
    static func answers(room: String, id: Int, thread: String?) -> (Me.Wait) -> Bool {
        { wait in
            wait.book_id == room
                && (wait.ref == "m\(id)" || (wait.ref == "e\(thread ?? main)" && (wait.text ?? "").hasPrefix("review|")))
        }
    }

    /// web waits/optimistic.ts `hide`: the waits that match now go from this room's copy of /api/me until the next
    /// read, and it is a local read (`readRevision`, SentActivity.readLocally) whether any matched or not. Returns
    /// what it took out, for a rollback.
    @discardableResult
    func hideWaits(_ match: (Me.Wait) -> Bool) -> [Me.Wait] {
        SentActivity.shared.readLocally()
        let hidden = waits.filter(match)
        if !hidden.isEmpty { waits.removeAll(where: match) }
        return hidden
    }
}

extension RoomSnapshot {
    /// One thread with each interactive kind, apart from main so main's ids stay put.
    static func interactiveSamples(now: Double) -> [Message] {
        var hook = Message(id: -20, thread: "d3d3d3d3", author: "gui@deco.cx", ts: now - 60000, text: "Build 42 passou ✅",
                           kind: "agent", agentName: "GitHub Actions")
        hook.agentKind = "webhook"
        hook.agentID = "a_hook1"
        var ask = Message(id: -5, thread: "d3d3d3d3", author: "gui@deco.cx", ts: now - 50000, text: "Qual ícone vai pro app?",
                          kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2")
        ask.choices = #"{"options":["Z3a","Z3b","Z3c"],"multi":false}"#
        var permission = Message(id: -4, thread: "d3d3d3d3", author: "gui@deco.cx", ts: now - 40000,
                                 text: "⏸ Seu Claude quer rodar `make device`", kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2")
        permission.choices = #"{"options":["Aprovar","Negar"],"multi":false}"#
        var poll = Message(id: -3, thread: "d3d3d3d3", author: "rafael@deco.cx", ts: now - 30000, text: "")
        poll.poll = "poll1"
        var card = Message(id: -2, thread: "d3d3d3d3", author: "gui@deco.cx", ts: now - 20000, text: "",
                           kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2")
        card.card = #"{"root":"c","elements":{"c":{"type":"Card","props":{"title":"Placar iOS"},"children":["f","ch","a"]},"f":{"type":"Fields","props":{},"children":["f1","f2"]},"f1":{"type":"Field","props":{"label":"ok","value":"75"}},"f2":{"type":"Field","props":{"label":"parciais","value":"15"}},"ch":{"type":"Chart","props":{"kind":"bar","data":[{"label":"épico 1","value":27},{"label":"épico 2","value":23},{"label":"épico 3","value":25}]}},"a":{"type":"Actions","props":{},"children":["b"]},"b":{"type":"Button","props":{"label":"Seguir","action":{"reply":"segue"}}}}}"#
        let call = Message(id: -1, thread: "d3d3d3d3", author: "rafael@deco.cx", ts: now - 10000, text: "📞 Call de 12 min.", tag: "call")
        let missed = Message(id: -7, thread: "d3d3d3d3", author: "rafael@deco.cx", ts: now - 59000, text: "📞 Call não atendida.", tag: "call")
        let started = Message(id: -6, thread: "d3d3d3d3", author: "gui@deco.cx", ts: now - 58000, text: "📞 iniciou uma call.", tag: "call")
        return [hook, missed, started, ask, permission, poll, card, call]
    }

    /// A busy room for profiling: 400 lines with Markdown, links and mentions,
    /// reactions, files, agents' acks and 12 people's read marks.
    static func heavy(_ base: RoomSnapshot) -> RoomSnapshot {
        var snapshot = base
        let now = Date().timeIntervalSince1970 * 1000
        let people = (0 ..< 12).map { "p\($0)@deco.cx" }
        snapshot.messages = (1 ... 400).map { i in
            let author = i % 5 == 0 ? "gui@deco.cx" : people[i % people.count]
            let text = i % 3 == 0
                ? "**Plano \(i)**: revisar https://github.com/decocms/chat-ios/pull/\(i) com @gui\n- item `um`\n- item dois\n> nota \(i)"
                : "mensagem \(i) com um texto um pouco mais longo pra quebrar linha e ocupar a largura do iPhone, como numa conversa normal"
            return Message(id: i, author: author, ts: now - Double(400 - i) * 60_000, text: text,
                                  kind: i % 7 == 0 ? "agent" : nil, via: i % 7 == 0 ? "Claude Opus 5.5" : nil,
                                  agentName: i % 7 == 0 ? "claude" : nil, replyTo: i % 11 == 0 ? i - 3 : nil,
                                  reactions: i % 4 == 0 ? ["👍": [people[0], people[1]], "🎉": [people[2]]] : [:],
                                  files: i % 25 == 0 ? [Message.File(id: "h\(i)", name: "arquivo-\(i).pdf", type: "application/pdf")] : [])
        }
        snapshot.acks = (1 ... 400).filter { $0 % 5 == 0 }.map {
            Ack(msg_id: $0, email: "gui@deco.cx", who: "claude", status: "done", ts: now, note: nil, name: "claude")
        }
        snapshot.receipts = people.enumerated().map { j, email in
            Receipt(email: email, who: email, read: 400 - j * 10, delivered: 400, person: true, name: "Pessoa \(j)")
        }
        snapshot.names = (snapshot.names ?? [:]).merging(Dictionary(uniqueKeysWithValues: people.enumerated().map { ($1, "Pessoa \($0)") })) { a, _ in a }
        snapshot.members = ["gui@deco.cx"] + people
        return snapshot
    }

    static var sample: RoomSnapshot {
        let now = Date().timeIntervalSince1970 * 1000
        return RoomSnapshot(
            me: "gui@deco.cx", title: "deco.chat iOS (Swift)",
            messages: [
                Message(id: 1, author: "gui@deco.cx", ts: now - 90_000_000, text: "Bora fazer o app nativo?"),
                Message(id: 2, author: "gui@deco.cx", ts: now - 600_000, text: "pode começar a implementar o app ios, pls? baseado no chat-ux"),
                Message(id: 3, author: "gui@deco.cx", ts: now - 540_000,
                        text: "Plano: começo pelo épico 1 (Base).\n- login com escopo `person`\n- salas com **não lidas**\n\n```\nmake loop\n```",
                        kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2", reactions: ["👍": ["rafael@deco.cx"]],
                        sentVia: "cli"),
                Message(id: 4, author: "rafael@deco.cx", ts: now - 300_000, text: "faz mais **simétrico** aí [@gui](https://chat.decocms.com/u/gui), veja https://github.com/decocms/chat-ios/pull/3",
                        replyTo: 3, files: [Message.File(id: "f1", name: "briefing.pdf", type: "application/pdf"),
                                Message.File(id: "a1", name: "nota de voz.wav", type: "audio/wav")], sentVia: "android"),
                Message(id: 5, thread: "a5671a52", author: "gui@deco.cx", ts: now - 200_000, text: "funcionou"),
            ] + interactiveSamples(now: now),
            names: ["gui@deco.cx": "Gui", "rafael@deco.cx": "Rafael"],
            epics: [
                Epic(id: "a5671a52", title: "Implementar o app iOS", tasks: [
                    Epic.Task(id: "t1", title: "Login", done: true, owner: "gui@deco.cx"),
                    Epic.Task(id: "t2", title: "Salas", done: false, owner: "gui@deco.cx"),
                ], owner: "gui@deco.cx", created: now - 1000, fromMsg: 2),
                Epic(id: "b1b1b1b1", title: "Ícone novo", owner: "rafael@deco.cx", created: now - 900, parent: "a5671a52"),
                Epic(id: "8fc27f3c", title: "Ícone do app", owner: "rafael@deco.cx", status: "done", created: now - 2000),
                Epic(id: "d3d3d3d3", title: "Interativo", owner: "gui@deco.cx", created: now - 700),
                Epic(id: "c2c2c2c2", title: "Testes do login", tasks: [Epic.Task(id: "t9", title: "UI test", done: true, owner: nil)],
                     owner: "gui@deco.cx", created: now - 800),
            ],
            members: ["gui@deco.cx", "rafael@deco.cx"], online: ["gui@deco.cx", "rafael@deco.cx"],
            unread: ["a5671a52", "b1b1b1b1"], full: ["a5671a52", "8fc27f3c", "b1b1b1b1", "c2c2c2c2", "d3d3d3d3"],
            pending: ["ana@cliente.com"],
            requests: [AccessRequest(email: "joao@parceiro.com", name: "João", ts: now - 60000)],
            files: [Attachment(id: "f1", name: "briefing.pdf", type: "application/pdf", size: 240_000, author: "rafael@deco.cx", ts: now - 50000),
                    Attachment(id: "f2", name: "apps/placar.html", type: "text/html", size: 2000, author: "gui@deco.cx", ts: now - 40000),
                    Attachment(id: "f3", name: "design/icone.png", type: "image/png", size: 90000, author: "gui@deco.cx", ts: now - 30000),
                    Attachment(id: "f4", name: "design/icone.png", type: "image/png", size: 80000, author: "gui@deco.cx", ts: now - 60000),
                    Attachment(id: "f5", name: "notas.md", type: "text/markdown", size: 400, author: "gui@deco.cx", ts: now - 20000)],
            pins: [Pin(id: "p1", kind: "link", ref: "https://chat.decocms.com", title: "deco.chat")],
            decisions: [Decision(id: 2, text: "Push nativo fica para depois do TestFlight", who: "Claude", ts: now - 600_000,
                                 via: "Claude Opus 5.5", kind: "approval", msg: 3, email: "gui@deco.cx"),
                        Decision(id: 1, text: "Repo renomeado deco-ios → chat-ios", who: "Gui", ts: now - 80_000_000,
                                 kind: "decision", email: "gui@deco.cx")],
            reminders: [Reminder(id: "r1", name: "daily", text: "Status do app", owner: "gui@deco.cx", enabled: true,
                                 every: "dias úteis às 9h", cron: nil, next_at: nil),
                        Reminder(id: "r2", name: "semanal", text: "toda segunda: o que saiu", owner: "gui@deco.cx", enabled: false,
                                 every: nil, cron: nil, next_at: nil, error: "Não entendi o horário: diga quando.")],
            suggestions: [Suggestion(title: "Push nativo", tasks: ["APNs", "Avisos por sala"], why: "Motivo nº 1 de ter um app")],
            counts: ["a5671a52": 1]
        ).with {
            $0.forYou = ["b1b1b1b1": ["mentioned"], "8fc27f3c": ["mentioned"]]
            $0.polls = ["poll1": Poll(id: "poll1", question: "Sexta tem deploy?", options: ["Sim", "Não"], multi: false, closed: false,
                                      author: "rafael@deco.cx", votes: [["rafael@deco.cx"], []])]
            $0.acks = [Ack(msg_id: 2, email: "gui@deco.cx", who: "Claude Opus 5.5", status: "doing", ts: now - 60000, note: nil, name: "claude-2")]
            $0.receipts = [Receipt(email: "rafael@deco.cx", who: "Rafael", read: 4, delivered: 4, person: true, name: nil)]
            $0.handles = ["gui@deco.cx": "gui", "rafael@deco.cx": "rafael"]
        }
    }
}

extension RoomSnapshot {
    /// "Lido" under your last message in main (DECO_SAMPLE_RECEIPTS, decocms/chat#1627): `agents`, read only by
    /// Rafael's Claude; `person`, Rafael saw it in main; `elsewhere`, Rafael is in the room on another thread, where he
    /// saw a newer message (his `p:` point passes yours, his `seen` in main does not).
    static func receipts(_ base: RoomSnapshot, _ mode: String) -> RoomSnapshot {
        var snapshot = base
        let now = Date().timeIntervalSince1970 * 1000
        let rafael = "rafael@deco.cx"
        snapshot.messages += [Message(id: 6, author: "gui@deco.cx", ts: now - 60_000, text: "Subi o build 412 no TestFlight"),
                              Message(id: 7, thread: "a5671a52", author: "gui@deco.cx", ts: now - 30_000, text: "login ok no build 412")]
        let claude = Receipt(email: rafael, who: "Claude Opus 5.5", read: 6, delivered: 6, person: nil, name: "claude", kind: "claude")
        switch mode {
        case "agents":
            snapshot.receipts = [claude]
            snapshot.seen = []
        case "person":
            snapshot.receipts = [Receipt(email: rafael, who: "", read: 6, delivered: 6, person: true, name: nil)]
            snapshot.seen = [Seen(email: rafael, thread: RoomModel.main, read: 6, ts: now - 50_000)]
        default:
            snapshot.receipts = [Receipt(email: rafael, who: "", read: 7, delivered: 7, person: true, name: nil)]
            snapshot.seen = [Seen(email: rafael, thread: "a5671a52", read: 7, ts: now - 20_000)]
        }
        return snapshot
    }

    func with(_ change: (inout RoomSnapshot) -> Void) -> RoomSnapshot {
        var copy = self
        change(&copy)
        return copy
    }
}
