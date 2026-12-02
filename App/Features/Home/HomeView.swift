import SwiftUI

/// Screens reached from the home besides rooms.
enum HomeScreen: Hashable { case archived, company }

struct HomeView: View {
    let auth: AuthModel
    let lock: AppLock
    @State private var model: HomeModel
    @State private var path = NavigationPath()
    @State private var sheet: Sheet?
    @State private var leaving: Book?
    @Environment(\.scenePhase) private var phase

    enum Sheet: Identifiable {
        case settings, newRoom, newMessage, edit(Book), route(String, RouteSuggestion)
        var id: String {
            switch self {
            case .settings: "settings"
            case .newRoom: "newRoom"
            case .newMessage: "newMessage"
            case let .edit(book): "edit-\(book.id)"
            case let .route(text, _): "route-\(text)"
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
        NavigationStack(path: $path) {
            Group {
                if model.state == .ready, model.me?.books.isEmpty == true, !Onboarding.done {
                    OnboardingView(model: model) { id in open(RoomLink(roomID: id)) }
                } else {
                    VStack(spacing: 0) {
                        header
                        content
                    }
                    .safeAreaInset(edge: .bottom) {
                        if model.state == .ready, model.filter != .waiting {
                            AskBar(model: model) { text, suggestion in sheet = .route(text, suggestion) }
                        }
                    }
                }
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: RoomLink.self) { link in
                RoomGate(link: link, api: model.api, auth: auth,
                         known: model.me?.books.first { $0.id == link.roomID }, waits: model.me?.waits ?? []) { await model.load() }
                    // A room's state belongs to that room: another link is a new view.
                    .id(link)
                    .environment(\.roomSwitching, RoomSwitching(model: model,
                                                                 open: { path = NavigationPath([RoomLink(roomID: $0)]) },
                                                                 home: { path = NavigationPath() }))
            }
            .navigationDestination(for: HomeScreen.self) { screen in
                switch screen {
                case .archived: ArchivedView(api: model.api) { open(RoomLink(roomID: $0)) }
                case .company: CompanyRoomsView(api: model.api) { open(RoomLink(roomID: $0)) }
                }
            }
        }
        .tint(Theme.foreground)
        // A room link opens in the app: tapped in a message, or handed to the app.
        .environment(\.openURL, OpenURLAction { url in
            guard let link = RoomLink(url) else { return .systemAction }
            path.append(link)
            return .handled
        })
        .onOpenURL { url in if let link = RoomLink(url) { path = NavigationPath([link]) } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .settings:
                if let me = model.me {
                    SettingsView(api: model.api, auth: auth, lock: lock, me: me) { await model.load() }
                }
            case .newRoom:
                NewRoomSheet(api: model.api) { id in self.sheet = nil; open(RoomLink(roomID: id)) }
            case .newMessage:
                NewMessageSheet(model: model) { id in self.sheet = nil; open(RoomLink(roomID: id)) }
            case let .edit(book):
                EditRoomSheet(book: book, model: model, auth: auth)
            case let .route(text, suggestion):
                RouteSheet(text: text, suggestion: suggestion, api: model.api) { id, thread in
                    self.sheet = nil
                    open(RoomLink(roomID: id, thread: thread))
                }
            }
        }
        .confirmationDialog("Sair da sala?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
                            titleVisibility: .visible, presenting: leaving) { book in
            Button("Sair da sala", role: .destructive) { Task { await model.leave(book) } }
                .accessibilityIdentifier(A11y.Home.confirmLeave)
        } message: { book in
            Text("Você deixa de ver \(book.title) até alguém te chamar de novo.")
        }
        .task {
            await model.load()
            model.goLive(auth: auth)
            // The UI tests open a link the way iOS would hand one to the app.
            if let raw = ProcessInfo.processInfo.environment["DECO_OPEN_URL"], let url = URL(string: raw),
               let link = RoomLink(url) { path = NavigationPath([link]) }
        }
        // Back from a room or from the background: unread counts moved.
        .onChange(of: path.count) { _, now in if now == 0 { Task { await model.load() } } }
        .onChange(of: phase) { _, now in if now == .active { Task { await model.load() } } }
        .onChange(of: model.filter) { _, now in if now == .waiting { Task { await model.loadInbox() } } }
    }

