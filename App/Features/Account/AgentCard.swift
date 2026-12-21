import SwiftUI

/// What the room already knows about one agent (its roster, presence and acks): the live half of its card. No request
/// of its own; nil when the room does not say it. Web profile/agentLive.ts.
struct AgentLive: Equatable {
    struct Doing: Equatable {
        let note: String?
        let msgID: Int
        let thread: String
    }

    /// Its kind (claude, codex…) or the model it reported: picks its mark.
    var kind: String?
    /// The model its process reports; nil = no process here.
    var model: String?
    var sandbox: Bool
    /// Its switch here; nil = not said (another person's agent: on while it runs).
    var on: Bool?
    var listening: Bool
    var working: Bool
    var context: FullAgent.Context?
    /// Its machine's name (only your own agents say it).
    var machine: String?
    var seenAt: Double?
    /// Its last "doing" ack, still fresh: what it works on, and where.
    var task: Doing?
    /// Its `a_` id when it is yours (the switch's target).
    var id: String?
    /// Its client's plan usage on its machine; only your own agents say it.
    var usage: InboxAgents.Usage?

    /// A "doing" ack older than this is not current work.
    static let doingMS: Double = 20 * 60_000

    static func of(_ presence: AgentsRoom?, acks: [Ack], thread: (Int) -> String?, me: String?, now: Double,
                   owner: String, name: String) -> AgentLive? {
        guard let presence else { return nil }
        let row = presence.callable?.first { $0.email == owner && $0.name == name }
        let process = presence.agents.first { agent in row?.process != nil && agent.id == row?.process }
            ?? presence.agents.first { $0.email == owner && $0.name == name }
        let mine = owner == me ? presence.mine?.first { $0.id == row?.id || $0.name == name } : nil
        if row == nil, process == nil, mine == nil { return nil }
        let machineID = row?.machine ?? mine?.machine ?? process?.machine
        let ack = acks.filter { $0.email == owner && $0.name == name }.max { $0.ts < $1.ts }
        let task = ack.flatMap { ack -> Doing? in
            guard ack.status == "doing", now - ack.ts < doingMS else { return nil }
            return Doing(note: ack.note, msgID: ack.msg_id, thread: thread(ack.msg_id) ?? "main")
        }
        return AgentLive(
            kind: row?.kind ?? mine?.kind ?? process?.who,
            model: process?.who,
            sandbox: row?.source == "sandbox",
            on: row?.on ?? mine?.on ?? (process != nil ? true : nil),
            listening: row?.listening ?? mine?.listening ?? process?.listening ?? false,
            working: mine?.working == true || task != nil,
            context: row?.context ?? process?.context,
            machine: mine?.machine_name ?? presence.machines?.first { $0.id == machineID }?.name,
            seenAt: process?.seen_at,
            task: task,
            id: mine?.id ?? (owner == me && row?.source == "agent" ? row?.id : nil),
            usage: mine?.usage
        )
    }
}

/// What a bot's card says about it: its creator's display name (never an email) and when. Web profile/botInfo.ts.
struct BotInfo: Equatable {
    let by: String?
    let at: Double

    /// The card's line for one bot of the room's list (GET /api/books/:id/bots), by its id; nil when it is not there.
    static func of(_ bots: [RoomBots.Bot], id: String) -> BotInfo? {
        bots.first { $0.id == id }.map { BotInfo(by: $0.created_by_name, at: $0.created_at) }
    }
}

/// GET /api/books/:id/bots: the part a bot's card reads (shared/schemas.ts BotsResult).
struct RoomBots: Decodable {
    struct Bot: Decodable, Equatable {
        let id: String
        var created_by_name: String? = nil
        let created_at: Double
        /// Pessoas' Bots section (web BotsSection.svelte): its name and picture (on our origin).
        var name: String? = nil
        var avatar_url: String? = nil
    }

    let bots: [Bot]
}

