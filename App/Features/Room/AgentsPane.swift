import SwiftTerm
import SwiftUI

/// Your agent in this room (agents.*): its state, Ligar / Desligar, each of
/// your agents' delivery switch with context and limits, the queue of what
/// you asked, Adicionar agent (Computador, Nuvem, Sessão) and the setup card.
struct AgentsPane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var room: AgentsRoom?
    @State private var error: String?
    @State private var adding = false
    @State private var copied = false

    private var mine: [FullAgent] {
        (room?.agents ?? []).filter { $0.email == model.me && !removedLocally.contains($0.persona ?? "") }
    }

    /// Your agents here with the status the server computes (RoomAgentRow `status`, decocms/chat shared/agentStatus.ts).
    /// Empty from an older server: the pane keeps its old rows then.
    private var statusRows: [AgentsRoom.Reading] {
        let gone = (room?.agents ?? []).filter { removedLocally.contains($0.persona ?? "") }
        return (room?.mine ?? []).filter { row in
            row.status != nil && !gone.contains { $0.agent == row.id || ($0.id != nil && $0.id == row.process) }
        }
    }

    /// The session row of one of your room agents (its context, and its persona to rename or remove it).
    private func sessionOf(_ row: AgentsRoom.Reading) -> FullAgent? {
        mine.first { $0.agent == row.id || ($0.id != nil && $0.id == row.process) }
    }

    /// The web's agentStatus wording (agents/roomCopy.ts).
    private var state: String {
        guard let room else { return "" }
        if model.queue.contains(where: { $0.state == .blocked }) { return String(localized: "Seu agent espera você no terminal") }
        let base: String
        if mine.isEmpty { base = String(localized: "Agent não conectado") }
        else if !room.claude_on { base = String(localized: "Agent desligado nesta sala") }
        else if model.workingAcks.contains(where: { $0.email == model.me }) { base = String(localized: "Agent trabalhando aqui") }
        else if mine.contains(where: \.listening) { base = String(localized: "Agent ouvindo esta sala") }
        else { base = String(localized: "Agent ainda não está ouvindo") }
        let queued = model.queue.count
        return queued > 0 ? base + " · " + String(localized: "\(queued) na fila") : base
    }

    var body: some View {
        list
            .alert("Renomear agent", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nome", text: $newName).accessibilityIdentifier(A11y.Agents.renameField)
                Button("Cancelar", role: .cancel) { renaming = nil }
                Button("Salvar") {
                    let target = renaming
                    renaming = nil
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard let target, !name.isEmpty else { return }
                    Task { renamedLocally[target.id] = name; await run { try await api.renamePersona(target.id, name: name) } }
                }
                .accessibilityIdentifier(A11y.Agents.renameSave)
            }
            .confirmationDialog("Remover @\(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible) {
                Button("Remover agent", role: .destructive) {
                    let target = removing
                    removing = nil
                    guard let target else { return }
                    Task { removedLocally.insert(target.id); await run { try await api.deletePersona(target.id) } }
                }
                .accessibilityIdentifier(A11y.Agents.removeConfirm)
            } message: { Text("Ele sai de todas as salas e para de receber pedidos.") }
    }

    @State private var renaming: (id: String, name: String)?
    @State private var newName = ""
    @State private var removing: (id: String, name: String)?
    @State private var renamedLocally: [String: String] = [:]
    @State private var removedLocally: Set<String> = []
    /// The row whose command was just copied ("Copiado"), and the row whose action is on its way.
    @State private var copiedRow: String?
    @State private var acting: String?

    private var list: some View {
        List {
            Section {
                Text(state).font(.subheadline.weight(.semibold)).accessibilityIdentifier(A11y.Agents.state)
                if let room {
                    Toggle(room.claude_on ? "Desligar agent" : "Ligar agent", isOn: Binding(get: { room.claude_on }, set: { on in
                        Task { await run { _ = try await api.setClaude(model.book.id, on: on) } }
                    }))
                    .accessibilityIdentifier(A11y.Agents.toggle)
                }
            }
            if !statusRows.isEmpty {
                Section {
                    ForEach(statusRows, id: \.id) { row in statusRow(row) }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Seus agents aqui")
                        Text(AgentStatus.summary(statusRows.compactMap(\.status)))
                            .textCase(nil)
                            .accessibilityIdentifier(A11y.Agents.summary)
                    }
                }
            } else if !mine.isEmpty {
                Section("Seus agents aqui") {
                    ForEach(mine, id: \.key) { agent in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: Binding(get: { agent.delivery ?? true }, set: { on in
                                Task { await run { try await api.setDelivery(model.book.id, on: on, persona: agent.persona, machine: agent.persona == nil ? agent.machine : nil, agent: agent.persona == nil && agent.machine == nil ? agent.id : nil) } }
                            })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("✻ @\(renamedLocally[agent.persona ?? ""] ?? agent.name ?? agent.who)\(agent.repo.map { " · \($0)" } ?? "")").font(.subheadline.weight(.medium))
                                    Text(agent.listening ? String(localized: "ouvindo")
                                         : agent.delivery == false ? String(localized: "entrega desligada")
                                         : agent.seen_at.map { String(localized: "visto \(Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .named)))") } ?? String(localized: "offline"))
                                        .font(.caption).foregroundStyle(agent.listening ? Theme.success : Theme.mutedForeground)
                                }
                            }
                            .accessibilityIdentifier(A11y.Agents.delivery(agent.key))
                            AgentLimits(context: agent.context, usage: room?.mine?.first { reading in
                                if let id = agent.agent { return reading.id == id }
                                return agent.id != nil && reading.process == agent.id
                            }?.usage)
                        }
                        // agents.personas: an agent (persona) of yours can be renamed and removed.
                        .contextMenu {
                            if let persona = agent.persona {
                                Button { renaming = (persona, agent.name ?? agent.who); newName = agent.name ?? agent.who } label: {
                                    Label("Renomear", systemImage: "pencil")
                                }
                                .accessibilityIdentifier(A11y.Agents.rename(agent.key))
                                Button(role: .destructive) { removing = (persona, agent.name ?? agent.who) } label: {
                                    Label("Remover agent", systemImage: "trash")
                                }
                                .accessibilityIdentifier(A11y.Agents.remove(agent.key))
                            }
                        }
                    }
                }
            }
            Section("Fila do seu agent") {
                if model.queue.isEmpty {
                    Text("Nada na fila: tudo que você pediu nesta sala nas últimas 48h foi feito ou respondido.")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                }
                ForEach(model.queue, id: \.message.id) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String.strippingMarkdownForPreview(item.message.text)).lineLimit(2)
                        HStack {
                            Text(item.state == .blocked ? LocalizedStringKey("espera você no terminal")
                                 : item.state == .doing ? LocalizedStringKey("fazendo") : LocalizedStringKey("na fila"))
                                .font(.caption).foregroundStyle(item.state == .blocked ? Theme.destructive : Theme.mutedForeground)
                            Spacer()
                            Button("Tirar da fila (já resolvido)") { Task { await model.dismissFromQueue(item.message) } }
                                .font(.caption)
                                .disabled(model.dismissPhase == .pending || model.dismissPhase == .unconfirmed)
                                .accessibilityIdentifier(A11y.Agents.dismiss(item.message.id))
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(A11y.Agents.queued(item.message.id))
                }
                // web AgentQueue.svelte: a refused dismiss brought its row back; an unconfirmed one keeps the queue
                // busy until you say you checked (roomCopy.ts `unconfirmed`, `reviewed`).
                if model.dismissPhase == .error {
                    Text("Não foi possível concluir. Tente novamente.").font(.caption).foregroundStyle(Theme.destructive)
                } else if model.dismissPhase == .unconfirmed {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ainda sem confirmação. Confira o estado atual antes de tentar novamente.").font(.caption)
                        Button("Conferi o estado atual") { model.reviewDismiss() }
                            .buttonStyle(.bordered).font(.caption)
                            .accessibilityIdentifier(A11y.Agents.reviewed)
                    }
                    .accessibilityIdentifier(A11y.Agents.unconfirmed)
                }
            }
            Section {
                Button { adding = true } label: { Label("Adicionar agent", systemImage: "plus") }
                    .accessibilityIdentifier(A11y.Agents.add)
            }
            if mine.isEmpty && statusRows.isEmpty {
                // agents.setup
                Section("Conecte seu agent") {
                    Text(Self.prompt(room: model.book.id)).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    Button(copied ? "Copiado" : "Copiar") {
                        UIPasteboard.general.string = Self.prompt(room: model.book.id)
                        copied = true
                    }
                    .accessibilityIdentifier(A11y.Agents.copySetup)
                    Text("esperando seu agent conectar…").font(.caption).foregroundStyle(Theme.mutedForeground)
                }
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .sheet(isPresented: $adding) { AddAgentSheet(model: model, api: api, room: room) { adding = false; Task { await load(again: true) } } }
        .task { await load() }
        .refreshable { await load(again: true) }
        // A read the room got meanwhile (the /ws-me `agents` notice, an action in "Seus agents").
        .onChange(of: model.agentsRoom) { _, read in if let read, !HomeModel.usesSampleData { room = read } }
    }

    /// One of your agents with its status (the approved "Seus agents" mock, phone): @name, one short line (strong and
    /// red only when it needs you, a spinner while the app reconnects it), at most one button, and its switch, which
    /// shows only your intent (`on`).
    @ViewBuilder
    private func statusRow(_ row: AgentsRoom.Reading) -> some View {
        let status = row.status ?? AgentStatus(kind: "off", tone: "off", needs_you: false)
        let session = sessionOf(row)
        let kind = row.kind ?? "claude"
        let client = AddAgentSheet.kindName(kind)
        let name = renamedLocally[session?.persona ?? ""] ?? row.name ?? session?.name ?? session?.who ?? client
        let key = session?.key ?? row.id
        let tone = Self.color(status.toneKind)
        let on = row.on ?? session?.delivery ?? true
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { on }, set: { on in
                Task { await run { try await api.setDelivery(model.book.id, on: on, agent: row.id) } }
            })) {
                HStack(alignment: .top, spacing: 10) {
                    AgentTile(via: kind, size: 32)
                        .opacity(on ? 1 : 0.5)
                        .overlay(alignment: .bottomTrailing) {
                            Circle().fill(tone).frame(width: 9, height: 9)
                                .overlay(Circle().stroke(Theme.background, lineWidth: 1.5))
                                .offset(x: 2, y: 2)
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "@\(name)").font(.subheadline.weight(.medium)).lineLimit(1)
                        HStack(spacing: 4) {
                            if status.busy { ProgressView().controlSize(.mini) }
                            Text(status.line(client: client, machine: row.machine_name) ?? fallback(session))
                                .font(status.toneKind == .bad ? Font.caption.weight(.semibold) : Font.caption)
                                .foregroundStyle(status.toneKind == .bad ? Theme.destructive : Theme.mutedForeground)
                                .lineLimit(2)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(A11y.Agents.status(row.id))
                    }
                }
            }
            .accessibilityIdentifier(A11y.Agents.delivery(key))
            if let title = status.button(client: client), let act = status.act(kind: kind) {
                Button(copiedRow == row.id ? String(localized: "Copiado") : title) { Task { await perform(act, row: row) } }
                    .buttonStyle(.bordered).controlSize(.small)
                    .disabled(acting == row.id)
                    .padding(.leading, 42)
                    .accessibilityIdentifier(A11y.Agents.action(row.id))
            }
            AgentLimits(context: session?.context, usage: row.usage)
        }
        .contextMenu {
            if let persona = session?.persona {
                Button { renaming = (persona, name); newName = name } label: {
                    Label("Renomear", systemImage: "pencil")
                }
                .accessibilityIdentifier(A11y.Agents.rename(key))
                Button(role: .destructive) { removing = (persona, name) } label: {
                    Label("Remover agent", systemImage: "trash")
                }
                .accessibilityIdentifier(A11y.Agents.remove(key))
            }
        }
    }

    /// The dot: green listening, amber while the app handles it, grey stopped, red when it needs you.
    private static func color(_ tone: AgentStatus.Tone) -> Color {
        switch tone {
        case .on: Theme.success
        case .warn: Theme.warning
        case .bad: Theme.destructive
        case .off: Theme.mutedForeground
        }
    }

    /// Today's wording, for a status kind this build doesn't know.
    private func fallback(_ session: FullAgent?) -> String {
        guard let session else { return String(localized: "offline") }
        return session.listening ? String(localized: "ouvindo")
            : session.delivery == false ? String(localized: "entrega desligada")
            : session.seen_at.map { String(localized: "visto \(Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .named)))") } ?? String(localized: "offline")
    }

    /// The row's one action: bring the terminal to the front (login, open), relaunch it (retry), or copy the command
    /// that runs on the computer (update, install).
    private func perform(_ act: AgentStatus.Act, row: AgentsRoom.Reading) async {
        switch act {
        case let .copy(command):
            UIPasteboard.general.string = command
            copiedRow = row.id
            try? await Task.sleep(for: .seconds(2))
            if copiedRow == row.id { copiedRow = nil }
        case .focus, .retry:
            acting = row.id
            defer { acting = nil }
            await run {
                if act == .focus { try await api.focusTerminal(model.book.id) }
                else { try await api.retryRoomAgent(model.book.id, agent: row.id) }
            }
        }
    }

    static func prompt(room: String) -> String {
        "Read https://chat.decocms.com/llms.txt and set up deco.chat for this project. Room: https://chat.decocms.com/b/\(room)"
    }

    /// The room's one agents read of this open (RoomModel.agentsReads), shared with its header and pictures; `again`
    /// (after your own agent actions, a pull) reads it anew for all of them (web agents/room.ts `refresh(true)`).
    private func load(again: Bool = false) async {
        if HomeModel.usesSampleData {
            room = room ?? AgentsRoom(claude_on: true, agents: [
                FullAgent(email: "gui@deco.cx", who: "Claude Opus 5.5", repo: "deco-ios", seen_at: nil, listening: true,
                          context: .init(tokens: 120_000, window: 200_000, limits: .init(five_hour: .init(p: 42, r: Date().timeIntervalSince1970 + 3600),
                                                                                       seven_day: .init(p: 18, r: Date().timeIntervalSince1970 + 86400 * 3))),
                          id: "a1", persona: "p1", machine: "m1", delivery: true, name: "claude-2"),
            ], machines: [.init(id: "m1", name: "MacBook do Gui", kind: "herdr-app", online: true, on: true, kinds: ["claude": "2.1.4", "codex": "0.9.1"]),
                          .init(id: "m2", name: "Mac mini do escritório", kind: "herdr", online: false, on: false,
                                seen_at: Date().timeIntervalSince1970 * 1000 - 7_200_000, kinds: ["claude": "2.0.9"])],
                personas: nil, callable: nil, mine: [
                    .init(id: "a_sample", process: "a1", usage: .init(
                        five_hour: .init(pct: 50, resets_at: Date().timeIntervalSince1970 + 9000),
                        at: Date().timeIntervalSince1970 * 1000),
                      name: "claude-2", kind: "claude", machine_name: "MacBook do Gui", on: true,
                      status: .init(kind: "listening", tone: "on", needs_you: false)),
                    .init(id: "a_login", process: nil, usage: nil, name: "claudin", kind: "claude", machine_name: "MacBook do Gui",
                          on: true, status: .init(kind: "login", tone: "bad", action: "login", needs_you: true)),
                ])
            return
        }
        do {
            let data = again ? try await model.agentsReads.refresh() : try await model.agentsReads.open()
            room = try JSONDecoder().decode(AgentsRoom.self, from: data)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func run(_ action: () async throws -> Void) async {
        do {
            if !HomeModel.usesSampleData { try await action() }
            await load(again: true)
        } catch { self.error = error.localizedDescription }
    }
}

/// agents.context: Contexto, Sessão de 5h and Semana, with when they reset.
struct AgentLimits: View {
    let context: FullAgent.Context?

    var usage: InboxAgents.Usage? = nil

    var body: some View {
        if context != nil || usage != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let percent = context?.percent { meter("Contexto", Double(percent), nil) }
                plan("Sessão de 5h", usage?.five_hour, context?.limits?.five_hour, weekly: false)
                plan("Semana", usage?.seven_day, context?.limits?.seven_day, weekly: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(A11y.Agents.limits)
        }
    }

    @ViewBuilder
    private func plan(_ label: LocalizedStringKey, _ window: InboxAgents.Usage.Window?, _ legacy: FullAgent.Context.Limit?, weekly: Bool) -> some View {
        let now = Date().timeIntervalSince1970
        if let window {
            if window.resets_at == 0 || window.resets_at > now {
                let pace = usage?.forecast(window, weekly: weekly, now: now)
                // web planPace.ts USAGE_STALE: a reading older than an hour is dimmed and has no projection.
                let stale = usage?.at.map { abs(now - $0 / 1000) > 3600 } ?? false
                meter(label, max(0, min(100, window.pct)), window.resets_at > 0 ? window.resets_at : nil, pace?.fraction)
                    .opacity(stale ? 0.5 : 1)
                if let pace { Text(pace.text).font(.caption2).foregroundStyle(Theme.mutedForeground) }
            }
        } else if let legacy, legacy.r > now {
            meter(label, legacy.p, legacy.r)
        }
    }

    private func meter(_ label: LocalizedStringKey, _ percent: Double, _ reset: Double?, _ fraction: Double? = nil) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption2).frame(width: 80, alignment: .leading)
            ProgressView(value: min(percent, 100), total: 100)
                .tint(percent >= 80 ? Theme.destructive : percent >= 60 ? Theme.warning : Theme.success)
                .overlay {
                    if let fraction {
                        GeometryReader { geo in
                            Rectangle().frame(width: 2).offset(x: geo.size.width * CGFloat(fraction) - 1)
                        }
                    }
                }
            Text(reset.map { "\(Int(percent))% · " + String(localized: "reseta \(Date(timeIntervalSince1970: $0).formatted(.relative(presentation: .named)))") }
                 ?? "\(Int(percent))%")
                .font(.caption2).monospacedDigit().foregroundStyle(Theme.mutedForeground)
        }
    }
}

