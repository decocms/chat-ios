import SwiftUI

/// The Inbox (decocms/chat #1238, #1254, #1267, #1270, #1274): your own room, where you and your agents go through what
/// waits for you, with chat, threads and the doc "Hoje". Nobody else is ever in it, so it has no Pessoas/Equipe.
enum SmartInbox {
    /// decocms/chat shared/dm.ts isSmartInboxId.
    static func isID(_ id: String) -> Bool { id.wholeMatch(of: /si[0-9a-f]{20}/) != nil }

    /// The UI tests' Inbox (sample data).
    static let sampleID = "si0123456789abcdef0123"

    /// chat's notice written in your Inbox (decocms/chat shared/dm.ts CHAT_NOTICE_PREFIX, #1379, #1460).
    static let noticePrefix = "chat-notice-"

    /// web shared/dm.ts isChatNotice: chat's official notice ("Aviso oficial").
    static func isNotice(author: String, clientID: String?) -> Bool {
        author == OfficialChat.author && (clientID?.hasPrefix(noticePrefix) ?? false)
    }

    /// The mark next to the time of chat's lines in the Inbox, the conversation "chat" (web Message.svelte chatMark,
    /// mock chat-inbox-v3): chat's notice is an "Aviso oficial"; chat's other lines there (the summary of the day) are
    /// yours alone, "só você vê". None outside the Inbox, on a person's or an agent's line, or on a call note.
    enum Mark: Equatable { case notice, mine }

    static func mark(roomID: String, author: String, clientID: String?, tag: String?) -> Mark? {
        guard isID(roomID), author == OfficialChat.author, tag != "call" else { return nil }
        return isNotice(author: author, clientID: clientID) ? .notice : .mine
    }

    /// The composer's place in the Inbox (web smart-inbox/agents.ts smartComposer, SmartComposer.svelte): not read
    /// yet; no agent of yours on here ("Ligue seu agent" in the input's place); or on, by the name the composer says
    /// ("Fale com @<name>…"), the one listening first.
    enum Composer: Equatable { case unknown, off, on(String) }

    static func composer(_ agents: InboxAgents?) -> Composer {
        guard let agents else { return .unknown }
        let on = (agents.mine ?? []).filter(\.on)
        guard let first = on.first(where: \.listening) ?? on.first else { return .off }
        return .on(first.name)
    }
}

// MARK: Seus agents: the data

/// `/api/books/<inbox>/agents`, the part "Seus agents" reads (decocms/chat shared/schemas.ts AgentsResult).
struct InboxAgents: Decodable, Equatable {
    /// The plan usage of the account an agent runs with on its machine (5 hours, week), as its runner reported it.
    struct Usage: Decodable, Equatable {
        /// `pct` = % used, `resets_at` = when it resets (epoch s).
        struct Window: Decodable, Equatable { let pct: Double; let resets_at: Double }
        var five_hour: Window? = nil
        var seven_day: Window? = nil
        var at: Double? = nil
        var plan: String? = nil
        /// The account it belongs to: email, and plan and org when known (an agent card's "email · plano").
        struct Account: Decodable, Equatable { let email: String; var plan: String? = nil; var org: String? = nil }
        var account: Account? = nil

        func forecast(_ window: Window, weekly: Bool, now: Double) -> (fraction: Double, text: String)? {
            guard let at else { return nil }
            let sample = at / 1000
            let length = weekly ? 604800.0 : 18000.0
            let elapsed = sample - (window.resets_at - length)
            let pct = max(0, window.pct)
            guard abs(now - sample) <= 3600, window.resets_at > now, pct < 100,
                  elapsed >= (weekly ? 86400 : 3600), elapsed < length,
                  ![five_hour, seven_day].compactMap({ $0 }).contains(where: { $0.resets_at > 0 && $0.resets_at <= sample })
            else { return nil }
            let fraction = elapsed / length
            let end = pct / fraction
            if end > 105 {
                let out = window.resets_at - length + elapsed * 100 / pct
                guard out > now else { return nil }
                let step = weekly ? 3600.0 : 600.0
                let near = (out / step).rounded() * step
                let date = Date(timeIntervalSince1970: near > now ? near : near + step)
                let time = weekly ? date.formatted(.dateTime.weekday().hour().minute()) : date.formatted(date: .omitted, time: .shortened)
                return (fraction, String(localized: "No ritmo atual, acaba em \(time)"))
            }
            if end >= 95 { return (fraction, String(localized: "No ritmo")) }
            let step = fraction < 0.5 ? 5.0 : 1.0
            let left = Int(((100 - end) / step).rounded() * step)
            return (fraction, String(localized: "No ritmo atual, sobra cerca de \(left)%"))
        }
    }