/// Whose card a tap opened: an agent (its person and @name here) or a channel bot or webhook (its synthetic owner).
struct AgentCardTarget: Identifiable, Equatable {
    let owner: String
    let name: String
    var kind: String?
    /// `@<handle>-<agent>` when the server said it (/a/:id).
    var full: String?
    /// A bot's own picture (its messages' face).
    var picture: String?
    var id: String { "\(owner)/\(name)" }

    /// A bot (a channel bot, a webhook) has no person (web chat/model.ts isBotOwner).
    var isBot: Bool { botID != nil || owner.hasSuffix("@webhook.invalid") }
    /// A channel bot's id (shared/channelBot.ts channelBotId): its card manages it.
    var botID: String? {
        owner.wholeMatch(of: /bot-([0-9a-f]{16})@channel\.invalid/).map { String($0.1) }
    }

    /// The face and @name of a message's author, when it is an agent or a bot.
    init?(_ message: Message, room: String) {
        guard message.isAgent || message.isBot, message.author != OfficialChat.author else { return nil }
        owner = message.author
        name = message.agentName ?? message.via ?? "agent"
        kind = message.via
        picture = message.isBot ? message.botPicturePath(room: room) : nil
    }

    init(owner: String, name: String, kind: String? = nil, full: String? = nil, picture: String? = nil) {
        self.owner = owner
        self.name = name
        self.kind = kind
        self.full = full
        self.picture = picture
    }
}

/// An agent's own card (profile.agent-card, profile.bot-card; web profile/AgentCard.svelte + CardPopover.svelte): its
/// face, its @full name, its account (email · plan), model and machine chips, how it is here (on/off, working, its
/// current task, plan usage, context, last seen: what the room already knows, `live`) and its person, whose card
/// "de @dono" opens. No "Mandar mensagem": you talk to an agent in a room. A bot has its picture, the BOT tag, "Criado
/// por" and "Criado em", and "Gerenciar".
struct AgentCard: View {
    let api: ChatAPI
    let target: AgentCardTarget
    var live: AgentLive?
    var botInfo: (() async -> BotInfo?)?
    var large = false
    var onOpen: ((Int, String) -> Void)?
    var onToggle: ((Bool) -> Void)?
    var onOwner: ((String) -> Void)?
    var onManage: ((String) -> Void)?