/// agents.where + agents.personas: Computador (a named agent on a machine
/// running the deco.chat app), Nuvem (a sandbox) or Sessão (paste the setup
/// into an agent already open).
struct AddAgentSheet: View {
    let model: RoomModel
    let api: ChatAPI
    let room: AgentsRoom?
    let done: () -> Void
    @State private var place = "computer"
    @State private var name = ""
    @State private var picked: (machine: AgentsRoom.Machine, kind: String)?
    @State private var error: String?

    private static let runs = ["claude", "codex"]
    static func kindName(_ kind: String) -> String { kind == "codex" ? "Codex" : "Claude Code" }

    /// Web wizardCards: computers (not sandboxes), ready ones first; an older CLI = Claude only.
    private var cards: [(machine: AgentsRoom.Machine, agents: [(kind: String, version: String?)], ready: Bool)] {
        let all = (room?.machines ?? []).filter { $0.kind != "sandbox" }.map { machine in
            let agents = Self.runs.map { kind in (kind: kind, version: machine.kinds == nil ? (kind == "claude" ? "" : nil) : machine.kinds?[kind]) }
            return (machine: machine, agents: agents, ready: machine.online && agents.contains { $0.version != nil })
        }
        return all.filter(\.ready) + all.filter { !$0.ready }
    }

