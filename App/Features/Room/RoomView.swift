import os
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct RoomView: View {
    let auth: AuthModel
    let api: ChatAPI
    @State private var model: RoomModel
    @State private var sending = false
    @State private var showThreads = false
    @State private var switching = false
    @State private var welcoming = false
    static let signposter = OSSignposter(subsystem: "cx.deco.ios", category: "perf")
    @MainActor static var openSpan: OSSignpostIntervalState?
    @State private var atBottom = true
    @State private var olderArmed = true
    @State private var enteredAt = Date()
    /// inbox.workspace: what the Inbox item that opened this room is about.
    @State private var artifact: ItemArtifact?
    /// The link that opened this room, followed once its state is here (navigation.deep-links).
    private let link: RoomLink
    @State private var arrived = false
    /// The app a link points to, for the Apps pane.
    @State private var linkedApp: RoomLink.Target?
    /// A link to this room tapped inside it.
    @State private var tapped: RoomLink?
    @Environment(\.roomSwitching) private var roomSwitching
    @State private var width: CGFloat = 390
    @State private var person: String?
    @State private var pane: RoomPane?
    @State private var docMode = DocPane.Mode.read
    /// The newest message when the doc opened: the line over the composer shows what came after it.
    @State private var openedAt = 0
    @State private var showEmoji = false
    @State private var emojiFor: Message?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var viewing: URL?
    @State private var forwarding: [Message]?
    @State private var dictation = Dictation()
    @State private var showPoll = false
    @FocusState private var composerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(book: Book, auth: AuthModel, api: ChatAPI, link: RoomLink, waits: [Me.Wait] = [], unreadCounts: [String: Int] = [:]) {
        self.auth = auth
        self.api = api
        let model = RoomModel(book: book, thread: link.thread ?? RoomModel.main)
        model.waits = waits
        model.unreadCounts = unreadCounts
        self.link = link
        _model = State(initialValue: model)
    }

    /// Doc and Tarefas open in the chat's place inside the room, not as a page over it: the bar (the Doc button closes
    /// what it opened), the composer and the chat's scroll stay (documents.message-box).
    private var docked: RoomPane? { pane == .doc || pane == .tasks ? pane : nil }

    /// ← and the left edge: out of the doc to the chat, then out of the thread to the room's main conversation.
    private func goBack() {
        if docked != nil { pane = nil } else { model.open(RoomModel.main) }
    }

    var body: some View {
        Group {
            if let removed = model.lost {
                // room-shell.access-lost
                ContentUnavailableView(removed ? "Você foi removido desta sala." : "Sem acesso a esta sala…",
                                       systemImage: "lock",
                                       description: Text(removed ? "Peça pra alguém da sala te chamar de novo." : "Peça acesso pelo link da sala."))
                    .accessibilityIdentifier(A11y.Room.lost)
            } else {
                timeline
                    .accessibilityHidden(docked != nil)
                    .overlay {
                        if let docked {
                            RoomPaneView(pane: docked, model: model, api: api, auth: auth, docMode: $docMode) { _, _ in }
                                // In a thread the room's own edge gesture does it (ThreadEdgeBack below).
                                .modifier(ThreadEdgeBack(isInThread: model.thread == RoomModel.main, back: goBack))
                        }
                    }
                    .safeAreaInset(edge: .top) {
                        if docMode != .full {
                            VStack(spacing: 0) {
                                statusBar
                                if let names = othersInCall { joinBar(names) }
                                if let artifact { artifactBar(artifact) }
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        // The keyboard leaves room for one field: the doc's, while you edit it.
                        if docMode != .edit { composer }
                    }
            }
        }
            .background(Theme.background)
            .modifier(ThreadEdgeBack(isInThread: model.thread != RoomModel.main, back: goBack))
            .navigationDestination(item: Binding(get: { docked == nil ? pane : nil }, set: { if docked == nil { pane = $0 } })) { pane in
                RoomPaneView(pane: pane, model: model, api: api, auth: auth, app: linkedApp) { thread, message in
                    Task { await follow(RoomLink(roomID: model.book.id, thread: thread, message: message)) }
                }
                .navigationTitle(pane.title)
                .navigationBarTitleDisplayMode(.inline)
            }
            .onChange(of: pane) { _, now in
                if now == nil { linkedApp = nil }
                docMode = .read
                if docked != nil { composerFocused = false; openedAt = model.newestID }
            }
            .toolbar(docMode == .full ? .hidden : .visible, for: .navigationBar)
            // A link to this room moves inside it, as on the web; any other is the home's.
            .modifier(OwnLinks(room: model.book.id, tapped: $tapped))
            .onChange(of: tapped) { _, link in
                guard let link else { return }
                tapped = nil
                Task { await follow(link) }
            }
            .overlay(alignment: .top) {
                if let notice = model.notice {
                    Text(notice).font(.footnote.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(.bar))
                        .padding(.top, 6)
                        .accessibilityIdentifier(A11y.Room.notice)
                        .task { try? await Task.sleep(nanoseconds: 3_000_000_000); model.notice = nil }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(model.thread != RoomModel.main || docked != nil)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .toolbar {
                // Leading, after the back button: centered, a long name runs
                // under the back button and the three buttons (iOS 26 glass).
                // In a thread, back goes to the room's main conversation, not home (as the web's ←).
                // From the doc, back goes to the chat it covers.
                if model.thread != RoomModel.main || docked != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: goBack) { Image(systemName: "chevron.left").font(.body.weight(.semibold)) }
                            .accessibilityLabel(docked == nil ? "Voltar pra conversa principal" : "Voltar pra conversa")
                            .accessibilityIdentifier(docked == nil ? A11y.Room.backToMain : A11y.Pane.back)
                    }
                }
                if #available(iOS 26, *) {
                    ToolbarItem(placement: .topBarLeading) { header }.sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) { header }
                }
                // room-shell.top-bar: Doc and Pessoas in sight, the rest under ⋮.
                // One item, so the bar can't fold Pessoas into its overflow.
                // Editing the doc, its "Pronto" takes their place.
                if docMode != .edit { ToolbarItem(placement: .topBarTrailing) { HStack(spacing: 18) {
                    if model.book.isGroup {
                        // dms.group: a DM's bar with Pessoas (who's in it, invite one more) in sight and no Doc.
                        // Its search stays under ⋮, so the title keeps a DM's width (a third button cut it to "Rafa…").
                        Button { pane = .people } label: { Image(systemName: "person.2") }
                            .accessibilityLabel("Pessoas")
                            .accessibilityIdentifier(A11y.Pane.people)
                    } else if model.book.isDM {
                        // dms.conversation: a DM has no Doc or Pessoas; its search is "in the conversation".
                        Button { pane = .search } label: { Image(systemName: "magnifyingglass") }
                            .accessibilityLabel("Buscar na conversa")
                            .accessibilityIdentifier(A11y.Pane.open(RoomPane.search.rawValue))
                    } else {
                    // One tap opens the doc, the next one closes it, back to the chat as it was.
                    Button { pane = pane == .doc ? nil : .doc } label: {
                            // documents.task-progress: "Doc 2/4" in a thread with tasks.
                            if let epic = model.epic, !epic.tasks.isEmpty {
                                Label("\(epic.tasksDone)/\(epic.tasks.count)", systemImage: "doc.text").labelStyle(.titleAndIcon)
                                    .font(.caption.weight(.semibold))
                            } else {
                                Image(systemName: "doc.text")
                            }
                        }
                        .symbolVariant(pane == .doc ? .fill : .none)
                        .accessibilityAddTraits(pane == .doc ? .isSelected : [])
                        .accessibilityLabel(model.epic.map { $0.tasks.isEmpty ? "Doc" : "Doc \($0.tasksDone)/\($0.tasks.count)" } ?? "Doc")
                            .accessibilityIdentifier(A11y.Pane.doc)
                        Button { pane = .people } label: { Image(systemName: "person.2") }
                            .accessibilityLabel("Pessoas")
                            .accessibilityIdentifier(A11y.Pane.people)
                    }
                    let epic = model.epic, call = model.callsOn ? callLabel : nil
                    let unread = !model.unreadThreads.subtracting([model.thread]).isEmpty
                    if pane == .doc { docMenu } else { StillMenu(key: [roomSwitching != nil, call, epic?.id, epic?.isDone, unread]) {
                        if let call {
                            // call.start-join
                            Button(action: startCall) { Label(call, systemImage: "phone") }
                                .accessibilityIdentifier(A11y.Call.start)
                        }
                        if roomSwitching != nil {
                            Button { switching = true } label: { Label("Trocar de sala", systemImage: "arrow.left.arrow.right") }
                                .accessibilityIdentifier(A11y.Home.switcherOpen)
                        }
                        // room-sidebar.thread-copy-link: the open thread's link and status at hand, not only in the
                        // thread list's long press.
                        if let epic {
                            Button { copyThreadLink(epic) } label: { Label("Copiar link da thread", systemImage: "link") }
                                .accessibilityIdentifier(A11y.Room.copyThreadLink)
                            Button { Task { await model.setStatus(epic.id, epic.isDone ? "todo" : "done") } } label: {
                                epic.isDone ? Label("Reabrir", systemImage: "arrow.uturn.backward")
                                    : Label("Marcar como feita", systemImage: "checkmark.circle")
                            }
                            .accessibilityIdentifier(A11y.Room.threadDoneMenu)
                            Divider()
                        }
                        Button { showThreads = true } label: { Label("Threads", systemImage: "list.bullet.indent") }
                            .accessibilityIdentifier(A11y.Room.threads)
                        ForEach([RoomPane.agents, .sandboxes, .tasks, .files, .apps, .pins, .decisions, .reminders, .search]) { item in
                            Button { pane = item } label: { Label(item.title, systemImage: item.icon) }
                                .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .overlay(alignment: .topTrailing) {
                                if unread {
                                    Circle().fill(Theme.destructive).frame(width: 8, height: 8).offset(x: 4, y: -3)
                                }
                            }
                    }
                    .accessibilityLabel("Mais")
                    .accessibilityIdentifier(A11y.Pane.more) }
                } } }
            }
            // inbox.wait-badges: what waits on you here goes once it's answered or read
            // (the server resolves it); read it again on each thread and after you write.
            .task(id: "\(model.thread)-\(model.messages.last?.id ?? 0)") { await refreshWaits() }
            .task(id: model.loaded) {
                // Once: this runs again each time the room comes back from a pane.
                guard model.loaded, !arrived else { return }
                arrived = true
                await follow(link)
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
                if loaded, Welcome.shows(book: model.book, me: model.me) { welcoming = true }
            }
            .sheet(isPresented: $welcoming, onDismiss: { Welcome.done(model.me) }) {
                WelcomeSheet(inviter: model.displayName(model.book.owner ?? ""), room: model.title, roomID: model.book.id) {
                    welcoming = false
                }
            }
            .sheet(isPresented: $switching) {
                if let roomSwitching { RoomSwitcherSheet(switching: roomSwitching, current: model.book.id) }
            }
            .sheet(isPresented: $showThreads) {
                ThreadsSheet(model: model) { thread in
                    pane = nil
                    model.open(thread)
                    showThreads = false
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: Binding(get: { person.map(Person.init) }, set: { person = $0?.id })) { who in
                ProfileView(api: api, who: who.id, name: model.displayName(who.id), photoVersion: model.avatars[who.id])
            }
            .sheet(isPresented: $showEmoji) {
                EmojiPicker { emoji in
                    if let target = emojiFor { model.react(target.id, emoji); emojiFor = nil } else { model.draft += emoji }
                }
            }
            .sheet(item: Binding(get: { viewing.map(ViewedFile.init) }, set: { viewing = $0?.url })) { file in
                FileViewer(url: file.url).ignoresSafeArea()
            }
            .sheet(item: Binding(get: { forwarding.map(Forwarded.init) }, set: { forwarding = $0?.messages })) { item in
                ForwardSheet(messages: item.messages, from: model, api: api) {
                    forwarding = nil
                    model.selecting = false
                    model.selected = []
                }
            }
            .sheet(isPresented: $showPoll) { PollCreateSheet(model: model) }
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
            .onAppear { model.start(auth: auth); Chime.openRoom = model.book.id }
            .onDisappear { model.stop(); if Chime.openRoom == model.book.id { Chime.openRoom = nil } }
    }

    /// The doc's own ⋯, in the room's bar while the doc is open.
    private var docMenu: some View {
        StillMenu(key: []) {
            Button { docMode = .edit } label: { Label("Editar", systemImage: "pencil") }
                .accessibilityIdentifier(A11y.Doc.edit)
            Button { docMode = .versions } label: { Label("Versões do doc", systemImage: "clock.arrow.circlepath") }
                .accessibilityIdentifier(A11y.Doc.versions)
            Button { docMode = .full } label: { Label("Expandir", systemImage: "arrow.up.left.and.arrow.down.right") }
                .accessibilityIdentifier(A11y.Doc.expand)
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityIdentifier(A11y.Doc.menu)
    }

    /// The PWA's one-line header: title ▾ and who is here (room-shell.phone-header).
    private var header: some View {
        // Web RoomHeader on a phone: the room's face (36), title 15 over a 12 subtitle.
        Button { showThreads = true } label: {
            HStack(spacing: 8) {
                if model.book.isDM, let peer = dmPeer {
                    Avatar(email: peer, name: model.displayName(peer), photoVersion: model.avatars[peer] ?? model.book.peerAvatar, size: 36)
                } else if model.book.isGroup {
                    GroupAvatar(people: model.groupPeople.map {
                        GroupAvatar.Face(email: $0, name: model.displayName($0), photoVersion: model.avatars[$0])
                    }, size: 36, ring: Theme.background)
                    .accessibilityIdentifier(A11y.Room.groupFace)
                } else {
                    RoomIcon(book: model.book, size: 36)
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        (docked.map { Text($0.title) } ?? Text(model.threadTitle)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    if !model.loaded, model.connected {
                        // Who's here isn't known yet (it read "0 pessoas").
                        Skeleton(width: 72, height: 10).frame(height: 15)
                    } else {
                        Text(model.connected ? (docked != nil ? model.threadTitle : model.book.isDM ? dmStatus : model.book.isGroup && model.thread == RoomModel.main ? model.groupSubtitle : model.presence) : String(localized: "reconectando…"))
                            .font(.system(size: 12)).lineLimit(1)
                            .foregroundStyle(model.connected ? Theme.mutedForeground : Theme.destructive)
                            .accessibilityIdentifier(model.connected ? A11y.Room.presence : A11y.Room.offline)
                    }
                }
            }
            .foregroundStyle(Theme.foreground)
            // What's left beside the back button and Doc/Pessoas/⋮ (~270pt);
            // without a cap the bar pushes those into its overflow menu.
            // "Doc 1/2" is wider than the bare icon. A group's bar has two buttons (Pessoas, ⋮), not three:
            // its title takes that room ("Rafael, Valls" whole on the iPhone Air, not "Rafa…").
            .frame(maxWidth: max(80, width - (model.book.isGroup ? 215 : model.epic?.tasks.isEmpty == false ? 310 : 270)),
                   alignment: .leading)
        }
        .accessibilityIdentifier(A11y.Room.title)
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !model.loaded {
                        RoomSkeleton()
                    } else if model.hasOlder {
                        ProgressView().frame(maxWidth: .infinity).padding(8)
                            .onAppear {
                                // iOS 17: the spinner coming into view is the cue (iOS 18+ reads the scroll offset).
                                if #unavailable(iOS 18) { loadOlder(proxy) }
                            }
                            .accessibilityIdentifier(A11y.Room.older)
                    }
                    let all = model.messages.filter { !model.isHidden($0) }
                    let messages = ProcessInfo.processInfo.environment["DECO_EXP_WINDOW"] != nil ? Array(all.suffix(60)) : all
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        // chat.notices: a run of the same reminder shows once, "rodou N×".
                        if !(message.tag == "reminder" && previous?.tag == "reminder"
                             && previous?.text.split(separator: "\n").first == message.text.split(separator: "\n").first) {
                        if previous.map({ !Calendar.current.isDate($0.date, inSameDayAs: message.date) }) ?? true {
                            DaySeparator(date: message.date)
                        }
                        MessageRow(
                            model: model, api: api, runs: model.reminderRuns(before: index, in: messages), message: message,
                            // A reply always starts its own group: its quote sits on top of its name (web model.ts).
                            grouped: message.replyTo == nil && previous.map { $0.author == message.author && $0.isAgent == message.isAgent
                                && $0.agentName == message.agentName && message.ts - $0.ts < 5 * 60 * 1000
                                && Calendar.current.isDate($0.date, inSameDayAs: message.date) } ?? false,
                            onReply: { model.replyingTo = model.message(message.id) ?? message; composerFocused = true },
                            onQuote: { id in withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) } },
                            onPerson: { person = $0 },
                            onThread: { model.open($0) },
                            onFile: { file in Task { viewing = try? await FileDownload.local(file, room: model.book.id, api: api) } },
                            onEmoji: { emojiFor = message; showEmoji = true },
                            onForward: { forwarding = [model.message(message.id) ?? message] },
                            onJoinCall: startCall
                        )
                        .id(message.id)
                        }
                    }
                    if model.loaded, model.thread == RoomModel.main, model.epics.isEmpty, !model.book.isConversation {
                        StartChecklist()
                    }
                    if let prod = model.epic?.prod {
                        ProductionBanner(prod: prod, epic: model.epic!, model: model)
                    }
                    if model.loaded, model.messages.isEmpty {
                        Text("Nada aqui ainda. Escreva a primeira mensagem.")
                            .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    if !model.workers.isEmpty { WorkingCard(workers: model.workers) }
                    // Whether you're at the end: only then does a new line pull the view down.
                    Color.clear.frame(height: 1)
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
                .padding(.bottom, 5)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .olderOnReachingTop { loadOlder(proxy) }
            .accessibilityIdentifier(A11y.Room.timeline)
            .onChange(of: model.messages.last?.id) { _, last in
                // Reading further up a busy room: stay there; your own line always comes into view.
                guard let last, atBottom || model.messages.last?.author == model.me else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: model.thread) { _, _ in
                if let last = model.messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
            // chat.scroll-anchor: a link to a message scrolls to it and lights it up.
            .onChange(of: model.focus) { _, focus in
                guard let focus else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(focus, anchor: .center) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation { model.focus = nil } }
            }
        }
    }

    @ViewBuilder private var composer: some View {
        if model.selecting, docked == nil {
            selectionBar
        } else {
            composerBody
        }
    }

    /// forward.select / forward.copy: the bar that replaces the composer.
    private var selectionBar: some View {
        HStack(spacing: 16) {
            Button("Cancelar") { model.selecting = false; model.selected = [] }
            Spacer()
            Text("\(model.selected.count) selecionadas").font(.subheadline.weight(.medium))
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
                                Image(systemName: "text.quote").font(.caption)
                                Text(quote.label).font(.caption.weight(.medium)).lineLimit(1)
                                Button { model.threadQuotes.removeAll { $0.id == quote.id } } label: {
                                    Image(systemName: "xmark").font(.caption2.weight(.bold))
                                }
                                .accessibilityLabel("Remover trecho")
                            }
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(Capsule().fill(Theme.muted))
                            .foregroundStyle(Theme.foreground)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.quote(quote.label))
                        }
                    }
                }
            }
            if docked != nil { PeekLine(model: model, after: openedAt, sending: sending) { pane = nil } }
            MentionSuggestions(model: model)
            if model.madeThread != nil {
                HStack {
                    Text("Thread criada").font(.caption.weight(.medium))
                    Spacer()
                    Button("Desfazer") { Task { await model.undoThread() } }.font(.caption.weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.undoThread)
                }
            }
            if let epic = model.epic, epic.isDone {
                // chat.thread-end: writing here reopens it.
                Label("Thread feita. Escreva aqui pra continuar.", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Room.threadEnd)
            }
            if let editing = model.editing {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.link).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Editando mensagem").font(.caption.weight(.semibold))
                        Text(String.strippingMarkdownForPreview(editing.text)).font(.caption).lineLimit(1)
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
                        Text("Respondendo a \(model.name(of: reply))").font(.caption.weight(.semibold))
                        Text(String.strippingMarkdownForPreview(reply.text)).font(.caption).lineLimit(1)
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
            if model.unconfirmed != nil {
                // system.unconfirmed: it may or may not have landed; the person checks.
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.warning)
                    Text("Ainda sem confirmação da sala.").font(.caption.weight(.medium))
                    Spacer()
                    Button("Conferi a sala") { model.dismissUnconfirmed() }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.checked)
                    Button("Enviar de novo") { Task { await model.resend() } }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.resend)
                }
                .accessibilityIdentifier(A11y.Room.unconfirmed)
            }
            if let typing = model.typingLine {
                Text(typing).font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                    .accessibilityIdentifier(A11y.Room.typing)
            }
            if let error = model.sendError ?? dictation.error {
                Text(error).font(.caption).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.sendError)
            }
            if !model.attachments.isEmpty || model.uploading > 0 {
                // composer.attachments: removable cards before sending.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.attachments) { file in
                            HStack(spacing: 6) {
                                Image(systemName: file.type.hasPrefix("image/") ? "photo" : "doc")
                                Text(file.name).font(.caption).lineLimit(1).frame(maxWidth: 120)
                                Button { model.detach(file) } label: { Image(systemName: "xmark.circle.fill") }
                                    .foregroundStyle(Theme.mutedForeground).accessibilityLabel("Remover \(file.name)")
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.muted))
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.attachment(file.id))
                        }
                        if model.uploading > 0 { ProgressView() }
                    }
                }
            }
            // room-shell.phone-layout: one rounded field (24) holding "+", the text,
            // emoji and mic; send takes the mic's place once there's something to send.
            HStack(alignment: .bottom, spacing: 2) {
                StillMenu(key: []) {
                    Button { showPhotos = true } label: { Label("Fotos", systemImage: "photo.on.rectangle") }
                    Button { showFiles = true } label: { Label("Arquivos", systemImage: "folder") }
                    Button { showPoll = true } label: { Label("Nova votação", systemImage: "chart.bar.xaxis") }
                        .accessibilityIdentifier(A11y.Interactive.pollCreate)
                } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                        .frame(width: 32, height: 32).contentShape(Circle())
                }
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Anexar")
                .accessibilityIdentifier(A11y.Room.attach)
                TextField(model.epic.map { String(localized: "Escrever em \($0.title)") } ?? String(localized: "Mensagem"), text: $model.draft, axis: .vertical)
                    .font(.system(size: 17))
                    .lineLimit(1 ... 6)
                    .padding(.horizontal, 6).padding(.vertical, 5)
                    .frame(minHeight: 32)
                    .focused($composerFocused)
                    .accessibilityIdentifier(A11y.Room.composer)
                Button { showEmoji = true } label: {
                    Image(systemName: "face.smiling").font(.system(size: 17)).frame(width: 32, height: 32)
                }
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Emoji")
                .accessibilityIdentifier(A11y.Room.emoji)
                if dictation.listening || (!canSend && model.editing == nil) {
                    Button { Task { await dictation.toggle(into: $model.draft) } } label: {
                        Image(systemName: dictation.listening ? "stop.fill" : "mic").font(.system(size: 16, weight: .medium))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(dictation.listening ? Theme.destructive : .clear))
                            .foregroundStyle(dictation.listening ? .white : Theme.mutedForeground)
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
                            await model.send()
                            sending = false
                            // An edit is a one-off: put the keyboard away when it's saved.
                            if wasEditing, model.editing == nil { composerFocused = false }
                        }
                    } label: {
                        Image(systemName: model.editing == nil ? "arrow.up" : "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(canSend ? Theme.primary : Theme.muted))
                            .foregroundStyle(canSend ? Theme.primaryForeground : Theme.mutedForeground)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel(model.editing == nil ? "Enviar" : "Salvar edição")
                    .accessibilityIdentifier(A11y.Room.send)
                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.15), value: canSend)
            .padding(.horizontal, 6).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 24).fill(Theme.muted))
            .overlay {
                if composerFocused { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.input, lineWidth: 1) }
            }
        }
        .padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 12)
        .background(Theme.background)
    }

    /// A DM's other person (nil in your own DM).
    private var dmPeer: String? { model.members.first { $0 != model.me } }
    private var dmStatus: String {
        guard let peer = dmPeer else { return String(localized: "suas notas") }
        return model.online.contains(peer) ? String(localized: "online") : ""
    }

    /// One page of older lines per trip to the top. Not on the way in, and not
    /// again until the last page has settled — the spinner's onAppear used to
    /// fire after every page and pull the whole history.
    private func loadOlder(_ proxy: ScrollViewProxy) {
        guard model.hasOlder, olderArmed, Date().timeIntervalSince(enteredAt) > 1.5 else { return }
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
            if model.message(message) == nil { model.notice = String(localized: "Mensagem não encontrada") } else { model.focus = message }
        }
        switch link.target {
        case .doc: pane = .doc
        case .app: linkedApp = link.target; pane = .apps
        case let .file(id):
            if model.file(id) == nil { await model.fetchFiles() }
            if let file = model.file(id) { viewing = try? await FileDownload.local(file, room: model.book.id, api: api) }
            if viewing == nil { model.notice = String(localized: "Não deu pra abrir o arquivo") }
        case nil: break
        }
    }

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

    private func startCall() {
        Task {
            await CallHub.shared.join(room: model.book.id, title: model.title, thread: model.book.isDM ? RoomModel.main : model.thread,
                                      me: model.me, names: model.names, avatars: model.avatars, auth: auth)
        }
    }

    /// call.start-join: a call is on here — "Entrar na call: Ana, Bia".
    private func joinBar(_ names: [String]) -> some View {
        Button(action: startCall) {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.caption)
                Text("Entrar na call: \(names.prefix(4).joined(separator: ", "))\(names.count > 4 ? " +\(names.count - 4)" : "")")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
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
            Text(artifact.name).font(.subheadline.weight(.medium)).lineLimit(1)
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
            .font(.subheadline.weight(.semibold))
            .accessibilityIdentifier(A11y.Room.artifactOpen)
            Button { withAnimation { self.artifact = nil } } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Fechar")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.artifact)
    }

    /// At most one /api/me per quiet 2 s: a busy room changes the id often, and each change cancels the last wait.
    private func refreshWaits() async {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        guard !Task.isCancelled, !HomeModel.usesSampleData, let me = try? await api.me() else { return }
        model.waits = (me.waits ?? []).filter { $0.book_id == model.book.id }
        model.unreadCounts = me.unreadCounts(in: model.book.id)
    }

    private var canSend: Bool {
        !sending && model.uploading == 0
            && (!model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (model.editing == nil && (!model.attachments.isEmpty || !model.threadQuotes.isEmpty)))
    }
}