    /// One of your agents in this room (RoomAgentRow).
    struct Agent: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        let kind: String
        var machine: String? = nil
        var machine_name: String? = nil
        let online: Bool
        var on: Bool
        let listening: Bool
        var working: Bool? = nil
        var usage: Usage? = nil
    }

    var mine: [Agent]? = nil
    var machines: [AgentsRoom.Machine]? = nil

    /// "Ligar como @nome" (web smart-inbox/agents.ts ligarOptions): an agent installed on a computer of yours that is
    /// online and is not in this room yet, by the name its kind takes here (claude, claude-2, …).
    struct Ligar: Equatable, Identifiable {
        let machine: AgentsRoom.Machine
        let kind: String
        let name: String
        var id: String { "\(machine.id):\(kind)" }
    }

    var ligar: [Ligar] {
        let mine = mine ?? []
        var taken = Set(mine.map(\.name))
        var out: [Ligar] = []
        for machine in machines ?? [] where machine.kind != "sandbox" && machine.online {
            // An older CLI says nothing of its kinds: Claude only.
            let kinds = machine.kinds ?? ["claude": ""]
            for kind in ["claude", "codex"] where kinds[kind] != nil {
                if mine.contains(where: { $0.kind == kind && $0.machine == machine.id }) { continue }
                let name = Self.freeName(kind, taken: taken)
                taken.insert(name)
                out.append(Ligar(machine: machine, kind: kind, name: name))
            }
        }
        return out
    }

    static func freeName(_ kind: String, taken: Set<String>) -> String {
        if !taken.contains(kind) { return kind }
        return (2 ... 99).map { "\(kind)-\($0)" }.first { !taken.contains($0) } ?? kind
    }

    /// "Uso e ritmo": one line per account (machine and kind); two agents of one client on one computer share it.
    struct UsageLine: Equatable, Identifiable {
        let id: String
        let name: String
        let kind: String
        let pace: UsagePace?
    }

    func usageLines(now: Date = Date()) -> [UsageLine] {
        var seen = Set<String>()
        return (mine ?? []).compactMap { agent in
            let key = "\(agent.machine ?? ""):\(agent.kind)"
            guard seen.insert(key).inserted else { return nil }
            return UsageLine(id: key, name: agent.name, kind: agent.kind, pace: UsagePace(agent.usage, now: now))
        }
    }
}

/// The pace of a plan's week (decocms/chat shared/usagePace.ts): how much of the week is used, what the same pace each
/// day would have used by now ("esperado hoje"), and what is left at the week's end if the pace stays.
struct UsagePace: Equatable {
    struct Five: Equatable { let pct: Double; let resetsAt: Date? }

    /// % of the week used.
    let week: Double
    /// % of the week passed. nil: the reset is unknown.
    let expected: Int?
    /// % left at the week's end at this pace (0 when it runs out first). nil: too early, or the reset is unknown.
    let left: Int?
    /// When it runs out at this pace, when that comes before the reset.
    let outAt: Date?
    let resetsAt: Date?
    let fiveHour: Five?

    static let weekSeconds: Double = 7 * 24 * 3600
    /// Before this part of the week has passed, a projection says too little (1% in the first hour reads as 168%).
    static let early = 0.03

