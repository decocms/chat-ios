import os
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct RoomView: View {
    let auth: AuthModel
    let api: ChatAPI
    @State private var model: RoomModel
    @State private var sending = false
    @State private var sendingThread: String?
    @State private var showThreads = false
    /// composer.agent-ask: the composer has the turn from your Claude's ask ("Outra coisa…"), the asks the room took
    /// from the card (they leave it before the room's update), and the clock of their 15 min (re-read every 30 s).
    @State private var askAway = false
    /// composer.wait-done: the thread's wait is opened from its pill (web Composer.svelte `opened`).
    @State private var waitOpen = false
    /// ✓ Feito waiting 5 s for Desfazer before it reaches the server (web Composer.svelte `undo`).
    @State private var waitUndo: WaitUndo?
    /// The ask the review chip goes to next (web Composer.svelte `jumpAt`), round the end; a new set starts over.
    @State private var reviewAt = 0
    @State private var askSent: Set<Int> = []
    @State private var askClock = Date()
    /// The card's picked options, kept answers and tab (ComposerAsks.Slider): they stay while the composer has the turn.
    @State private var askState = ComposerAsks.Slider()
    /// The picked options that the last "Outra coisa…" put at the top of the draft (web drafts.ts `choice`).
    @State private var askChoice = ""
    @State private var switching = false
    @State private var welcoming = false
    static let signposter = OSSignposter(subsystem: "cx.deco.ios", category: "perf")
    @MainActor static var openSpan: OSSignpostIntervalState?
    /// `divider`: the top of the "N mensagens não lidas" line, where a thread lands when it opens.
    private enum TimelineAnchor { case bottom, divider }
    @State private var atBottom = true
    /// How far the end of the chat is under the bottom of what you see, and the height you see (the composer and the
    /// header out): ↓ shows, follows and glides from these (web controller.ts metrics, surface.ts `end`).
    @State private var below: CGFloat = 0
    @State private var viewport: CGFloat = 0
    /// The ↓ button's glide to the newest message (web controller.ts `gliding`): a new message meanwhile retargets it.
    @State private var gliding = false
    @State private var glides = 0
    /// The content's height at the last measure: a change is the chat growing, not a scroll.
    @State private var lastContentHeight: CGFloat?
    /// chat.day-pill: the chat's visible top in the window, the time the pill speaks for, whether it shows, its fade.
    @State private var timelineTop: CGFloat = 0
    @State private var dayPillTS: Double?
    @State private var dayPillShown = false
    @State private var dayPillHide: Task<Void, Never>?
    @State private var olderArmed = true
    @State private var enteredAt = Date()
    /// inbox.workspace: what the Inbox item that opened this room is about.
    @State private var artifact: ItemArtifact?
    /// The link that opened this room, followed once its state is here (navigation.deep-links).
    private let link: RoomLink
    @State private var arrived = false
    /// Bumped once the first lines are in and the link followed: the timeline then shows the end.
    @State private var settled = 0
    /// The app a link points to, for the Apps pane.
    @State private var linkedApp: RoomLink.Target?
    /// A link to this room tapped inside it.
    @State private var tapped: RoomLink?
    @Environment(\.roomSwitching) private var roomSwitching
    @State private var width: CGFloat = 390
    @State private var person: String?
    /// profile.agent-card / profile.bot-card: the agent or bot whose card is open.
    @State private var agentCard: AgentCardTarget?
    @State private var pane: RoomPane?
    @State private var showEmoji = false
    @State private var emojiFor: Message?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var viewing: URL?
    @State private var channelDocument: AppSource?
    /// files.side-panel: an HTML, Markdown or text file of a message, read over the chat (web SideFilePanel on a phone).
    @State private var textFile: FileTextView.Opened?
    @State private var forwarding: [Message]?
    @State private var dictation = Dictation()
    @State private var showPoll = false
    /// "Seus agents" of your Inbox.
    @State private var inboxAgents = false
    /// room-shell.rename-thread: the thread whose "Renomear thread" dialog is open, and what is typed in it.
    @State private var renaming: String?
    @State private var renameDraft = ""
    /// navigation.room-icon-picker: "Ícone da sala" from the banner (room-shell.icon-hint).
    @State private var iconPicker = false
    /// The banner's ✕ in this visit, before the store is read again.
    @State private var iconHintClosed = false
    @FocusState private var composerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    // New messages as in WhatsApp (web chat#1498, chat-viewport/controller.ts; NewMessages.swift).
    /// chat.unread-divider: your read point in the room (ReadPoints: /api/me's `read_id`, or a read here a moment ago)
    /// as it was when the room opened, before this open reads it; nil = not known, so a thread opens at its newest
    /// message (decocms/chat#1537).
    @State private var readFrom: Int?
    /// Per thread, the newest message you saw there in this visit (web controller.ts `seen`): a later open starts after.
    @State private var seenIn: [String: Int] = [:]
    /// The first unread message of the thread on screen: "N mensagens não lidas" goes over it while the thread is open.
    @State private var divider: Int?
    /// The thread that opened and still has to place its line and land on it (web `opening` / `toDivider`).
    @State private var toDivider: String?
    /// The line the view is landing on; a scroll, a jump or ↓ cancels it (don't fight the reader).
    @State private var landing: Int?
    /// chat.new-messages-pill: the newest message when you left the bottom (↓ counts what came after it), and whether
    /// you are more than a chat height above the newest message.
    @State private var leftAt: Int?
    @State private var far = false
    /// The @ button: your mentions after this point count, less the ones passed (seen on screen or jumped to).
    @State private var mentionFrom: Int?
    @State private var passed: Set<Int> = []
    /// Rows coming on screen pass mentions only once the thread has landed (not during its first layout).
    @State private var watching = false
    /// The newest message when the app went to the background: what came meanwhile goes under the line.
    @State private var hiddenAt: Int?
    @Environment(\.scenePhase) private var scenePhase

    init(book: Book, auth: AuthModel, api: ChatAPI, link: RoomLink, readFrom: Int?, waits: [Me.Wait] = [],
         unreadCounts: [String: Int] = [:], notificationLevel: String = "mentions") {
        self.auth = auth
        self.api = api
        // A room opened by itself opens on its threads list over its main chat (web `roomHome`, `?threads=1`,
        // decocms/chat#1522; Gimenes deco.chat msg 4096), not on the thread you left there; a link to a thread, a
        // message or a pane goes there. A DM, a group, the chat channel and the smart Inbox have no list.
        let model = RoomModel(book: book, thread: link.thread ?? RoomModel.main)
        _showThreads = State(initialValue: link.threads && link.thread == nil && link.message == nil && link.target == nil
                             && Self.hasThreadsList(book))
        model.waits = waits
        model.unreadCounts = unreadCounts
        model.notificationLevel = notificationLevel
        self.link = link
        _model = State(initialValue: model)
        _readFrom = State(initialValue: readFrom)
    }

    var body: some View {
        Group {
            if let removed = model.lost {
                // room-shell.access-lost
                EmptyState(title: Text(removed ? "Você foi removido desta sala." : "Sem acesso a esta sala."),
                           description: Text(removed ? "Peça pra alguém da sala te chamar de novo." : "Peça acesso pelo link da sala."),
                           icon: "lock")
                    .frame(maxHeight: .infinity)
                    .accessibilityIdentifier(A11y.Room.lost)
            } else {
                timeline
                    // The warnings standard's snackbar (Snack.swift): over the conversation, above the composer.
                    .overlay(alignment: .bottom) { if !showThreads { snackbar } }
                    .safeAreaInset(edge: .top) {
                        VStack(spacing: 0) {
                            statusBar
                            if let names = othersInCall { joinBar(names) }
                            if let artifact { artifactBar(artifact) }
                            if showsIconHint {
                                RoomIconHint(title: model.title, tint: liveBook.tint, open: { iconPicker = true }) {
                                    iconHintClosed = true
                                    if let me = meEmail { RoomIconIdeas.HintStore().hide(email: me, room: model.book.id) }
                                }
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        // A room's thread or main: the composer sits on the foot bar; the keyboard hides the bar.
                        VStack(spacing: 0) {
                            composer
                            if footBar && !composerFocused { threadBarView(open: nil) }
                        }
                        // composer.agent-ask (web asks.ts askExpired): an ask older than 15 min leaves by itself.
                        .task(id: waitingAsks.map(\.id)) {
                            while !waitingAsks.isEmpty, !Task.isCancelled {
                                try? await Task.sleep(for: .seconds(30))
                                askClock = Date()
                            }
                        }
                        .onChange(of: waitingAsks.isEmpty) { _, none in if none { askAway = false } }
                        .onChange(of: reviewJumps.map(\.msg)) { _, _ in reviewAt = 0 }
                        .onChange(of: model.thread) { _, _ in
                            // Leaving the thread sends what Desfazer still held (web onDestroy(settleUndo)).
                            settleWaitUndo()
                            waitOpen = false
                            askAway = false
                            askState = ComposerAsks.Slider()
                            askChoice = ""
                        }
                    }
                    // The threads panel (web #1481, msg 3364): in the chat's place under the top bar, as Doc and the
                    // ⋮ panes, over the timeline (which keeps its place); the foot bar stays, with Threads open. A row
                    // opens its thread and closes the panel.
                    .overlay {
                        if showThreads {
                            ThreadsPanel(model: model, open: { thread, index in
                                // From the list on main (the room's page), ← comes back to the list (decocms/chat#1522);
                                // the row keeps its place while it is open (decocms/chat#1523, web heldPlace).
                                let fromList = model.thread == RoomModel.main
                                model.heldRow = HeldRow.place(model.heldRow, open: thread, index: index)
                                model.open(thread, fromList: fromList)
                                pane = nil
                                showThreads = false
                            }, api: api, found: { thread, message in
                                // A hit of the top bar's search: its thread at its message, as the Busca pane's.
                                showThreads = false
                                Task { await follow(RoomLink(roomID: model.book.id, thread: thread, message: message)) }
                            })
                            .overlay(alignment: .bottom) { snackbar }
                            .safeAreaInset(edge: .bottom, spacing: 0) { threadBarView(open: nil) }
                            .background(Theme.background.ignoresSafeArea(edges: .bottom))
                        }
                    }
            }
        }
            .background(Theme.background)
            .modifier(ThreadEdgeBack(back: goBack))
            .navigationDestination(item: $pane) { pane in
                RoomPaneView(pane: pane, model: model, api: api, auth: auth, app: linkedApp) { thread, message in
                    Task { await follow(RoomLink(roomID: model.book.id, thread: thread, message: message)) }
                }
                // The foot bar stays under the panes Busca, the bar and ⋮ open, with Doc open when it is its pane.
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 0) {
                        // room-shell.focus-peek: Doc covers the chat; what came back since shows over the foot bar.
                        if pane == .doc { FocusPeekLine(model: model) { self.pane = nil } }
                        if footBar, pane == .doc || pane == .tasks || pane == .search || barApps.contains(pane) { threadBarView(open: pane) }
                    }
                }
            }
            .onChange(of: pane) { _, now in
                if now == nil { linkedApp = nil } else { showThreads = false }
            }
            // inbox.agent-off-composer: "Seus agents" reads the room's one agents read (RoomModel.agentsReads).
            .sheet(isPresented: $inboxAgents) { InboxAgentsSheet(api: api, roomID: model.book.id, room: model) }
            // A link to this room moves inside it, as on the web; any other is the home's.
            .modifier(OwnLinks(room: model.book.id, tapped: $tapped))
            .onChange(of: tapped) { _, link in
                guard let link else { return }
                tapped = nil
                Task { await follow(link) }
            }
            .modifier(RoomNotice(model: model))
            .modifier(RenameThreadDialog(model: model, renaming: $renaming, draft: $renameDraft))
            // A row's or a card's "Renomear thread" (ThreadMenuItems) opens the same dialog on its thread.
            .onChange(of: model.renameAsked) { _, id in
                guard let id else { return }
                model.renameAsked = nil
                startRenaming(id)
            }
            .navigationBarTitleDisplayMode(.inline)
            // room-shell.top-bar: the web's phone bar (RoomHeader.svelte, layout B). Its own ← in the main thread too,
            // with the count of what waits for you; the edge swipe goes back as the system's did (ThreadEdgeBack).
            .navigationBarBackButtonHidden(true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { backButton }
                // Leading, after ←: centered, a long name runs under ← and the buttons (iOS 26 glass).
                if #available(iOS 26, *) {
                    ToolbarItem(placement: .topBarLeading) { header.modifier(titleMenu) }.sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) { header.modifier(titleMenu) }
                }
                // Doc and Equipe, search, then ⋮. One item, so the bar can't fold a button into its overflow. Where
                // the foot bar shows (a room's threads and main), only Busca and ⋮ (deco.chat msgs 3279, 3328): Doc is
                // the foot bar's, Equipe is in ⋮.
                ToolbarItem(placement: .topBarTrailing) { HStack(spacing: 0) {
                    if !model.book.isConversation && !footBar {
                        Button { pane = .doc } label: { DecoIcon("file-02", size: 20) }
                            .accessibilityLabel("Doc")
                            .accessibilityIdentifier(A11y.Pane.doc)
                        if SmartInbox.isID(model.book.id) {
                            // Your Inbox is a room of one: no Equipe; "Seus agents" in its place.
                            Button { inboxAgents = true } label: { Image(systemName: "sparkles") }
                                .accessibilityLabel("Seus agents")
                                .accessibilityIdentifier(A11y.InboxAgents.open)
                        } else {
                            Button { pane = .people } label: { DecoIcon("users-01", size: 20) }
                                .accessibilityLabel("Equipe")
                                .accessibilityIdentifier(A11y.Pane.people)
                        }
                    }
                    // The search opens its pane (a DM's and a group's: "Buscar na conversa").
                    Button { pane = .search } label: { DecoIcon("search-md", size: 20) }
                        .accessibilityLabel(searchLabel)
                        .accessibilityIdentifier(A11y.Pane.open(RoomPane.search.rawValue))
                    let epic = model.book.isChatChannel ? nil : model.epic
                    // Where the foot bar shows, the call is its Chamada, not a ⋮ item (msgs 3272, 3328).
                    let call = model.callsOn && !model.book.isChatChannel && !footBar ? callLabel : nil
                    let renamable = model.canRenameThread, killable = epic.map(model.canKill) ?? false
                    let plain = callPlain
                    let bold = epic.map { model.isBold($0.id) }
                    StillMenu(key: [roomSwitching != nil, call, epic?.id, epic?.isDone, renamable, killable, footBar, plain, bold]) {
                        moreItems(epic: epic, call: call, renamable: renamable, killable: killable, plain: plain)
                    } label: {
                        DecoIcon("dots-horizontal", size: 20).rotationEffect(.degrees(90))
                    }
                    .accessibilityLabel("Mais opções")
                    .accessibilityIdentifier(A11y.Pane.more)
                }
                // 40pt round buttons (HEADER_PHONE_ICON), icons 20, muted.
                .buttonStyle(RoomToolbarAction())
                }
            }
            // inbox.wait-badges: what waits on you here goes once it's answered or read
            // (the server resolves it); read it again on each thread and after you write.
            .task(id: "\(model.thread)-\(model.messages.last?.id ?? 0)") { await refreshWaits() }
            // The room's icon and colour as the lists have them now (RoomIconVersion): a new icon shows at once, and a
            // room opened by a link before /api/me came gets its icon when the list comes.
            // A view of its own, so a new /api/me redraws it and not the room.
            .background { RoomFaceSync(model: model) }
            // room-sidebar Pra você: the server's list for this room, read once per open (web RoomScene `roomInbox`).
            .task(id: "forYou-\(model.book.id)") { await model.readForYou(api) }
            // navigation.search-recent (web navigation/recent.ts `enter`): the thread on screen is your newest place,
            // with the room's and the thread's titles as they are now (a rename updates it).
            .onChange(of: "\(model.me ?? "")\n\(model.thread)\n\(model.title)\n\(model.epic?.title ?? "")", initial: true) {
                guard let me = model.me else { return }
                RecentPlaces.enter(account: me, .init(roomID: model.book.id, thread: model.thread, room: model.title,
                                                      title: model.epic?.title ?? ""))
            }
            .task(id: model.loaded) {
                // Once: this runs again each time the room comes back from a pane.
                guard model.loaded, !arrived else { return }
                arrived = true
                await follow(link)
                // Lines that come after the skeleton was drawn (no cache, a slow socket): the bottom anchor left the
                // room ~200pt short of its last message, under the composer. A link to a message scrolls to it instead.
                if link.message == nil { settled += 1 } else {
                    // A link to a message jumps there (no unread line); the @ still counts mentions after the read point.
                    mentionFrom = NewMessages.readPoint(room: readFrom, seen: nil) ?? model.messages.last?.id
                }
                guard let message = link.message, model.message(message) != nil, artifact == nil else { return }
                await model.fetchFiles()
                try? await Task.sleep(nanoseconds: 500_000_000)
                artifact = ItemArtifact.find(focus: message, messages: model.messages, files: model.files,
                                             doc: model.docs[model.epic?.id ?? ""])
            }
            .onAppear { RoomView.openSpan = RoomView.signposter.beginInterval("RoomOpen", id: RoomView.signposter.makeSignpostID()) }
            .onChange(of: model.loaded) { _, loaded in
                // Profiling: the room is open once the first frame with its messages is drawn.
                if loaded, let span = RoomView.openSpan {
                    DispatchQueue.main.async { RoomView.signposter.endInterval("RoomOpen", span); RoomView.openSpan = nil }
                }
                // A room you wrote in is not your first (decocms/chat-desktop#376). The UI tests' sample room has your
                // lines in every room, so it does not count there.
                if loaded, Welcome.shows(book: model.book, me: model.me,
                                         beenHere: !HomeModel.usesSampleData && model.wroteHere) { welcoming = true }
            }
            .sheet(isPresented: $welcoming, onDismiss: { Welcome.done(model.me) }) {
                WelcomeSheet(inviter: model.displayName(model.book.owner ?? ""), room: model.title, roomID: model.book.id,
                             origin: api.origin, me: model.me) {
                    welcoming = false
                }
            }
            .sheet(isPresented: $switching) {
                if let roomSwitching { RoomSwitcherSheet(switching: roomSwitching, current: model.book.id) }
            }
            // Another room (the switcher, a link) closes the panel.
            .onChange(of: model.book.id) { _, _ in showThreads = false }
            .sheet(item: Binding(get: { person.map(Person.init) }, set: { person = $0?.id })) { who in
                ProfileView(api: api, who: who.id, name: model.displayName(who.id), photoVersion: model.avatars[who.id])
            }
            .sheet(item: $agentCard) { target in agentCardSheet(target) }
            .sheet(isPresented: $showEmoji) {
                EmojiPicker { emoji in
                    if let target = emojiFor { model.react(target.id, emoji); emojiFor = nil } else { model.draft += emoji }
                }
            }
            .sheet(item: Binding(get: { viewing.map(ViewedFile.init) }, set: { viewing = $0?.url })) { file in
                FileViewer(url: file.url).ignoresSafeArea()
            }
            .sheet(item: $textFile) { file in
                NavigationStack {
                    FileTextView(file: file, room: model.book.id, api: api)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Fechar") { textFile = nil }.accessibilityIdentifier(A11y.Files.close)
                            }
                        }
                }
            }
            .sheet(item: $channelDocument) { source in
                NavigationStack {
                    ScrollView {
                        AppFrame(host: AppHost(source: source, model: model, api: api)).padding()
                    }
                    .toolbar {
                        Button("Fechar") { channelDocument = nil }
                            .accessibilityIdentifier(A11y.Apps.closeDocument)
                    }
                }
            }
            .sheet(item: Binding(get: { forwarding.map(Forwarded.init) }, set: { forwarding = $0?.messages })) { item in
                ForwardSheet(messages: item.messages, from: model, api: api) {
                    forwarding = nil
                    model.selecting = false
                    model.selected = []
                }
            }
            .sheet(isPresented: $showPoll) { PollCreateSheet(model: model) }
            // The screenshots' test data (DECO_SAMPLE_DATA only): the room opens with "Ícone da sala" up.
            .task {
                if HomeModel.usesSampleData, ProcessInfo.processInfo.environment["DECO_SAMPLE_ROOM_ICON"] == "sheet" {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    iconPicker = true
                }
            }
            .sheet(isPresented: $iconPicker) {
                if let home = roomSwitching?.model {
                    RoomIconSheet.forRoom(liveBook, model: home) { model.notice = String(localized: "Pedido enviado ao seu agent") }
                }
            }
            .sheet(isPresented: Binding(get: { model.history != nil }, set: { if !$0 { model.history = nil } })) {
                HistorySheet(versions: model.history?.versions ?? [], model: model)
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: RoomModel.maxFiles, matching: .images)
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                photoItems = []
                Task {
                    for (i, item) in items.enumerated() {
                        guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                        let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                        await model.attach(data: jpeg, name: "foto-\(i + 1).jpg", type: "image/jpeg", api: api)
                    }
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                guard case let .success(urls) = result else { return }
                Task {
                    for url in urls {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        guard let data = try? Data(contentsOf: url) else { continue }
                        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                        await model.attach(data: data, name: url.lastPathComponent, type: type, api: api)
                    }
                }
            }
            .environment(\.richContext, richContext)
            .onAppear { model.start(auth: auth); Chime.openRoom = model.book.id; AppLinkNames.shared.api = api }
            // The room's socket reads the thread it opens at, and each one picked here: the home's lists draw it read at
            // once (web session.ts `readNow`, decocms/chat#1504), so Back does not re-sort them when /api/me comes.
            .onChange(of: model.thread, initial: true) { _, thread in roomSwitching?.model.readNow(room: model.book.id, thread: thread) }
            .onDisappear {
                settleWaitUndo()
                // decocms/chat#1537: what you read here is your read point at the next open, until /api/me has it.
                if let upTo = readUpTo { roomSwitching?.model.read(room: model.book.id, upTo: upTo) }
                model.stop(); if Chime.openRoom == model.book.id { Chime.openRoom = nil }
            }
    }

    // ponytail: measured, not derived from the bar's layout; re-measure if a new iOS folds the buttons again.
    private static var glassSlack: CGFloat {
        if #available(iOS 27, *) { return 0 }
        return 20
    }

    /// ←: home from the main thread ("Suas salas"), from a thread the thread you came from or else the main thread (web
    /// RoomHeader `data-phone-back`, navigation.history), with the number of what waits for you at its top right
    /// (user-center.count).
    private var backButton: some View {
        let inThread = model.thread != RoomModel.main
        let toThread = model.threadHistory.previous.map { $0 != RoomModel.main } ?? false
        let waiting = roomSwitching?.model.me?.unreadForYou ?? 0
        // The threads list on main is the room's page: ← leaves it as Back leaves a page (web `threadsPage`).
        let label = showThreads && inThread ? String(localized: "Voltar para o chat")
            : toThread ? String(localized: "Voltar à thread anterior")
            : cameFromHome ? String(localized: "Voltar para \(backTitle)")
            : !inThread ? String(localized: "Suas salas")
            : roomThreads ? String(localized: "Voltar para os threads da sala") : String(localized: "Voltar pra sala principal")
        return Button(action: goBack) {
            DecoIcon("arrow-left", size: IconSize.md)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
                .overlay(alignment: .topTrailing) {
                    if waiting > 0 {
                        CountBadge(count: waiting)
                            .overlay(Capsule().stroke(Theme.background, lineWidth: 2))
                            .offset(x: 4, y: -2)
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.mutedForeground)
        .accessibilityLabel(waiting > 0 ? label + " · " + (waiting == 1 ? String(localized: "1 aviso pra você")
                                                            : String(localized: "\(waiting) avisos pra você")) : label)
        .accessibilityIdentifier(showThreads && inThread ? A11y.Room.closeThreads : inThread ? A11y.Room.backToMain : A11y.Room.back)
    }

    private func goBack() {
        // The threads panel over a thread: ← (and the edge swipe) go back to the chat (web RoomHeader `sheetTitle`).
        // Over main it is the room's page (decocms/chat#1522): ← leaves it as from the main chat.
        if showThreads, model.thread != RoomModel.main { showThreads = false; return }
        // navigation.history (web router.ts): back to the thread opened before, main too (after the room's icon opened
        // the room, ← returns to the thread; Android RoomShell.back), the threads list it was opened from as the list;
        // else a thread goes to the room's threads list (its main, where it has none) and main leaves the room.
        let toList = model.threadHistory.toList
        if model.back() { showThreads = toList; return }
        if model.thread == RoomModel.main || cameFromHome { dismiss() } else { model.open(RoomModel.main, record: false); showThreads = roomThreads }
    }

    /// Escada: a thread opened from the home (Pra você) goes back there, not to its room; a link's thread goes to its room.
    private var cameFromHome: Bool { link.from != nil && link.thread == model.thread && link.thread != RoomModel.main }

    /// The room as a place to go back to: the Inbox's threads go back to the Inbox.
    private var roomName: String { SmartInbox.isID(model.book.id) ? String(localized: "Inbox") : model.title }

    /// The bar's back slot names where ← goes (goBack): the thread before, the room, or the home's place you came from.
    private var backTitle: String {
        if showThreads, model.thread != RoomModel.main { return model.threadTitle }
        if let previous = model.threadHistory.previous {
            return previous == RoomModel.main ? roomName : model.epics.first { $0.id == previous }?.title ?? roomName
        }
        if model.thread == RoomModel.main || cameFromHome { return link.from ?? String(localized: "Voltar") }
        return roomName
    }

    /// A room's thread: the room's icon opens the room on its threads list, as a tap on a room does (web
    /// RoomCrumbLink, the computer's room crumb; decocms/chat#1522, Gimenes deco.chat msgs 4039, 4096). Not with the
    /// threads panel's title.
    private var roomLink: Bool { roomCrumb && !showThreads }

    /// The crumb is a link: a new step, so ← returns to the thread (web: always a history push).
    private func openRoomThreads() {
        model.open(RoomModel.main)
        showThreads = true
    }

    /// ⋮'s items (the web's phone ⋮, RoomHeader `phoneMoreItems`), in its order. Where the foot bar shows (a room's
    /// threads and main, the Inbox's threads; deco.chat msgs 3325, 3328): the panes first, Apps, Arquivos, Equipe (not
    /// in the Inbox), Lembretes, then the thread's Renomear and Deletar thread; Threads, the link and the call are the
    /// foot bar's. Elsewhere: the open thread's link, rename and kill; the call; Arquivos, Apps and Lembretes. Then the
    /// iOS-only items.
    @ViewBuilder
    private func moreItems(epic: Epic?, call: String?, renamable: Bool, killable: Bool, plain: Bool) -> some View {
        if footBar {
            ForEach(barApps) { item in
                Button { pane = item } label: { Label(item == .people ? "Equipe" : item.title, systemImage: item.icon) }
                    .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
            }
            if epic != nil || plain { Divider() }
            if let epic { renameAndKill(epic.id, renamable: renamable, killable: killable) }
            if plain { callPlainItem }
        } else {
            if let epic {
                Button { copyThreadLink(epic) } label: { Label("Copiar link da thread", image: "Icon-link-01") }
                    .accessibilityIdentifier(A11y.Room.copyThreadLink)
                renameAndKill(epic.id, renamable: renamable, killable: killable)
                Divider()
            }
            if let call {
                // call.start-join
                Button(action: startCall) { Label(call, systemImage: "phone") }
                    .accessibilityIdentifier(A11y.Call.start)
                if plain { callPlainItem }
                Divider()
            }
            // phoneMenuPanes: Arquivos, Apps and Lembretes (the chat channel has no apps and no reminders).
            let panes: [RoomPane] = model.book.isChatChannel ? [.files] : [.files, .apps, .reminders]
            ForEach(panes) { item in
                Button { pane = item } label: { Label(item.title, systemImage: item.icon) }
                    .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
            }
        }
        // iOS only, until each has its place as on the web (the doc's bar, Equipe, the drawer).
        Divider()
        if let epic {
            Button { Task { await model.setStatus(epic.id, epic.isDone ? "todo" : "done") } } label: {
                epic.isDone ? Label("Reabrir", image: "Icon-reverse-left")
                    : Label("Marcar como feita", image: "Icon-check-circle")
            }
            .accessibilityIdentifier(A11y.Room.threadDoneMenu)
        }
        if roomSwitching != nil {
            Button { switching = true } label: { Label("Trocar de sala", systemImage: "arrow.left.arrow.right") }
                .accessibilityIdentifier(A11y.Home.switcherOpen)
        }
        let more: [RoomPane] = model.book.isChatChannel ? [] : model.book.isGroup ? [.people]
            : model.book.isDM ? [] : [.agents, .sandboxes, .tasks, .pins, .decisions]
        ForEach(more) { item in
            Button { pane = item } label: { Label(item.title, systemImage: item.icon) }
                .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
        }
    }

    /// The room as the home's /api/me has it now (the room keeps the row it opened with): a new icon shows at once.
    private var liveBook: Book { roomSwitching?.model.me?.books.first { $0.id == model.book.id } ?? model.book }

    private var meEmail: String? { roomSwitching?.model.me?.email ?? model.me }

    /// room-shell.icon-hint: over the main conversation of a room you made in the last 7 days that has no icon, until
    /// its ✕ (web RoomIconHint, iconIdeas.ts showsIconHint).
    private var showsIconHint: Bool {
        guard roomSwitching != nil, model.thread == RoomModel.main, !showThreads, !SmartInbox.isID(model.book.id) else { return false }
        let book = liveBook, me = meEmail
        let hidden = iconHintClosed || me.map { RoomIconIdeas.HintStore().hidden(email: $0, room: book.id) } ?? true
        return RoomIconIdeas.showsHint(owner: book.owner, isDM: book.isDM || book.isChatChannel, isGroup: book.isGroup,
                                       icon: book.icon, createdAt: book.createdAt, me: me,
                                       now: Date().timeIntervalSince1970 * 1000, hidden: hidden)
    }

    /// room-shell.title-menu (web RoomHeader `roomMenu`, Pamela msg 10221): a long press on the room's name in the top
    /// bar opens the list's room menu; ⋮ does not change. Not in a DM, a group, the chat channel, the smart Inbox or
    /// the threads panel's bar; and, as on Android, not on a thread's title (its room icon is the button to the room's
    /// threads there, and a menu over the whole title would take that tap).
    private var titleMenu: RoomTitleMenu {
        let on = roomSwitching != nil && !model.book.isConversation && !SmartInbox.isID(model.book.id) && !showThreads
            && model.thread == RoomModel.main
        return RoomTitleMenu(book: on ? liveBook : nil, home: roomSwitching?.model)
    }

    /// The room's thread list (web `roomThreads`, ThreadsPanel): a room's; not the smart Inbox, whose thread list is
    /// the Inbox itself, a DM, a group or the chat channel.
    private var roomThreads: Bool { Self.hasThreadsList(model.book) }

    static func hasThreadsList(_ book: Book) -> Bool { !book.isConversation && !book.isChatChannel && !SmartInbox.isID(book.id) }

    /// A room's thread, from a room or the Inbox (web RoomHeader `threadBar`, decocms/chat #1452): the title is the
    /// room over the thread.
    private var threadBar: Bool { roomCrumb && !model.book.isChatChannel }

    /// The foot bar (web RoomHeader `footBar`): a room's or the Inbox's threads, and a room's main chat (deco.chat
    /// msg 3328); not the Inbox's main, a DM, a group or the chat channel. The top bar there is ← title · Busca · ⋮.
    private var footBar: Bool { threadBar || roomThreads }

    /// ⋮'s panes where the foot bar shows (web `MENU_ORDER`, deco.chat msg 3325): Apps, Arquivos, Equipe (not in the
    /// Inbox), Lembretes.
    private var barApps: [RoomPane] {
        [.apps, .files] + (SmartInbox.isID(model.book.id) ? [] : [RoomPane.people]) + [.reminders]
    }

    /// The foot bar, the Escada (Gui, 27/12, whatsapp-proposal demo-navegacao.html): `[‹ where you came from] [the
    /// views of this place] [Mais]`. A room: ‹ · Threads · Chat · Doc · Mais, the list before the chat (one level
    /// deeper). A thread: ‹ · Chat · Doc · Tarefas · Mais. ‹ is goBack (the system's ← and edge swipe do the same).
    /// Mais holds what lost its slot: the link, the call, Apps, Arquivos, Equipe, Lembretes. `open` is the pane on screen
    /// (nil: the conversation). Going down a level the items come in from the trailing edge, going up from the leading.
    private func threadBarView(open: RoomPane?) -> some View {
        let epic = model.epic
        let inMain = model.thread == RoomModel.main
        return PhoneBar {
            HStack(spacing: 0) {
                PhoneBarBack(title: backTitle) {
                    pane = nil
                    goBack()
                }
                .accessibilityIdentifier(A11y.ThreadBar.back)
                if inMain {
                    PhoneBarItem(title: "Threads", image: "TabThreads", active: showThreads) {
                        pane = nil
                        showThreads = true
                    }
                    .accessibilityIdentifier(A11y.ThreadBar.threads)
                }
                PhoneBarItem(title: "Chat", image: "ThreadChat", active: open == nil && !showThreads) {
                    pane = nil
                    showThreads = false
                }
                .accessibilityIdentifier(A11y.ThreadBar.chat)
                PhoneBarItem(title: "Doc", image: "ThreadDoc", active: open == .doc && !showThreads) {
                    showThreads = false
                    pane = .doc
                }
                .accessibilityIdentifier(A11y.Pane.doc)
                if !inMain, epic != nil {
                    PhoneBarItem(title: "Tarefas", image: "check-circle", active: open == .tasks) {
                        showThreads = false
                        pane = .tasks
                    }
                    .accessibilityIdentifier(A11y.ThreadBar.tasks)
                }
                barMore(inMain: inMain, epic: epic, open: open)
            }
            .id(inMain)
            .transition(reduceMotion ? .opacity : .move(edge: inMain ? .leading : .trailing).combined(with: .opacity))
        }
        .clipped()
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: inMain)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Barra da thread")
        .accessibilityIdentifier(A11y.ThreadBar.bar)
    }

    /// The bar's Mais: in a room's thread its Threads first (as the web's), the link (the room's on main), the call,
    /// then ⋮'s panes (Apps, Arquivos, Equipe, Lembretes). Marked while one of those panes is open.
    private func barMore(inMain: Bool, epic: Epic?, open: RoomPane?) -> some View {
        let calls = model.callsOn, call = callLabel, panes = barApps, threads = !inMain && roomThreads
        return StillMenu(key: [inMain, epic?.id, calls, call, panes.map(\.rawValue), threads, open?.rawValue]) {
            if threads {
                Button { pane = nil; openRoomThreads() } label: { Label("Threads", image: "TabThreads") }
                    .accessibilityIdentifier(A11y.ThreadBar.threads)
                Divider()
            }
            Button {
                if inMain { copyRoomLink() } else if let epic { copyThreadLink(epic) }
            } label: { Label(inMain ? "Copiar link da sala" : "Copiar link da thread", image: "Icon-link-01") }
                .disabled(!inMain && epic == nil)
                .accessibilityIdentifier(A11y.ThreadBar.link)
            Button(action: startCall) { Label(call, systemImage: "phone") }
                .disabled(!calls)
                .accessibilityIdentifier(A11y.ThreadBar.call)
            Divider()
            ForEach(panes) { item in
                Button { pane = item } label: { Label(item == .people ? "Equipe" : item.title, systemImage: item.icon) }
                    .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
            }
        } label: {
            PhoneBarLabel(title: "Mais", image: "dots-horizontal", active: open.map(panes.contains) ?? false)
        }
        .accessibilityIdentifier(A11y.ThreadBar.more)
    }

    /// web searchPlaceholder: a DM's and a group's "Buscar na conversa", else "Buscar em <sala>".
    private var searchLabel: String {
        if model.book.isConversation { return String(localized: "Buscar na conversa") }
        return model.title.isEmpty ? String(localized: "Buscar nesta sala") : String(localized: "Buscar em \(model.title)")
    }

    /// The thread of a room (not a DM's or a group's): its line 1 is "<sala> › <thread>" (web `roomCrumb`).
    private var roomCrumb: Bool { !model.book.isConversation && model.thread != RoomModel.main }

    /// The smart Inbox's main thread: the conversation "chat" (web RoomHeader `soloMain`, decocms/chat #1379): chat's
    /// picture, "chat", and "(lock) Seu Inbox · resumo só seu" under it.
    private var soloMain: Bool { SmartInbox.isID(model.book.id) && model.thread == RoomModel.main }

    /// Line 2 (web `phoneSubtitle`): the main thread's who-is-here, a thread's "2 de 4 tarefas", a DM's "online".
    private var subtitle: String {
        if soloMain { return String(localized: "Seu Inbox · resumo só seu") }
        if model.book.isDM { return dmStatus }
        if model.thread == RoomModel.main { return model.mainSubtitle(agents: model.book.isConversation ? 0 : model.agentsListening ?? 0) }
        guard let epic = model.epic, !epic.tasks.isEmpty else { return "" }
        return String(localized: "\(epic.tasksDone) de \(epic.tasks.count) tarefas")
    }

    /// A room's thread (web RoomHeader `data-phone-crumb`, #1452): the room and the thread's progress on a small line,
    /// the thread's title under it.
    private var threadCrumb: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text(SmartInbox.isID(model.book.id) ? "Inbox" : model.title).fontWeight(.medium)
                    .lineLimit(1).layoutPriority(1)
                    .accessibilityIdentifier(A11y.Room.crumb)
                if model.mainDraft { mainDraftPencil }
                // The connection is the chip's above the composer (ds-aviso), not red text in the title.
                if !subtitle.isEmpty {
                    DecoIcon("chevron-right", size: 12).font(.inter(size: 12)).foregroundStyle(Theme.subtleForeground)
                    Text(subtitle).lineLimit(1)
                        .accessibilityIdentifier(A11y.Room.presence)
                }
            }
            .font(.inter(size: 12))
            .foregroundStyle(Theme.mutedForeground)
            .frame(minHeight: 16)
            Text(model.threadTitle).lineLimit(1)
                .font(.inter(size: 15, weight: .medium))
                .frame(minHeight: 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// room-sidebar.draft-row (web RoomBarTitle `data-main-draft`): main's unsent draft, a pencil after the room's name.
    private var mainDraftPencil: some View {
        DecoIcon("pencil-01", size: 12).font(.inter(size: 12, weight: .medium)).foregroundStyle(Theme.warning)
            .accessibilityLabel(Text("Rascunho não enviado"))
    }

    /// The web's phone title (RoomHeader `data-phone-title`): the face, line 1 "<sala> › <thread>" in a room's thread
    /// (else the title), line 2 the subtitle. Only a label: it no longer drops the threads down (deco.chat msg 3135);
    /// a room's threads are Back to its main chat, ⋮ Threads and the Home's Threads tab. The chat channel's opens its
    /// official profile.
    @ViewBuilder private var header: some View {
        if model.book.isChatChannel {
            Button { person = OfficialChat.author } label: { headerFace }
                .buttonStyle(.plain)
                .accessibilityIdentifier(A11y.Room.title)
        } else if roomLink {
            // The room's icon is a button of its own; the thread's crumb is the title (threadCrumb's element).
            headerFace.accessibilityElement(children: .contain)
        } else {
            headerFace
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(A11y.Room.title)
        }
    }

    private var headerFace: some View {
            HStack(spacing: 8) {
                if model.book.isChatChannel || soloMain {
                    OfficialChatFace(size: 36)
                } else if model.book.isDM, let peer = dmPeer {
                    Avatar(email: peer, name: model.displayName(peer), photoVersion: model.avatars[peer] ?? model.book.peerAvatar, size: 36)
                } else if model.book.isGroup {
                    // Avatar size "sm" (32), two faces.
                    GroupAvatar(people: model.groupPeople.map {
                        GroupAvatar.Face(email: $0, name: model.displayName($0), photoVersion: model.avatars[$0])
                    }, size: 32, ring: Theme.background)
                    .accessibilityIdentifier(A11y.Room.groupFace)
                } else if roomLink {
                    // A 44 pt hit area around the 36 pt icon (web `after:-inset-1`).
                    Button(action: openRoomThreads) { RoomIcon(book: model.roomFace, size: 36) }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle().inset(by: -4))
                        .accessibilityLabel(String(localized: "Abrir os threads de \(model.title)"))
                        .accessibilityIdentifier(A11y.Room.threadsLink)
                } else {
                    RoomIcon(book: model.roomFace, size: 36)
                }
                if showThreads {
                    // The panel's bar (web RoomHeader `sheetTitle`, msg 3364): "Threads", the room under it.
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Threads").font(.inter(size: 15, weight: .semibold)).lineLimit(1)
                            .frame(minHeight: 20)
                        Text(model.title).font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                            .frame(minHeight: 16)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if threadBar {
                    threadCrumb
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(A11y.Room.title)
                } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        if roomCrumb {
                            Text(model.title).foregroundStyle(Theme.mutedForeground)
                                .lineLimit(1).frame(maxWidth: 96, alignment: .leading)
                                .layoutPriority(-1)
                                .accessibilityIdentifier(A11y.Room.crumb)
                            if model.mainDraft { mainDraftPencil }
                            DecoIcon("chevron-right", size: 16).font(.inter(size: 14, weight: .medium))
                                .foregroundStyle(Theme.subtleForeground)
                        }
                        Text(soloMain ? OfficialChat.name : model.threadTitle).lineLimit(1)
                    }
                    .font(.inter(size: 15, weight: .medium))
                    .frame(minHeight: 20)
                    if model.book.isChatChannel {
                        Text("Perfil oficial do deco.chat").font(.inter(size: 12)).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    } else if !model.loaded {
                        // Who's here isn't known yet (it read "0 pessoas").
                        Skeleton(width: 72, height: 10).frame(height: 16)
                    } else if !subtitle.isEmpty {
                        HStack(spacing: 4) {
                            if soloMain { DecoIcon("lock-01", size: 10) }
                            Text(subtitle).lineLimit(1)
                        }
                        .font(.inter(size: 12)).frame(minHeight: 16)
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(A11y.Room.presence)
                    }
                }
                }
            }
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            // What's left beside ← and the bar's 40pt buttons (Doc, Equipe, search, ⋮; a DM's and a group's: search,
            // ⋮); without a cap the bar pushes those into its overflow menu. 138 is ←, the bar's margins and the glass
            // around the buttons, measured on the iPhone Air (iOS 26.5).
            // Where the foot bar shows, Busca and ⋮ only (msgs 3279, 3328), as a DM's.
            .frame(maxWidth: max(80, width - 138 - (footBar || model.book.isConversation ? 2 : 4) * 40
                                    - Self.glassSlack),
                   alignment: .leading)
    }

    /// The warnings standard's foot (ds-aviso), above the composer or bar, centered: the snackbar (Snack.swift, 16
    /// above; a notice such as "Copiado" or "Thread deletada · Desfazer" is the same snackbar and goes first) and,
    /// under it, the connection's chip (8 above).
    private var snackbar: some View {
        VStack(spacing: 0) {
            if let brief = InboxBriefs.bar.shown(in: model.book.id), let undo = brief.undo {
                // The Inbox's summary: "Desfazer" for 5 s after an action on one row (inbox.brief-undo).
                BriefUndoBar(model: brief, undo: undo)
                    .padding(.bottom, model.link == nil ? 16 : 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let notice = model.notice, !(showThreads && model.noticeOfKill) {
                NoticePill(text: notice, undo: model.noticeUndo == nil ? nil : { Task { await model.undoKill() } },
                           id: A11y.Room.notice, undoID: A11y.Room.noticeUndo) { model.notice = nil }
                    .padding(.bottom, model.link == nil ? 16 : 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let snack = model.snack {
                RoomSnackbar(snack: snack) { model.dismissSnack() }
                    .padding(.bottom, model.link == nil ? 0 : -8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let link = model.link {
                ConnectionChip(link: link) { model.reconnect() }
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: model.snack?.id)
        .animation(.snappy, value: InboxBriefs.bar.shown(in: model.book.id)?.undo?.id)
        .animation(.snappy, value: model.notice)
        .animation(.easeOut(duration: 0.2), value: model.link)
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !model.loaded {
                        RoomSkeleton()
                    } else if model.hasOlder {
                        Spinner().frame(maxWidth: .infinity).padding(8)
                            .onAppear {
                                // iOS 17: the spinner coming into view is the cue (iOS 18+ reads the scroll offset).
                                if #unavailable(iOS 18) { loadOlder(proxy) }
                            }
                            .accessibilityIdentifier(A11y.Room.older)
                    }
                    // A broadcast's thread (Broadcast.swift, web BroadcastCard): what it asks of whom, and its
                    // recipient's Feito/Ciente, on top.
                    if model.loaded, model.thread != RoomModel.main, let epic = model.epic, epic.broadcast != nil {
                        BroadcastCardView(epic: epic, model: model)
                    }
                    // composer.agent-ask (web asks.ts heldByComposer): an ask that the composer holds is not in the body.
                    let held = Set(ComposerAsks.waiting(model.timelineMessages, thread: model.thread, me: model.me,
                                                        members: model.members, now: max(askClock, Date())).map(\.id))
                    let visible = model.timelineMessages.filter { !model.isHidden($0) && !held.contains($0.id) }
                    let started = Set(model.epics.compactMap(\.fromMsg))
                    // chat.system-lines (web composer/asks.ts askDone/askLines/askAnswer): your Claude's answered asks
                    // are system lines; the answer their line says leaves the timeline.
                    let asks = SystemLines.asks(in: visible, me: model.me, started: started)
                    let all = asks.answers.isEmpty ? visible : visible.filter { !asks.answers.contains($0.id) }
                    let messages = ProcessInfo.processInfo.environment["DECO_EXP_WINDOW"] != nil ? Array(all.suffix(60)) : all
                    let attention = RowAttention.unanswered(messages, reader: model.me, thread: model.thread,
                                                             room: model.book.id, waits: model.waits,
                                                             handle: model.me.flatMap { model.handles[$0] },
                                                             uid: model.me.flatMap { model.uids[$0] },
                                                             origin: auth.origin,
                                                             sendingThread: model.outbox.last { !$0.failed }?.thread ?? sendingThread)
                    let seen = model.seenFaces(in: messages.filter { $0.thread == model.thread })
                    // chat.unread-divider: the row the line goes over (the first one at or after the unread message).
                    // chat.system-lines (web foldMessages `system`): system lines in a row are one row, drawn by the first.
                    let system = SystemLines.fold(messages, standalone: SystemLines.standalone(
                        in: messages, started: started), ask: asks.line)
                    let dividerRow = divider.flatMap { id in messages.first { $0.id >= id }.map { system.head[$0.id] ?? $0.id } }
                    let mentionIDs = Set(unreadMentions(messages))
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        // chat.notices: a run of the same reminder shows once, "rodou N×" (a person's reminders; chat's
                        // fold with the system lines).
                        if !system.folded(message.id), system.runs[message.id] != nil || previous.map({ system.head[$0.id] != nil }) == true
                            || !(message.tag == "reminder" && previous?.tag == "reminder"
                             && previous?.text.split(separator: "\n").first == message.text.split(separator: "\n").first) {
                        if previous.map({ !Calendar.current.isDate($0.date, inSameDayAs: message.date) }) ?? true {
                            DaySeparator(date: message.date)
                        }
                        let outgoing = model.outgoing(message)
                        VStack(alignment: .trailing, spacing: 0) {
                        if message.id == dividerRow, let count = NewMessages.unreadCount(messages, from: message.id, me: model.me) {
                            Color.clear.frame(height: 0).id(TimelineAnchor.divider)
                            UnreadDivider(count: count)
                        }
                        if let run = system.runs[message.id] {
                            SystemLineRow(lines: run, model: model, faces: run.reduce(into: [RoomModel.SeenFace]()) { faces, line in
                                for face in seen[line.id] ?? [] where !faces.contains(where: { $0.key == face.key }) { faces.append(face) }
                            }, asks: asks.done)
                        } else {
                        MessageRow(
                            model: model, api: api, runs: model.reminderRuns(before: index, in: messages), message: message,
                            grouped: MessageRow.joins(message, after: previous),
                            attention: attention[message.id],
                            seen: seen[message.id] ?? [],
                            onReply: { model.replyingTo = model.message(message.id) ?? message; composerFocused = true },
                            onQuote: { id in withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) } },
                            onPerson: { person = $0 },
                            onAgent: { agentCard = AgentCardTarget($0, room: model.book.id) },
                            onThread: { model.open($0) },
                            cardNews: cardNews,
                            onFile: { file in Task { await openFile(file) } },
                            onEmoji: { emojiFor = message; showEmoji = true },
                            onForward: { forwarding = [model.message(message.id) ?? message] },
                            onJoinCall: startCall,
                            onDeclineCall: declineCall
                        )
                        // chat.optimistic-send: dimmed until the room's copy takes its place; nothing to act on yet.
                        .opacity(outgoing == nil ? 1 : 0.55)
                        .allowsHitTesting(outgoing == nil)
                        if let outgoing, outgoing.failed { UnsentBar(model: model, clientID: outgoing.clientID) }
                        }
                        }
                        .background(DayPillRowReader(ts: message.ts))
                        .id(message.id)
                        // The @ button stops counting a mention that came on screen (web controller.ts passMentions).
                        .onAppear { if watching, mentionIDs.contains(message.id) { passed.insert(message.id) } }
                        }
                    }
                    if model.loaded, model.thread == RoomModel.main, model.epics.isEmpty, !model.book.isConversation {
                        StartChecklist()
                    }
                    if let prod = model.epic?.prod {
                        ProductionBanner(prod: prod, epic: model.epic!, model: model)
                    }
                    // A done broadcast names its recipient (web broadcastDoneLine).
                    if model.thread != RoomModel.main, let epic = model.epic,
                       let line = Broadcast.doneLine(epic, name: { model.displayName($0) }) {
                        Text(verbatim: "✓ " + line).font(.inter(.subheadline).weight(.semibold))
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                            .padding(14)
                            .accessibilityIdentifier(A11y.Room.broadcastEnd)
                    }
                    if model.loaded, model.timelineMessages.isEmpty {
                        Text(model.book.isChatChannel ? "Nada aqui ainda." : "Nada aqui ainda. Escreva a primeira mensagem.")
                            .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    if !model.workers.isEmpty { WorkingCard(workers: model.workers, doing: model.doingTask) }
                    Color.clear.frame(height: 1).id(TimelineAnchor.bottom)
                }
                .padding(.bottom, 5)
                // Where the end of the chat is, on screen (iOS 17 too): the content's frame, as it scrolls.
                .background(GeometryReader { geometry in
                    Color.clear.preference(key: TimelineEnd.self, value: TimelineEnd.Value(content: geometry.frame(in: .global)))
                })
            }
            .background(GeometryReader { geometry in
                // What you see of the chat: its frame less the header and the composer (safe area insets).
                let frame = geometry.frame(in: .global)
                Color.clear.preference(key: TimelineEnd.self, value: TimelineEnd.Value(
                    top: frame.minY + geometry.safeAreaInsets.top, bottom: frame.maxY - geometry.safeAreaInsets.bottom))
            })
            .onPreferenceChange(TimelineEnd.self) { value in measured(value) }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .olderOnReachingTop { loadOlder(proxy) }
            .onReaderScroll { landing = nil }
            // chat.day-pill: the day of the topmost message in view while you scroll, over the list (web DayPill).
            .onPreferenceChange(DayPillRows.self) { rows in
                let ts = DayPill.at(rows, top: timelineTop)
                if ts != dayPillTS { dayPillTS = ts }
            }
            .onDayPillScroll { yours in
                dayPillHide?.cancel()
                if yours {
                    if (lastContentHeight ?? 0) > viewport + 1 { dayPillShown = true }
                } else if dayPillShown {
                    dayPillHide = Task { @MainActor in
                        try? await Task.sleep(for: DayPill.hold)
                        if !Task.isCancelled { dayPillShown = false }
                    }
                }
            }
            .overlay(alignment: .top) { FloatingDayPill(ts: dayPillTS, shown: dayPillShown) }
            .accessibilityIdentifier(A11y.Room.timeline)
            // chat.new-messages-pill: ↓ while you are away from the newest message, @ over it while a mention of you
            // is unread (web JumpToLatest.svelte), bottom right over the composer.
            .overlay(alignment: .bottomTrailing) {
                let shown = model.timelineMessages.filter { !model.isHidden($0) }
                let count = atBottom ? 0 : NewMessages.countBelow(shown, leftAt: leftAt, me: model.me)
                JumpButtons(showLatest: model.loaded && NewMessages.showsLatest(atBottom: atBottom, count: count, far: far),
                            count: count, mentions: model.loaded ? unreadMentions(shown).count : 0,
                            latest: { toLatest(proxy) }, mention: nextMention)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: atBottom)
            }
            .onChange(of: atBottom) { _, now in
                // Back at the newest message: ↓ goes and its count starts again (web controller.ts pin / unpin).
                if now { leftAt = nil; far = false } else if leftAt == nil { leftAt = model.timelineMessages.last?.id ?? 0 }
            }
            .onChange(of: model.timelineMessages.last?.id) { _, last in
                lineSinceHidden()
                // A thread that opened with no line yet: its messages are here now.
                if toDivider == model.thread, landOnDivider(proxy) { return }
                // The chat grew under the ↓ button's glide: it aims at the new end (web controller.ts `bottom`).
                if gliding { glide(proxy); return }
                // Reading further up a busy room: stay there; your own line always comes into view.
                guard last != nil, atBottom || model.timelineMessages.last?.author == model.me else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(TimelineAnchor.bottom, anchor: .bottom) }
            }
            .onChange(of: settled) { _, _ in
                // chat.unread-divider: the room opens at its first unread message, else at the newest (web #1498).
                // A notification opens the same way: no notification here names a message (web payload.ts drops #m).
                beginThread(model.thread)
                if landOnDivider(proxy) { return }
                if let last = model.messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: model.thread) { old, new in
                // The thread you leave: what you saw there is read (web controller.ts `seen`).
                if watching, let last = model.messages(in: old).last?.id { seenIn[old] = max(seenIn[old] ?? 0, last) }
                beginThread(new)
                if landOnDivider(proxy) { return }
                if !model.messages.isEmpty { proxy.scrollTo(TimelineAnchor.bottom, anchor: .bottom) }
            }
            .onChange(of: scenePhase) { _, phase in
                // One open rule (decocms/chat#1502): out of view (inactive too, as an unfocused web tab) the room reads
                // nothing; back in view is an open, and what came meanwhile goes under the line (web controller.ts
                // visibility).
                guard phase == .active else {
                    if hiddenAt == nil { hiddenAt = model.timelineMessages.last?.id }
                    model.setVisible(false, auth: auth)
                    return
                }
                model.setVisible(true, auth: auth)
                guard let since = hiddenAt else { return }
                lineSinceHidden()
                // The socket was closed while away: what came then arrives with its open, a moment from now.
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                    if scenePhase == .active, hiddenAt == since { hiddenAt = nil }
                }
            }
            // chat.scroll-anchor: a link to a message scrolls to it and lights it up.
            .onChange(of: model.focus) { _, focus in
                guard let focus else { return }
                // The chat goes to this message: it does not land on the unread line, which stays drawn.
                toDivider = nil
                landing = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(focus, anchor: .center) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation { model.focus = nil } }
            }
            // Last, so the scroll view's own modifiers (older pages at the top) stay on the scroll view.
            .background(Theme.wallpaper)
        }
    }

    @ViewBuilder private var composer: some View {
        // onboarding.welcome-chat: the welcome's end, over the composer of the room it landed in (web WelcomeLanding).
        if let landing = WelcomeLandings.shared.current, landing.room == model.book.id, !landing.closed,
           model.thread == RoomModel.main {
            WelcomeLandingCard(landing: landing, model: model, onconnect: { pane = .agents }, oninvite: { pane = .people })
        }
        if model.selecting {
            selectionBar
        } else if model.book.isChatChannel {
            Text("Esta conversa é só para receber.")
                .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                .padding(.vertical, 12).frame(maxWidth: .infinity)
                .background(.bar)
                .accessibilityIdentifier(A11y.Room.receiveOnly)
        } else if smartComposer == .off {
            agentOffBar
        } else if !waitingAsks.isEmpty, !askAway, model.editing == nil {
            // composer.agent-ask (web Composer.svelte `holding`): your Claude's ask in the composer's place.
            ComposerAskCard(asks: waitingAsks, model: model, state: $askState, ontype: { ask, prefill in
                // web Composer.svelte `type` → drafts.ts reply(ask, prefill): a multi-select's picked options lead
                // the draft; in Revisar it is a normal message.
                model.replyingTo = ask
                if ask != nil, !prefill.isEmpty {
                    model.draft = ComposerAsks.withChoice(model.draft, previous: askChoice, next: prefill)
                    askChoice = prefill
                }
                askAway = true
                composerFocused = true
            }, onsent: { ids in askSent.formUnion(ids) })
        } else if !waitingAsks.isEmpty, askAway {
            VStack(spacing: 0) {
                ComposerAskPill(asks: waitingAsks) {
                    if let reply = model.replyingTo, waitingAsks.contains(where: { $0.id == reply.id }) { model.replyingTo = nil }
                    askAway = false
                }
                composerBody
            }
        } else if let wait = waitHere, waitOpen, model.editing == nil {
            // composer.wait-done (web ComposerAsk `waitNow`): the thread's wait in the composer's place.
            WaitCard(wait: wait, busy: false, run: { action in runWait(wait, action) }, close: { waitOpen = false })
        } else {
            VStack(spacing: 0) {
                if waitingAsks.isEmpty, let wait = waitHere { WaitPill(wait: wait) { waitOpen = true } }
                if waitingAsks.isEmpty, !reviewJumps.isEmpty {
                    ReviewChip(jumps: reviewJumps, at: reviewAt) { jumpToReview() }
                }
                if waitUndo != nil { WaitUndoRow { undoWait() } }
                composerBody
            }
        }
    }

    /// composer.wait-done: this thread's highest wait on you that the bar handles (b › m), with no question of your
    /// Claude waiting (web Composer.svelte `waitHere`). A task in review is the review chip's (reviewJumps).
    private var waitHere: Me.Wait? {
        guard waitingAsks.isEmpty else { return nil }
        return DoneWaits.first(DoneWaits.here(model.waits, room: model.book.id, thread: model.thread))
    }

    /// "Pedido de ok" (web Composer.svelte `jumps`, decocms/chat#1660): this thread's tasks of yours in review with an
    /// ask to go to, the oldest ask first.
    private var reviewJumps: [ReviewJumps.Jump<Me.Wait>] {
        ReviewJumps.of(model.waits, room: model.book.id, thread: model.thread)
    }

    /// The review chip: to the next ask, scrolled to and lit as a link to a message is (chat.scroll-anchor, `follow`).
    private func jumpToReview() {
        let jumps = reviewJumps
        guard !jumps.isEmpty else { return }
        let next = jumps[reviewAt % jumps.count]
        reviewAt = (reviewAt + 1) % jumps.count
        Task { await follow(RoomLink(roomID: model.book.id, thread: model.thread, message: next.msg)) }
    }

    struct WaitUndo {
        let wait: Me.Wait
        let hidden: [Me.Wait]
        let timer: Task<Void, Never>
    }

    /// One action of the thread's wait (web ComposerAsk.svelte `runWait`).
    private func runWait(_ wait: Me.Wait, _ action: DoneWaits.Action) {
        switch action.effect {
        case .compose:
            // Responder: a reply to the message that waits (m, b), else a message in the thread; sending it resolves it.
            if "mb".contains(wait.ref.first ?? " "), let id = Int(wait.ref.dropFirst()), let message = model.message(id),
               !message.deleted {
                model.replyingTo = message
            }
            waitOpen = false
            composerFocused = true
        case .resolve:
            // ✓ Feito: the wait leaves every list at once and reaches the server after 5 s, unless Desfazer.
            settleWaitUndo()
            let hidden = model.hideWaits { $0.id == wait.id }
            waitOpen = false
            let timer = Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { settleWaitUndo() }
            }
            waitUndo = WaitUndo(wait: wait, hidden: hidden, timer: timer)
        }
    }

    /// Sends what Desfazer still held: the room's resolve; a refusal brings the wait back.
    private func settleWaitUndo() {
        guard let undo = waitUndo else { return }
        undo.timer.cancel()
        waitUndo = nil
        guard !HomeModel.usesSampleData else { return }
        let room = model.book.id
        Task {
            do { try await api.resolveWait(room, ref: undo.wait.ref) } catch {
                let back = undo.hidden.filter { wait in !model.waits.contains { $0.id == wait.id } }
                model.waits.append(contentsOf: back)
            }
        }
    }

    /// Desfazer: the wait comes back and nothing reaches the server.
    private func undoWait() {
        guard let undo = waitUndo else { return }
        undo.timer.cancel()
        waitUndo = nil
        let back = undo.hidden.filter { wait in !model.waits.contains { $0.id == wait.id } }
        model.waits.append(contentsOf: back)
    }

    /// composer.agent-ask (web asks.ts composerAsks): your Claude's asks that wait on you in this thread,
    /// the oldest first, less those the card already sent.
    private var waitingAsks: [Message] {
        ComposerAsks.waiting(model.messages, thread: model.thread, me: model.me, members: model.members,
                             now: max(askClock, Date()))
            .filter { !askSent.contains($0.id) }
    }

    /// inbox.agent-off-composer (web SmartComposer): in your Inbox, what its composer is; elsewhere `.unknown`, the
    /// plain composer.
    private var smartComposer: SmartInbox.Composer {
        // The room's agents read (RoomModel.agentsReads); a failed read keeps what was read, or the plain composer
        // (web: the composer when they can't be read).
        guard SmartInbox.isID(model.book.id) else { return .unknown }
        return SmartInbox.composer(HomeModel.usesSampleData ? .sample : model.inboxAgents)
    }

    /// With no agent of yours on in the Inbox, a quiet bar in the composer's place: the notices and the summary arrive
    /// anyway, and Ligar opens "Seus agents", where one is switched on or added (web "Seu agent · Conectar").
    private var agentOffBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ligue seu agent para conversar aqui").font(.inter(size: 15, weight: .medium))
                    .foregroundStyle(Theme.foreground)
                Text("Os avisos e o seu resumo chegam mesmo sem agent").font(.inter(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Ligar") { inboxAgents = true }
                .font(.inter(size: 14, weight: .medium))
                .buttonStyle(.deco(.outline))
                .accessibilityIdentifier(A11y.Room.agentOn)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.agentOff)
    }

    /// The field's placeholder; in the Inbox with an agent of yours on, "Fale com @<agent>…" (web SmartComposer).
    private var composerPlaceholder: String {
        if case let .on(name) = smartComposer { return String(localized: "Fale com @\(name)…") }
        return model.epic.map { String(localized: "Escrever em \($0.title)") } ?? String(localized: "Mensagem")
    }

    /// forward.select / forward.copy: the bar that replaces the composer.
    private var selectionBar: some View {
        HStack(spacing: 16) {
            Button("Cancelar") { model.selecting = false; model.selected = [] }
            Spacer()
            Text("\(model.selected.count) selecionadas").font(.inter(.subheadline).weight(.medium))
            Spacer()
            Button { model.copySelection() } label: { Image(systemName: "doc.on.doc") }
                .accessibilityLabel("Copiar")
                .accessibilityIdentifier(A11y.Room.copySelection)
            Button { forwarding = model.messages.filter { model.selected.contains($0.id) } } label: {
                Image(systemName: "arrowshape.turn.up.right")
            }
            .accessibilityLabel("Encaminhar")
            .accessibilityIdentifier(A11y.Room.forwardSelection)
        }
        .disabled(model.selected.isEmpty && false)
        .padding(.horizontal, 16).frame(height: 52)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.selectionBar)
    }

    private var composerBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.threadQuotes.isEmpty {
                // composer.app-reference: what an app quoted, sent before your text.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.threadQuotes) { quote in
                            HStack(spacing: 6) {
                                Image(systemName: "text.quote").font(.inter(.caption))
                                Text(quote.label).font(.inter(.caption).weight(.medium)).lineLimit(1)
                                Button { model.threadQuotes.removeAll { $0.id == quote.id } } label: {
                                    DecoIcon("x", size: 12).font(.inter(.caption2).weight(.bold))
                                }
                                .accessibilityLabel("Remover trecho")
                            }
                            .chip()
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.quote(quote.label))
                        }
                    }
                }
            }
            MentionSuggestions(model: model)
            if model.madeThread != nil {
                HStack {
                    Text("Thread criada").font(.inter(.caption).weight(.medium))
                    Spacer()
                    Button("Desfazer") { Task { await model.undoThread() } }.font(.inter(.caption).weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.undoThread)
                }
            }
            if let epic = model.epic, epic.isDone {
                // chat.thread-end: writing here reopens it.
                Label("Thread feita. Escreva aqui pra continuar.", image: "Icon-check-circle")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Room.threadEnd)
            }
            if let editing = model.editing {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.link).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Editando mensagem").font(.inter(.caption).weight(.semibold))
                        Text(String.strippingMarkdownForPreview(editing.text)).font(.inter(.caption)).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button { model.cancelEditing() } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground).accessibilityLabel("Cancelar edição")
                }
                .frame(height: 34)
                .accessibilityIdentifier(A11y.Room.editBar)
            }
            if let reply = model.replyingTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.brandGreen).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Respondendo a \(model.name(of: reply))").font(.inter(.caption).weight(.semibold))
                        Text(String.quotePreview(reply.text)).font(.inter(.caption)).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button { model.replyingTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Cancelar resposta")
                }
                .frame(height: 34)
                .accessibilityIdentifier(A11y.Room.replyBar)
            }
            if let typing = model.typingLine {
                Text(typing).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                    .accessibilityIdentifier(A11y.Room.typing)
            }
            if !model.attachments.isEmpty || model.uploading > 0 {
                // composer.attachments: removable cards before sending.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.attachments) { file in
                            HStack(spacing: 6) {
                                Image(systemName: file.type.hasPrefix("image/") ? "photo" : "doc")
                                Text(file.name).font(.inter(.caption)).lineLimit(1).frame(maxWidth: 120)
                                Button { model.detach(file) } label: { Image(systemName: "xmark.circle.fill") }
                                    .foregroundStyle(Theme.mutedForeground).accessibilityLabel("Remover \(file.name)")
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.muted))
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.attachment(file.id))
                        }
                        if model.uploading > 0 { Spinner() }
                    }
                }
            }
            // WhatsApp's composer: "+" on the left, a round field holding the text and the emoji, the mic on the right;
            // send takes the mic's place once there's something to send.
            HStack(alignment: .bottom, spacing: 6) {
                StillMenu(key: []) {
                    Button { showPhotos = true } label: { Label("Fotos", image: "Icon-image-01") }
                    Button { showFiles = true } label: { Label("Arquivos", image: "Icon-folder") }
                    Button { showPoll = true } label: { Label("Nova votação", image: "Icon-bar-chart-square-02") }
                        .accessibilityIdentifier(A11y.Interactive.pollCreate)
                } label: {
                    DecoIcon("plus", size: 24).font(.inter(size: 22, weight: .regular))
                        .frame(width: 36, height: 36).contentShape(Circle())
                }
                .foregroundStyle(Theme.foreground)
                .accessibilityLabel("Anexar")
                .accessibilityIdentifier(A11y.Room.attach)
                HStack(alignment: .bottom, spacing: 0) {
                TextField(composerPlaceholder, text: $model.draft, axis: .vertical)
                    .font(.inter(size: 17))
                    .lineLimit(1 ... 6)
                    .padding(.horizontal, 6).padding(.vertical, 5)
                    .frame(minHeight: 32)
                    .focused($composerFocused)
                    // chat.typing-indicator: leaving the field is a stop (web composer/typing.ts, on blur).
                    .onChange(of: composerFocused) { _, focused in if !focused { model.typingStopped() } }
                    .accessibilityIdentifier(A11y.Room.composer)
                Button { showEmoji = true } label: {
                    DecoIcon("face-smile", size: 20).font(.inter(size: 17))
                }
                .buttonStyle(.decoIcon)
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Emoji")
                .accessibilityIdentifier(A11y.Room.emoji)
                }
                .padding(.leading, 8).padding(.trailing, 2).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.muted))
                .overlay {
                    if composerFocused { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.input, lineWidth: 1) }
                }
                if dictation.listening || (!canSend && model.editing == nil) {
                    Button {
                        Task {
                            await dictation.toggle(into: $model.draft)
                            // The warnings standard: dictation that did not start is the snackbar's, not red text
                            // under the composer.
                            if let error = dictation.error { model.warn(.limit(error)); dictation.clearError() }
                        }
                    } label: {
                        Image(systemName: dictation.listening ? "stop.fill" : "mic").font(.inter(size: 19, weight: .regular))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(dictation.listening ? Theme.destructive : .clear))
                            .foregroundStyle(dictation.listening ? .white : Theme.foreground)
                    }
                    .accessibilityLabel(dictation.listening ? Text("Parar ditado") : Text("Ditar"))
                    .accessibilityIdentifier(A11y.Room.dictate)
                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                } else {
                    Button {
                        Task {
                            dictation.stop()
                            sending = true
                            let wasEditing = model.editing != nil
                            sendingThread = wasEditing ? nil : model.thread
                            await model.send()
                            sendingThread = nil
                            sending = false
                            // An edit is a one-off: put the keyboard away when it's saved.
                            if wasEditing, model.editing == nil { composerFocused = false }
                        }
                    } label: {
                        Image(systemName: model.editing == nil ? "arrow.up" : "checkmark")
                            .font(.inter(size: 16, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(canSend ? Theme.unread : Theme.muted))
                            .foregroundStyle(canSend ? Theme.background : Theme.mutedForeground)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel(model.editing == nil ? "Enviar" : "Salvar edição")
                    .accessibilityIdentifier(A11y.Room.send)
                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.15), value: canSend)
            // composer.drafts: under the field, as the web's (ComposerForm's last child, OrphanDrafts.svelte).
            OrphanDrafts(model: model)
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 8)
        .background(Theme.background)
    }

    /// A DM's other person (nil in your own DM).
    private var dmPeer: String? { model.members.first { $0 != model.me } }
    private var dmStatus: String {
        guard let peer = dmPeer else { return String(localized: "suas notas") }
        return model.online.contains(peer) ? String(localized: "online") : ""
    }

    // MARK: New messages (web chat#1498, chat-viewport/controller.ts)

    /// The newest line you read in this visit (web controller.ts `seen`): the threads you left and the one on screen,
    /// or only up to where the app went to the background (what came after is still unread).
    private var readUpTo: Int? {
        if let hiddenAt { return hiddenAt }
        let here = model.messages.last { model.outgoing($0) == nil }?.id
        return [here, seenIn.values.max()].compactMap { $0 }.max()
    }

    /// A thread opens: its line is found once its messages are here, and the ↓ and @ start again.
    private func beginThread(_ thread: String) {
        divider = nil
        leftAt = atBottom ? nil : model.timelineMessages.last?.id
        far = false
        passed = []
        watching = false
        landing = nil
        mentionFrom = NewMessages.readPoint(room: readFrom, seen: seenIn[thread]) ?? model.messages(in: thread).last?.id
        toDivider = thread
    }

    /// Places the "N mensagens não lidas" line over the thread's first unread message and puts it near the top; false
    /// when nothing is unread (or the read point is unknown): the thread opens at its newest message.
    /// Back in view: the line goes over the first message that came while away, once it is here.
    private func lineSinceHidden() {
        guard scenePhase == .active, let since = hiddenAt else { return }
        guard divider == nil else { hiddenAt = nil; return }
        divider = NewMessages.firstUnread(model.timelineMessages.filter { !model.isHidden($0) }, after: since, me: model.me)
        if divider != nil { hiddenAt = nil }
    }

    private func landOnDivider(_ proxy: ScrollViewProxy) -> Bool {
        guard toDivider == model.thread else { return false }
        let shown = model.timelineMessages.filter { !model.isHidden($0) }
        let messages = shown.filter { model.outgoing($0) == nil }
        guard !messages.isEmpty else { return false }
        toDivider = nil
        let point = NewMessages.readPoint(room: readFrom, seen: seenIn[model.thread])
        mentionFrom = point ?? messages.last?.id
        divider = NewMessages.firstUnread(messages, after: point, me: model.me)
        guard let divider, let row = shown.first(where: { $0.id >= divider })?.id else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { watching = true }
            return false
        }
        landing = row
        // The row first (the line is not drawn yet), then the line itself UNREAD_TOP down from the top (web
        // controller.ts), not at the top edge.
        proxy.scrollTo(row, anchor: .top)
        DispatchQueue.main.async { if landing == row { landOnLine(proxy) } }
        // Rows above draw late in a lazy stack: land again once they have, unless the reader moved first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if landing == row { landOnLine(proxy) }
            landing = nil
            watching = true
        }
        return true
    }

    /// room-sidebar.thread-card-news (web controller.ts `unreadIn`): a thread card's "N novas", the number its "N
    /// mensagens não lidas" line would show if it opened now (same read point, same messages, same "not yours"). Only
    /// while the room says the thread is new for you (`unreadThreads`) and you follow it; 0 with no read point.
    private func cardNews(_ epic: Epic) -> Int {
        guard model.unreadThreads.contains(epic.id), model.follows(epic, origin: auth.origin) else { return 0 }
        let lines = model.messages(in: epic.id).filter { !model.isHidden($0) }
            .map { ThreadCardNews.Line(id: $0.id, author: $0.author, agent: $0.isAgent) }
        return ThreadCardNews.count(lines, after: NewMessages.readPoint(room: readFrom, seen: seenIn[epic.id]),
                                    me: model.me, unread: true)
    }

    /// The @ button's count: your mentions in the thread after the read point that you have not seen.
    private func unreadMentions(_ shown: [Message]) -> [Int] {
        guard let me = model.me else { return [] }
        return NewMessages.mentions(shown, from: mentionFrom, passed: passed, me: me) {
            RowAttention.mentions($0, reader: me, handle: model.handles[me], uid: model.uids[me], origin: auth.origin)
        }
    }

    /// The "N mensagens não lidas" line, `NewMessages.dividerTop` down from the top of what you see.
    private func landOnLine(_ proxy: ScrollViewProxy) {
        // The anchor has no height: its top goes to this fraction of the chat's height.
        let anchor = viewport > NewMessages.dividerTop ? UnitPoint(x: 0.5, y: NewMessages.dividerTop / viewport) : .top
        proxy.scrollTo(TimelineAnchor.divider, anchor: anchor)
    }

    /// Where the end of the chat is now: at the bottom (within 80 pt, as the web), far (more than a chat height up).
    private func measured(_ value: TimelineEnd.Value) {
        guard let content = value.content, let top = value.top, let bottom = value.bottom else { return }
        let height = bottom - top
        if abs(height - viewport) > 0.5 { viewport = height }
        if abs(top - timelineTop) > 0.5 { timelineTop = top }
        let grew = abs(content.height - (lastContentHeight ?? content.height)) > 0.5
        if grew || lastContentHeight == nil { lastContentHeight = content.height }
        let now = content.maxY - bottom
        if abs(now - below) > 0.5 { below = now }
        let far = NewMessages.far(below: now, viewport: height)
        if far != self.far { self.far = far }
        // Only a scroll leaves the bottom: a new line growing the chat keeps it there, so it follows (web `pinned`).
        let bottomNow = NewMessages.atBottom(below: now)
        if bottomNow != atBottom, bottomNow || !grew { atBottom = bottomNow }
    }

    /// ↓: to the newest message, and the chat follows new messages again (web chat#1500, surface.ts `end`). It glides;
    /// from more than two chat heights up it first jumps at once to one chat height above the end; with reduced motion
    /// it jumps.
    private func toLatest(_ proxy: ScrollViewProxy) {
        toDivider = nil
        landing = nil
        leftAt = nil
        far = false
        if reduceMotion {
            proxy.scrollTo(TimelineAnchor.bottom, anchor: .bottom)
            return
        }
        guard NewMessages.jumpsFirst(below: below, viewport: viewport) else { return glide(proxy) }
        // The end one chat height under the bottom of what you see: the bottom anchor at twice the chat's height.
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { proxy.scrollTo(TimelineAnchor.bottom, anchor: UnitPoint(x: 0.5, y: 2)) }
        // The glide starts once the jump has drawn, so it is not folded into it.
        DispatchQueue.main.async { glide(proxy) }
    }

    /// The glide itself: a new message meanwhile calls it again, so it aims at the new end, not a snap.
    private func glide(_ proxy: ScrollViewProxy) {
        gliding = true
        glides += 1
        let mine = glides
        withAnimation(.easeOut(duration: 0.3)) {
            proxy.scrollTo(TimelineAnchor.bottom, anchor: .bottom)
        } completion: {
            if glides == mine { gliding = false }
        }
    }

    /// @: to your next unread mention, lit (chat.scroll-anchor); it is then passed.
    private func nextMention() {
        guard let id = unreadMentions(model.timelineMessages.filter { !model.isHidden($0) }).first else { return }
        passed.insert(id)
        model.focus = id
    }

    /// One page of older lines per trip to the top. Not on the way in, and not
    /// again until the last page has settled — the spinner's onAppear used to
    /// fire after every page and pull the whole history.
    private func loadOlder(_ proxy: ScrollViewProxy) {
        guard model.hasOlder, olderArmed else { return }
        if #unavailable(iOS 18) {
            guard Date().timeIntervalSince(enteredAt) > 1.5 else { return }
        }
        olderArmed = false
        let anchor = model.messages.first?.id
        model.loadOlder()
        // Keep the line that was on top where it was.
        if let anchor { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo(anchor, anchor: .top) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { olderArmed = true }
    }

    /// Goes where a link to this room points: its thread, then the message, the doc, the file or the app.
    private func follow(_ link: RoomLink) async {
        pane = nil
        let thread = link.thread ?? link.message.flatMap { model.message($0)?.thread } ?? RoomModel.main
        if thread != model.thread { model.open(thread) }
        if let message = link.message {
            await model.reach(message)
            // The warnings standard: a link with no place on screen yet says so in the snackbar.
            if model.message(message) == nil { model.warn(.refused(String(localized: "Mensagem não encontrada."))) } else { model.focus = message }
        }
        switch link.target {
        case .doc:
            if !model.book.isChatChannel { pane = .doc }
        case .app: linkedApp = link.target; pane = .apps
        case let .file(id):
            if model.file(id) == nil { await model.fetchFiles() }
            if let file = model.file(id) {
                await openFile(file)
            } else {
                model.warn(.failed(Self.openFileFailure)) { Task { await follow(link) } }
            }
        case nil: break
        }
    }

    private func openFile(_ file: Message.File) async {
        if model.book.isChatChannel, file.isHTML {
            channelDocument = .room(name: file.name, fileID: file.id)
        } else if let text = await FileTextView.load(file, room: model.book.id, api: api) {
            textFile = text
        } else {
            do { viewing = try await FileDownload.local(file, room: model.book.id, api: api) }
            catch {
                model.warn(error, Self.openFileFailure, context: "file.open") { Task { await openFile(file) } }
            }
        }
    }

    /// C02: a file that did not open (from a link or a chip): the snackbar, with "Tentar de novo".
    private static var openFileFailure: String { String(localized: "Não deu para abrir o arquivo.") }

    /// Who's in this room's call while you aren't (nil = no call, or you're in it).
    private var othersInCall: [String]? {
        let people = model.callPeers.filter { !$0.isRecorder && $0.email != model.me }
        let mine = CallHub.shared.call?.room == model.book.id && CallHub.shared.inCall
        return people.isEmpty || mine ? nil : people.map { model.displayName($0.email) }
    }

    private var callLabel: String {
        if othersInCall != nil { return String(localized: "Entrar na call") }
        if model.book.isDM { return String(localized: "Ligar pra \(model.title)") }
        return String(localized: "Iniciar chamada")
    }

    private func startCall() { joinCall(record: true) }
    /// chat.call-lines: Recusar on the ringing line — RingCard's decline when the ring came on /ws-me, else the same
    /// call (web createCallApi().decline(room)).
    private func declineCall() {
        Task {
            if CallHub.shared.ring?.room == model.book.id { await CallHub.shared.decline(auth: auth) }
            else { try? await api.callDecline(model.book.id) }
        }
    }

    private func joinCall(record: Bool) {
        Task {
            await CallHub.shared.join(room: model.book.id, title: model.title, thread: model.book.isDM ? RoomModel.main : model.thread,
                                      me: model.me, names: model.names, avatars: model.avatars, auth: auth, record: record)
        }
    }

    /// "Call sem gravar" (web RoomScene `onstartcallplain`): a room whose calls are recorded, with no call on (the
    /// recorder alone doesn't count) and none of yours here.
    private var callPlain: Bool {
        let mine = CallHub.shared.call?.room == model.book.id && CallHub.shared.inCall
        return model.callsOn && model.callRecorded && !mine && model.callPeers.allSatisfy(\.isRecorder)
    }

    /// ⋮'s "Call sem gravar": starts this room's call without the recorder (`norec=1`).
    private var callPlainItem: some View {
        Button { joinCall(record: false) } label: { Label("Call sem gravar", systemImage: "video.slash") }
            .accessibilityIdentifier(A11y.Call.startPlain)
    }

    /// call.start-join: a call is on here — "Entrar na call: Ana, Bia".
    private func joinBar(_ names: [String]) -> some View {
        Button(action: startCall) {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.inter(.caption))
                Text("Entrar na call: \(names.prefix(4).joined(separator: ", "))\(names.count > 4 ? " +\(names.count - 4)" : "")")
                    .font(.inter(.subheadline).weight(.semibold)).lineLimit(1)
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.success))
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .accessibilityIdentifier(A11y.Call.join)
    }

    /// inbox.workspace on the phone: the thing the item is about, one tap away over the thread.
    private func artifactBar(_ artifact: ItemArtifact) -> some View {
        HStack(spacing: 10) {
            Image(systemName: { if case .doc = artifact { return "doc.text" }; return "paperclip" }())
                .foregroundStyle(Theme.mutedForeground)
            Text(artifact.name).font(.inter(.subheadline).weight(.medium)).lineLimit(1)
            Spacer()
            Button("Abrir") {
                switch artifact {
                case .doc: pane = .doc
                case let .file(file):
                    Task {
                        viewing = try? await FileDownload.local(Message.File(id: file.id, name: file.name, type: file.type),
                                                                room: model.book.id, api: api)
                    }
                }
            }
            .font(.inter(.subheadline).weight(.semibold))
            .accessibilityIdentifier(A11y.Room.artifactOpen)
            Button { withAnimation { self.artifact = nil } } label: { DecoIcon("x", size: 20) }
                .buttonStyle(.decoIcon).controlSize(.small)
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Fechar")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.card))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.artifact)
    }

    /// At most one /api/me per quiet 2 s: a busy room changes the id often, and each change cancels the last wait.
    private func refreshWaits() async {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        guard !Task.isCancelled, !HomeModel.usesSampleData, let me = try? await api.me() else { return }
        // A wait under Desfazer stays hidden until its resolve is sent (web hideWait's hold).
        let waits = (me.waits ?? []).filter { $0.book_id == model.book.id && $0.id != waitUndo?.wait.id }
        // web application/inbox.ts: what waits on you changed, so Pra você reads the server's list again.
        if waits != model.waits { model.readForYouSoon() }
        model.waits = waits
        model.unreadCounts = me.unreadCounts(in: model.book.id)
        model.notificationLevel = me.notificationLevel
    }

    private var canSend: Bool {
        !sending && model.uploading == 0
            && (!model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (model.editing == nil && (!model.attachments.isEmpty || !model.threadQuotes.isEmpty)))
    }
}

