import SwiftUI
import UIKit

/// The welcome conversation (onboarding.welcome-chat; web welcome/WelcomeChat.svelte + ConnectCard.svelte): the
/// guide's script in the chat's shape, a new person's first run. @chat's lines come one after another, as typed; your
/// answers are yours, on the right; a card sits where there is something to do. It ends in the room you make or pick.
/// A phone draws the conversation alone (web `phone`), so nothing is revealed around it.
struct WelcomeChatView: View {
    let model: HomeModel
    let session: WelcomeSession
    /// Open a room (its id): the welcome turns into it.
    let opened: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shown = 1
    @State private var open: [CompanyRooms.Room]?
    @State private var query = ""
    @State private var joined: Set<String> = []
    @State private var joining: String?
    @State private var idea = ""
    @State private var making = Making.idle
    @State private var going: String?
    @State private var copied = false
    @State private var helpOpen = false

    enum Making { case idle, busy, failed }

    private func say(_ key: String, _ vars: [String: String] = [:]) -> String { WelcomeCopy.say(key, vars) }

    private var me: Me? { model.me }
    private var first: String {
        String((me?.name?.isEmpty == false ? me!.name! : me?.email ?? "").split(separator: " ").first ?? "")
    }
    private var progress: WelcomeProgress { session.progress }
    private var live: WelcomeLive { session.live }
    /// The AI you said you use (Claude, ChatGPT) in what the guide says; the tool it opens on a computer's card.
    private var client: String { progress.pick?.aiName ?? "" }
    private var tool: String { progress.pick?.agentName ?? "" }

    private var rooms: [Book] { WelcomeModel.roomCards(me?.books ?? []) }
    // What the guide says about your rooms follows what is there; a room you join or make here does not count.
    private var facts: WelcomeFacts {
        WelcomeFacts(rooms: rooms.filter { !joined.contains($0.id) && $0.id != progress.created?.id && $0.id != progress.landed?.id }.count,
                     org: open?.count)
    }
    private var lines: [WelcomeLine] { WelcomeModel.script(progress, live: live, skipLabel: say("skip"), facts: facts) }
    private var visible: [WelcomeLine] { Array(lines.prefix(shown)) }
    /// The rooms to pick at the last step: yours, and the company's you joined here.
    private var picks: [WelcomeRoom] {
        rooms.map { WelcomeRoom(id: $0.id, title: $0.title) }
            + (open ?? []).filter { joined.contains($0.id) && !rooms.map(\.id).contains($0.id) }.map { WelcomeRoom(id: $0.id, title: $0.title) }
    }

