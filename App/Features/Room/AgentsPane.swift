import SwiftTerm
import SwiftUI

/// Your agent in this room (agents.*): its state, Ligar / Desligar, each of
/// your agents' delivery switch with context and limits, the queue of what
/// you asked, Adicionar agent (Computador, Nuvem) and the setup card.
struct AgentsPane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var room: AgentsRoom?
    @State private var error: String?
    /// C01: the pane did not load (its foot says so, with "Tentar de novo").
    @State private var loadFailed: String?
    @State private var adding = false

    private var mine: [FullAgent] {
        (room?.agents ?? []).filter { $0.email == model.me && !removedLocally.contains($0.persona ?? "") }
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
                    Task { renamedLocally[target.id] = name; await run(String(localized: "Não deu para renomear o agent.")) { try await api.renamePersona(target.id, name: name) } }
                }
                .accessibilityIdentifier(A11y.Agents.renameSave)
            }
            .confirmationDialog("Remover @\(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible) {
                Button("Remover agent", role: .destructive) {
                    let target = removing
                    removing = nil
                    guard let target else { return }
                    Task { removedLocally.insert(target.id); await run(String(localized: "Não deu para remover o agent.")) { try await api.deletePersona(target.id) } }
                }
                .accessibilityIdentifier(A11y.Agents.removeConfirm)
            } message: { Text("Ele sai de todas as salas e para de receber pedidos.") }
    }

    @State private var renaming: (id: String, name: String)?
    @State private var newName = ""
    @State private var removing: (id: String, name: String)?
    @State private var renamedLocally: [String: String] = [:]
    @State private var removedLocally: Set<String> = []

    /// The room's live row of one of your agents (its usage, and why it went off).
    private func reading(of agent: FullAgent) -> AgentsRoom.Reading? {
        room?.mine?.first { reading in
            if let id = agent.agent { return reading.id == id }
            return agent.id != nil && reading.process == agent.id
        }
    }

    /// Your agents here as the room's agents answer lists them (RoomAgentRow, `mine`), with what their status needs.
    /// Empty from an older server (rows without `kind`/`on`): the pane keeps its old rows then.
    private var statusRows: [AgentsRoom.Reading] {
        let gone = (room?.agents ?? []).filter { removedLocally.contains($0.persona ?? "") }
        return (room?.mine ?? []).filter { row in
            row.kind != nil && row.on != nil && !gone.contains { $0.agent == row.id || ($0.id != nil && $0.id == row.process) }
        }
    }

    /// The session row of one of your room agents (its context, and its persona to rename or remove it).
    private func sessionOf(_ row: AgentsRoom.Reading) -> FullAgent? {
        mine.first { $0.agent == row.id || ($0.id != nil && $0.id == row.process) }
    }

    /// The row whose command was just copied ("Copiado"), and the row whose "Tentar de novo" is on its way.
    @State private var copiedRow: String?
    @State private var acting: String?
    /// The app's clock (ms) for the statuses' time limits; the pane's clock task moves it.
    @State private var now = Date().timeIntervalSince1970 * 1000

    /// One of your agents (web AgentRows.svelte): its logo with a dot of its tone, @name, one short status line under it
    /// (muted while the app handles it, strong only when it needs you, a spinner while it opens or reconnects), its
    /// switch (your intent; none for a session opened by hand that closed), and at most one button.
    @ViewBuilder
    private func statusRow(_ row: AgentsRoom.Reading, status: AgentStatus.Status) -> some View {
        let session = sessionOf(row)
        let kind = row.kind ?? "claude"
        let client = AgentStatus.kindName(kind)
        let name = renamedLocally[session?.persona ?? ""] ?? row.name ?? session?.name ?? session?.who ?? client
        let key = session?.key ?? row.id
        let on = row.on ?? false
        // A phone names the computer on every row (decocms/chat#1616: "or on a phone").
        let machine = row.machine_name ?? (AgentStatus.lang == .pt ? "computador" : "computer")
        let label = AgentStatus.text(AgentStatus.lang, status.kind, agent: client, machine: machine)
        let rest = status.tone == .on
            ? ([client] + (row.managed == false ? [AgentStatus.lang == .pt ? "sessão" : "session"] : []) + [machine]).joined(separator: " · ")
            : ""
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                AgentTile(via: kind, size: 32)
                    .opacity(on ? 1 : 0.5)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(Self.dot(status.tone)).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Theme.background, lineWidth: 1.5))
                            .offset(x: 2, y: 2)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "@\(name)").font(.inter(.subheadline).weight(.medium)).lineLimit(1)
                        .foregroundStyle(on ? Theme.foreground : Theme.mutedForeground)
                    HStack(spacing: 4) {
                        if status.busy { ProgressView().controlSize(.mini) }
                        Text(verbatim: rest.isEmpty ? label : "\(label) · \(rest)")
                            .font(status.tone == .bad ? Font.inter(.caption).weight(.medium) : Font.inter(.caption))
                            .foregroundStyle(status.tone == .bad ? Theme.foreground : Theme.mutedForeground)
                            .lineLimit(1).truncationMode(.tail)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.Agents.status(row.id))
                }
                Spacer(minLength: 8)
                if status.kind != .closed {
                    Toggle("@\(name)", isOn: Binding(get: { on }, set: { on in
                        Task { await run(String(localized: "Não deu para mudar o agent.")) { try await api.setDelivery(model.book.id, on: on, agent: row.id) } }
                    }))
                    .labelsHidden()
                    .accessibilityIdentifier(A11y.Agents.delivery(key))
                }
            }
            if let action = status.action {
                Button(copiedRow == row.id ? AgentStatus.copied() : AgentStatus.button(AgentStatus.lang, action)) {
                    Task { await perform(action, row: row) }
                }
                .buttonStyle(.deco(.outline)).controlSize(.small)
                .disabled(acting == row.id)
                .padding(.leading, 42)
                .accessibilityIdentifier(A11y.Agents.action(row.id))
            }
            AgentLimits(context: session?.context, usage: row.usage)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Agents.row(row.id))
        .contextMenu { personaMenu(session?.persona, name: name, key: key) }
    }

    /// Rename and remove, for an agent of yours with a persona.
    @ViewBuilder
    private func personaMenu(_ persona: String?, name: String, key: String) -> some View {
        if let persona {
            Button { renaming = (persona, name); newName = name } label: {
                Label("Renomear", image: "Icon-pencil-01")
            }
            .accessibilityIdentifier(A11y.Agents.rename(key))
            Button(role: .destructive) { removing = (persona, name) } label: {
                Label("Remover agent", image: "Icon-trash-01")
            }
            .accessibilityIdentifier(A11y.Agents.remove(key))
        }
    }

    /// The dot: green when it answers, amber while the app handles it, grey for nothing to do, red when it needs you.
    private static func dot(_ tone: AgentStatus.Tone) -> SwiftUI.Color {
        switch tone {
        case .on: Theme.brandLime
        case .wait: Theme.warning
        case .off: Theme.mutedForeground
        case .bad: Theme.destructive
        }
    }

    /// The row's one action: "Tentar de novo" turns it off and on again (a new launch, its relaunches start over, as on
    /// the web); "Atualizar" and "Instalar" copy the command its computer needs.
    private func perform(_ action: AgentStatus.Action, row: AgentsRoom.Reading) async {
        switch action {
        case .retry:
            acting = row.id
            defer { acting = nil }
            await run(String(localized: "Não deu para mudar o agent.")) {
                try await api.setDelivery(model.book.id, on: false, agent: row.id)
                try await api.setDelivery(model.book.id, on: true, agent: row.id)
            }
        case .update, .install:
            UIPasteboard.general.string = AgentStatus.command(action, kind: row.kind ?? "claude", platform: row.fail_detail)
            copiedRow = row.id
            try? await Task.sleep(for: .seconds(1.5))
            if copiedRow == row.id { copiedRow = nil }
        }
    }

    private var list: some View {
        List {
            Section {
                Text(state).font(.inter(.subheadline).weight(.semibold)).accessibilityIdentifier(A11y.Agents.state)
                if let room {
                    Toggle(room.claude_on ? "Desligar agent" : "Ligar agent", isOn: Binding(get: { room.claude_on }, set: { on in
                        Task { await run(on ? String(localized: "Não deu para ligar o agent.") : String(localized: "Não deu para desligar o agent.")) { _ = try await api.setClaude(model.book.id, on: on) } }
                    }))
                    .accessibilityIdentifier(A11y.Agents.toggle)
                }
            }
            if !statusRows.isEmpty {
                // The approved "Seus agents" card (decocms/chat#1616, Pamela, thread 7320b629): the switch is your intent,
                // one short status line next to it, at most one button. A phone always names the computer.
                let statuses = statusRows.map { $0.status(now: now) }
                Section {
                    ForEach(Array(statusRows.enumerated()), id: \.element.id) { index, row in
                        statusRow(row, status: statuses[index])
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Seus agents aqui")
                        if let summary = AgentStatus.header(AgentStatus.lang, statuses, agent: AgentStatus.kindName(statusRows.first?.kind ?? "claude")) {
                            let needs = statuses.contains(where: \.needsYou)
                            HStack(spacing: 6) {
                                if needs { Circle().fill(Theme.destructive).frame(width: 7, height: 7) }
                                Text(verbatim: summary)
                                    .font(needs ? Font.inter(.caption).weight(.medium) : Font.inter(.caption))
                                    .foregroundStyle(needs ? Theme.foreground : Theme.mutedForeground)
                            }
                            .textCase(nil)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier(A11y.Agents.summary)
                        }
                    }
                }
            } else if !mine.isEmpty {
                Section("Seus agents aqui") {
                    ForEach(mine, id: \.key) { agent in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: Binding(get: { agent.delivery ?? true }, set: { on in
                                Task { await run(String(localized: "Não deu para mudar o agent.")) { try await api.setDelivery(model.book.id, on: on, persona: agent.persona, machine: agent.persona == nil ? agent.machine : nil, agent: agent.persona == nil && agent.machine == nil ? agent.id : nil) } }
                            })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("✻ @\(renamedLocally[agent.persona ?? ""] ?? agent.name ?? agent.who)\(agent.repo.map { " · \($0)" } ?? "")").font(.inter(.subheadline).weight(.medium))
                                    Text(agent.listening ? String(localized: "ouvindo")
                                         : agent.delivery == false ? String(localized: "entrega desligada")
                                         : agent.seen_at.map { String(localized: "visto \(Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .named)))") } ?? String(localized: "offline"))
                                        .font(.inter(.caption)).foregroundStyle(agent.listening ? Theme.success : Theme.mutedForeground)
                                }
                            }
                            .accessibilityIdentifier(A11y.Agents.delivery(agent.key))
                            AgentLimits(context: agent.context, usage: reading(of: agent)?.usage)
                        }
                        // agents.personas: an agent (persona) of yours can be renamed and removed.
                        .contextMenu { personaMenu(agent.persona, name: agent.name ?? agent.who, key: agent.key) }
                    }
                }
            }
            Section("Fila do seu agent") {
                if model.queue.isEmpty {
                    Text("Nada na fila: tudo que você pediu nesta sala nas últimas 48h foi feito ou respondido.")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                ForEach(model.queue, id: \.message.id) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String.strippingMarkdownForPreview(item.message.text)).lineLimit(2)
                        HStack {
                            Text(item.state == .blocked ? LocalizedStringKey("espera você no terminal")
                                 : item.state == .doing ? LocalizedStringKey("fazendo") : LocalizedStringKey("na fila"))
                                .font(.inter(.caption)).foregroundStyle(item.state == .blocked ? Theme.destructive : Theme.mutedForeground)
                            Spacer()
                            Button("Tirar da fila (já resolvido)") { Task { await model.dismissFromQueue(item.message) } }
                                .font(.inter(.caption))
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
                    // The row is back, with its button: the failure under the queue (the warnings standard).
                    FailureLine(text: String(localized: "Não deu para tirar da fila."))
                } else if model.dismissPhase == .unconfirmed {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ainda sem confirmação").font(.inter(.caption))
                        Button("Conferi o estado atual") { model.reviewDismiss() }
                            .buttonStyle(.deco(.outline)).font(.inter(.caption))
                            .accessibilityIdentifier(A11y.Agents.reviewed)
                    }
                    .accessibilityIdentifier(A11y.Agents.unconfirmed)
                }
            }
            Section {
                Button { adding = true } label: { Label("Adicionar agent", image: "Icon-plus") }
                    .accessibilityIdentifier(A11y.Agents.add)
            }
            if mine.isEmpty && statusRows.isEmpty {
                // agents.setup
                // The onboarding's prompt line, as the web's SetupInstructions (decocms/chat#1657).
                Section("Conecte seu agent") {
                    PromptLine(prompt: Self.prompt(api: api, me: model.me, room: model.book.id), copyID: A11y.Agents.copySetup)
                    Text("esperando seu agent conectar…").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            // C01 (the pane did not load) with "Tentar de novo", or an action of the pane that did not go.
            if let loadFailed {
                FailureLine(text: loadFailed) { Task { await load(again: true) } }
            } else if let error {
                FailureLine(text: error)
            }
        }
        .sheet(isPresented: $adding) { AddAgentSheet(model: model, api: api, room: room) { adding = false; Task { await load(again: true) } } }
        .task { await load() }
        // The room's clock: the opening stages' time limits read it (web AgentRows.svelte `now`, every 10 s there).
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                now = Date().timeIntervalSince1970 * 1000
            }
        }
        .refreshable { await load(again: true) }
        // A read the room got meanwhile (the /ws-me `agents` notice, an action in "Seus agents").
        .onChange(of: model.agentsRoom) { _, read in if let read, !HomeModel.usesSampleData { room = read } }
    }

    /// The sample room's "Seus agents" (DECO_SAMPLE_DATA): one listening, one the server opens again, one that did not
    /// come back (its "Tentar de novo"), one you turned off. Header: "1 precisa de você · 1 ouvindo · 1 reconectando".
    static func sampleMine(now: Double) -> [AgentsRoom.Reading] {
        let mac = "MacBook do Gui"
        return [
            .init(id: "a_sample", process: "a1", usage: .init(five_hour: .init(pct: 50, resets_at: now / 1000 + 9000), at: now),
                  name: "claude-2", kind: "claude", machine: "m1", machine_name: mac, on: true, listening: true, managed: true,
                  online: true, server_now: now),
            .init(id: "a_retry", process: nil, usage: nil, name: "codex", kind: "codex", machine: "m1", machine_name: mac,
                  on: true, listening: false, managed: true, online: true, switched_at: now + 120_000, server_now: now,
                  retries: 2, fail_reason: "ended"),
            .init(id: "a_stuck", process: nil, usage: nil, name: "claude-docs", kind: "claude", machine: "m1", machine_name: mac,
                  on: true, listening: false, managed: true, online: true, switched_at: now - 3_600_000, server_now: now,
                  retries: AgentStatus.relaunchMax + 1, fail_reason: "ended"),
            .init(id: "a_off", process: nil, usage: nil, name: "claude-3", kind: "claude", machine: "m1", machine_name: mac,
                  on: false, listening: false, managed: true, online: true, server_now: now),
        ]
    }

    /// The prompt to connect your agent to this room: the onboarding's, in its in-app form (web inAppPrompt,
    /// decocms/chat#1657), for the AI you picked in the welcome on this device, else Claude.
    static func prompt(api: ChatAPI, me: String?, room: String) -> String {
        WelcomePrompt.inApp(origin: api.origin, email: me ?? "", room: room)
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
                personas: nil, callable: nil, mine: Self.sampleMine(now: Date().timeIntervalSince1970 * 1000))
            return
        }
        do {
            let data = again ? try await model.agentsReads.refresh() : try await model.agentsReads.open()
            room = try JSONDecoder().decode(AgentsRoom.self, from: data)
            loadFailed = nil
        } catch {
            loadFailed = ErrorText.say(error, String(localized: "Não deu para carregar os agents."), context: "agents")
        }
    }

    /// An action of the pane; `failure`: its "Não deu para <ação>.", shown at the pane's foot when it did not go.
    private func run(_ failure: String, _ action: () async throws -> Void) async {
        error = nil
        do {
            if !HomeModel.usesSampleData { try await action() }
            await load(again: true)
        } catch { self.error = ErrorText.say(error, failure, context: "agents.action") }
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
                if let pace { Text(pace.text).font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground) }
            }
        } else if let legacy, legacy.r > now {
            meter(label, legacy.p, legacy.r)
        }
    }

    private func meter(_ label: LocalizedStringKey, _ percent: Double, _ reset: Double?, _ fraction: Double? = nil) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.inter(.caption2)).frame(width: 80, alignment: .leading)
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
                .font(.inter(.caption2)).monospacedDigit().foregroundStyle(Theme.mutedForeground)
        }
    }
}