extension RoomView {
    /// An agent's or a bot's card from the room (web RoomScene provideAgentRoom): what the room knows of it, a jump to
    /// its current task, your own agent's switch, its person's card, and a bot's "Gerenciar" (the People pane).
    fileprivate func agentCardSheet(_ target: AgentCardTarget) -> some View {
        let live = AgentLive.of(model.agentsRoom, acks: model.acks, thread: { model.message($0)?.thread }, me: model.me,
                                now: Date().timeIntervalSince1970 * 1000, owner: target.owner, name: target.name)
        let room = model.book.id
        return AgentCard(
            api: api, target: target, live: live,
            botInfo: target.botID.map { id in
                { HomeModel.usesSampleData ? nil : (try? await api.bots(room)).flatMap { BotInfo.of($0.bots, id: id) } }
            },
            onOpen: { _, thread in agentCard = nil; model.open(thread) },
            onToggle: target.owner == model.me ? live?.id.map { id in
                { on in Task { try? await api.setDelivery(room, on: on, agent: id); _ = try? await model.agentsReads.refresh() } }
            } : nil,
            onOwner: { owner in
                agentCard = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { person = owner }
            },
            onManage: { _ in
                agentCard = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pane = .people }
            }
        )
    }
}

private struct Person: Identifiable {
    let id: String
}

