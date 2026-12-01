import SwiftUI

@MainActor
@Observable
final class HomeModel {
    enum State: Equatable {
        case loading
        case ready
        case failed(String)
    }

    /// The UI tests render from samples: they test the screens, not the server,
    /// and an injected token is not a real one.
    static let sampleDataVariable = "DECO_SAMPLE_DATA"
    static var usesSampleData: Bool { ProcessInfo.processInfo.environment[sampleDataVariable] != nil }

    private(set) var state: State = .loading
    private(set) var me: Me?
    let api: ChatAPI
    private var live: RoomSocket?
    private var reload: Task<Void, Never>?

    init(api: ChatAPI) { self.api = api }

    /// The person's channel (/ws-me): `me` means /api/me changed. Refetch at most
    /// every 300 ms, and once on every (re)connect, as the desktop does.
    func goLive(auth: AuthModel) {
        guard live == nil, !Self.usesSampleData else { return }
        let socket = RoomSocket(origin: auth.origin, path: "/ws-me", token: auth.accessToken)
        socket.onEvent = { [weak self] event in if event == .meChanged { self?.scheduleLoad() } }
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

    enum Filter: String { case all, unread }
    var filter: Filter = .all
    var query = ""

    /// Rooms, newest activity first (a phone list, not the desktop rail's order).
    var rooms: [Book] { (me?.books ?? []).sorted { $0.updatedAt > $1.updatedAt } }
    var unreadCount: Int { rooms.filter { $0.unread != .none }.count }

    /// What the list shows: the chip's filter, then the search (accent- and
    /// case-insensitive, as the web's `fold`).
    var shown: [Book] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return rooms.filter { book in
            (filter == .all || book.unread != .none)
                && (q.isEmpty || book.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }
    }

    func load() async {
        if Self.usesSampleData {
            me = .sample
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
    }
}

struct HomeView: View {
    let auth: AuthModel
    let lock: AppLock
    @State private var model: HomeModel
    @State private var path: [RoomLink] = []
    @State private var showSettings = false
    @Environment(\.scenePhase) private var phase

    init(auth: AuthModel, lock: AppLock) {
        self.auth = auth
        self.lock = lock
        _model = State(initialValue: HomeModel(api: ChatAPI(origin: auth.origin, token: auth.accessToken)))
        RemoteImages.shared.configure(origin: auth.origin, token: auth.accessToken)
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                content
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: RoomLink.self) { link in
                RoomGate(link: link, api: model.api, auth: auth,
                         known: model.me?.books.first { $0.id == link.roomID }) { await model.load() }
            }
        }
        .tint(Theme.foreground)
        // A room link opens in the app: tapped in a message, or handed to the app.
        .environment(\.openURL, OpenURLAction { url in
            guard let link = RoomLink(url) else { return .systemAction }
            path.append(link)
            return .handled
        })
        .onOpenURL { url in if let link = RoomLink(url) { path = [link] } }
        .sheet(isPresented: $showSettings) {
            if let me = model.me {
                SettingsView(api: model.api, auth: auth, lock: lock, me: me) { await model.load() }
            }
        }
        .task {
            await model.load()
            model.goLive(auth: auth)
            // The UI tests open a link the way iOS would hand one to the app.
            if let raw = ProcessInfo.processInfo.environment["DECO_OPEN_URL"], let url = URL(string: raw),
               let link = RoomLink(url) { path = [link] }
        }
        // Back from a room or from the background: unread counts moved.
        .onChange(of: path) { _, now in if now.isEmpty { Task { await model.load() } } }
        .onChange(of: phase) { _, now in if now == .active { Task { await model.load() } } }
    }