/// agents.where + agents.personas: Computador (a named agent on a machine
/// running the deco.chat app, and the onboarding's prompt line for any other
/// computer) or Nuvem (a sandbox). The web dropped "Numa sessão aberta" for the
/// prompt line (decocms/chat#1657): the same prompt twice.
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
                Text(card.machine.name).font(.inter(.subheadline).weight(.semibold))
                Spacer()
                if card.machine.online {
                    Text("online").font(.inter(.caption)).foregroundStyle(Theme.success)
                } else if let seen = card.machine.seen_at {
                    Text("visto \(Date(timeIntervalSince1970: seen / 1000), format: .relative(presentation: .named))")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                } else {
                    Text("offline").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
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
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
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
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(A11y.Agents.place)
                switch place {
                case "computer":
                    // agents.add-wizard: step 1, one card per computer with its agents; step 2, the name.
                    if let picked {
                        Section {
                            LabeledContent("Agent", value: "\(Self.kindName(picked.kind)) · \(picked.machine.name)")
                            Button("Trocar") { self.picked = nil }.font(.inter(.footnote))
                            TextField("Nome", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .accessibilityIdentifier(A11y.Agents.name)
                        } header: { Text("Passo 2 de 2") } footer: {
                            Text("Ele entra nesta sala ligado e responde por @\(name.isEmpty ? "nome" : name).")
                        }
                    } else {
                        Section {
                            ForEach(cards, id: \.machine.id) { card in machineCard(card) }
                            if cards.isEmpty {
                                Text("Nenhum computador com o app deco.chat ainda.")
                                    .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                            }
                        } header: { Text("Passo 1 de 2") } footer: { Text("Com o computador ligado e o app do deco.chat aberto.") }
                        // The onboarding's prompt line (web AgentAddWizard, decocms/chat#1657): the AI installs and
                        // connects everything, no terminal.
                        Section {
                            PromptLine(prompt: AgentsPane.prompt(api: api, me: model.me, room: model.book.id), copyID: A11y.Agents.copyPrompt)
                        } footer: { Text("Outro computador? Cole o prompt na IA dele.") }
                    }
                case "cloud":
                    Section { TextField("Nome da máquina", text: $name) } footer: {
                        Text("24h · cerca de US$0,13/h na sua conta do freestyle.sh.")
                    }
                default:
                    EmptyView()
                }
                if let error { Text(verbatim: error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Adicionar agent").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { done() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(place == "computer" ? "Adicionar" : "Criar") { Task { await create() } }
                        .disabled(place == "computer" && picked == nil)
                        .accessibilityIdentifier(A11y.Agents.create)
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
        } catch { self.error = ErrorText.say(error, String(localized: "Não deu para adicionar o agent."), context: "agents.add") }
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
                    if text.contains("\"error\"") { status = String(localized: "falhou") }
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