/// "Hoje", "Ontem", else the date (chat.messages).
struct DaySeparator: View {
    let date: Date

    var body: some View {
        // WhatsApp's day pill, in the middle of the timeline.
        DayCapsule(text: DayPill.day(date))
            .frame(maxWidth: .infinity)
            .padding(.top, 14).padding(.bottom, 6)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.dayPill)
            // chat.day-pill: the floating pill hides while a divider is under it.
            .background(DayPillRowReader(ts: nil))
    }
}

/// The day divider's capsule; the floating day pill (chat.day-pill) wears the same.
private struct DayCapsule: View {
    let text: String

    var body: some View {
        Text(text).font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.mutedForeground)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Theme.bubble).shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5))
    }
}

/// chat.day-pill: the timeline's rows in view (messages and day dividers), in the window, for `DayPill.at`.
private struct DayPillRows: PreferenceKey {
    static let defaultValue: [DayPill.Row] = []
    static func reduce(value: inout [DayPill.Row], nextValue: () -> [DayPill.Row]) { value.append(contentsOf: nextValue()) }
}

/// One row's frame for DayPillRows: a message's time, or nil for a day divider.
private struct DayPillRowReader: View {
    let ts: Double?

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            Color.clear.preference(key: DayPillRows.self, value: [DayPill.Row(ts: ts, minY: frame.minY, maxY: frame.maxY)])
        }
    }
}