    private func open(_ link: RoomLink) { path.append(link) }

    /// The PWA's phone home bar (web HomePanel): a 28 pt title, + for a new room
    /// or message, your account, a search pill, and the filter chips.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Conversas")
                    .font(.system(size: 28, weight: .bold)).tracking(-0.4)
                    .foregroundStyle(Theme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button { sheet = .newRoom } label: { Label("Nova sala", systemImage: "plus.bubble") }
                        .accessibilityIdentifier(A11y.Home.newRoom)
                    Button { sheet = .newMessage } label: { Label("Nova mensagem", systemImage: "square.and.pencil") }
                        .accessibilityIdentifier(A11y.Home.newMessage)
                } label: {
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Theme.muted))
                }
                .accessibilityLabel("Novo")
                .accessibilityIdentifier(A11y.Home.plus)
                Menu {
                    if let me = model.me { Text(me.email) }
                    Button { sheet = .settings } label: { Label("Configurações", systemImage: "gearshape") }
                        .accessibilityIdentifier(A11y.Account.open)
                    Button { path.append(HomeScreen.archived) } label: { Label("Salas arquivadas", systemImage: "archivebox") }
                        .accessibilityIdentifier(A11y.Home.archived)
                    Button { path.append(HomeScreen.company) } label: { Label("Salas da empresa", systemImage: "building.2") }
                        .accessibilityIdentifier(A11y.Home.company)
                    Button("Sair deste aparelho", role: .destructive) { auth.signOut() }
                        .accessibilityIdentifier(A11y.Home.signOut)
                } label: {
                    Avatar(email: model.me?.email ?? "", name: model.me?.name ?? model.me?.email ?? "?",
                           photoVersion: model.me?.avatar, size: 34)
                        .overlay(alignment: .topTrailing) {
                            // user-center.count: what waits on you, on your face.
                            if model.waitingCount > 0 {
                                Text("\(model.waitingCount)").font(.system(size: 10, weight: .bold)).monospacedDigit()
                                    .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                    .background(Capsule().fill(Theme.destructive)).foregroundStyle(.white)
                                    .offset(x: 5, y: -4)
                                    .accessibilityIdentifier(A11y.Home.centerCount)
                            }
                        }
                }
                .accessibilityLabel("Conta")
                .accessibilityIdentifier(A11y.Home.account)
            }
            .frame(height: 56)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.mutedForeground)
                TextField("Buscar", text: $model.query)
                    .font(.system(size: 17))
                    .autocorrectionDisabled()
                    .accessibilityIdentifier(A11y.Home.search)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Limpar busca")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(Capsule().fill(Theme.muted))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Todas", count: nil, filter: .all)
                    if model.unreadCount > 0 { chip("Não lidas", count: model.unreadCount, filter: .unread) }
                    if model.waitingCount > 0 || model.filter == .waiting {
                        chip("Esperando você", count: model.waitingCount, filter: .waiting)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func chip(_ label: LocalizedStringKey, count: Int?, filter: HomeModel.Filter) -> some View {
        let on = model.filter == filter
        return Button { model.filter = filter } label: {
            HStack(spacing: 5) {
                Text(label)
                if let count { Text("\(count)").monospacedDigit() }
            }
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 14).frame(height: 32)
            .background(Capsule().fill(on ? Theme.primary : Theme.muted))
            .foregroundStyle(on ? Theme.primaryForeground : Theme.mutedForeground)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(A11y.Home.chip(filter.rawValue))
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().frame(maxHeight: .infinity).accessibilityIdentifier(A11y.Home.loading)
        case let .failed(message):
            ContentUnavailableView {
                Label("Não deu pra carregar suas salas", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Tentar de novo") { Task { await model.load() } }
            }
            .accessibilityIdentifier(A11y.Home.error)
        case .ready where model.filter == .waiting:
            InboxList(model: model, auth: auth) { item in open(RoomLink(roomID: item.bookID, thread: item.thread)) }
        case .ready:
            list
        }
    }

    private var list: some View {
        List {
            if !model.agentAsks.isEmpty || model.agentConnected == false {
                UserCenterBox(model: model, auth: auth) { ask in open(RoomLink(roomID: ask.book_id, thread: ask.thread)) }
                    .listRowBackground(Theme.background).listRowSeparator(.hidden)
            }
            // Message requests and invites waiting on you come first (dms.requests, auth.invite-accept).
            ForEach(model.me?.requests ?? []) { request in
                RequestRow(request: request, model: model) { id in open(RoomLink(roomID: id)) }
                    .listRowBackground(Theme.background).listRowSeparator(.hidden)
            }
            ForEach(model.me?.invites ?? []) { invite in
                NavigationLink(value: RoomLink(roomID: invite.book_id)) {
                    HStack(spacing: 12) {
                        Image(systemName: "envelope.badge").font(.title3).frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(invite.title).font(.body.weight(.semibold))
                            Text("Convite de \(invite.inviter_name ?? invite.inviter)").font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                    }
                }
                .accessibilityIdentifier(A11y.Home.invite(invite.book_id))
                .listRowBackground(Theme.background).listRowSeparator(.hidden)
            }
            ForEach(model.shown) { book in
                NavigationLink(value: RoomLink(roomID: book.id)) {
                    RoomRow(book: book, model: model)
                }
                .hidesLinkIndicator()
                .accessibilityIdentifier(A11y.Home.row(book.id))
                .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                .listRowBackground(Theme.background)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .leading) {
                    if book.unread != .none {
                        Button { Task { await model.markRead(book) } } label: { Label("Lida", systemImage: "checkmark") }
                            .tint(Color(hex: 0x216BF2))
                    }
                }
                .contextMenu { roomMenu(book) }
            }
            ForEach(model.me?.sent ?? []) { sent in
                HStack(spacing: 12) {
                    Avatar(email: sent.email, name: sent.email, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sent.email).font(.body).lineLimit(1)
                        Text(sent.declined == true ? LocalizedStringKey("recusou") : LocalizedStringKey("esperando resposta"))
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(A11y.Home.sent(sent.email))
                .listRowBackground(Theme.background).listRowSeparator(.hidden)
            }
            if let result = model.searchResult { SearchSections(result: result) { link in open(link) } }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if model.shown.isEmpty, model.searchResult == nil, model.me?.invites?.isEmpty ?? true {
                Text(model.query.isEmpty ? String(localized: "Tudo lido.") : String(localized: "Nenhuma conversa com “\(model.query)”."))
                    .font(.subheadline).foregroundStyle(Theme.mutedForeground)
            }
        }
        .refreshable { await model.load() }
        .accessibilityIdentifier(A11y.Home.list)
    }

    /// Long press on a room (navigation.room-menu).
    @ViewBuilder private func roomMenu(_ book: Book) -> some View {
        if book.unread != .none {
            Button { Task { await model.markRead(book) } } label: { Label("Marcar como lida", systemImage: "checkmark.circle") }
                .accessibilityIdentifier(A11y.Home.markRead)
        }
        Button { UIPasteboard.general.string = "https://chat.decocms.com/b/\(book.id)" } label: {
            Label("Copiar link", systemImage: "link")
        }
        if !book.isDM {
            Button { sheet = .edit(book) } label: { Label("Editar sala…", systemImage: "pencil") }
                .accessibilityIdentifier(A11y.Home.edit)
        }
        Button { Task { await model.archive(book) } } label: { Label("Arquivar", systemImage: "archivebox") }
            .accessibilityIdentifier(A11y.Home.archive)
        if !book.isDM {
            Button(role: .destructive) { leaving = book } label: { Label("Sair da sala", systemImage: "rectangle.portrait.and.arrow.right") }
                .accessibilityIdentifier(A11y.Home.leave)
        }
    }
}

extension View {
    /// The list rows carry their own marks; the chevron only takes room (as Messages).
    @ViewBuilder func hidesLinkIndicator() -> some View {
        if #available(iOS 26, *) { navigationLinkIndicatorVisibility(.hidden) } else { self }
    }
}
