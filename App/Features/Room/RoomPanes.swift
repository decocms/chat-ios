import SwiftUI

/// The room's side panes (room-shell.panes). On a phone each replaces the chat
/// under the top bar, and ← goes back to it (room-shell.phone-sheet).
enum RoomPane: String, Identifiable, CaseIterable {
    case doc, people, files, pins, decisions, reminders, search
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .doc: "Doc"
        case .people: "Pessoas"
        case .files: "Arquivos"
        case .pins: "Fixados"
        case .decisions: "Decisões"
        case .reminders: "Lembretes"
        case .search: "Buscar na sala"
        }
    }

    var icon: String {
        switch self {
        case .doc: "doc.text"
        case .people: "person.2"
        case .files: "paperclip"
        case .pins: "pin"
        case .decisions: "checkmark.seal"
        case .reminders: "alarm"
        case .search: "magnifyingglass"
        }
    }
}

struct RoomPaneView: View {
    let pane: RoomPane
    let model: RoomModel
    let api: ChatAPI
    let openThread: (String, Int?) -> Void

    var body: some View {
        Group {
            switch pane {
            case .doc: DocPane(model: model)
            case .people: PeoplePane(model: model, api: api)
            case .files: FilesPane(model: model)
            case .pins: PinsPane(model: model)
            case .decisions: DecisionsPane(model: model)
            case .reminders: RemindersPane(model: model)
            case .search: RoomSearchPane(model: model, api: api, openThread: openThread)
            }
        }
        .navigationTitle(pane.title)
        .navigationBarTitleDisplayMode(.inline)
        .background(Theme.background)
        .accessibilityIdentifier(A11y.Pane.view(pane.rawValue))
    }
}

/// The room's or the open thread's doc, read-only here; editing comes with the docs epic.
struct DocPane: View {
    let model: RoomModel
    private var key: String { model.thread == RoomModel.main ? "" : model.thread }

    var body: some View {
        ScrollView {
            if let text = model.docs[key] {
                if text.isEmpty {
                    Text("Este doc ainda está vazio.").foregroundStyle(Theme.mutedForeground).padding(.top, 40)
                } else {
                    MarkdownText(text: text).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier(A11y.Pane.docText)
                }
            } else {
                ProgressView().padding(.top, 40)
            }
        }
        .task { await model.fetchDoc(epic: key.isEmpty ? nil : key) }
    }
}