/// chat.day-pill (web DayPill.svelte): the day of the topmost message in view, floating at the top of the chat while
/// you scroll. It sits in the chat's overlay, under the top bar (the safe area), and does not move the rows.
private struct FloatingDayPill: View {
    let ts: Double?
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var said = ""

    var body: some View {
        let visible = shown && ts != nil && !said.isEmpty
        DayCapsule(text: said)
            .padding(.top, 8).padding(.horizontal, 16)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: visible ? DayPill.fadeIn : DayPill.fadeOut), value: visible)
            .allowsHitTesting(false)
            .accessibilityHidden(!visible)
            .accessibilityIdentifier(A11y.Room.dayPillFloating)
            // The last day it said stays on it while it fades over a divider.
            .onAppear { if let ts { said = DayPill.label(Date(timeIntervalSince1970: ts / 1000)) } }
            .onChange(of: ts) { _, ts in if let ts { said = DayPill.label(Date(timeIntervalSince1970: ts / 1000)) } }
    }
}

extension RoomView {
    /// room-shell.rename-thread, room-sidebar.kill-thread: in the open thread's ⋮ after "Copiar link da thread", as the
    /// web's ⋮ on a phone (RoomHeader.svelte); "Deletar thread" only where you can also rename. Between them the read
    /// item (ThreadMenuItems): the open thread has nothing new, so "Marcar como não lida", which goes back to the
    /// room's list (or main) first, as ← does, since the open view would read it again.
    @ViewBuilder private func renameAndKill(_ id: String, renamable: Bool, killable: Bool) -> some View {
        if renamable {
            Button { startRenaming(id) } label: { Label("Renomear thread", image: "Icon-pencil-01") }
                .accessibilityIdentifier(A11y.Room.renameThread)
        }
        let unread = model.isBold(id)
        Button {
            if !unread, model.thread == id { model.open(RoomModel.main, record: false); showThreads = roomThreads }
            Task { await model.setThreadRead(id, read: unread) }
        } label: {
            if unread { Label("Marcar como lida", image: "Icon-check") } else { Label("Marcar como não lida", image: "Icon-mail-01") }
        }
        .accessibilityIdentifier(A11y.Room.threadReadMenu)
        if renamable, killable {
            Button(role: .destructive) { Task { await model.killThread(id, via: "header") } } label: {
                Label("Deletar thread", image: "Icon-trash-01")
            }
            .accessibilityIdentifier(A11y.Room.killThreadMenu)
        }
    }

