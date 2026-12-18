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
                Text(room.title).font(.body)
                if let at = room.archived_at {
                    Text("Arquivada \(Date(timeIntervalSince1970: at / 1000), format: .relative(presentation: .named))")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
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
                        Text("\(room.people) pessoas").font(.caption).foregroundStyle(Theme.mutedForeground)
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
            result = CompanyRooms(domain: "deco.cx", rooms: [
                .init(id: "org0000001", title: "Comercial", icon: nil, people: 12, opened_by_name: "Ana", new: true),
            ])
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

/// First run with no rooms (onboarding.steps, onboarding.agent-wait): your
/// name, your Claude, your first room — "Passo n de 3", each skippable.
enum Onboarding {
    static let key = "onboarding.done"
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct OnboardingView: View {
    let model: HomeModel
    let opened: (String) -> Void
    @State private var step = 1
    @State private var name = ""
    @State private var room = ""
    @State private var agentConnected = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Passo \(step) de 3").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedForeground)
                .accessibilityIdentifier(A11y.Onboarding.step)
            switch step {
            case 1:
                Text("Como te chamam?").font(.title2.weight(.bold))
                TextField("Seu nome", text: $name).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier(A11y.Onboarding.name)
            case 2:
                Text("Conecte o seu Claude").font(.title2.weight(.bold))
                Text("No computador, rode no terminal:").foregroundStyle(Theme.mutedForeground)
                Text("npm i -g @decocms/chat && deco-chat login").font(.system(.footnote, design: .monospaced))
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                    .textSelection(.enabled)
                if agentConnected {
                    Label("Seu agent conectou.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        .accessibilityIdentifier(A11y.Onboarding.agentConnected)
                } else {
                    HStack(spacing: 8) { ProgressView(); Text("Esperando o seu agent…").foregroundStyle(Theme.mutedForeground) }
                }
            default:
                Text("Sua primeira sala").font(.title2.weight(.bold))
                TextField("O que é e com quem?", text: $room, axis: .vertical).lineLimit(2 ... 5)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier(A11y.Onboarding.room)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.destructive) }
            Spacer()
            HStack {
                if step > 1 { Button("Voltar") { step -= 1 }.accessibilityIdentifier(A11y.Onboarding.back) }
                Spacer()
                Button("Pular") { next() }.accessibilityIdentifier(A11y.Onboarding.skip)
                Button(step == 3 ? "Criar sala" : "Continuar") { Task { await advance() } }
                    .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground)
                    .accessibilityIdentifier(A11y.Onboarding.next)
            }
        }
        .padding(24)
        .task(id: step) { if step == 2 { await waitForAgent() } }
        // Home checks again on foreground, even after the 150 attempts have ended.
        .onChange(of: model.agentConnected) { _, connected in
            if step == 2, connected == true { agentConnected = true }
        }
        .onAppear { name = model.me?.name ?? ""; if !(model.me?.name ?? "").isEmpty { step = 2 } }
    }

    private func next() {
        if step < 3 { step += 1 } else { Onboarding.done = true; Task { await model.load() } }
    }

    private func advance() async {
        do {
            switch step {
            case 1:
                if !name.isEmpty, !HomeModel.usesSampleData { try await model.api.setName(name) }
                next()
            case 2:
                next()
            default:
                guard !room.trimmingCharacters(in: .whitespaces).isEmpty else { return next() }
                let id = HomeModel.usesSampleData ? "5eb8262ac56f" : try await model.api.startRoom(room).id
                Onboarding.done = true
                opened(id)
                await model.load()
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Polls every 4 s, at most 150 times (as the web), until a Claude shows up.
    private func waitForAgent() async {
        if HomeModel.usesSampleData { try? await Task.sleep(nanoseconds: 800_000_000); agentConnected = true; return }
        for _ in 0 ..< 150 where !Task.isCancelled {
            if agentConnected || model.agentConnected == true { agentConnected = true; return }
            if (try? await model.api.agentsConnected()) == true { agentConnected = true; return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
        }
    }
}
