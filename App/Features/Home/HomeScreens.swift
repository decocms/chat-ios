import SwiftUI

/// Salas arquivadas (home.archived): Restaurar or Abrir.
struct ArchivedView: View {
    let api: ChatAPI
    let open: (String) -> Void
    @State private var rooms: [ArchivedRoom]?
    /// C01: the list did not load (the screen says so, with "Tentar de novo").
    @State private var loadFailed: String?
    /// A "Restaurar" that did not go, by room: under its row.
    @State private var failed: [String: String] = [:]

    var body: some View {
        let split = ArchivedRoom.split(rooms ?? [])
        List {
            if let rooms, rooms.isEmpty {
                Text("Nenhuma sala arquivada.").foregroundStyle(Theme.mutedForeground)
            }
            if !split.rooms.isEmpty {
                Section {
                    ForEach(split.rooms) { row($0) }
                } header: {
                    Text("Salas").accessibilityIdentifier(A11y.Home.archivedRooms)
                }
            }
            // dms.group: archived DMs and group conversations under their own heading (web ArchivedPanel).
            if !split.conversations.isEmpty {
                Section {
                    ForEach(split.conversations) { row($0) }
                } header: {
                    Text("Conversas").accessibilityIdentifier(A11y.Home.archivedConversations)
                }
            }
        }
        .overlay {
            if let loadFailed {
                EmptyState(title: Text(verbatim: loadFailed), icon: "wifi.exclamationmark", tone: .error) {
                    Button("Tentar de novo") { Task { await load() } }
                }
            } else if rooms == nil { Spinner() }
        }
        .navigationTitle("Salas arquivadas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .accessibilityIdentifier(A11y.Home.archivedList)
    }

    private func row(_ room: ArchivedRoom) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            rowLine(room)
            if let failure = failed[room.id] { FailureLine(text: failure) { Task { await restore(room) } } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.archivedRow(room.id))
    }

    private func rowLine(_ room: ArchivedRoom) -> some View {
        HStack {
            // A room's own icon, else its marble, as in the list (RoomIcon); DMs and groups keep their plain row.
            if !room.isConversation {
                RoomIcon(book: Book(id: room.id, title: room.title, updatedAt: 0, icon: room.icon), size: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(room.title).font(.inter(.body))
                if let at = room.archived_at {
                    Text("Arquivada \(Date(timeIntervalSince1970: at / 1000), format: .relative(presentation: .named))")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            Spacer()
            Button("Abrir") { open(room.id) }.buttonStyle(.deco(.outline)).controlSize(.small)
            Button("Restaurar") { Task { await restore(room) } }
                .buttonStyle(.deco).controlSize(.small)
                .accessibilityIdentifier(A11y.Home.restore(room.id))
        }
    }

    private func load() async {
        if HomeModel.usesSampleData {
            rooms = rooms ?? [ArchivedRoom(id: "old0000001", title: "Lançamento 2025", archived_at: 1_760_000_000_000, summary: nil),
                              ArchivedRoom(id: "grpold00001", title: "Ana, Bia", archived_at: 1_759_000_000_000, summary: nil, group: true),
                              ArchivedRoom(id: "dmold000001", title: "Caio", archived_at: 1_758_000_000_000, summary: nil, dm: true)]
            return
        }
        loadFailed = nil
        do { rooms = try await api.archived() } catch {
            loadFailed = ErrorText.say(error, String(localized: "Não deu para carregar as salas arquivadas."), context: "archived")
        }
    }

    private func restore(_ room: ArchivedRoom) async {
        failed[room.id] = nil
        do {
            if !HomeModel.usesSampleData { try await api.setArchived(room.id, false) }
            rooms?.removeAll { $0.id == room.id }
        } catch {
            failed[room.id] = ErrorText.say(error, String(localized: "Não deu para restaurar a sala."), context: "archive.restore")
        }
    }
}

/// Salas da empresa (home.company-rooms): rooms open to your domain you didn't join.
struct CompanyRoomsView: View {
    let api: ChatAPI
    let open: (String) -> Void
    @State private var result: CompanyRooms?
    /// C01: the list did not load (the screen says so, with "Tentar de novo").
    @State private var loadFailed: String?
    /// An "Entrar" that did not go, by room: under its row.
    @State private var failed: [String: String] = [:]

    var body: some View {
        List {
            if let result, result.rooms.isEmpty {
                Group {
                    if let domain = result.domain {
                        Text("Nenhuma sala aberta pra @\(domain) que você ainda não esteja.")
                    } else {
                        Text("Salas da empresa aparecem pra quem entra com email de empresa.")
                    }
                }
                .foregroundStyle(Theme.mutedForeground)
            }
            ForEach(result?.rooms ?? []) { room in
                HStack(spacing: 12) {
                    RoomIcon(book: Book(id: room.id, title: room.title, updatedAt: 0, icon: room.icon), size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(room.title)
                        Text("\(room.people) pessoas").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button("Entrar") { Task { await join(room) } }
                        .buttonStyle(.deco).controlSize(.small)
                        .accessibilityIdentifier(A11y.Home.join(room.id))
                }
                .safeAreaInset(edge: .bottom, spacing: 4) {
                    if let failure = failed[room.id] {
                        FailureLine(text: failure) { Task { await join(room) } }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 52)
                    }
                }
            }
        }
        .overlay {
            if let loadFailed {
                EmptyState(title: Text(verbatim: loadFailed), icon: "wifi.exclamationmark", tone: .error) {
                    Button("Tentar de novo") { Task { await load() } }
                }
            } else if result == nil { Spinner() }
        }
        .navigationTitle(result?.domain.map { "@\($0)" } ?? String(localized: "Salas da empresa"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
    }

    private func load() async {
        if HomeModel.usesSampleData {
            result = .sample
            return
        }
        loadFailed = nil
        do { result = try await api.companyRooms() } catch {
            loadFailed = ErrorText.say(error, String(localized: "Não deu para carregar as salas da empresa."), context: "company")
        }
    }

    private func join(_ room: CompanyRooms.Room) async {
        failed[room.id] = nil
        do {
            if !HomeModel.usesSampleData { _ = try await api.join(room.id) }
            open(room.id)
        } catch {
            failed[room.id] = ErrorText.say(error, String(localized: "Não deu para entrar na sala."), context: "company.join")
        }
    }
}

/// First run with no rooms: the welcome conversation (WelcomeChatView) until it lands in a room.
enum Onboarding {
    static let key = "onboarding.done"
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}