    /// Opens "Renomear thread" with the title as it is now (not as the menu last drew it).
    private func startRenaming(_ id: String) {
        renameDraft = model.epics.first { $0.id == id }?.title ?? ""
        renaming = id
    }

    /// The foot bar's Link in a room's main (deco.chat msg 3328): the room's link.
    private func copyRoomLink() {
        UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)"
        model.notice = String(localized: "Link da sala copiado")
    }

    private func copyThreadLink(_ epic: Epic) {
        UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)?t=\(epic.id)"
        model.notice = String(localized: "Link da thread copiado")
    }

    /// room-sidebar.status: a thread's status pill; the menu changes it.
    @ViewBuilder var statusBar: some View {
        if let epic = model.epic {
            HStack {
                StillMenu(key: [epic.id, epic.displayStatus]) {
                    ForEach(["todo", "doing", "review", "done"], id: \.self) { status in
                        Button { Task { await model.setStatus(epic.id, status) } } label: {
                            Label(StatusPill.label(status), systemImage: StatusPill.icon(status))
                        }
                    }
                } label: {
                    StatusPill(status: epic.displayStatus)
                }
                .accessibilityIdentifier(A11y.Room.status)
                // room-sidebar.thread-copy-link: 🔗 right after the status, as on the web.
                Button { copyThreadLink(epic) } label: {
                    DecoIcon("link-01", size: 16).font(.inter(.caption).weight(.semibold)).frame(width: 32, height: 26).contentShape(Rectangle())
                }
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Copiar link da thread")
                .accessibilityIdentifier(A11y.Room.threadLink)
                Button { pane = .tasks } label: {
                    Text(epic.tasks.isEmpty ? LocalizedStringKey("Tarefas") : LocalizedStringKey("\(epic.tasksDone)/\(epic.tasks.count) tarefas"))
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                .accessibilityIdentifier(A11y.Tasks.open)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.bar)
        }
    }
}

