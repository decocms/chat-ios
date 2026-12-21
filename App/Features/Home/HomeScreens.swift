import SwiftUI

/// Salas arquivadas (home.archived), web ArchivedPanel.svelte: the company's rooms archived for everyone, for the
/// whole domain; then "Minhas": the other rooms archived for everyone you are in, and the rooms you archived only for
/// yourself; then the archived DMs and groups ("Conversas"). Entrar (Ver when you aren't a member) and Restaurar.
struct ArchivedView: View {
    let api: ChatAPI
    /// Your email: "Arquivada por você".
    let me: String?
    let open: (String) -> Void
    @State private var result: ArchivedResult?
    @State private var pending: String?
    @State private var error: String?

    var body: some View {
        let split = ArchivedRoom.split(result?.books ?? [])
        List {
            Text("Fora da busca geral e do Inbox. Entre para ler ou buscar dentro, ou restaure.")
                .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                .listRowBackground(Color.clear)
            if let result, !result.org.isEmpty {
                Section {
                    ForEach(result.org) { row($0, line: byLine($0), member: $0.member) }
                } header: {
                    Label {
                        Text("Da empresa (\(result.domain ?? "")), para todos com email @\(result.domain ?? "")")
                            .accessibilityIdentifier(A11y.Home.archivedOrg)
                    } icon: { Image("Icon-users-01") }
                }
            }
            if let result, !result.rooms.isEmpty || !split.rooms.isEmpty {
                Section {
                    ForEach(result.rooms) { row($0, line: byLine($0), member: $0.member) }
                    ForEach(split.rooms) { room in
                        row(room, line: String(localized: "Só para você · \(ago(room.archived_at))"), member: true)
                    }
                } header: {
                    Label {
                        Text("Minhas").accessibilityIdentifier(A11y.Home.archivedRooms)
                    } icon: { Image("Icon-user-01") }
                }
            }
            // dms.group: archived DMs and group conversations under their own heading (web ArchivedPanel).
            if !split.conversations.isEmpty {
                Section {
                    ForEach(split.conversations) { conversation($0) }
                } header: {
                    Text("Conversas").accessibilityIdentifier(A11y.Home.archivedConversations)
                }
            }
            if let result, result.isEmpty { Text("Nada arquivado.").foregroundStyle(Theme.mutedForeground) }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .overlay { if result == nil, error == nil { Spinner() } }
        .navigationTitle("Salas arquivadas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .accessibilityIdentifier(A11y.Home.archivedList)
    }

    /// web ArchivedPanel `ago(room.archived_at)`.
    private func ago(_ at: Double?) -> String { at.map { RoomRow.ago($0) } ?? "" }

    /// web ArchivedPanel `byLine`: who archived it and when, how many members, and "você não é membro".
    private func byLine(_ room: ArchivedRoom) -> String {
        let when = ago(room.archived_at)
        let by = room.archived_by ?? ""
        var parts = [by == me
            ? String(localized: "Arquivada por você · \(when)")
            : String(localized: "Arquivada por \(room.archived_by_name?.split(separator: " ").first.map(String.init) ?? by.split(separator: "@").first.map(String.init) ?? "") · \(when)")]
        parts.append(room.memberCount == 1 ? String(localized: "1 membro") : String(localized: "\(room.memberCount) membros"))
        if !room.member { parts.append(String(localized: "você não é membro")) }
        return parts.joined(separator: " · ")
    }

    /// web ArchivedPanel `row`: the room, its line, Entrar (Ver when you aren't a member) and Restaurar (members only).
    private func row(_ room: ArchivedRoom, line: String, member: Bool) -> some View {
        HStack(spacing: 12) {
            RoomIcon(book: Book(id: room.id, title: room.title, updatedAt: 0), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(room.title).font(.inter(.body).weight(.medium)).lineLimit(1)
                Text(line).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            Spacer()
            Button(member ? "Entrar" : "Ver") { open(room.id) }.buttonStyle(.deco(.outline)).controlSize(.small)
                .accessibilityIdentifier(A11y.Home.archivedEnter(room.id))
            if member { restoreButton(room) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.archivedRow(room.id))
    }

    /// web ArchivedPanel `card`: a DM or a group, "arquivada {ago}", Abrir and Restaurar.
    private func conversation(_ room: ArchivedRoom) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(room.title).font(.inter(.body))
                if room.archived_at != nil {
                    Text("arquivada \(ago(room.archived_at))").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            Spacer()
            Button("Abrir") { open(room.id) }.buttonStyle(.deco(.ghost)).controlSize(.small)
            restoreButton(room)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.archivedRow(room.id))
    }

    private func restoreButton(_ room: ArchivedRoom) -> some View {
        Button {
            Task { await restore(room) }
        } label: {
            if pending == room.id { Spinner() } else { Text("Restaurar") }
        }
        .buttonStyle(.deco(.secondary)).controlSize(.small)
        .disabled(pending != nil)
        .accessibilityIdentifier(A11y.Home.restore(room.id))
    }

    private func load() async {
        if HomeModel.usesSampleData {
            result = result ?? ArchivedResult(
                books: [ArchivedRoom(id: "old0000001", title: "Lançamento 2025", archived_at: 1_760_000_000_000, summary: nil),
                        ArchivedRoom(id: "grpold00001", title: "Ana, Bia", archived_at: 1_759_000_000_000, summary: nil, group: true),
                        ArchivedRoom(id: "dmold000001", title: "Caio", archived_at: 1_758_000_000_000, summary: nil, dm: true)],
                org: [ArchivedRoom(id: "orgold00001", title: "Campanha Natal", archived_at: 1_761_000_000_000, summary: nil,
                                   members: "ana@deco.cx,caio@deco.cx,rafael@deco.cx", archived_by: "ana@deco.cx",
                                   archived_by_name: "Ana Souza", member: false)],
                rooms: [ArchivedRoom(id: "allold00001", title: "Freela site", archived_at: 1_760_500_000_000, summary: nil,
                                     members: "you@deco.cx", archived_by: "you@deco.cx", archived_by_name: nil)],
                domain: "deco.cx")
            return
        }
        do { result = try await api.archived() } catch { self.error = error.localizedDescription }
    }

    /// web createArchivedSession `restore`: a room archived for everyone is restored for everyone, by a member (scope
    /// "room"); the rest only for you.
    private func restore(_ room: ArchivedRoom) async {
        guard pending == nil, let now = result else { return }
        let forAll = (now.org + now.rooms).first { $0.id == room.id }
        if let forAll, !forAll.member { return }
        pending = room.id
        error = nil
        defer { pending = nil }
        do {
            if !HomeModel.usesSampleData { try await api.setArchived(room.id, false, scope: forAll != nil ? .room : nil) }
            result = result?.without(room.id)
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
                        .buttonStyle(.deco).controlSize(.small)
                        .accessibilityIdentifier(A11y.Home.join(room.id))
                }
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .overlay { if result == nil, error == nil { Spinner() } }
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