/// Pessoas (people.*): members by Online / Offline / Convidados, their agents,
/// invite by email, cancel or resend an invite, remove, access requests, the
/// company switch, and a DM from a member.
struct PeoplePane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var agents: [RoomAgent] = []
    @State private var email = ""
    @State private var org: RoomOrg?
    @State private var removing: String?
    @State private var canceling: String?
    @State private var status: String?
    @State private var error: String?

    private var online: [String] { model.members.filter { model.online.contains($0) } }
    private var offline: [String] { model.members.filter { !model.online.contains($0) } }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("email@empresa.com", text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier(A11y.Pane.inviteEmail)
                    Button("Convidar") { Task { await invite(email) } }
                        .disabled(!email.contains("@"))
                        .accessibilityIdentifier(A11y.Pane.invite)
                }
                if let domain = org?.domain, !model.book.isDM {
                    Toggle("Aberta pra @\(domain)", isOn: Binding(get: { org?.org != nil }, set: { on in
                        Task { await run { org = try await api.setOrgOpen(model.book.id, on) } }
                    }))
                    .accessibilityIdentifier(A11y.Pane.orgOpen)
                }
                if let status { Text(status).font(.footnote).foregroundStyle(Color(hex: 0x009A41)) }
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.destructive) }
            }
            if !model.requests.isEmpty {
                Section("Pedindo pra entrar — \(model.requests.count)") {
                    ForEach(model.requests) { request in
                        HStack {
                            Text(request.name ?? request.email)
                            Spacer()
                            Button("Liberar") { Task { await run { try await api.answerAccess(model.book.id, email: request.email, ok: true) } } }
                                .buttonStyle(.borderedProminent).tint(Theme.primary).controlSize(.small)
                                .accessibilityIdentifier(A11y.Pane.allow(request.email))
                            Button("Recusar") { Task { await run { try await api.answerAccess(model.book.id, email: request.email, ok: false) } } }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }
            Section("Online — \(online.count)") { ForEach(online, id: \.self) { person($0, online: true) } }
            Section("Offline — \(offline.count)") { ForEach(offline, id: \.self) { person($0, online: false) } }
            let guests = model.pending + model.invited
            if !guests.isEmpty {
                Section("Convidados — \(guests.count)") {
                    ForEach(guests, id: \.self) { guest in
                        HStack {
                            Avatar(email: guest, name: guest, size: 30).opacity(0.6)
                            Text(guest).lineLimit(1)
                            Spacer()
                            Menu {
                                Button("Reenviar") { Task { await invite(guest) } }
                                Button("Copiar convite") {
                                    UIPasteboard.general.string = String(localized: "Te convidei pra \(model.title) no deco.chat: https://chat.decocms.com/b/\(model.book.id)")
                                    status = String(localized: "Convite copiado")
                                }
                                Button("Cancelar convite", role: .destructive) { canceling = guest }
                            } label: { Image(systemName: "ellipsis.circle") }
                                .accessibilityIdentifier(A11y.Pane.guestMenu(guest))
                        }
                        .accessibilityIdentifier(A11y.Pane.guest(guest))
                    }
                }
            }
        }
        .confirmationDialog("Remover da sala?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { email in
            Button("Remover", role: .destructive) { Task { await run { try await api.removeMember(model.book.id, email: email) } } }
                .accessibilityIdentifier(A11y.Pane.confirmRemove)
        }
        .confirmationDialog("Cancelar convite?", isPresented: Binding(get: { canceling != nil }, set: { if !$0 { canceling = nil } }),
                            titleVisibility: .visible, presenting: canceling) { email in
            Button("Cancelar convite", role: .destructive) { Task { await run { try await api.removeMember(model.book.id, email: email) } } }
        }
        .task {
            guard !HomeModel.usesSampleData else {
                agents = [RoomAgent(email: "gui@deco.cx", who: "Gui", repo: "deco-ios", seen_at: nil, listening: true,
                                    context: .init(tokens: 64000, window: 200_000), name: "claude-2")]
                return
            }
            agents = (try? await api.roomAgents(model.book.id)) ?? []
            org = try? await api.org(model.book.id)
        }
    }

    private func person(_ email: String, online: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 32)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(online ? Color(hex: 0x009A41) : Theme.border).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Theme.background, lineWidth: 1.5))
                    }
                Text(model.displayName(email)).opacity(online ? 1 : 0.6)
                Spacer()
                if email != model.me {
                    Menu {
                        Button("Abrir conversa com \(model.displayName(email))") { Task { await openDM(email) } }
                            .accessibilityIdentifier(A11y.Pane.dm(email))
                        if !model.book.isDM {
                            Button("Remover da sala", role: .destructive) { removing = email }
                                .accessibilityIdentifier(A11y.Pane.remove(email))
                        }
                    } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedForeground) }
                        .accessibilityIdentifier(A11y.Pane.personMenu(email))
                }
            }
            // Their agents, as the web's member list (room-sidebar.agent-presence).
            ForEach(agents.filter { $0.email == email }) { agent in
                AgentLine(agent: agent).padding(.leading, 42)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.person(email))
    }

    private func invite(_ address: String) async {
        let value = address.trimmingCharacters(in: .whitespaces).lowercased()
        await run { try await api.invite(model.book.id, email: value) }
        if error == nil {
            UIPasteboard.general.string = String(localized: "Te convidei pra \(model.title) no deco.chat: https://chat.decocms.com/b/\(model.book.id)")
            status = String(localized: "Convite enviado pra \(value). A instrução foi copiada.")
            email = ""
        }
    }

    private func openDM(_ email: String) async {
        await run {
            if let id = try await api.connect(email), let url = URL(string: "cx.deco.ios://b/\(id)") {
                await UIApplication.shared.open(url)
            }
        }
    }

    private func run(_ action: () async throws -> Void) async {
        do {
            if !HomeModel.usesSampleData { try await action() }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

/// One agent: mark, @name · repo, listening or when seen, context bar.
struct AgentLine: View {
    let agent: RoomAgent

    var body: some View {
        HStack(spacing: 8) {
            Text("✻").foregroundStyle(Theme.brandGreenText)
            VStack(alignment: .leading, spacing: 2) {
                Text("@\(agent.name ?? agent.who)\(agent.repo.map { " · \($0)" } ?? "")").font(.caption.weight(.medium))
                if agent.listening {
                    Text("ouvindo").font(.caption2).foregroundStyle(Color(hex: 0x009A41))
                } else if let seen = agent.seen_at {
                    Text("visto \(Date(timeIntervalSince1970: seen / 1000), format: .relative(presentation: .named))")
                        .font(.caption2).foregroundStyle(Theme.mutedForeground)
                }
            }
            Spacer()
            if let percent = agent.context?.percent {
                ProgressView(value: Double(percent), total: 100)
                    .tint(percent >= 80 ? Theme.destructive : percent >= 60 ? Color(hex: 0xC56E00) : Color(hex: 0x009A41))
                    .frame(width: 50)
                Text("\(percent)%").font(.caption2).monospacedDigit().foregroundStyle(Theme.mutedForeground)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Pane.agent(agent.name ?? agent.who))
    }
}

struct FilesPane: View {
    let model: RoomModel

    var body: some View {
        List {
            if model.files.isEmpty { Text("Nenhum arquivo ainda.").foregroundStyle(Theme.mutedForeground) }
            ForEach(model.files) { file in
                HStack(spacing: 10) {
                    Image(systemName: file.type.hasPrefix("image") ? "photo" : file.type.contains("pdf") ? "doc.richtext" : "doc")
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name).lineLimit(1)
                        Text("\(model.displayName(file.author)) · \(Int64(file.size), format: .byteCount(style: .file))")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityIdentifier(A11y.Pane.file(file.id))
            }
        }
        .task { await model.fetchFiles() }
    }
}

struct PinsPane: View {
    let model: RoomModel

    var body: some View {
        List {
            if model.pins.isEmpty { Text("Nada fixado.").foregroundStyle(Theme.mutedForeground) }
            ForEach(model.pins) { pin in
                PinRow(pin: pin)
                    .swipeActions { Button("Desafixar", role: .destructive) { Task { await model.unpin(pin) } } }
            }
        }
    }
}

struct PinRow: View {
    let pin: Pin
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL(string: pin.ref), url.scheme?.hasPrefix("http") == true { openURL(url) }
        } label: {
            Label(pin.title ?? pin.ref, systemImage: pin.kind == "file" ? "paperclip" : pin.kind == "app" ? "square.grid.2x2" : "link")
                .lineLimit(1)
        }
        .accessibilityIdentifier(A11y.Pane.pin(pin.id))
    }
}

struct DecisionsPane: View {
    let model: RoomModel

    var body: some View {
        List {
            if model.decisions.isEmpty { Text("Nenhuma decisão registrada.").foregroundStyle(Theme.mutedForeground) }
            ForEach(model.decisions) { decision in
                VStack(alignment: .leading, spacing: 3) {
                    Text(decision.text)
                    Text("\(decision.who) · \(Date(timeIntervalSince1970: decision.ts / 1000), format: .dateTime.day().month())")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                }
                .swipeActions { Button("Apagar", role: .destructive) { Task { await model.deleteDecision(decision) } } }
                .accessibilityIdentifier(A11y.Pane.decision(decision.id))
            }
        }
    }
}

struct RemindersPane: View {
    let model: RoomModel

    var body: some View {
        List {
            if model.reminders.isEmpty { Text("Nenhum lembrete.").foregroundStyle(Theme.mutedForeground) }
            ForEach(model.reminders) { reminder in
                Toggle(isOn: Binding(get: { reminder.enabled }, set: { on in Task { await model.setReminder(reminder, on: on) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reminder.name ?? reminder.text).lineLimit(2)
                        if let every = reminder.every ?? reminder.cron {
                            Text(every).font(.caption).foregroundStyle(Theme.mutedForeground)
                        }
                    }
                }
                .swipeActions { Button("Apagar", role: .destructive) { Task { await model.deleteReminder(reminder) } } }
                .accessibilityIdentifier(A11y.Pane.reminder(reminder.id))
            }
        }
    }
}

/// Buscar na sala (room-shell.room-search): words and/or a person, Mostrar mais.
struct RoomSearchPane: View {
    let model: RoomModel
    let api: ChatAPI
    let openThread: (String, Int?) -> Void
    @State private var query = ""
    @State private var from: String?
    @State private var hits: [RoomSearchResult.Hit] = []
    @State private var more = false
    @State private var searched = false

    var body: some View {
        List {
            TextField("Palavras", text: $query)
                .onSubmit { Task { await search(reset: true) } }
                .submitLabel(.search)
                .accessibilityIdentifier(A11y.Pane.searchField)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(model.members, id: \.self) { email in
                        Button { from = from == email ? nil : email; Task { await search(reset: true) } } label: {
                            Text(model.displayName(email)).font(.caption.weight(.medium))
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(Capsule().fill(from == email ? Theme.primary : Theme.muted))
                                .foregroundStyle(from == email ? Theme.primaryForeground : Theme.foreground)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Pane.searchPerson(email))
                    }
                }
            }
            if searched, hits.isEmpty { Text("Nada encontrado.").foregroundStyle(Theme.mutedForeground) }
            ForEach(hits) { hit in
                Button { openThread(hit.thread, hit.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.snippet).foregroundStyle(Theme.foreground).lineLimit(3)
                        Text("\(model.displayName(hit.author)) · \(hit.topic ?? String(localized: "principal"))")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityIdentifier(A11y.Pane.searchHit(hit.id))
            }
            if more {
                Button("Mostrar mais") { Task { await search(reset: false) } }
                    .accessibilityIdentifier(A11y.Pane.searchMore)
            }
        }
    }

    private func search(reset: Bool) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty || from != nil else { return }
        if HomeModel.usesSampleData {
            let all = model.messages.filter { (q.isEmpty || $0.text.localizedCaseInsensitiveContains(q)) && (from == nil || $0.author == from) }
            hits = all.map { RoomSearchResult.Hit(id: $0.id, thread: $0.thread, topic: nil, author: $0.author, snippet: $0.text, ts: $0.ts) }
            more = false
            searched = true
            return
        }
        let before = reset ? nil : hits.last?.id
        guard let result = try? await api.roomSearch(model.book.id, query: q, from: from, before: before) else { return }
        hits = reset ? result.messages : hits + result.messages
        more = result.more
        searched = true
    }
}