struct StatusPill: View {
    let status: String

    var body: some View {
        Label(Self.label(status), systemImage: Self.icon(status))
            .font(.inter(.caption).weight(.semibold))
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Self.color(status).opacity(0.15)))
            .foregroundStyle(Self.color(status))
    }

    static func label(_ status: String) -> LocalizedStringKey {
        switch status {
        case "doing": "Fazendo"
        case "review": "Requer ação"
        case "done": "Feito"
        case "dismissed": "Descartada"
        default: "A fazer"
        }
    }

    static func icon(_ status: String) -> String {
        switch status {
        case "doing": "circle.lefthalf.filled"
        case "review": "exclamationmark.circle"
        case "done": "checkmark.circle.fill"
        default: "circle"
        }
    }

    static func color(_ status: String) -> Color {
        switch status {
        case "doing": Theme.notice
        case "review": Theme.warning
        case "done": Theme.success
        default: Theme.mutedForeground
        }
    }
}

/// Links to the room that's open stay in it. A modifier of its own, as HomeView's AppLinks: a redraw of the room doesn't
/// make a new action, which would redraw everything that reads it.
private struct OwnLinks: ViewModifier {
    let room: String
    @Binding var tapped: RoomLink?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if let link = RoomLink(url), link.roomID == room { tapped = link } else { openURL(url) }
            return .handled
        })
    }
}