private struct Person: Identifiable {
    let id: String
}

/// "Hoje", "Ontem", else the date (chat.messages).
private struct DaySeparator: View {
    let date: Date

    var body: some View {
        // Web Chat.svelte: a hairline each side, the day in the middle.
        HStack(spacing: 12) {
            Rectangle().fill(Theme.border).frame(height: 1)
            Text(label).font(.caption.weight(.medium)).foregroundStyle(Theme.mutedForeground).fixedSize()
            Rectangle().fill(Theme.border).frame(height: 1)
        }
        .padding(.horizontal, 28)
        .padding(.top, 21)
        .padding(.bottom, 3)
    }

    private var label: String {
        if Calendar.current.isDateInToday(date) { return String(localized: "Hoje") }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "Ontem") }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

extension RoomView {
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
                    Image(systemName: "link").font(.caption.weight(.semibold)).frame(width: 32, height: 26).contentShape(Rectangle())
                }
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Copiar link da thread")
                .accessibilityIdentifier(A11y.Room.threadLink)
                Button { pane = pane == .tasks ? nil : .tasks } label: {
                    Text(epic.tasks.isEmpty ? LocalizedStringKey("Tarefas") : LocalizedStringKey("\(epic.tasksDone)/\(epic.tasks.count) tarefas"))
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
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
            .font(.caption.weight(.semibold))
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
            Text("Comece por aqui").font(.subheadline.weight(.semibold))
            Label("Diga o que esta sala quer entregar", systemImage: "1.circle")
            Label("Chame o seu Claude com @claude", systemImage: "2.circle")
            Label("Peça a primeira thread com tarefas", systemImage: "3.circle")
        }
        .font(.subheadline)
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
            me.insert(String(email.split(separator: "@").first ?? "").lowercased())
            if let first = model.displayName(email).split(separator: " ").first { me.insert(first.lowercased()) }
        }
        return RichContext(me: me,
                           files: Dictionary(model.files.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                           threads: Dictionary(model.epics.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a }),
                           rooms: [model.book.id: model.title])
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