    private var prompt: String {
        WelcomePrompt.text(progress.pick ?? .claude, origin: model.api.origin.absoluteString.trimmingCharacters(in: ["/"]),
                           name: me?.name ?? "", email: me?.email ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(visible.enumerated()), id: \.offset) { index, item in
                            line(item).id(index).transition(.opacity)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: visible.count) { _, count in
                    withAnimation(reduced ? nil : .default) { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }
        }
        .background(Theme.background)
        .accessibilityIdentifier(A11y.Onboarding.welcome)
        // A conversation you come back to shows at once; a first run types its lines.
        .onAppear { if progress.pick != nil || progress.skipped { shown = lines.count } }
        .task(id: "\(shown)/\(lines.count)") { await typeNext() }
        .task(id: progress.pick) { await session.watch() }
        .task { await loadOrg() }
        .task(id: progress.landed?.id) { await leave() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            OfficialChatFace(size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: say("row")).font(.inter(.headline))
                Text(verbatim: say("guideNote")).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .overlay(alignment: .bottom) { Separator() }
    }

    // MARK: The pace

    private func typeNext() async {
        if shown > lines.count { shown = lines.count; return }
        guard shown < lines.count else { return }
        let delay = WelcomeModel.lineDelay(lines[shown], before: text(of: lines[shown - 1]), reduced: reduced)
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000))
        guard !Task.isCancelled else { return }
        withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { shown += 1 }
    }

    /// After the guide's last line: 600 ms to read it, then the room.
    private func leave() async {
        guard let room = progress.landed else { return }
        while shown < lines.count, !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
        try? await Task.sleep(nanoseconds: reduced ? 0 : 850_000_000)
        guard !Task.isCancelled else { return }
        WelcomeLandings.shared.update(room.id) { $0.at = Date().timeIntervalSince1970 * 1000 }
        Onboarding.done = true
        opened(room.id)
        await model.load()
    }

    /// The words of a line, for the guide's reading pause.
    private func text(of item: WelcomeLine) -> String {
        switch item {
        case let .guide(key): say(key, ["name": first, "client": client, "agent": live.online ?? progress.pick?.rawValue ?? ""])
        case let .you(text): text
        case .machine: live.machine.map { say("found", ["client": tool, "machine": $0.name]) } ?? ""
        default: ""
        }
    }

    // MARK: Lines

    @ViewBuilder private func line(_ item: WelcomeLine) -> some View {
        switch item {
        case .guide:
            guideLine(text(of: item))
        case let .you(text):
            HStack {
                Spacer(minLength: 48)
                Text(verbatim: text).font(.inter(.body))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.primary.opacity(0.15)))
            }
        case .connect: indented { connectCard }
        case .prompt: indented { VStack(alignment: .leading, spacing: 12) { card { promptCard }; later } }
        case .machine: if live.machine != nil, progress.pick != nil { indented { VStack(alignment: .leading, spacing: 12) { card { machineCard }; later } } }
        case .rooms: indented { roomsList }
        case .org: indented { orgList }
        case .how: indented { howList }
        case .create: if progress.created == nil, progress.landed == nil { indented { createCard } }
        }
    }

    private func guideLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            OfficialChatFace(size: 28)
            Text(verbatim: text).font(.inter(.body)).foregroundStyle(Theme.foreground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func indented<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.leading, 36)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
    }

    // MARK: Cards

    /// "Qual IA você usa?" (web ConnectCard): one button per AI with the tool it opens under its name, then "Conectar
    /// depois".
    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(WelcomeAgent.allCases, id: \.self) { agent in
                let chosen = progress.pick == agent
                Button { session.pick(agent) } label: {
                    HStack(spacing: 12) {
                        AgentTile(via: agent.rawValue, size: 36).opacity(progress.pick != nil && !chosen ? 0.6 : 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: agent.aiName).font(.inter(.body).weight(.semibold))
                            Text(verbatim: say(agent == .claude ? "viaClaude" : "viaCodex")).font(.inter(.caption))
                                .foregroundStyle(Theme.mutedForeground)
                        }
                        Spacer()
                        Image(systemName: chosen ? "checkmark.circle.fill" : "arrow.right")
                    }
                    .padding(.horizontal, 12).frame(height: 60)
                    .background(RoundedRectangle(cornerRadius: 12).fill(chosen ? Theme.agentTile(agent.rawValue).opacity(0.25) : Theme.muted))
                }
                .buttonStyle(.plain)
                .disabled(live.online != nil)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier(A11y.Onboarding.agent(agent.rawValue))
            }
            // "Conectar depois" (Pamela, deco.chat thread 84a670d1): a secondary button of normal width under the AIs,
            // weaker than them; its words wrap, never cut.
            if progress.pick == nil, live.online == nil {
                laterButton { session.skip() }
                    .padding(.top, 4)
                    .accessibilityAddTraits(progress.skipped ? .isSelected : [])
                    .accessibilityIdentifier(A11y.Onboarding.skip)
            }
        }
    }

    /// "Conectar depois" from the first second of the wait (Pamela, deco.chat thread 84a670d1), under the prompt card
    /// and the one-tap Conectar card: the onboarding goes on and the AI you picked stays picked.
    @ViewBuilder private var later: some View {
        if live.online == nil, !progress.skipped {
            laterButton { session.skip() }.accessibilityIdentifier(A11y.Onboarding.later)
        }
    }

    /// web `<Button variant="secondary">` with "Conectar depois": its own width, the text wraps when it must.
    private func laterButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: say("skip")).lineLimit(nil).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.deco(.secondary))
    }

    /// The complete prompt for the AI you picked, with "Copiar prompt", and the wait for your agent (the mix).
    @ViewBuilder private var promptCard: some View {
        if live.online == nil {
            HStack(spacing: 8) {
                // One line with an ellipsis, inside the card's width: the long prompt never widens the screen or
                // scrolls sideways (decocms/chat#1671).
                Text(verbatim: prompt).font(.inter(.caption, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.background))
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = prompt
                    copied = true
                } label: {
                    Label(say(copied ? "copied" : "copyPrompt"), systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.deco).controlSize(.small)
                .layoutPriority(1)
                .accessibilityIdentifier(A11y.Onboarding.copyPrompt)
            }
        }
        waiting
    }

    /// Your agent's face and name, and under them the step you are on, in plain words (web waitingView "mix").
    private var waiting: some View {
        let step = WelcomeModel.waitingStep(copied: copied, live: live)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AgentTile(via: progress.pick?.rawValue, size: 36)
                    .saturation(step == .online ? 1 : 0).opacity(step == .online ? 1 : 0.5)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(step == .online ? Theme.success : Theme.mutedForeground.opacity(0.5))
                            .frame(width: 10, height: 10).overlay(Circle().stroke(Theme.muted, lineWidth: 2))
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: live.online.map { "@\($0)" } ?? client).font(.inter(.subheadline).weight(.medium))
                    HStack(spacing: 5) {
                        if step == .paste || step == .connecting { Spinner().controlSize(.mini) }
                        Text(verbatim: say(step == .online ? "agentOnline" : step == .connecting ? "mixConnecting"
                                : step == .paste ? "mixPaste" : "mixCopy", ["client": client]))
                        if step == .online { Image(systemName: "checkmark") }
                    }
                    .font(.inter(.caption)).foregroundStyle(step == .online ? Theme.success : Theme.mutedForeground)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.Onboarding.waiting)
                }
                Spacer()
                if step != .online, live.late {
                    Button(say("notShown")) { helpOpen.toggle() }.font(.inter(.caption))
                        .accessibilityIdentifier(A11y.Onboarding.notShown)
                }
            }
            if helpOpen, live.online == nil {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(["helpFolder", "helpLogin", "help", "helpDesktop"], id: \.self) { key in
                        Label { Text(verbatim: say(key, ["client": client])) } icon: { Image(systemName: "arrow.right") }
                            .font(.inter(.footnote))
                    }
                    Link(say("getApp"), destination: model.api.origin.appending(path: "download")).font(.inter(.footnote))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
            }
        }
    }

    /// "Achei o Claude Code no MacBook. Um toque e ele entra." with Conectar.
    @ViewBuilder private var machineCard: some View {
        HStack(spacing: 10) {
            AgentTile(via: progress.pick?.rawValue, size: 32)
            Text(verbatim: text(of: .machine)).font(.inter(.subheadline))
            Spacer(minLength: 4)
            Button(say(session.connecting == .busy ? "connecting" : "connect")) { Task { await session.connect() } }
                .buttonStyle(.deco).controlSize(.small)
                .disabled(session.connecting == .busy)
                .accessibilityIdentifier(A11y.Onboarding.connect)
        }
        if session.connecting == .failed { Text(verbatim: say("connectFailed")).font(.inter(.caption)).foregroundStyle(Theme.destructive) }
    }

    /// Your rooms, each with its last line: a look inside before you open it.
    private var roomsList: some View {
        VStack(spacing: 6) {
            ForEach(rooms) { room in
                Button { land(WelcomeRoom(id: room.id, title: room.title)) } label: {
                    HStack(spacing: 10) {
                        RoomIcon(book: room, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: room.title).font(.inter(.subheadline).weight(.medium)).lineLimit(1)
                            Text(verbatim: room.lastText.map { "\(room.lastByName.map { "\($0): " } ?? "")\($0)" } ?? say("peekNone"))
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "arrow.right").foregroundStyle(Theme.mutedForeground)
                    }
                    .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
                }
                .buttonStyle(.plain)
                .disabled(going != nil)
                .accessibilityIdentifier(A11y.Onboarding.room(room.id))
            }
        }
    }

    /// The rooms open to your company: Entrar, then Abrir; a search past six.
    private var orgList: some View {
        VStack(alignment: .leading, spacing: 6) {
            if (open?.count ?? 0) > WelcomeModel.orgSearchAt {
                TextField(say("orgSearch"), text: $query).decoInput()
                    .accessibilityIdentifier(A11y.Onboarding.orgSearch)
            }
            let shown = WelcomeModel.filterRooms(open ?? [], query: query)
            ForEach(shown) { room in
                let inside = joined.contains(room.id)
                HStack(spacing: 10) {
                    RoomIcon(book: Book(id: room.id, title: room.title, updatedAt: 0, icon: room.icon), size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: room.title).font(.inter(.subheadline).weight(.medium)).lineLimit(1)
                        Text(verbatim: room.people == 1 ? say("person") : say("people", ["count": "\(room.people)"]))
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button(say(inside ? "open" : "join")) {
                        if inside { land(WelcomeRoom(id: room.id, title: room.title)) } else { Task { await join(room.id) } }
                    }
                    .buttonStyle(.deco(.outline)).controlSize(.small)
                    .disabled(joining == room.id)
                    .accessibilityIdentifier(A11y.Onboarding.org(room.id))
                }
                .padding(8)
            }
            if shown.isEmpty { Text(verbatim: say("orgEmpty")).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground) }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.muted.opacity(0.5)))
    }

    private var howList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach([("bubble.left", "howThreads"), ("doc.text", "howDoc"), ("at", "howMention")], id: \.1) { icon, key in
                Label { Text(verbatim: say(key)) } icon: { Image(systemName: icon).foregroundStyle(Theme.mutedForeground) }
                    .font(.inter(.subheadline))
            }
        }
        .accessibilityIdentifier(A11y.Onboarding.how)
    }

    /// One line, what the room is about, with the name it will have; or one of your rooms, one tap.
    private var createCard: some View {
        let suggested = WelcomeModel.suggestTitle(idea)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    TextField(say("createPlaceholder"), text: $idea, axis: .vertical).lineLimit(1 ... 3)
                        .accessibilityIdentifier(A11y.Onboarding.idea)
                    if !suggested.isEmpty {
                        Text(verbatim: say("createName", ["title": suggested])).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                            .accessibilityIdentifier(A11y.Onboarding.suggested)
                    }
                }
                Button(say(making == .busy ? "creating" : "create")) { Task { await make() } }
                    .buttonStyle(.deco).controlSize(.small)
                    .disabled(idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || making == .busy)
                    .accessibilityIdentifier(A11y.Onboarding.create)
            }
            .padding(10).background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
            if making == .failed { Text(verbatim: say("failed")).font(.inter(.caption)).foregroundStyle(Theme.destructive) }
            if !picks.isEmpty {
                Text(verbatim: say("pickOne")).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(picks, id: \.id) { room in
                            Button(room.title) { land(room) }.buttonStyle(.deco(.outline)).controlSize(.small)
                                .disabled(going != nil || making == .busy)
                                .accessibilityIdentifier(A11y.Onboarding.pick(room.id))
                        }
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func loadOrg() async {
        if HomeModel.usesSampleData { open = CompanyRooms.sample.rooms; return }
        open = (try? await model.api.companyRooms().rooms) ?? []
    }

    private func join(_ room: String) async {
        joining = room
        do {
            if !HomeModel.usesSampleData { _ = try await model.api.join(room) }
            joined.insert(room)
            await model.load()
        } catch {
            // The button stays: try again.
        }
        joining = nil
    }

    private func make() async {
        let text = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, making != .busy else { return }
        making = .busy
        do {
            let id = HomeModel.usesSampleData ? "5eb8262ac56f" : try await model.api.startRoom(text).id
            let suggested = WelcomeModel.suggestTitle(text)
            let room = WelcomeRoom(id: id, title: suggested.isEmpty ? text : suggested)
            session.created(room)
            making = .idle
            land(room, made: true, about: text)
        } catch {
            making = .failed
        }
    }

    /// The last step: the room you made or picked. Your agent is called there with your request, or @chat welcomes
    /// you there when you skipped.
    private func land(_ room: WelcomeRoom, made: Bool = false, about: String = "") {
        guard going == nil, progress.landed == nil else { return }
        going = room.id
        session.land(room, made: made, idea: about, kickoff: live.online == nil ? nil : { agent in
            WelcomeCopy.say(made ? "kickoffMade" : "kickoffPicked", ["agent": agent, "idea": about])
        })
    }
}

