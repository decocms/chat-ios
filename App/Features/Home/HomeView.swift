import SwiftUI

/// Screens reached from the home besides rooms.
/// Pra você (the threads for you in every room) is a page of Salas now: the tab bar is Inbox · Salas · DMs · Você.
enum HomeScreen: Hashable { case archived, company, forYou }

struct HomeView: View {
    let auth: AuthModel
    let lock: AppLock
    @State private var model: HomeModel
    @State private var path = NavigationPath()
    @State private var organizing = false
    @State private var sheet: Sheet?
    @State private var leaving: Book?
    /// The folder whose name field is open for "Renomear pasta" (a new folder's is `model.naming`).
    @State private var renaming: String?
    @State private var newFolderName = ""
    /// The room whose "Arquivar" waits for its confirmation (web AppNavigationDialogs "archive").
    @State private var archiving: Book?
    @FocusState private var searching: Bool
    /// Pra você's pill (web HomePanel `threadsPill`, not kept: it opens on Pra você).
    @State private var threadsPill: InboxPill = .all
    /// navigation.search-recent (web app-navigation/search.ts `recent`): your last places, as they were when the search
    /// field took focus; listed while nothing is typed. No room is on screen under the home, so none is left out.
    @State private var recent: [RecentPlaces.Place] = []
    @State private var deleting: Book?
    @Environment(\.scenePhase) private var phase

    enum Sheet: Identifiable {
        case newRoom, newBroadcast(BroadcastAudience.Room?), newMessage, edit(Book), move(Book), profile(ProfileLink)
        case agents(String)
        var id: String {
            switch self {
            case let .agents(room): "agents-\(room)"
            case .newRoom: "newRoom"
            case let .newBroadcast(room): "newBroadcast-\(room?.id ?? "")"
            case .newMessage: "newMessage"
            case let .edit(book): "edit-\(book.id)"
            case let .move(book): "move-\(book.id)"
            case let .profile(link): "profile-\(link)"
            }
        }
    }

    init(auth: AuthModel, lock: AppLock) {
        self.auth = auth
        self.lock = lock
        _model = State(initialValue: HomeModel(api: ChatAPI(origin: auth.origin, token: auth.accessToken)))
        RemoteImages.shared.configure(origin: auth.origin, token: auth.accessToken)
    }