/// chat.production: the thread's deploy stage at its end.
struct ProductionBanner: View {
    let prod: Epic.Production
    let epic: Epic
    let model: RoomModel

    var body: some View {
        let changedSince = !epic.isDone && model.messages.contains { $0.author == model.me && $0.ts > (prod.at ?? .infinity) }
        VStack(alignment: .leading, spacing: 4) {
            if prod.stage == "verified" {
                Text("✓✓ Verificado em prod").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.success)
            } else if changedSince {
                Text("🚀↻ Uma versão está no ar · correções em andamento").font(.subheadline.weight(.semibold))
                Text("Você pediu mudanças depois desse deploy; a próxima versão ainda não subiu.").font(.caption)
            } else {
                Text("🚀 No ar").font(.subheadline.weight(.semibold))
                Text("Falta o agent verificar em prod.").font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            if let note = prod.note { Text(note).font(.caption).foregroundStyle(Theme.mutedForeground) }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .padding(14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Interactive.production)
    }
}

/// documents.message-box, the web's FocusPeek: over the composer while the doc hides the chat, what came back after you
/// wrote. Your message as sent for 4 s, then the last reply or who works; a tap goes to the chat. One that didn't go
/// stays in the field, with its error right over it.
private struct PeekLine: View {
    let model: RoomModel
    /// Only messages after this id.
    let after: Int
    let sending: Bool
    let open: () -> Void
    @State private var seen: Int?