/// The welcome's end in the room it turned into (onboarding.welcome-chat; web welcome/WelcomeLanding.svelte), over the
/// composer: how your agent's call went (it answers in the room itself), or @chat's welcome when you skipped it, then a
/// card to bring in who works on this with you. Only for the visit that landed.
struct WelcomeLandingCard: View {
    let landing: WelcomeLanding
    let model: RoomModel
    /// The room's agents (Equipe): turn yours on here, or connect one.
    let onconnect: () -> Void
    /// The room's people, where you invite by email.
    let oninvite: () -> Void

    @State private var now = Date().timeIntervalSince1970 * 1000
    @State private var copied = false

    private func say(_ key: String, _ vars: [String: String] = [:]) -> String { WelcomeCopy.say(key, vars) }

    private var answered: Bool {
        guard let sentAt = landing.agent?.sentAt, sentAt > 0 else { return false }
        return model.messages.contains { $0.isAgent && $0.ts >= sentAt - 30_000 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let agent = landing.agent {
                if !answered {
                    HStack(spacing: 8) {
                        AgentTile(via: agent.kind.rawValue, size: 20)
                        switch agent.status {
                        case .away:
                            Text(verbatim: say("landAway", ["agent": agent.name])).font(.inter(.caption))
                            Button(say("landTurnOn"), action: onconnect).buttonStyle(.deco(.outline)).controlSize(.mini)
                        case .failed:
                            Text(verbatim: say("landFailed", ["agent": agent.name])).font(.inter(.caption))
                        default:
                            if agent.status == .calling { Spinner().controlSize(.mini) }
                            let reading = agent.sentAt > 0 && now - agent.sentAt > WelcomeLanding.readingAfterMS
                            Text(verbatim: say(reading ? "landReading" : "landCalled", ["agent": agent.name])).font(.inter(.caption))
                        }
                    }
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Onboarding.landingAgent)
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    OfficialChatFace(size: 24)
                    Text(verbatim: say(landing.doc ? "landSkippedDoc" : "landSkipped", ["room": landing.title])).font(.inter(.subheadline))
                }
                .accessibilityIdentifier(A11y.Onboarding.landingSkipped)
                Button(action: onconnect) { Label(say("landConnect"), image: "Icon-plus") }
                    .buttonStyle(.deco(.outline)).controlSize(.small)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(verbatim: say("inviteTitle")).font(.inter(.subheadline).weight(.medium))
                    Spacer()
                    Button { WelcomeLandings.shared.update(landing.room) { $0.closed = true } } label: { DecoIcon("x", size: 16) }
                        .buttonStyle(.decoIcon).controlSize(.small).foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel(Text(verbatim: say("close")))
                        .accessibilityIdentifier(A11y.Onboarding.landingClose)
                }
                HStack(spacing: 8) {
                    Button {
                        UIPasteboard.general.string = "https://chat.decocms.com/b/\(landing.room)"
                        copied = true
                    } label: { Label(say(copied ? "inviteCopied" : "inviteCopy"), systemImage: copied ? "checkmark" : "link") }
                        .accessibilityIdentifier(A11y.Onboarding.inviteCopy)
                    Button(action: oninvite) { Label(say("inviteEmail"), image: "Icon-mail-01") }
                        .accessibilityIdentifier(A11y.Onboarding.inviteEmail)
                }
                .buttonStyle(.deco(.outline)).controlSize(.small)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
        }
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityIdentifier(A11y.Onboarding.landing)
        .task {
            // Skipped, in a room you made: a short start for its doc, once.
            if landing.agent == nil, landing.made, !landing.doc {
                let name = String((model.displayName(model.me ?? "")).split(separator: " ").first ?? "")
                await model.saveDoc(say("docTemplate", ["room": landing.title, "idea": landing.idea, "name": name]))
                WelcomeLandings.shared.update(landing.room) { $0.doc = true }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                now = Date().timeIntervalSince1970 * 1000
            }
        }
    }
}