/// room-shell.skeleton: the room's shape while it loads.
/// The lines as MessageRow draws them, so nothing moves when they land: on a phone
/// a 28 face on the name's line and the text under it; from a tablet up, the 40 face column.
struct RoomSkeleton: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let stacked = sizeClass != .regular
        VStack(alignment: .leading, spacing: 24) {
            ForEach([(96, 0.6, 0.4), (128, 0.8, 0), (80, 0.5, 0), (112, 0.7, 0.3)], id: \.0) { name, text, more in
                HStack(alignment: .top, spacing: 16) {
                    if !stacked { Skeleton(width: 40, height: 40) }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            if stacked { Skeleton(width: 28, height: 28) }
                            Skeleton(width: CGFloat(name), height: 12)
                            Skeleton(width: 40, height: 10)
                        }
                        ForEach([text, more].filter { $0 > 0 }, id: \.self) { share in
                            Skeleton(height: 14).containerRelativeFrame(.horizontal) { width, _ in max(0, width - (stacked ? 56 : 112)) * share }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel("Carregando a sala")
        .accessibilityIdentifier(A11y.Room.skeleton)
    }
}

/// onboarding.room-start: a room with no threads yet says how to begin; it
/// goes away with the first thread.
struct StartChecklist: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Comece por aqui").font(.inter(.subheadline).weight(.semibold))
            Label("Diga o que esta sala quer entregar", systemImage: "1.circle")
            Label("Chame o seu Claude com @claude", systemImage: "2.circle")
            Label("Peça a primeira thread com tarefas", systemImage: "3.circle")
        }
        .font(.inter(.subheadline))
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .padding(14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Room.start)
    }
}

extension RoomView {
    /// Who you are and the names behind ids, for chips and mentions.
    var richContext: RichContext {
        var me: Set<String> = []
        if let email = model.me {
            if let handle = model.handles[email] { me.insert(handle.lowercased()) }
            me.insert(String(email.split(separator: "@").first ?? "").lowercased())
            if let first = model.displayName(email).split(separator: " ").first { me.insert(first.lowercased()) }
        }
        return RichContext(me: me,
                           files: Dictionary(model.files.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                           threads: Dictionary(model.epics.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a }),
                           rooms: [model.book.id: model.title],
                           links: localLinks)
    }

    /// rich-text.app-links: what the open room's own state names without asking (web linkResolver.ts `localLink`):
    /// its threads with their owners, and the call chat. A message link and the room itself ask the server.
    private var localLinks: [String: LinkResolution] {
        let room = model.book.id
        var links: [String: LinkResolution] = [:]
        for epic in model.epics {
            links[LinkResolution.key(RoomLink(roomID: room, thread: epic.id))] =
                .thread(room: room, thread: epic.id, title: epic.title, ownerName: epic.owner.map(model.displayName))
        }
        links[LinkResolution.key(RoomLink(roomID: room, thread: LinkResolution.callThread))] = model.book.isDM ? .private
            : .thread(room: room, thread: LinkResolution.callThread, title: "", ownerName: nil)
        return links
    }
}