    /// The PWA's phone home bar (web HomePanel): a 28 pt title, your account on
    /// the right, a search pill, and the filter chips under it.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Conversas")
                    .font(.system(size: 28, weight: .bold)).tracking(-0.4)
                    .foregroundStyle(Theme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    if let me = model.me { Text(me.email) }
                    Button { showSettings = true } label: { Label("Configurações", systemImage: "gearshape") }
                        .accessibilityIdentifier(A11y.Account.open)
                    Button("Sair deste aparelho", role: .destructive) { auth.signOut() }
                        .accessibilityIdentifier(A11y.Home.signOut)
                } label: {
                    Avatar(email: model.me?.email ?? "", name: model.me?.name ?? model.me?.email ?? "?",
                           photoVersion: model.me?.avatar, size: 34)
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

            if model.unreadCount > 0 {
                HStack(spacing: 8) {
                    chip("Todas", count: nil, filter: .all)
                    chip("Não lidas", count: model.unreadCount, filter: .unread)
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
        case .ready where model.rooms.isEmpty:
            ContentUnavailableView("Nenhuma sala ainda", systemImage: "bubble.left.and.bubble.right",
                                   description: Text("Salas que você criar ou para as quais for convidado aparecem aqui."))
                .accessibilityIdentifier(A11y.Home.empty)
        case .ready:
            List {
                // Invites waiting on you open the room's gate (auth.invite-accept).
                ForEach(model.me?.invites ?? []) { invite in
                    NavigationLink(value: RoomLink(roomID: invite.book_id)) {
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.badge").font(.title3).frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.muted))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(invite.title).font(.body.weight(.semibold))
                                Text("Convite de \(invite.inviter_name ?? invite.inviter)").font(.caption)
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    .accessibilityIdentifier(A11y.Home.invite(invite.book_id))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden)
                }
                ForEach(model.shown) { book in
                    NavigationLink(value: RoomLink(roomID: book.id)) { RoomRow(book: book) }
                        .accessibilityIdentifier(A11y.Home.row(book.id))
                        .listRowBackground(Theme.background)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if model.shown.isEmpty {
                    Text(model.query.isEmpty ? String(localized: "Tudo lido.") : String(localized: "Nenhuma conversa com “\(model.query)”."))
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                }
            }
            .refreshable { await model.load() }
            .accessibilityIdentifier(A11y.Home.list)
        }
    }
}

private struct RoomRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            RoomIcon(book: book, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title.isEmpty ? String(localized: "Sem título") : book.title)
                    .font(.body.weight(book.unread == .none ? .regular : .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Text(book.updatedDate, format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 8)
            switch book.unread {
            case .none: EmptyView()
            case let .human(count):
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.destructive)).foregroundStyle(.white)
                    .accessibilityIdentifier(A11y.Home.unread(book.id))
            case .agent:
                Circle().fill(Theme.destructive).frame(width: 8, height: 8)
                    .accessibilityIdentifier(A11y.Home.unread(book.id))
            }
        }
        .padding(.vertical, 4)
    }
}

extension Me {
    static let sample = Me(email: "gui@deco.cx", name: "Gui", books: [
        Book(id: "5eb8262ac56f", title: "deco.chat iOS (Swift)", updatedAt: Date().timeIntervalSince1970 * 1000 - 60000,
             lastHumanID: 62, lastAgentID: 60, readID: 58),
        Book(id: "e557920a4fe6", title: "deco.chat desktop (Rust)", updatedAt: Date().timeIntervalSince1970 * 1000 - 3_600_000,
             lastHumanID: 10, lastAgentID: 14, readID: 10),
        Book(id: "f94aedb83899", title: "chat-ux", updatedAt: Date().timeIntervalSince1970 * 1000 - 86_400_000,
             lastHumanID: 5, lastAgentID: 5, readID: 5),
    ])
}

/// The room's own icon when it has one (as the web's rail), else its initial.
struct RoomIcon: View {
    let book: Book
    var size: CGFloat = 40
    @State private var image: UIImage?

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4)
            .fill(Avatar.color(for: book.id).opacity(0.15))
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Text(String(book.title.first ?? "#")).font(.headline).foregroundStyle(Avatar.color(for: book.id))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size / 4))
            .task(id: book.icon) {
                guard let path = book.iconPath else { image = nil; return }
                image = RemoteImages.shared.cached(path)
                if image == nil { image = await RemoteImages.shared.load(path) }
            }
            .accessibilityHidden(true)
    }
}
