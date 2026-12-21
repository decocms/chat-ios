import SwiftUI

/// Salas arquivadas (home.archived): Restaurar or Abrir.
struct ArchivedView: View {
    let api: ChatAPI
    let open: (String) -> Void
    @State private var rooms: [ArchivedRoom]?
    @State private var error: String?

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
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .overlay { if rooms == nil, error == nil { ProgressView() } }
        .navigationTitle("Salas arquivadas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .accessibilityIdentifier(A11y.Home.archivedList)
    }

    private func row(_ room: ArchivedRoom) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(room.title).font(.inter(.body))
                if let at = room.archived_at {
                    Text("Arquivada \(Date(timeIntervalSince1970: at / 1000), format: .relative(presentation: .named))")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            Spacer()
            Button("Abrir") { open(room.id) }.buttonStyle(.bordered).controlSize(.small)
            Button("Restaurar") { Task { await restore(room) } }
                .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground).controlSize(.small)
                .accessibilityIdentifier(A11y.Home.restore(room.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.archivedRow(room.id))
    }

    private func load() async {
        if HomeModel.usesSampleData {
            rooms = rooms ?? [ArchivedRoom(id: "old0000001", title: "Lançamento 2025", archived_at: 1_760_000_000_000, summary: nil),
                              ArchivedRoom(id: "grpold00001", title: "Ana, Bia", archived_at: 1_759_000_000_000, summary: nil, group: true),
                              ArchivedRoom(id: "dmold000001", title: "Caio", archived_at: 1_758_000_000_000, summary: nil, dm: true)]
            return
        }
        do { rooms = try await api.archived() } catch { self.error = error.localizedDescription }
    }

    private func restore(_ room: ArchivedRoom) async {
        do {
            if !HomeModel.usesSampleData { try await api.setArchived(room.id, false) }
            rooms?.removeAll { $0.id == room.id }
        } catch { self.error = error.localizedDescription }
    }
}

/// Salas da empresa (home.company-rooms): rooms open to your domain you didn't join.
struct CompanyRoomsView: View {
    let api: ChatAPI
    let open: (String) -> Void
    @State private var result: CompanyRooms?
    @State private var error: String?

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
                        .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground).controlSize(.small)
                        .accessibilityIdentifier(A11y.Home.join(room.id))
                }
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .overlay { if result == nil, error == nil { ProgressView() } }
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
        do { result = try await api.companyRooms() } catch { self.error = error.localizedDescription }
    }

    private func join(_ room: CompanyRooms.Room) async {
        do {
            if !HomeModel.usesSampleData { _ = try await api.join(room.id) }
            open(room.id)
        } catch { self.error = error.localizedDescription }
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