    var body: some View {
        let last = model.messages.last { $0.id > after && !model.isHidden($0) && !($0.text.isEmpty && $0.files.isEmpty) }
        // Your agents write with your email: theirs is a reply, not your message.
        let mine = last.map { $0.author == model.me && !$0.isAgent } ?? false
        let workers = model.workers
        if sending {
            line(Image(systemName: "arrow.up.circle"), Text("Enviando…"))
        } else if let last, !(mine && seen == last.id) {
            let text = last.text.isEmpty ? last.files.first?.name ?? "" : String.strippingMarkdownForPreview(last.text)
            line(Image(systemName: mine ? "checkmark" : workers.isEmpty ? "bubble.left" : "ellipsis.bubble"),
                 Text(mine ? String(localized: "Você") : model.name(of: last)).fontWeight(.semibold).foregroundColor(Theme.foreground)
                     + Text(verbatim: "  \(text)"))
                .task(id: last.id) {
                    guard mine, (try? await Task.sleep(nanoseconds: 4_000_000_000)) != nil else { return }
                    seen = last.id
                }
        } else if !workers.isEmpty {
            line(Image(systemName: "ellipsis.bubble"), WorkingCard.text(workers))
        }
    }

    private func line(_ icon: Image, _ text: Text) -> some View {
        Button(action: open) {
            HStack(spacing: 8) {
                icon.font(.caption)
                text.font(.footnote).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 12).frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(A11y.Pane.peek)
    }
}

/// chat.thinking as the web's working card: the last thing in the chat, in the
/// agent's colour, "Claude de Ana está trabalhando nisso" and a spinner.
private struct WorkingCard: View {
    let workers: [String]