    /// The next free name for this kind here: claude, claude-2, …
    private func freeName(_ kind: String) -> String {
        let taken = Set((room?.agents ?? []).compactMap(\.name))
        if !taken.contains(kind) { return kind }
        return (2 ... 99).map { "\(kind)-\($0)" }.first { !taken.contains($0) } ?? kind
    }

    private func machineCard(_ card: (machine: AgentsRoom.Machine, agents: [(kind: String, version: String?)], ready: Bool)) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "laptopcomputer")
                Text(card.machine.name).font(.subheadline.weight(.semibold))
                Spacer()
                if card.machine.online {
                    Text("online").font(.caption).foregroundStyle(Theme.success)
                } else if let seen = card.machine.seen_at {
                    Text("visto \(Date(timeIntervalSince1970: seen / 1000), format: .relative(presentation: .named))")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                } else {
                    Text("offline").font(.caption).foregroundStyle(Theme.mutedForeground)
                }
            }
            ForEach(card.agents, id: \.kind) { agent in
                Button {
                    picked = (card.machine, agent.kind)
                    name = freeName(agent.kind)
                } label: {
                    HStack {
                        Text("✻ \(Self.kindName(agent.kind))")
                        Spacer()
                        Text(agent.version == nil ? String(localized: "não instalado") : agent.version!.isEmpty ? "" : "v\(agent.version!)")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .disabled(!card.machine.online || agent.version == nil)
                .accessibilityIdentifier(A11y.Agents.pick(card.machine.id, agent.kind))
            }
        }
        .opacity(card.ready ? 1 : 0.5)
        .padding(.vertical, 4)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Onde roda", selection: $place) {
                    Text("Computador").tag("computer")
                    Text("Nuvem").tag("cloud")
                    Text("Sessão").tag("session")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(A11y.Agents.place)
                switch place {
                case "computer":
                    // agents.add-wizard: step 1, one card per computer with its agents; step 2, the name.
                    if let picked {
                        Section {
                            LabeledContent("Agent", value: "\(Self.kindName(picked.kind)) · \(picked.machine.name)")
                            Button("Trocar") { self.picked = nil }.font(.footnote)
                            TextField("Nome", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .accessibilityIdentifier(A11y.Agents.name)
                        } header: { Text("Passo 2 de 2") } footer: {
                            Text("Ele entra nesta sala ligado e responde por @\(name.isEmpty ? "nome" : name).")
                        }
                    } else {
                        Section {
                            ForEach(cards, id: \.machine.id) { card in machineCard(card) }
                            if cards.isEmpty {
                                Text("Nenhum computador seu ainda. Abra o app do deco.chat no computador, ou use Sessão.")
                                    .font(.footnote).foregroundStyle(Theme.mutedForeground)
                            }
                        } header: { Text("Passo 1 de 2") } footer: { Text("Com o computador ligado e o app do deco.chat aberto.") }
                    }
                case "cloud":
                    Section { TextField("Nome da máquina", text: $name) } footer: {
                        Text("24h · cerca de US$0,13/h na sua conta do freestyle.sh.")
                    }
                default:
                    Section {
                        Text(AgentsPane.prompt(room: model.book.id)).font(.system(.footnote, design: .monospaced))
                        Button("Copiar") { UIPasteboard.general.string = AgentsPane.prompt(room: model.book.id); done() }
                    } footer: { Text("Cole num agent já aberto.") }
                }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Adicionar agent").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { done() } }
                if place != "session" {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(place == "computer" ? "Adicionar" : "Criar") { Task { await create() } }
                            .disabled(place == "computer" && picked == nil)
                            .accessibilityIdentifier(A11y.Agents.create)
                    }
                }
            }
        }

    }

    private func create() async {
        guard !HomeModel.usesSampleData else { return done() }
        do {
            if place == "computer", let picked {
                _ = try await api.createPersona(machine: picked.machine.id, kind: picked.kind, name: name, book: model.book.id)
            } else if place == "cloud" {
                try await api.createSandbox(model.book.id, name: name)
            }
            done()
        } catch { self.error = error.localizedDescription }
    }
}