/// The phone bar's round icon buttons (web HEADER_PHONE_ICON: size-10 rounded-full, icon 20, muted ghost).
private struct RoomToolbarAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inter(size: 20))
            .foregroundStyle(Theme.mutedForeground)
            .frame(width: 40, height: 40)
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

private struct ViewedFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct Forwarded: Identifiable {
    let messages: [Message]
    var id: String { messages.map { String($0.id) }.joined(separator: ",") }
}

/// A broadcast's thread, on top (web BroadcastCard.svelte): "Para você · prazo sex., 19/12 · marque quando terminar" and,
/// for its recipient, "Marcar como feito" (or "Ciente"), which marks the thread done. Done, it says "Feito" / "Ciente".
/// It reads the thread's `broadcast`, not the c wait, so it still says what it was once done.
struct BroadcastCardView: View {
    /// The failure beside the button (the warnings standard: next to its origin).
    static var failure: String { String(localized: "Não deu para marcar como feito.") }
    let epic: Epic
    let model: RoomModel
    @State private var busy = false

    var body: some View {
        if let card = Broadcast.card(epic, me: model.me) {
            HStack(spacing: 12) {
                Avatar(email: card.sender, name: model.displayName(card.sender), photoVersion: model.avatars[card.sender], size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Broadcast.head(card, name: { model.displayName($0) })).font(.inter(.subheadline).weight(.medium))
                    Text(verbatim: Broadcast.stateLine(card)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                Spacer(minLength: 0)
                if card.done {
                    Label(card.mode == .ack ? String(localized: "Ciente") : String(localized: "Feito"), image: "Icon-check-circle")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                } else if card.mine {
                    Button {
                        busy = true
                        Task { await model.markBroadcastDone(epic.id); busy = false }
                    } label: {
                        Label(Broadcast.doneLabel(card.mode), image: "Icon-check").font(.inter(.subheadline).weight(.medium))
                    }
                    .buttonStyle(.deco)
                    .disabled(busy)
                    .accessibilityIdentifier(A11y.Room.broadcastDone)
                }
            }
            .padding(12)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The warnings standard: a refused "Marcar como feito" says so under its button, with "Tentar de novo".
                if model.broadcastFailed == epic.id, card.mine, !card.done {
                    FailureLine(text: Self.failure) { busy = true; Task { await model.markBroadcastDone(epic.id); busy = false } }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 12).padding(.bottom, 10)
                }
            }
            .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.card))
            .padding(.horizontal, 10).padding(.top, 10)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.broadcastCard)
        }
    }
}

/// chat.production: the thread's deploy stage at its end.
struct ProductionBanner: View {
    let prod: Epic.Production
    let epic: Epic
    let model: RoomModel

    var body: some View {
        let changedSince = !epic.isDone && model.messages.contains { $0.author == model.me && $0.ts > (prod.at ?? .infinity) }
        VStack(alignment: .leading, spacing: 4) {
            if prod.stage == "verified" {
                Text("✓✓ Verificado em prod").font(.inter(.subheadline).weight(.semibold)).foregroundStyle(Theme.success)
            } else if changedSince {
                Text("🚀↻ Uma versão está no ar · correções em andamento").font(.inter(.subheadline).weight(.semibold))
                Text("Você pediu mudanças depois desse deploy; a próxima versão ainda não subiu.").font(.inter(.caption))
            } else {
                Text("🚀 No ar").font(.inter(.subheadline).weight(.semibold))
                Text("Falta o agent verificar em prod.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            if let note = prod.note { Text(note).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .padding(14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Interactive.production)
    }
}

/// chat.thinking as the web's working card: the last thing in the chat, in the
/// agent's colour, "Claude de Ana está trabalhando nisso" and a spinner. With a task of the thread in doing, it names
/// it and its place: "Claude de Ana está fazendo: <task> · 2 de 5" (web ChatWorking.svelte).
private struct WorkingCard: View {
    let workers: [String]
    var doing: (task: Epic.Task, k: Int, n: Int)?

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.18))
                .overlay { Text("✻").font(.inter(size: 15, weight: .bold)) }
                .frame(width: 32, height: 32)
            Group {
                if let doing {
                    Text(verbatim: "\(workers.joined(separator: ", ")) ")
                        + (workers.count == 1 ? Text("está fazendo:") : Text("estão fazendo:"))
                        + Text(verbatim: " \(doing.task.title)").fontWeight(.semibold)
                        + Text(verbatim: " · ").fontWeight(.regular).foregroundColor(.white.opacity(0.8))
                        + Text("\(doing.k) de \(doing.n)").fontWeight(.regular).foregroundColor(.white.opacity(0.8))
                } else {
                    Text(workers.count == 1 ? "\(workers[0]) está trabalhando nisso"
                                            : "\(workers.joined(separator: ", ")) estão trabalhando nisso")
                }
            }
            .font(.inter(size: 14, weight: .medium))
            Spacer(minLength: 0)
            // ponytail: a system spinner, not the web's turning ✻: a forever animation keeps the UI tests from going idle.
            Spinner().foregroundStyle(.white)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.agentTile(nil)))
        .padding(.horizontal, 12).padding(.top, 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Interactive.workers)
    }
}

/// The timeline's measures for chat.new-messages-pill: the content's frame and what you see of the chat, in the window.
private struct TimelineEnd: PreferenceKey {
    struct Value: Equatable {
        var content: CGRect?
        var top: CGFloat?
        var bottom: CGFloat?
    }
    static let defaultValue = Value()
    static func reduce(value: inout Value, nextValue: () -> Value) {
        let next = nextValue()
        value.content = next.content ?? value.content
        value.top = next.top ?? value.top
        value.bottom = next.bottom ?? value.bottom
    }
}

extension View {
    /// The reader's own scroll (iOS 18+): a landing on the unread line gives way to it.
    @ViewBuilder func onReaderScroll(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollPhaseChange { _, current in if current == .interacting { action() } }
        } else {
            self
        }
    }

    /// chat.day-pill (iOS 18+): `true` when your finger moves the chat, `false` when its scroll comes to rest after one
    /// of yours (a fling's end too). A scroll you did not make (a jump, a new line, the room opening) says nothing.
    @ViewBuilder func onDayPillScroll(_ action: @escaping (_ yours: Bool) -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollPhaseChange { previous, current in
                if current == .interacting { action(true) }
                if current == .idle, previous == .interacting || previous == .decelerating { action(false) }
            }
        } else {
            self
        }
    }

    /// Only a user scroll can request history. Initial layout and programmatic
    /// jumps can also put the viewport near the top on a slow device.
    @ViewBuilder func olderOnReachingTop(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollPhaseChange { previous, current, context in
                guard current == .idle, previous == .interacting || previous == .decelerating else { return }
                let geometry = context.geometry
                if geometry.contentOffset.y + geometry.contentInsets.top < 80 { action() }
            }
        } else {
            self
        }
    }
}


/// The left edge goes back as ← does: a thread to the thread it was opened from (else main), the main conversation home. The bar's
/// own ← hides the system's back button, and with it the navigation stack's edge gesture.
private struct ThreadEdgeBack: ViewModifier {
    let back: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.gesture(ThreadEdgePan(back: back))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .global)
                    .onEnded { drag in
                        let offset = drag.translation
                        if drag.startLocation.x <= 20, offset.width >= 60, offset.width > abs(offset.height) * 1.5 {
                            back()
                        }
                    }
            )
        }
    }
}

@available(iOS 18, *)
private struct ThreadEdgePan: UIGestureRecognizerRepresentable {
    let back: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let pan = UIScreenEdgePanGestureRecognizer()
        pan.edges = .left
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIScreenEdgePanGestureRecognizer, context: Context) {
        if pan.state == .ended, pan.translation(in: pan.view).x >= 60 {
            back()
        }
    }
}

/// The room's notice (shown at the foot as the snackbar, RoomView `snackbar`): gone after the model's noticeLife (3 s); after "Deletar thread" it carries "Desfazer"
/// and stays the model's undoWindow (5 s). Under the thread sheet, "Deletar thread"'s notices show in the sheet instead
/// (ThreadsPanel).
private struct RoomNotice: ViewModifier {
    let model: RoomModel

    func body(content: Content) -> some View {
        content
            // Shown at the foot as the snackbar (RoomView `snackbar`, ds-aviso); here only its clock.
            .task(id: model.notice) {
                guard model.notice != nil, model.noticeUndo == nil else { return }
                do {
                    try await Task.sleep(nanoseconds: UInt64(model.noticeLife * 1_000_000_000))
                    model.notice = nil
                } catch {}
            }
    }
}

/// room-shell.rename-thread: the ⋮'s "Renomear thread" dialog, as the web's on a phone (RoomHeader.svelte). The field
/// opens with the title selected; Salvar (or return) sends a new title; it closes without saving when another thread
/// comes on screen or you can no longer rename this one.
private struct RenameThreadDialog: ViewModifier {
    let model: RoomModel
    @Binding var renaming: String?
    @Binding var draft: String

    func body(content: Content) -> some View {
        content
            .alert("Renomear thread", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nome da thread", text: Binding(get: { draft }, set: { draft = RoomModel.clamped($0) }))
                    .submitLabel(.done)
                    .onSubmit(save)
                    .accessibilityIdentifier(A11y.Room.renameField)
                Button("Cancelar", role: .cancel) { renaming = nil }
                Button("Salvar", action: save)
                    .disabled(RoomModel.renamedTitle(draft, shown: shownTitle) == nil)
                    .accessibilityIdentifier(A11y.Room.renameSave)
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                guard renaming != nil, let field = note.object as? UITextField else { return }
                DispatchQueue.main.async { field.selectAll(nil) }
            }
            .onChange(of: model.thread) { _, _ in renaming = nil }
            .onChange(of: model.canRenameThread) { _, can in if !can { renaming = nil } }
    }

    /// The title of the thread being renamed (a row's may not be the open one).
    private var shownTitle: String { model.epics.first { $0.id == renaming }?.title ?? model.threadTitle }

    private func save() {
        guard let id = renaming else { return }
        renaming = nil
        let text = draft
        Task { await model.renameThread(id, to: text) }
    }
}

/// The room's notice capsule. After "Deletar thread" it carries "Desfazer" (room-sidebar.kill-thread).
struct NoticePill: View {
    let text: String
    let undo: (() -> Void)?
    let id: String
    let undoID: String
    let dismiss: () -> Void

    /// ds-aviso: the room's notice is the snackbar (DarkToast), "Desfazer" its one button.
    var body: some View {
        DarkToast(icon: "info-circle", label: Text(verbatim: text), labelID: id,
                  button: undo == nil ? nil : Text("Desfazer"), buttonID: undoID, action: undo, dismiss: dismiss)
            .accessibilityElement(children: .contain)
    }
}

/// chat.optimistic-send: under a send the room did not confirm, "Não enviada" with Tentar de novo (the same client
/// id) and Apagar (web composer/outbox.ts, chat-android ChatPane OutgoingRow).
private struct UnsentBar: View {
    let model: RoomModel
    let clientID: String

    var body: some View {
        HStack(spacing: 12) {
            DecoIcon("alert-circle", size: 14).foregroundStyle(Theme.destructive)
            Text("Não enviada").font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.destructive)
            Button("Tentar de novo") { Task { await model.retry(clientID) } }
                .font(.inter(.caption).weight(.semibold))
                .accessibilityIdentifier(A11y.Room.resend)
            // ds-aviso: "Apagar" is not red; the line's red is "Não enviada".
            Button("Apagar") { model.discard(clientID) }
                .font(.inter(.caption).weight(.semibold))
                .accessibilityIdentifier(A11y.Room.discardUnsent)
        }
        .padding(.horizontal, 14).padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.unsent)
    }
}

/// Hands the room its icon and colour as the lists have them now (RoomModel.listed): from your rooms (/api/me), else
/// the company's rooms (a room outside your list), else the ones it opened with (RoomIconVersion). Draws nothing.
private struct RoomFaceSync: View {
    let model: RoomModel
    @Environment(\.roomSwitching) private var roomSwitching

    private struct Listed: Equatable {
        let icon: Double?
        let tint: String?
    }

    private var listed: Listed {
        let home = roomSwitching?.model
        let mine = home?.me?.books.first { $0.id == model.book.id }
        let company = home?.companyRooms.first { $0.id == model.book.id }
        return Listed(icon: RoomIconVersion.pick(opened: model.book.icon, mine: mine.map(\.icon), company: company.map(\.icon)),
                      tint: mine.map(\.tint) ?? model.book.tint)
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: listed, initial: true) { _, now in model.listed(icon: now.icon, tint: now.tint) }
    }
}

/// room-shell.title-menu: the room menu (RoomMenuItems) as the room name's long-press menu; what needs a sheet or a
/// confirmation is the home's (HomeModel.menuAsk), presented over the room.
struct RoomTitleMenu: ViewModifier {
    let book: Book?
    let home: HomeModel?

    func body(content: Content) -> some View {
        if let book, let home {
            // A menu with a primary action opens on a long press (with the system's haptic) and does nothing on a tap,
            // as the title did. A `.contextMenu` never fires on an iOS 26 toolbar item.
            Menu {
                RoomMenuItems(book: book, model: home) { home.menuAsk = $0 }
            } label: {
                content
            } primaryAction: {}
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityHint(Text("Toque longo abre o menu da sala"))
        } else {
            content
        }
    }
}