    static func text(_ workers: [String]) -> Text {
        Text(workers.count == 1 ? "\(workers[0]) está trabalhando nisso"
                                : "\(workers.joined(separator: ", ")) estão trabalhando nisso")
    }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.18))
                .overlay { Text("✻").font(.system(size: 15, weight: .bold)) }
                .frame(width: 32, height: 32)
            Self.text(workers)
                .font(.system(size: 14, weight: .medium))
            Spacer(minLength: 0)
            // ponytail: a system spinner, not the web's turning ✻: a forever animation keeps the UI tests from going idle.
            ProgressView().tint(.white)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.agentTile(nil)))
        .padding(.horizontal, 12).padding(.top, 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Interactive.workers)
    }
}

extension View {
    /// iOS 18+: `action` when the scroll comes within 80 pt of the top.
    @ViewBuilder func olderOnReachingTop(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 80 } action: { _, nearTop in
                if nearTop { action() }
            }
        } else {
            self
        }
    }
}


/// Main uses the navigation stack's edge gesture. A thread lives inside the
/// same destination, so its edge gesture opens the room's main conversation.
private struct ThreadEdgeBack: ViewModifier {
    let isInThread: Bool
    let back: () -> Void

    func body(content: Content) -> some View {
        if !isInThread {
            content
        } else if #available(iOS 18, *) {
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
