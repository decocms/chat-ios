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
    private let api: ChatAPI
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

    /// Rooms, newest activity first (a phone list, not the desktop rail's order).
    var rooms: [Book] { (me?.books ?? []).sorted { $0.updatedAt > $1.updatedAt } }

    func load() async {
        if Self.usesSampleData {
            me = .sample
            state = .ready
            return
        }
        if me == nil { state = .loading }
        do {
            me = try await api.me()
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
    @State private var model: HomeModel
    @State private var path: [Book] = []
    @Environment(\.scenePhase) private var phase

    init(auth: AuthModel) {
        self.auth = auth
        _model = State(initialValue: HomeModel(api: ChatAPI(origin: auth.origin, token: auth.accessToken)))
        RemoteImages.shared.configure(origin: auth.origin, token: auth.accessToken)
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Salas")
                .navigationDestination(for: Book.self) { RoomView(book: $0, auth: auth) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if let me = model.me { Text(me.email) }
                            Button("Sair deste aparelho", role: .destructive) { auth.signOut() }
                                .accessibilityIdentifier(A11y.Home.signOut)
                        } label: {
                            Avatar(email: model.me?.email ?? "", name: model.me?.name ?? model.me?.email ?? "?", photoVersion: model.me?.avatar, size: 30)
                        }
                        .accessibilityIdentifier(A11y.Home.account)
                    }
                }
        }
        .tint(Theme.foreground)
        .task {
            await model.load()
            model.goLive(auth: auth)
        }
        // Back from a room or from the background: unread counts moved.
        .onChange(of: path) { _, now in if now.isEmpty { Task { await model.load() } } }
        .onChange(of: phase) { _, now in if now == .active { Task { await model.load() } } }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().accessibilityIdentifier(A11y.Home.loading)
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
            List(model.rooms) { book in
                NavigationLink(value: book) { RoomRow(book: book) }
                    .accessibilityIdentifier(A11y.Home.row(book.id))
                    .listRowBackground(Theme.background)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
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
                Text(book.title.isEmpty ? "Sem título" : book.title)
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