/// Agents na nuvem (sandboxes.*): your machines in this room, their state and
/// cost, Ligar / Pausar, Ver log, Terminal, Apagar; Criar sandbox (max 3) and
/// the agent do Studio.
struct SandboxesPane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var list: SandboxList?
    @State private var error: String?
    @State private var log: String?
    @State private var terminal: SandboxList.Sandbox?
    @State private var deleting: SandboxList.Sandbox?
    @State private var studioOrg: String?
    @State private var projects: [StudioProject] = []

    private var mine: [SandboxList.Sandbox] { list?.sandboxes ?? [] }

    var body: some View {
        List {
            if let list, !list.connected {
                Section {
                    Text("Conecte sua conta do freestyle.sh em Configurações → Agents na nuvem.").font(.subheadline)
                }
            }
            ForEach(mine) { sandbox in
                Section(sandbox.title ?? sandbox.name ?? sandbox.id) {
                    HStack {
                        Text(sandbox.preparing ? String(localized: "Preparando a máquina…") : stateLabel(sandbox.state))
                            .foregroundStyle(sandbox.state == "running" ? Theme.success : Theme.mutedForeground)
                            .accessibilityIdentifier(A11y.Sandboxes.state(sandbox.id))
                        Spacer()
                        if sandbox.provider != "studio" {
                            Text(sandbox.cost_unknown == true || sandbox.rate == nil ? String(localized: "Estimativa indisponível")
                                 : String(localized: "US$\(String(format: "%.2f", sandbox.rate ?? 0))/h · US$\(String(format: "%.2f", sandbox.cost ?? 0))"))
                                .font(.caption).foregroundStyle(Theme.mutedForeground)
                                .accessibilityIdentifier(A11y.Sandboxes.cost(sandbox.id))
                        }
                    }
                    if let error = sandbox.error { Text(error).font(.caption).foregroundStyle(Theme.destructive) }
                    if sandbox.provider != "studio" {
                        HStack {
                            Button(sandbox.state == "running" ? "Pausar" : "Ligar") {
                                Task { await run { try await api.sandbox(sandbox.id, sandbox.state == "running" ? "pause" : "start") } }
                            }
                            .accessibilityIdentifier(A11y.Sandboxes.power(sandbox.id))
                            Spacer()
                            Button("Ver log") { log = sandbox.log ?? String(localized: "Sem log ainda.") }
                                .accessibilityIdentifier(A11y.Sandboxes.log(sandbox.id))
                            Spacer()
                            Button("Terminal") { terminal = sandbox }.disabled(sandbox.state != "running")
                                .accessibilityIdentifier(A11y.Sandboxes.terminal(sandbox.id))
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("Apagar", role: .destructive) { deleting = sandbox }
                }
            }
            Section {
                Button { Task { await run { try await api.createSandbox(model.book.id, name: nil) } } } label: {
                    Label("Criar sandbox", systemImage: "plus")
                }
                .disabled(mine.count >= 3 || list?.connected == false)
                .accessibilityIdentifier(A11y.Sandboxes.create)
                if mine.count >= 3 { Text("No máximo 3 sandboxes seus por sala.").font(.caption).foregroundStyle(Theme.mutedForeground) }
            }
            if let orgs = list?.studio_orgs, !orgs.isEmpty {
                Section("Agent do Studio") {
                    Picker("Organização", selection: $studioOrg) {
                        Text("Escolha").tag(String?.none)
                        ForEach(orgs) { Text($0.name).tag(String?.some($0.slug)) }
                    }
                    if let studioOrg {
                        Button("Agent da organização") { Task { await run { try await api.createSandbox(model.book.id, name: nil, studio: (studioOrg, nil)) } } }
                        ForEach(projects) { project in
                            Button(project.title) { Task { await run { try await api.createSandbox(model.book.id, name: nil, studio: (studioOrg, project.id)) } } }
                        }
                    }
                }
            }
            if let error { Text(error).foregroundStyle(Theme.destructive) }
        }
        .onChange(of: studioOrg) { _, org in
            guard let org, !HomeModel.usesSampleData else { return }
            Task { projects = (try? await api.studioProjects(org)) ?? [] }
        }
        .sheet(isPresented: Binding(get: { log != nil }, set: { if !$0 { log = nil } })) {
            NavigationStack {
                ScrollView { Text(log ?? "").font(.system(.caption, design: .monospaced)).padding().textSelection(.enabled) }
                    .navigationTitle("Log").navigationBarTitleDisplayMode(.inline)
                    .accessibilityIdentifier(A11y.Sandboxes.logView)
            }
        }
        .sheet(item: $terminal) { sandbox in TerminalView(sandbox: sandbox, api: api) }
        .confirmationDialog("Apagar a sandbox?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { sandbox in
            Button("Apagar", role: .destructive) { Task { await run { try await api.deleteSandbox(sandbox.id) } } }
        }
        .task {
            await load()
            // While a machine prepares, look again every 5 s (as the web).
            while !Task.isCancelled, mine.contains(where: \.preparing), !HomeModel.usesSampleData {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await load()
            }
        }
    }

    private func stateLabel(_ state: String?) -> String {
        switch state {
        case "running": String(localized: "rodando")
        case "paused", "suspended": String(localized: "pausado")
        default: state ?? ""
        }
    }

    private func load() async {
        if HomeModel.usesSampleData {
            list = list ?? SandboxList(connected: true, claude: true, studio: false, studio_orgs: nil, sandboxes: [
                .init(id: "s1", name: "dev", vm_id: "vm1", ready: true, state: "running", error: nil, log: "setup ok\nclaude listening",
                      rate: 0.13, cost: 1.2, cost_unknown: nil, provider: nil, title: nil),
            ])
            return
        }
        do { list = try await api.sandboxes(model.book.id); error = nil } catch { self.error = error.localizedDescription }
    }

    private func run(_ action: () async throws -> Void) async {
        do {
            if HomeModel.usesSampleData {
                if let s = list?.sandboxes.first {
                    let next = s.state == "running" ? "paused" : "running"
                    list = SandboxList(connected: true, claude: true, studio: false, studio_orgs: nil, sandboxes: [
                        .init(id: s.id, name: s.name, vm_id: s.vm_id, ready: true, state: next, error: nil, log: s.log, rate: s.rate,
                              cost: s.cost, cost_unknown: nil, provider: nil, title: nil)])
                }
                return
            }
            try await action()
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

/// sandboxes.terminal: the machine's shell over freestyle's pty socket.
/// ponytail: a plain text terminal (no ANSI colours or cursor moves); a real
/// emulator (SwiftTerm) if people work in it for long.
/// sandboxes.terminal: an xterm on the sandbox's pty (SwiftTerm): colours,
/// cursor, the alternate screen for top/vim, the size sent to the pty, and
/// the keyboard's own row of Esc, Ctrl, Tab and arrows.
struct TerminalView: View {
    let sandbox: SandboxList.Sandbox
    let api: ChatAPI
    @State private var session = TerminalSession()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            XTerm(session: session)
                .ignoresSafeArea(.container, edges: .bottom)
                .background(Color.black)
                .navigationTitle(session.status).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Fechar") { session.close(); dismiss() } }
                .accessibilityIdentifier(A11y.Sandboxes.input)
        }
        .task { await session.connect(sandbox: sandbox, api: api) }
    }
}

@MainActor
@Observable
final class TerminalSession {
    var status = String(localized: "conectando…")
    @ObservationIgnored weak var view: SwiftTerm.TerminalView?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var size = (cols: 80, rows: 24)

    func connect(sandbox: SandboxList.Sandbox, api: ChatAPI) async {
        if HomeModel.usesSampleData {
            status = String(localized: "conectado")
            feed("\u{1B}[32m$\u{1B}[0m ")
            return
        }
        do {
            let (token, raw) = try await api.terminal(sandbox.id)
            guard var components = URLComponents(string: raw) else { return }
            components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "cols", value: "\(size.cols)"),
                                                                      URLQueryItem(name: "rows", value: "\(size.rows)")]
            let identity = Data(token.utf8).base64URLEncodedString()
            let task = URLSession.shared.webSocketTask(with: components.url!, protocols: ["freestyle-pty", "freestyle-identity.\(identity)"])
            socket = task
            task.resume()
            status = String(localized: "conectado")
            resize(cols: size.cols, rows: size.rows)
            while true {
                switch try await task.receive() {
                case let .data(data): view?.feed(byteArray: [UInt8](data)[...])
                case let .string(text):
                    if text.contains("\"exited\"") { status = String(localized: "encerrado") }
                    if text.contains("\"error\"") { status = String(localized: "erro") }
                @unknown default: break
                }
            }
        } catch {
            status = String(localized: "desconectado")
        }
    }

    /// What you type, as the terminal encodes it (keys, Ctrl, arrows).
    func send(_ bytes: ArraySlice<UInt8>) {
        if HomeModel.usesSampleData {
            // Samples: echo, and a new prompt on Enter.
            let text = String(decoding: bytes, as: UTF8.self)
            feed(text.replacingOccurrences(of: "\r", with: "\r\n\u{1B}[32m$\u{1B}[0m "))
            return
        }
        socket?.send(.data(Data(bytes))) { _ in }
    }

    /// The pty follows the view's size (`{"type":"resize"}`, as Android).
    func resize(cols: Int, rows: Int) {
        size = (cols, rows)
        socket?.send(.string(#"{"type":"resize","cols":\#(cols),"rows":\#(rows)}"#)) { _ in }
    }

    func close() { socket?.cancel() }

    private func feed(_ text: String) { view?.feed(text: text) }
}

private struct XTerm: UIViewRepresentable {
    let session: TerminalSession

    func makeCoordinator() -> Delegate { Delegate(session: session) }

    func makeUIView(context: Context) -> SwiftTerm.TerminalView {
        let view = SwiftTerm.TerminalView(frame: .zero)
        view.terminalDelegate = context.coordinator
        view.backgroundColor = .black
        view.nativeForegroundColor = .white
        view.nativeBackgroundColor = .black
        view.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        // A steady cursor: a blinking one never lets the UI tests go idle.
        view.setCursorStyle(.steadyBlock)
        session.view = view
        DispatchQueue.main.async { _ = view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_: SwiftTerm.TerminalView, context _: Context) {}

    final class Delegate: NSObject, TerminalViewDelegate {
        let session: TerminalSession
        init(session: TerminalSession) { self.session = session }

        func send(source _: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
            MainActor.assumeIsolated { session.send(data) }
        }

        func sizeChanged(source _: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
            MainActor.assumeIsolated { session.resize(cols: newCols, rows: newRows) }
        }

        func setTerminalTitle(source _: SwiftTerm.TerminalView, title _: String) {}
        func hostCurrentDirectoryUpdate(source _: SwiftTerm.TerminalView, directory _: String?) {}
        func scrolled(source _: SwiftTerm.TerminalView, position _: Double) {}
        func requestOpenLink(source _: SwiftTerm.TerminalView, link: String, params _: [String: String]) {
            if let url = URL(string: link) { MainActor.assumeIsolated { UIApplication.shared.open(url) } }
        }
        func bell(source _: SwiftTerm.TerminalView) {}
        func clipboardCopy(source _: SwiftTerm.TerminalView, content: Data) {
            MainActor.assumeIsolated { UIPasteboard.general.string = String(decoding: content, as: UTF8.self) }
        }
        func iTermContent(source _: SwiftTerm.TerminalView, content _: ArraySlice<UInt8>) {}
        func rangeChanged(source _: SwiftTerm.TerminalView, startY _: Int, endY _: Int) {}
    }
}

extension String {
    /// Drops ANSI escape sequences (colours, cursor moves) for the plain terminal.
    func strippingANSI() -> String {
        replacingOccurrences(of: #"\u{1B}\[[0-9;?]*[ -/]*[@-~]|\u{1B}\][^\u{07}]*\u{07}"#, with: "", options: .regularExpression)
    }
}