    /// nil: no reading of the week, or its week already reset ("sem dado").
    init?(_ usage: InboxAgents.Usage?, now: Date = Date()) {
        guard let w = usage?.seven_day else { return nil }
        let resetAt = w.resets_at > 0 ? Date(timeIntervalSince1970: w.resets_at) : nil
        if let resetAt, resetAt < now { return nil }
        week = w.pct
        resetsAt = resetAt
        if let five = usage?.five_hour {
            let at = five.resets_at > 0 ? Date(timeIntervalSince1970: five.resets_at) : nil
            fiveHour = at.map { $0 < now } == true ? nil : Five(pct: five.pct, resetsAt: at)
        } else {
            fiveHour = nil
        }
        guard let reset = resetAt else { expected = nil; left = nil; outAt = nil; return }
        let passed = min(1, max(0, 1 - reset.timeIntervalSince(now) / Self.weekSeconds))
        expected = Int((passed * 100).rounded())
        guard passed >= Self.early else { left = nil; outAt = nil; return }
        let projected = w.pct / passed
        left = max(0, Int((100 - projected).rounded()))
        // At this pace (pct per second since the week began), 100% comes at:
        let start = reset.addingTimeInterval(-Self.weekSeconds)
        outAt = projected > 100 && w.pct > 0
            ? start.addingTimeInterval(100 / w.pct * now.timeIntervalSince(start)) : nil
    }

    /// "no ritmo, sobra X%" (ok), "acaba antes" (tight), or nothing to say yet (early).
    enum Tone { case ok, tight, early }
    var tone: Tone { left == nil ? .early : outAt != nil ? .tight : .ok }
}

// MARK: Seus agents: the sheet

/// "Seus agents" of the Inbox (web SmartAgents.svelte): Agents, your agents in this room with each one's logo and its
/// switch here, and "Ligar como @nome" for an agent of a computer of yours that never joined; Uso e ritmo, each plan's
/// week with the mark of what the same pace would have used by now. The pace is a quiet line; only "acaba" is red.
struct InboxAgentsSheet: View {
    enum Tab: String, Hashable { case agents, usage }

    let api: ChatAPI
    let roomID: String
    /// The open Inbox's one agents read (RoomModel.agentsReads, web agents/room.ts: the room's store, no read of its
    /// own); nil when it opens from the home, with no room open: then it reads GET /api/books/:id/agents itself.
    let room: RoomModel?
    @State private var tab: Tab
    @State private var data: InboxAgents?
    @State private var error: String?
    /// C01: the agents did not load (with "Tentar de novo"); `error` is an action of the sheet that did not go.
    @State private var loadFailed: String?
    @State private var busy: String?
    @Environment(\.dismiss) private var dismiss

    init(api: ChatAPI, roomID: String, room: RoomModel? = nil, tab: Tab = .agents) {
        self.api = api
        self.roomID = roomID
        self.room = room
        _tab = State(initialValue: tab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Seus agents", selection: $tab) {
                    Text("Agents").tag(Tab.agents)
                    Text("Uso e ritmo").tag(Tab.usage)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .accessibilityIdentifier(A11y.InboxAgents.tabs)
                List {
                    switch tab {
                    case .agents: agents
                    case .usage: usage
                    }
                    if let loadFailed {
                        FailureLine(text: loadFailed) { Task { await load(again: true) } }
                    } else if let error {
                        FailureLine(text: error)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .overlay { if data == nil, loadFailed == nil { Spinner() } }
            }
            .background(Theme.background)
            .navigationTitle("Seus agents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }.accessibilityIdentifier(A11y.InboxAgents.close)
                }
            }
        }
        .task { await load() }
        .refreshable { await load(again: true) }
        // A read the room got meanwhile (the /ws-me `agents` notice).
        .onChange(of: room?.inboxAgents) { _, read in if let read, !HomeModel.usesSampleData { data = read } }
    }

    // MARK: Agents