    @State private var person: Profile?
    @State private var info: BotInfo?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if loaded || target.isBot { card } else { skeleton }
                if let bot = target.botID, let onManage {
                    Button { onManage(bot) } label: { Text("Gerenciar").frame(maxWidth: .infinity) }
                        .buttonStyle(.deco)
                        .accessibilityIdentifier(A11y.Profile.manageBot)
                }
            }
            .padding(20)
        }
        .presentationDetents(large ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier(A11y.Profile.agentCard)
        .task {
            if target.isBot {
                info = await botInfo?()
            } else {
                if HomeModel.usesSampleData {
                    person = nil
                } else {
                    person = try? await api.profile(target.owner)
                }
            }
            loaded = true
        }
    }

    private var handle: String {
        MentionRank.fold(person?.handle ?? String(target.owner.split(separator: "@").first ?? ""))
    }

    private var fullName: String {
        target.isBot ? target.name : (target.full ?? MentionRank.fold("\(handle)-\(target.name)"))
    }

    private var via: String? { live?.kind ?? target.kind ?? target.name }

    /// "Claude Opus 4.5" from "claude-opus-4-5-20251101" (web chat/model.ts prettyModel).
    static func prettyModel(_ value: String) -> String {
        guard let match = value.wholeMatch(of: /(?i)claude-(opus|sonnet|haiku|fable)-(\d+)-(\d+)(?:-\d{8})?/) else { return value }
        let family = String(match.1)
        return "Claude \(family.prefix(1).uppercased())\(family.dropFirst()) \(match.2).\(match.3)"
    }

    private var skeleton: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 16).fill(Theme.muted).frame(width: 64, height: 64)
            RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 128, height: 20)
            RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 96, height: 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var card: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                if target.isBot {
                    HookFace(path: target.picture, size: large ? 80 : 64)
                } else {
                    AgentTile(via: via, size: large ? 80 : 64)
                }
                Text(verbatim: "@\(fullName)")
                    .font(large ? .title3.weight(.semibold) : .headline)
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.top, 6)
                    .accessibilityIdentifier(A11y.Profile.agentFull)
                if target.isBot {
                    botLines
                }
                if let account = live?.usage?.account {
                    let plan = account.plan ?? live?.usage?.plan
                    HStack(spacing: 4) {
                        Text(verbatim: account.email).lineLimit(1).truncationMode(.middle)
                        if let plan, !plan.isEmpty { Text(verbatim: "· \(plan.prefix(1).uppercased())\(plan.dropFirst())") }
                    }
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Profile.agentAccount)
                }
                if live?.model != nil || live?.machine != nil {
                    HStack(spacing: 4) {
                        if let model = live?.model { chip(Self.prettyModel(model)) }
                        if let machine = live?.machine { chip(machine) }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)
            if let live { liveLines(live) }
            if !target.isBot { ownerLine }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.muted.opacity(0.5)))
    }

    @ViewBuilder private var botLines: some View {
        Text("Bot instalado nesta sala").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
        if let info {
            VStack(alignment: .leading, spacing: 6) {
                if let by = info.by {
                    Text("Criado por \(by)").font(.inter(.caption)).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                        .accessibilityIdentifier(A11y.Profile.botCreatedBy)
                }
                Text("Criado em \(Date(timeIntervalSince1970: info.at / 1000).formatted(date: .abbreviated, time: .omitted))")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Profile.botCreatedAt)
            }
            .padding(.top, 8)
        }
    }

    private func chip(_ text: String) -> some View {
        Text(verbatim: text).font(.inter(.caption2)).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(Theme.muted))
    }

    @ViewBuilder private func liveLines(_ live: AgentLive) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(live.listening ? Theme.brandLime : Theme.mutedForeground).frame(width: 8, height: 8)
                Text(verbatim: "\(live.on == false ? String(localized: "desligado") : String(localized: "ligado")) · \(live.working ? String(localized: "trabalhando") : live.listening ? String(localized: "ouvindo") : String(localized: "parado"))")
                    .font(.inter(.caption)).lineLimit(1)
                Spacer(minLength: 0)
                if let onToggle, let on = live.on {
                    Toggle("Ligar ou desligar nesta sala", isOn: Binding(get: { on }, set: { onToggle($0) }))
                        .labelsHidden().controlSize(.mini)
                        .accessibilityIdentifier(A11y.Profile.agentSwitch)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
            .accessibilityIdentifier(A11y.Profile.agentState)
            if let task = live.task {
                Button { onOpen?(task.msgID, task.thread) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fazendo agora").font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground)
                        Text(verbatim: task.note?.isEmpty == false ? task.note! : "#\(task.msgID)")
                            .font(.inter(.caption)).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                }
                .buttonStyle(.plain)
                .disabled(onOpen == nil)
                .accessibilityIdentifier(A11y.Profile.agentTask)
            }
            AgentLimits(context: live.context, usage: live.usage)
            if let seen = live.seenAt {
                Text("visto \(RoomRow.ago(seen))").font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground)
            }
        }
    }

    private var ownerLine: some View {
        Button { onOwner?(target.owner) } label: {
            HStack(spacing: 6) {
                Avatar(email: target.owner, name: person?.name ?? handle, size: 20)
                Text("de @\(handle)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
        .buttonStyle(.plain)
        .disabled(onOwner == nil)
        .accessibilityIdentifier(A11y.Profile.agentOwner)
    }
}