    var body: some View {
        // One stack over the tabs: a room covers the tab bar, as a chat does in WhatsApp.
        NavigationStack(path: $path) {
            // Tab items take no identifier (one on a tab's content would hide every id inside it): tests go by label.
            TabView(selection: tabSelection) {
                // Your Inbox (web PhoneTabs): a room of your own, so the tab opens it over the bar, as any room. Its
                // icon is the rail's cube, grey and faded as the web draws it when Inbox is not open (decocms/chat
                // #1441); the bar never shows with Inbox open (the room covers it), so it has no colour state here.
                Color.clear
                    .tabItem { Label { Text("Inbox") } icon: { Image("TabCube").renderingMode(.original) } }
                    .tag(HomeTab.inbox)
                    // Every tab's number comes from the one count (Me.tabCounts, decocms/chat#1503): what is unread
                    // for you there; Inbox is the other three summed.
                    .badge(model.tabCounts.inbox)
                // Salas and Threads take the web's Untitled UI icons (grid-01, layers-two-01): an outline when the
                // tab is not open, filled when it is (#1441). The system bar marks the open tab itself: no foot bar.
                chats
                    .tabItem { Label("Salas", image: tab == .chats ? "TabRoomsFill" : "TabRooms") }
                    .tag(HomeTab.chats)
                    .badge(model.tabCounts.rooms)
                // DMs: your DMs and groups, apart from the rooms (web #1489, Dex). A chat bubble, an outline when the tab
                // is not open and filled when it is, as the web's; the bar would fill it, so its variant is pinned.
                chats
                    .tabItem {
                        Label {
                            Text("DMs")
                        } icon: {
                            Image(systemName: tab == .dms ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right")
                                .environment(\.symbolVariants, .none)
                        }
                    }
                    .tag(HomeTab.dms)
                    .badge(model.tabCounts.dms)
                you
                    .tabItem { Label("Você", image: "Icon-user-01") }
                    .tag(HomeTab.you)
            }
            // The tab bar in the accent; what's inside keeps the app's tint.
            .tint(Theme.unread)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: RoomLink.self) { link in
                // The Inbox is in no list of rooms: its row is made here, so it opens without asking for access.
                let known = SmartInbox.isID(link.roomID) ? model.inboxBook(link.roomID)
                    : model.me?.books.first(where: { $0.id == link.roomID })
                RoomGate(link: link, api: model.api, auth: auth, known: known,
                         // decocms/chat#1537: the unread line from the one read point (ReadPoints), as the room opens.
                         // A saved /api/me (decocms/chat#1538) gives none: its read point is older than the room's.
                         readFrom: model.readPoint(room: link.roomID, server: model.meFromCopy ? nil : known?.readID),
                         waits: model.me?.waits ?? [],
                         unreadCounts: model.me?.unreadCounts(in: link.roomID) ?? [:],
                         notificationLevel: model.me?.notificationLevel ?? "mentions") { await model.load() }
                    // A room's state belongs to that room: another link is a new view.
                    .id(link)
                    .environment(\.roomSwitching, RoomSwitching(model: model,
                                                                 open: { path = NavigationPath([RoomLink(roomID: $0, from: String(localized: "Início"))]) },
                                                                 home: { path = NavigationPath() }))
            }
            .navigationDestination(for: HomeScreen.self) { screen in
                switch screen {
                case .archived: ArchivedView(api: model.api) { open(RoomLink(roomID: $0), from: String(localized: "Salas arquivadas")) }
                case .company: CompanyRoomsView(api: model.api) { open(RoomLink(roomID: $0), from: String(localized: "Salas da empresa")) }
                case .forYou:
                    // The list loads while the filter is Pra você's; back home puts it back (onChange of path.count).
                    forYou.onAppear { model.filter = .waiting }
                }
            }
        }
        .tint(Theme.foreground)
        // A room link opens in the app: tapped in a message, or handed to the app.
        .modifier(AppLinks(path: $path, sheet: $sheet))
        .onOpenURL { url in if let link = RoomLink(url) { path = NavigationPath([link]) } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case let .agents(room):
                InboxAgentsSheet(api: model.api, roomID: room)
            case .newRoom:
                // A new room has no threads yet: it opens on its main chat, where you write first (web session.ts).
                NewRoomSheet(api: model.api) { id in self.sheet = nil; open(RoomLink(roomID: id, thread: RoomModel.main)) }
            case let .newBroadcast(room):
                BroadcastComposerSheet(model: model, room: room) { link in self.sheet = nil; open(link) }
            case .newMessage:
                NewMessageSheet(model: model) { id in self.sheet = nil; open(RoomLink(roomID: id)) }
            case let .edit(book):
                EditRoomSheet(book: book, model: model, auth: auth)
            case let .move(book):
                MoveToFolderSheet(book: book, model: model)
            case let .profile(link):
                MentionProfile(api: model.api, link: link)
            }
        }
        // A new folder made where its row is not on screen (Recentes, a chip, a search): its name in an alert.
        .alert("Nome da pasta", isPresented: Binding(get: { model.naming != nil && !showsRail }, set: { if !$0 { model.cancelNewFolder() } })) {
            TextField(model.naming?.roomName ?? "", text: $newFolderName)
                .accessibilityIdentifier(A11y.Home.folderName)
            Button("Salvar") { model.finishNewFolder(newFolderName); newFolderName = "" }
                .accessibilityIdentifier(A11y.Home.folderSave)
            Button("Cancelar", role: .cancel) { model.cancelNewFolder(); newFolderName = "" }
        } message: {
            Text("Vazio, fica o nome da sala.")
        }
        .confirmationDialog(archiving.map(archiveTitle) ?? "", isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } }),
                            titleVisibility: .visible, presenting: archiving) { book in
            Button(book.archiveScope == .room ? String(localized: "Arquivar sala") : String(localized: "Arquivar"), role: .destructive) {
                Task { await model.archive(book) }
            }
            .accessibilityIdentifier(A11y.Home.confirmArchive)
        } message: { book in
            Text(archiveHelp(book))
        }
        .confirmationDialog("Sair da sala?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                            titleVisibility: .visible, presenting: leaving) { book in
            Button("Sair da sala", role: .destructive) { Task { await model.leave(book) } }
                .accessibilityIdentifier(A11y.Home.confirmLeave)
        } message: { book in
            Text("Você deixa de ver \(book.title) até alguém te chamar de novo.")
        }
        // "Apagar sala" (web AppNavigationDialogs, home/copy.ts deleteTitle / deleteHelp / deleteAction).
        .confirmationDialog(Text("Apagar “\(deleting?.title ?? "")” pra todos?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { book in
            Button("Apagar sala", role: .destructive) { Task { await model.delete(book) } }
                .accessibilityIdentifier(A11y.Home.confirmDelete)
        } message: { _ in
            Text("Todo mundo perde o acesso às mensagens, docs e arquivos da sala, e os agents e webhooks dela param. Não dá pra desfazer.")
        }
        // The warnings standard: a failure with no place on screen (a closed menu or dialog, a room that did not
        // open) is the home's snackbar, the room's own (RoomSnackbar).
        .overlay(alignment: .bottom) {
            ZStack {
                if let snack = model.snack {
                    RoomSnackbar(snack: snack) { model.dismissSnack() }.transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: model.snack?.id)
        }
        .task {
            // A device that left Pra você's list (a tab before) comes back to Salas, not to its filter.
            syncFilter()
            await model.load()
            model.goLive(auth: auth)
            await AppBadge.askPermission()
            // The UI tests open a link the way iOS would hand one to the app.
            if let raw = ProcessInfo.processInfo.environment["DECO_OPEN_URL"], let url = URL(string: raw),
               let link = RoomLink(url) { path = NavigationPath([link]) }
        }
        // Back from a room or from the background: unread counts moved.
        .onChange(of: path.count) { _, now in
            guard now == 0 else { return }
            if model.filter == .waiting { model.filter = .all }
            Task { await model.load() }
        }
        .onChange(of: phase) { _, now in
            guard now == .active else { return }
            // Pictures that failed while the app was away ask again (RemoteImages.retryFailed; a 403 or 404 stays).
            RemoteImages.shared.retryFailed()
            Task { await model.load() }
        }
        .onChange(of: model.filter) { _, now in if now == .waiting { Task { await model.loadInbox() } } }
    }

    /// A room or thread opened from the home: its bar's back slot names where it came from (Escada).
    private func open(_ link: RoomLink, from: String? = nil) {
        var link = link
        link.from = from ?? tab.title
        path.append(link)
    }

    /// web AppNavigationDialogs "archive" title: a DM names the other person (home/copy.ts archiveDmTitle), anything
    /// else its title (archiveTitle).
    private func archiveTitle(_ book: Book) -> String {
        book.isDM ? String(localized: "Arquivar a conversa com \(model.title(book))?")
            : String(localized: "Arquivar “\(model.title(book))”?")
    }

    /// web AppNavigationDialogs "archive" description: a DM's (archiveDmHelp); a room archived for everyone
    /// (shared/roomArchive.ts) says what that changes, before the click (archiveRoomHelp and its four points); a group,
    /// an Inbox or a channel is archived only for you (archiveHelp).
    private func archiveHelp(_ book: Book) -> String {
        if book.isDM {
            return String(localized: "Sai da sua lista de conversas e vai pro Arquivo. Nada é apagado e a outra pessoa não é avisada. Uma mensagem nova traz a conversa de volta.")
        }
        guard book.archiveScope == .room else {
            return String(localized: "Sai da sua lista e do inbox do seu agent e vai pro Arquivo. Nada é apagado: quem mais está na sala continua vendo, e você restaura quando quiser.")
        }
        let points = [
            String(localized: "Sai da lista de salas, da busca geral (⌘K e agents) e do Inbox."),
            String(localized: "Agents param e lembretes ficam pausados. Webhooks recusam novos posts."),
            String(localized: "Histórico, arquivos, apps e a busca dentro da sala continuam."),
            String(localized: "Qualquer membro pode restaurar depois."),
        ]
        return ([String(localized: "A sala vai para Salas arquivadas, para todos os membros. Nada é apagado.")]
            + points.map { "• \($0)" }).joined(separator: "\n")
    }

    /// The tab bar's places (WhatsApp's, without Ligações: the app has calls in a room but no call log), after your
    /// Inbox. The raw values are the web's names (Threads, Salas), kept on this device as `home.tab`.
    enum HomeTab: String, Hashable {
        case inbox, chats = "rooms", dms, you
        /// The tab's label, for a room's back slot.
        var title: String {
            switch self {
            case .inbox: String(localized: "Inbox")
            case .chats: String(localized: "Salas")
            case .dms: String(localized: "DMs")
            case .you: String(localized: "Você")
            }
        }
    }
    @State private var tab = HomeTab(rawValue: UserDefaults.standard.string(forKey: "home.tab") ?? "")
        .flatMap { $0 == .inbox ? nil : $0 } ?? .chats

    /// Inbox is not a place on the bar: it opens your room and the bar stays where it was.
    private var tabSelection: Binding<HomeTab> {
        Binding(get: { tab }, set: { now in
            if now == .inbox { openInbox(); return }
            tab = now
            UserDefaults.standard.set(now.rawValue, forKey: "home.tab")
            syncFilter()
        })
    }

    private func syncFilter() {
        if model.filter == .waiting { model.filter = .all }
        model.kind = tab == .dms ? .dms : .rooms
        // Folders are your rooms': none narrows the DMs.
        if tab == .dms { model.folder = nil }
    }

    /// Opens your Inbox room (POST /api/smart-inbox, which also asks your agents for the day's review), or its
    /// "Seus agents".
    private func openInbox(then agents: Bool = false) {
        Task {
            do {
                let id = try await model.openInbox()
                if agents { sheet = .agents(id) } else { path = NavigationPath([RoomLink(roomID: id)]) }
            } catch {
                // Was silent (`model.error` was never shown): the snackbar, with "Tentar de novo".
                model.warn(error, String(localized: "Não deu para abrir o Inbox."), context: "inbox.open") {
                    openInbox(then: agents)
                }
            }
        }
    }

    /// Conversas: the list under its header.
    private var chats: some View {
        Group {
            // onboarding.welcome-chat: a new person (no room yet, the first run not done) gets the welcome
            // conversation; once it opened it stays until it lands in a room (WelcomeSession.inProgress).
            if model.state == .ready, !Onboarding.done, let email = model.me?.email,
               model.me?.books.isEmpty == true || WelcomeSession.inProgress(email) {
                WelcomeChatView(model: model, session: WelcomeSession.of(email, api: model.api)) { id in open(RoomLink(roomID: id, thread: RoomModel.main)) }
            } else {
                VStack(spacing: 0) {
                    header
                    content.tourTarget("rooms")
                }
                // "<Nome> excluída · Desfazer" sits at the foot, and the floating + rises above it while it shows.
                .overlay(alignment: .bottomTrailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        fab
                        if let gone = model.deletedFolder {
                            FolderDeletedToast(deleted: gone, model: model).frame(maxWidth: .infinity)
                        }
                    }
                }
                // onboarding.tour: over the home's own areas (Buscar, the rooms, the +); the rest are passed.
                .tourOverlay()
            }
        }
        .background(Theme.background)
        .tint(Theme.foreground)
    }

    /// The floating + (web `data-home-fab`, #1484): 56pt, round, bottom right over the tab bar, with the same menu as
    /// the old header's +.
    private var fab: some View {
        StillMenu(key: []) {
            Button { sheet = .newRoom } label: { Label("Nova sala", systemImage: "plus.bubble") }
                .accessibilityIdentifier(A11y.Home.newRoom)
            // "Novo comunicado" (web NewMessage `data-new-broadcast`): one message to many, a thread each.
            Button { sheet = .newBroadcast(nil) } label: { Label("Novo comunicado", image: "Icon-bell-01") }
                .accessibilityIdentifier(A11y.Home.newBroadcast)
            Button { sheet = .newMessage } label: { Label("Nova mensagem", systemImage: "square.and.pencil") }
                .accessibilityIdentifier(A11y.Home.newMessage)
        } label: {
            // deco's purple, not WhatsApp's green.
            DecoIcon("plus", size: 24).font(.inter(size: 22, weight: .semibold))
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.unread))
                .foregroundStyle(Theme.background)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
        }
        .accessibilityLabel("Novo")
        .accessibilityIdentifier(A11y.Home.plus)
        .tourTarget("new")
        .padding(.trailing, 16).padding(.bottom, 16)
    }

    /// Pra você (inbox.threads): the threads for you, under what waits on you outside a thread.
    private var forYou: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pra você")
                .font(.inter(size: 34, weight: .bold)).tracking(-0.4)
                .foregroundStyle(Theme.foreground)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
            // Version B's pills (web HomePanel `threadsPills`, decocms/chat#1564): Pra você and its filters, no DMs
            // pill (the tab bar's DMs is that list).
            let counts = model.forYouCounts
            ListPillsRow(pills: ListPills.threadsTabPills.map { pill in
                switch pill {
                case .all, .dms: .init(id: pill, label: "Pra você", a11y: A11y.Inbox.pill(pill.rawValue))
                case .unread: .init(id: pill, label: "Não lidas", count: counts.unread, a11y: A11y.Inbox.pill(pill.rawValue))
                case .waiting: .init(id: pill, label: "Esperando você", count: counts.waiting, a11y: A11y.Inbox.pill(pill.rawValue))
                case .open: .init(id: pill, label: "Abertas", a11y: A11y.Inbox.pill(pill.rawValue))
                }
            }, active: threadsPill) { threadsPill = $0 }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .padding(.bottom, 8)
                .accessibilityIdentifier(A11y.Inbox.pills)
            InboxList(model: model, pill: threadsPill) { item, message in
                open(RoomLink(roomID: item.book_id, thread: item.thread, message: message), from: String(localized: "Pra você"))
            } dismiss: { item, seen in
                Task { await model.dismiss(item, seenID: seen, auth: auth) }
            } header: { waiting }
        }
        .background(Theme.background)
        .tint(Theme.foreground)
    }

    /// Você: your settings, as a place of its own.
    private var you: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Você")
                .font(.inter(size: 34, weight: .bold)).tracking(-0.4)
                .foregroundStyle(Theme.foreground)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
            if let me = model.me {
                SettingsView(api: model.api, auth: auth, lock: lock, me: me, inTab: true, places: AnyView(places)) { await model.load() }
            } else {
                Spinner().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .tint(Theme.foreground)
    }

    /// navigation.guide: opens the guide room. Was silent when it failed: the snackbar, with "Tentar de novo".
    private func openGuide() {
        Task {
            if HomeModel.usesSampleData { open(RoomLink(roomID: "f94aedb83899")); return }
            do { open(RoomLink(roomID: try await model.api.guideRoom())) } catch {
                model.warn(error, String(localized: "Não deu para abrir o guia."), context: "guide") { openGuide() }
            }
        }
    }

    /// What the old header's ⋯ and 📖 opened, now on the Você tab (web #1484 moved your account to the foot bar).
    @ViewBuilder private var places: some View {
        Section {
            Button { openInbox(then: true) } label: { Label("Seus agents", image: "Icon-stars-01") }
                .accessibilityIdentifier(A11y.Home.agents)
            // navigation.guide: the guide is a room of your own the server keeps up to date.
            Button { openGuide() } label: { Label("Guia do deco.chat", systemImage: "book") }
                .accessibilityIdentifier(A11y.Home.guide)
            // onboarding.tour: "Ver o tour" (web the guide's menu, AppNavigation.svelte), on the home's tab.
            Button { tab = .chats; Tour.shared.start() } label: { Label { Text("Ver o tour") } icon: { DecoIcon("play", size: IconSize.sm) } }
                .accessibilityIdentifier(A11y.Home.tour)
            Button { path.append(HomeScreen.archived) } label: { Label("Salas arquivadas", image: "Icon-archive") }
                .accessibilityIdentifier(A11y.Home.archived)
            Button { path.append(HomeScreen.company) } label: { Label("Salas da empresa", systemImage: "building.2") }
                .accessibilityIdentifier(A11y.Home.company)
        }
        .foregroundStyle(Theme.foreground)
    }

    /// The top of the phone home is only the search field, full width and sticky (web #1484, Gimenes msg 3388), then
    /// the filter chips. Nova sala, Novo comunicado and Nova mensagem are on the floating +; your account and the rest on Você.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                DecoIcon("search-md", size: 16).foregroundStyle(Theme.mutedForeground)
                TextField("Buscar", text: $model.query)
                    .font(.inter(size: 17))
                    .autocorrectionDisabled()
                    .accessibilityIdentifier(A11y.Home.search)
                    .focused($searching)
                    .submitLabel(.search)
                    // web SearchPalette.svelte: Enter opens the first row, a recent place while nothing is typed.
                    .onSubmit { if model.query.trimmingCharacters(in: .whitespaces).isEmpty, let first = recent.first { openPlace(first) } }
                    .onChange(of: searching) { _, now in
                        guard now, let me = model.me?.email else { return }
                        recent = Array(RecentPlaces.places(account: me).prefix(RecentPlaces.shown))
                    }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Limpar busca")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
            .tourTarget("search")
            // No title on screen (web: an sr-only h1); VoiceOver still finds the page's heading.
            .background(alignment: .leading) {
                Text(model.kind == .dms ? "DMs" : "Salas").foregroundStyle(.clear).accessibilityAddTraits(.isHeader).allowsHitTesting(false)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(Text("Todas"), count: nil, on: model.filter == .all && model.folder == nil) { model.filter = .all; model.folder = nil }
                        .accessibilityIdentifier(A11y.Home.chip(HomeModel.Filter.all.rawValue))
                    let unread = model.kind == .dms ? model.unreadConversations : model.unreadCount
                    chip(Text("Não lidas"), count: unread > 0 ? unread : nil, on: model.filter == .unread) {
                        model.filter = .unread; model.folder = nil
                    }
                    .accessibilityIdentifier(A11y.Home.chip(HomeModel.Filter.unread.rawValue))
                    // Pra você was a tab: the threads for you in every room, a page of Salas, with the tab's count.
                    if model.kind == .rooms {
                        let threads = model.tabCounts.threads
                        chip(Text("Pra você"), count: threads > 0 ? threads : nil, on: false) { path.append(HomeScreen.forYou) }
                            .accessibilityIdentifier(A11y.Home.chip(HomeModel.Filter.waiting.rawValue))
                    }
                    // navigation.reorder: newest first, or your own order with folders. Your rooms only: the DMs have
                    // their own order (newest first) and no folders.
                    if model.kind == .rooms {
                    Button { model.order = model.order == .recent ? .mine : .recent } label: {
                        Label(model.order == .recent ? "Recentes" : "Minha ordem", systemImage: "line.3.horizontal")
                            .font(.inter(size: 15, weight: .medium))
                            .padding(.horizontal, 14).frame(height: 32)
                            .overlay(Capsule().stroke(Theme.border))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Home.order)
                    if model.order == .mine {
                        Button(organizing ? "Pronto" : "Organizar") { withAnimation { organizing.toggle() } }
                            .font(.inter(size: 15, weight: .semibold))
                            .padding(.horizontal, 6).frame(height: 32)
                            .accessibilityIdentifier(A11y.Home.organize)
                    }
                    // Your folders as WhatsApp's lists, each with its rooms' news; after the order, which is the whole list's.
                    ForEach(model.me?.folders ?? []) { folder in
                        let count = model.rooms.filter { $0.railFolder == folder.id && $0.unread != .none }.count
                        chip(Text(verbatim: folder.name?.isEmpty == false ? folder.name! : String(localized: "Pasta")),
                             count: count > 0 ? count : nil, on: model.folder == folder.id) {
                            model.filter = .all; model.folder = folder.id
                        }
                        .accessibilityIdentifier(A11y.Home.folderChip(folder.id))
                    }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    /// A filter chip (FilterChip, the DS's; the same pill as a list's pills).
    private func chip(_ label: Text, count: Int?, on: Bool, select: @escaping () -> Void) -> some View {
        FilterChip(label: label, count: count, on: on, select: select)
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ListSkeleton().accessibilityIdentifier(A11y.Home.loading)
        case let .failed(message):
            // C01: what did not load, never the error's text (the one translator; the raw error is in the log).
            EmptyState(title: Text(verbatim: message),
                       icon: "wifi.exclamationmark", tone: .error) {
                Button("Tentar de novo") { Task { await model.load() } }
            }
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier(A11y.Home.error)
        case .ready:
            list
        }
    }

    /// What waits on you outside a thread: your agent's state, message requests and invites. Over both lists.
    @ViewBuilder private var waiting: some View {
        if model.agentConnected == false {
            UserCenterBox(model: model)
                .listRowBackground(Theme.background).listRowSeparator(.hidden)
        }
        // Invites, message requests and company rooms as one-line cards (dms.requests, auth.invite-accept, web #1484).
        HomeNotices(model: model) { id in open(RoomLink(roomID: id)) } openCompany: { path.append(HomeScreen.company) }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Theme.background).listRowSeparator(.hidden)
    }

    private var list: some View {
        List {
            if let link = model.pastedLink { pastedLinkRow(link) }
            if searching, model.query.trimmingCharacters(in: .whitespaces).isEmpty, !recent.isEmpty { recentSection }
            waiting
            if model.kind == .rooms, model.filter == .all, model.folder == nil, model.query.isEmpty, !organizing {
                // WhatsApp's "Arquivadas" over the list (not while you drag rooms around).
                NavigationLink(value: HomeScreen.archived) {
                    HStack(spacing: 12) {
                        DecoIcon("archive", size: IconSize.md).foregroundStyle(Theme.mutedForeground)
                            .frame(width: 56)
                        Text("Arquivadas").font(.inter(.body).weight(.semibold)).foregroundStyle(Theme.foreground)
                    }
                }
                .hidesLinkIndicator()
                .accessibilityIdentifier(A11y.Home.archivedEntry)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Theme.background)
                .listRowSeparator(.hidden)
            }
            if showsRail {
                rail
            } else {
                ForEach(model.shown) { book in roomLink(book) }
            }
            ForEach(model.me?.sent ?? []) { sent in
                HStack(spacing: 12) {
                    Avatar(email: sent.email, name: sent.email, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sent.email).font(.inter(.body)).lineLimit(1)
                        Text(sent.declined == true ? LocalizedStringKey("recusou") : LocalizedStringKey("esperando resposta"))
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(A11y.Home.sent(sent.email))
                .listRowBackground(Theme.background).listRowSeparator(.hidden)
            }
            if let result = model.searchResult { SearchSections(result: result) { link in open(link) } }
        }
        .listStyle(.plain)
        // inbox.send-to-top: a room with a new message slides to the top (web ChatList.svelte, flipList.ts).
        .rowSlide(model.shown.map(\.id), scope: "\(model.kind)|\(model.filter)|\(model.folder ?? "")|\(model.order)|\(model.query)")
        // The last row scrolls clear of the floating + (56pt and its 16pt margin).
        .contentMargins(.bottom, 88, for: .scrollContent)
        .environment(\.editMode, .constant(organizing && showsRail ? .active : .inactive))
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if model.shown.isEmpty, model.searchResult == nil, model.pastedLink == nil, model.me?.invites?.isEmpty ?? true {
                Text(!model.query.isEmpty ? String(localized: "Nenhuma conversa com “\(model.query)”.")
                     : model.kind == .dms && model.conversations.isEmpty ? String(localized: "Nenhuma DM ainda.")
                     : String(localized: "Tudo lido."))
                    .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            }
        }
        .refreshable { await model.load() }
        .accessibilityIdentifier(A11y.Home.list)
    }

    /// A pasted link's one row (navigation.search-paste-link, web SearchPalette.svelte `linkRow`): the room's name when
    /// you know it, else "Abrir este link" and the link.
    private func pastedLinkRow(_ link: RoomLink) -> some View {
        let book = model.me?.books.first { $0.id == link.roomID }
        return Section("Link") {
            Button { open(link) } label: {
                HStack(spacing: 12) {
                    DecoIcon("link-01", size: 20).font(.inter(size: 19)).foregroundStyle(Theme.mutedForeground).frame(width: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.map(model.title) ?? String(localized: "Abrir este link")).font(.inter(.body))
                            .foregroundStyle(Theme.foreground).lineLimit(1)
                        Text(book != nil ? String(localized: "Abrir este link") : model.query.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .accessibilityIdentifier(A11y.Home.searchLink)
        }
        .listRowBackground(Theme.background)
    }

    /// navigation.search-recent (web SearchPalette.svelte `recentRow`): a place you had on screen, the room named as you
    /// know it now (a DM after the person, "Você" for your own) and the thread as it was when you were there.
    private var recentSection: some View {
        Section("Recentes") {
            ForEach(recent, id: \.self) { place in
                let book = model.me?.books.first { $0.id == place.roomID }
                let title = book.map(model.title).flatMap { $0.isEmpty ? nil : $0 } ?? (place.room.isEmpty ? "deco.chat" : place.room)
                let detail = place.thread == RoomModel.main ? (book?.isDM == true ? "" : String(localized: "sala principal"))
                    : place.title.isEmpty ? String(localized: "Thread") : place.title
                Button { openPlace(place) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title).font(.inter(.body)).foregroundStyle(Theme.foreground).lineLimit(1)
                        if !detail.isEmpty {
                            Text(verbatim: detail).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                    }
                }
                .accessibilityIdentifier(A11y.Home.searchRecent(place.roomID, place.thread))
            }
        }
        .listRowBackground(Theme.background)
    }

    private func openPlace(_ place: RecentPlaces.Place) {
        searching = false
        open(RoomLink(roomID: place.roomID, thread: place.thread))
    }

    /// Long press on a room (navigation.room-menu).
    /// Your order with folders shows when nothing narrows the list.
    private var showsRail: Bool { model.kind == .rooms && model.order == .mine && model.filter == .all && model.folder == nil && model.query.isEmpty }

    private func roomLink(_ book: Book, inFolder: Bool = false) -> some View {
        NavigationLink(value: RoomLink(roomID: book.id, from: tab.title)) {
            RoomRow(book: book, model: model)
        }
        .hidesLinkIndicator()
        .accessibilityIdentifier(A11y.Home.row(book.id))
        .listRowInsets(EdgeInsets(top: 8, leading: inFolder ? 36 : 16, bottom: 8, trailing: 16))
        .listRowBackground(Theme.background)
        // WhatsApp's thin line, from the text on (RoomRow's alignment guide), not under the face.
        .listRowSeparator(.visible)
        .listRowSeparatorTint(Theme.border)
        .swipeActions(edge: .leading) {
            if model.roomUnread(book) {
                Button { Task { await model.markRead(book) } } label: { Label("Lida", image: "Icon-check") }
                    .tint(Color(hex: 0x216BF2))
            }
        }
        .contextMenu { roomMenu(book) }
    }

    /// navigation.reorder + navigation.folders: rooms and folders in your
    /// order (drag a row while organizing, or "Mover para pasta" / "Reordenar"). DMs and groups are the DMs tab.
    @ViewBuilder private var rail: some View {
        favorites
        ForEach(Rail.entries(model.me)) { entry in
            switch entry {
            case let .room(book):
                roomLink(book)
            case let .folder(folder, rooms):
                let open = !model.closedFolders.contains(folder.id)
                let new = model.naming?.id == folder.id ? model.naming : nil
                if new != nil || renaming == folder.id {
                    // Renomear pasta / Nova pasta…: the name opens in the row, with the keyboard.
                    FolderNameRow(folder: folder, initial: new == nil ? folder.name ?? "" : "",
                                  hint: new?.roomName ?? String(localized: "Nome da pasta")) { typed in
                        if new != nil { model.finishNewFolder(typed) } else { model.renameFolder(folder.id, to: typed) }
                        renaming = nil
                    } cancel: {
                        if new != nil { model.cancelNewFolder() } else { renaming = nil }
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden)
                } else {
                    HStack(spacing: 4) {
                        Button {
                            withAnimation(.snappy) {
                                if open { model.closedFolders.insert(folder.id) } else { model.closedFolders.remove(folder.id) }
                            }
                        } label: { FolderRow(folder: folder, rooms: rooms, open: open, model: model) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Home.folder(folder.id))
                        .accessibilityValue(open ? "aberta" : "fechada")
                        if !organizing {
                            Menu { folderMenu(folder, rooms) } label: {
                                DecoIcon("dots-horizontal", size: 20).rotationEffect(.degrees(90))
                                    .font(.inter(.body).weight(.semibold)).foregroundStyle(Theme.mutedForeground)
                                    .frame(width: 36, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Opções da pasta")
                            .accessibilityIdentifier(A11y.Home.folderMore(folder.id))
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 8))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden)
                    .contextMenu { folderMenu(folder, rooms) }
                }
                if open {
                    ForEach(rooms) { book in roomLink(book, inFolder: true) }
                }
            }
        }
        // Drag only while organizing: an always-on move makes the list never idle.
        .onMove(perform: organizing ? { from, to in
            var shape = model.railShape
            shape.move(fromOffsets: from, toOffset: to)
            Task { await model.saveRail(shape) }
        } : nil)
    }

    /// navigation.favorites (web PinnedRooms.svelte): the starred rooms on top of your rail, in the order of their
    /// stars, in a folder behind a star that opens and closes and stays so on this device. No star, no folder.
    @ViewBuilder private var favorites: some View {
        let rooms = Rail.favorites(model.me)
        if !rooms.isEmpty {
            let open = model.favoritesOpen
            Button { withAnimation(.snappy) { model.favoritesOpen.toggle() } } label: {
                FolderRow(folder: Me.Folder(id: "favorites", name: String(localized: "Favoritos"), tint: nil),
                          rooms: rooms, open: open, model: model, glyph: "star")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Salas fixadas"))
            .accessibilityIdentifier(A11y.Home.favorites)
            .accessibilityValue(open ? "aberta" : "fechada")
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 8))
            .listRowBackground(Theme.background)
            .listRowSeparator(.hidden)
            .moveDisabled(true)
            if open {
                ForEach(rooms) { book in roomLink(book, inFolder: true).moveDisabled(true) }
            }
        }
    }

    /// The folder's menu (⋮ or a long press; mock pastas-mobile 1): Renomear first, Cor, Marcar como lida, Reordenar
    /// and, apart and in red, Excluir pasta.
    @ViewBuilder private func folderMenu(_ folder: Me.Folder, _ rooms: [Book]) -> some View {
        Button { model.finishNewFolder(""); renaming = folder.id } label: { Label("Renomear pasta", image: "Icon-pencil-01") }
            .accessibilityIdentifier(A11y.Home.folderRename)
        // "Cor da pasta ›" (web FolderMenu): no colour and the six, the current one checked; a tap applies it.
        Picker(selection: Binding(get: { folder.tint }, set: { model.setFolderTint(folder.id, $0) })) {
            Label { Text("Sem cor") } icon: { Image(uiImage: FolderTile.dot(nil)) }
                .tag(String?.none)
            ForEach(Tint.allCases) { tint in
                Label { Text(tint.label) } icon: { Image(uiImage: FolderTile.dot(tint)) }
                    .tag(String?.some(tint.rawValue))
            }
        } label: { Label("Cor da pasta", image: "Icon-palette") }
        .pickerStyle(.menu)
        .accessibilityIdentifier(A11y.Home.folderSettings)
        if rooms.contains(where: model.roomUnread) {
            Button { Task { await model.markRead(rooms) } } label: { Label("Marcar como lida", image: "Icon-check-circle") }
                .accessibilityIdentifier(A11y.Home.folderRead)
        }
        reorder(folder.id)
        Divider()
        Button(role: .destructive) { withAnimation(.snappy) { model.deleteFolder(folder.id) } } label: {
            Label("Excluir pasta", image: "Icon-trash-01")
        }
        .accessibilityIdentifier(A11y.Home.folderDelete)
    }

    /// "Reordenar": one step up or down among its neighbours (only when it can move).
    @ViewBuilder private func reorder(_ id: String) -> some View {
        let shape = model.railShape
        if Rail.canStep(shape, id: id, by: -1) || Rail.canStep(shape, id: id, by: 1) {
            Menu { moveSteps(id) } label: { Label("Reordenar", systemImage: "arrow.up.arrow.down") }
                .accessibilityIdentifier(A11y.Home.reorder)
        }
    }

    @ViewBuilder private func moveSteps(_ id: String) -> some View {
        let shape = model.railShape
        if Rail.canStep(shape, id: id, by: -1) {
            Button { Task { await model.saveRail(Rail.step(shape, id: id, by: -1)) } } label: { Label("Para cima", systemImage: "arrow.up") }
                .accessibilityIdentifier(A11y.Home.moveUp)
        }
        if Rail.canStep(shape, id: id, by: 1) {
            Button { Task { await model.saveRail(Rail.step(shape, id: id, by: 1)) } } label: { Label("Para baixo", systemImage: "arrow.down") }
                .accessibilityIdentifier(A11y.Home.moveDown)
        }
    }

    @ViewBuilder private func roomMenu(_ book: Book) -> some View {
        // "Mover para pasta" on every room (not DMs nor group conversations), in any list, folders or not yet.
        if !book.isConversation {
            Button { sheet = .move(book) } label: {
                Label {
                    Text("Mover para pasta")
                    if model.me?.folders?.isEmpty ?? true { Text("Você ainda não tem pastas") }
                } icon: { Image(systemName: "folder") }
            }
            .accessibilityIdentifier(A11y.Home.move)
        }
        if showsRail, !book.isConversation { reorder(book.id) }
        // One read item, never hidden (deco.chat thread 04b8d09e msg 6266): a read room offers "Marcar como não lida".
        if model.roomUnread(book) {
            Button { Task { await model.markRead(book) } } label: { Label("Marcar como lida", image: "Icon-check-circle") }
                .accessibilityIdentifier(A11y.Home.markRead)
        } else {
            Button { Task { await model.markUnread(book) } } label: { Label("Marcar como não lida", image: "Icon-mail-01") }
                .accessibilityIdentifier(A11y.Home.markUnread)
        }
        // web RoomMenu: the star of the room's top bar, on every room that is not a DM.
        if !book.isConversation {
            let on = book.isFavorite
            Button { Task { await model.favorite(book, !on) } } label: {
                Label(on ? "Tirar dos favoritos" : "Favoritar sala", systemImage: on ? "star.slash" : "star")
            }
            .accessibilityIdentifier(A11y.Home.favorite)
        }
        Button { UIPasteboard.general.string = "https://chat.decocms.com/b/\(book.id)" } label: {
            Label("Copiar link", image: "Icon-link-01")
        }
        if !book.isConversation {
            Button { sheet = .edit(book) } label: { Label("Editar sala…", image: "Icon-pencil-01") }
                .accessibilityIdentifier(A11y.Home.edit)
        }
        // web RoomMenu: "Novo comunicado" with this room's members, in any room that is not a DM, a smart Inbox or a
        // chat channel.
        if !book.isDM, !book.isOfficialChat {
            Button {
                let name = book.title.trimmingCharacters(in: .whitespaces)
                sheet = .newBroadcast(.init(id: book.id, title: name.isEmpty ? book.id : name))
            } label: { Label("Comunicado para a sala", image: "Icon-bell-01") }
                .accessibilityIdentifier(A11y.Home.roomBroadcast)
        }
        Button { archiving = book } label: { Label("Arquivar", image: "Icon-archive") }
            .accessibilityIdentifier(A11y.Home.archive)
        if !book.isDM, !book.isChatChannel {
            Button(role: .destructive) { leaving = book } label: { Label("Sair da sala", image: "Icon-log-out-01") }
                .accessibilityIdentifier(A11y.Home.leave)
        }
        if book.deletable(by: model.me?.email) {
            Button(role: .destructive) { deleting = book } label: { Label("Apagar sala", image: "Icon-trash-01") }
                .accessibilityIdentifier(A11y.Home.delete)
        }
    }
}

extension View {
    /// The list rows carry their own marks; the chevron only takes room (as Messages).
    @ViewBuilder func hidesLinkIndicator() -> some View {
        if #available(iOS 26, *) { navigationLinkIndicatorVisibility(.hidden) } else { self }
    }
}

/// A room link or a profile link tapped anywhere opens in the app. A modifier of its own, so a redraw of the home doesn't
/// make a new action: everything under it would redraw, an open menu in the room included.
private struct AppLinks: ViewModifier {
    @Binding var path: NavigationPath
    @Binding var sheet: HomeView.Sheet?

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if let profile = ProfileLink(url) { sheet = .profile(profile); return .handled }
            guard let link = RoomLink(url) else { return .systemAction }
            path.append(link)
            return .handled
        })
    }
}