    @ViewBuilder private var agents: some View {
        let mine = data?.mine ?? []
        Section {
            ForEach(mine) { agent in
                HStack(spacing: 12) {
                    AgentTile(via: agent.kind, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "@\(agent.name)").font(.inter(.body).weight(.medium)).lineLimit(1)
                        Text(subtitle(agent)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    Toggle(isOn: Binding(get: { agent.on }, set: { on in Task { await switchAgent(agent, on: on) } })) {
                        Text("\(agent.name) nesta sala")
                    }
                    .labelsHidden()
                    .disabled(busy == agent.id)
                    .accessibilityIdentifier(A11y.InboxAgents.toggle(agent.id))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.InboxAgents.agent(agent.id))
            }
            if data != nil, mine.isEmpty {
                Text("Nenhum agent seu nesta sala ainda.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            }
        } header: {
            Text("Agents")
        } footer: {
            Text("Desligado nesta sala não gasta plano.")
        }
        if let data {
            let ligar = data.ligar
            Section {
                ForEach(ligar) { option in
                    Button { Task { await add(option) } } label: {
                        HStack(spacing: 12) {
                            AgentTile(via: option.kind, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ligar como @\(option.name)").font(.inter(.body).weight(.medium))
                                Text(verbatim: "\(AddAgentSheet.kindName(option.kind)) · \(option.machine.name)")
                                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                            }
                            Spacer(minLength: 8)
                            if busy == option.id { Spinner() }
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .disabled(busy != nil)
                    .accessibilityIdentifier(A11y.InboxAgents.ligar(option.name))
                }
                if ligar.isEmpty {
                    Text("Nenhum computador seu com o app do deco.chat aberto. Abra o app no computador para ligar um agent.")
                        .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
            } header: {
                Text("Ligar agent")
            } footer: {
                Text("Ele entra com o nome que já tem nesta máquina.")
            }
        }
    }

    private func subtitle(_ agent: InboxAgents.Agent) -> String {
        let client = AddAgentSheet.kindName(agent.kind)
        let place = agent.machine_name.map { "\(client) · \($0)" } ?? client
        let state: String
        if !agent.on { state = String(localized: "desligado nesta sala · não gasta plano") }
        else if agent.working == true { state = String(localized: "ocupado") }
        else if agent.listening || agent.online { state = String(localized: "livre") }
        else { state = String(localized: "offline") }
        return "\(place) · \(state)"
    }

    // MARK: Uso e ritmo

    @ViewBuilder private var usage: some View {
        let lines = data?.usageLines() ?? []
        Section {
            ForEach(lines) { line in UsageRow(line: line) }
            if data != nil, lines.isEmpty {
                Text("Nenhum agent seu com leitura de plano ainda.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            }
        } header: {
            Text("Uso da semana")
        }
    }

    // MARK: Loading and switches

    /// `again`: after your own agent actions or a pull, a new read (for the whole room when it is open, web agents/room.ts
    /// `refresh(true)`); else the room's read of this open.
    private func load(again: Bool = false) async {
        if HomeModel.usesSampleData {
            data = data ?? .sample
            return
        }
        do {
            if let reads = room?.agentsReads {
                let body = again ? try await reads.refresh() : try await reads.open()
                data = try JSONDecoder().decode(InboxAgents.self, from: body)
            } else {
                data = try await api.inboxAgents(roomID)
            }
            loadFailed = nil
        } catch {
            loadFailed = ErrorText.say(error, String(localized: "Não deu para carregar os agents."), context: "inbox.agents")
        }
    }

    private func switchAgent(_ agent: InboxAgents.Agent, on: Bool) async {
        busy = agent.id
        defer { busy = nil }
        // At once on the screen; the server's answer comes back with the reload.
        if let index = data?.mine?.firstIndex(where: { $0.id == agent.id }) { data?.mine?[index].on = on }
        guard !HomeModel.usesSampleData else { return }
        error = nil
        do {
            try await api.setDelivery(roomID, on: on, agent: agent.id)
            await load(again: true)
        } catch {
            self.error = ErrorText.say(error, on ? String(localized: "Não deu para ligar o agent.")
                                       : String(localized: "Não deu para desligar o agent."), context: "inbox.delivery")
            await load(again: true)
        }
    }

    private func add(_ option: InboxAgents.Ligar) async {
        busy = option.id
        defer { busy = nil }
        if HomeModel.usesSampleData {
            data?.mine = (data?.mine ?? []) + [InboxAgents.Agent(id: "a_\(option.name)", name: option.name, kind: option.kind,
                                                                  machine: option.machine.id, machine_name: option.machine.name,
                                                                  online: true, on: true, listening: false)]
            return
        }
        do {
            try await api.addRoomAgent(roomID, machine: option.machine.id, kind: option.kind, name: option.name)
            error = nil
            await load(again: true)
        } catch { self.error = ErrorText.say(error, String(localized: "Não deu para ligar o agent."), context: "inbox.add") }
    }
}

/// One account's week in "Uso e ritmo": its logo, client and @name, "N% da semana", the bar with the mark of what the
/// same pace would have used by now, and the pace in a quiet line (red only when the week runs out first).
private struct UsageRow: View {
    let line: InboxAgents.UsageLine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AgentTile(via: line.kind, size: 24)
                Text(verbatim: AddAgentSheet.kindName(line.kind)).font(.inter(.subheadline).weight(.medium))
                Text(verbatim: "@\(line.name)").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                Spacer(minLength: 4)
                if let pace = line.pace {
                    Text("\(Int(pace.week.rounded()))% da semana").font(.inter(.subheadline)).monospacedDigit()
                } else {
                    Text("sem dado").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                }
            }
            if let pace = line.pace {
                PaceMeter(value: pace.week, expected: pace.expected)
                if pace.expected != nil || pace.resetsAt != nil {
                    HStack(spacing: 4) {
                        if let expected = pace.expected { Text("Esperado hoje: \(expected)%.") }
                        if let reset = pace.resetsAt {
                            Text("Renova \(reset.formatted(.dateTime.weekday(.wide).hour().minute())).")
                        }
                    }
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                paceText(pace)
                    .font(.inter(.caption).weight(pace.tone == .tight ? .medium : .regular)).monospacedDigit()
                    .foregroundStyle(pace.tone == .tight ? Theme.destructive : Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.InboxAgents.pace(line.id))
                if let five = pace.fiveHour {
                    Text("Janela de 5h: \(Int(five.pct.rounded()))% usado").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.InboxAgents.usage(line.id))
    }

    private func paceText(_ pace: UsagePace) -> Text {
        switch pace.tone {
        case .early: Text("cedo pra saber o ritmo")
        case .tight: Text("no ritmo atual, acaba \(pace.outAt?.formatted(.dateTime.weekday(.wide)) ?? "")")
        case .ok: Text("no ritmo atual, sobra \(pace.left ?? 0)%")
        }
    }
}

/// The week's bar (web PaceMeter.svelte): a grey track, a dark fill, and the "esperado hoje" mark taller than the track.
struct PaceMeter: View {
    let value: Double
    let expected: Int?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.foreground.opacity(0.1)).frame(height: 6)
                Capsule().fill(Theme.primary).frame(width: width * min(max(value, 0), 100) / 100, height: 6)
                if let expected {
                    RoundedRectangle(cornerRadius: 1).fill(Theme.warning).frame(width: 2, height: 12)
                        .offset(x: max(0, width * CGFloat(min(max(expected, 0), 100)) / 100 - 1))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel(Text("\(Int(value.rounded()))% da semana"))
    }
}

extension InboxAgents {
    /// The UI tests' agents: Claude on the pace, Codex running out on Thursday, one never connected on the Mac mini.
    static var sample: InboxAgents {
        let now = Date().timeIntervalSince1970
        return InboxAgents(
            mine: [
                Agent(id: "a_claude", name: "claude", kind: "claude", machine: "m1", machine_name: "MacBook do Gui",
                      online: true, on: true, listening: true,
                      usage: Usage(five_hour: Usage.Window(pct: 12, resets_at: now + 3 * 3600),
                                   seven_day: Usage.Window(pct: 30, resets_at: now + 3.5 * 86400))),
                Agent(id: "a_codex", name: "codex", kind: "codex", machine: "m1", machine_name: "MacBook do Gui",
                      online: true, on: false, listening: false,
                      usage: Usage(seven_day: Usage.Window(pct: 62, resets_at: now + 3.5 * 86400))),
            ],
            machines: [
                .init(id: "m1", name: "MacBook do Gui", kind: "herdr-app", online: true, on: true,
                      kinds: ["claude": "2.1.4", "codex": "0.9.1"]),
                .init(id: "m2", name: "Mac mini", kind: "herdr", online: true, on: false, kinds: ["claude": "2.1.4"]),
            ])
    }
}
