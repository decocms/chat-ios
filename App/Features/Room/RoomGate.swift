import SwiftUI

/// Where a room link goes in the app (navigation.deep-links): a room, and
/// optionally a thread (`?t=`, `#e<id>`), a message, the doc, a file or an app
/// in it, as the web's router.ts reads them — from `https://chat.decocms.com/b/<id>`, from
/// `cx.deco.ios://b/<id>`, or from a link tapped inside a message.
struct RoomLink: Hashable {
    let roomID: String
    var thread: String?
    /// `#m<id>`: the message to scroll to and light up.
    var message: Int?
    var target: Target?
    /// A room opened by itself (the home's lists, search, the switcher) opens on its threads list (web `roomHome`,
    /// `?threads=1`, decocms/chat#1522); a link naming a thread, a message or a pane goes there. A URL opens the list
    /// only when it says `?threads=1`, as the web's router reads it.
    var threads = true
    /// The home's place it was opened from (a tab, Salas arquivadas): the bar's back slot names it, and a thread opened
    /// from there goes back there. nil: a link or a URL (a thread then goes back to its room).
    var from: String?

    enum Target: Hashable {
        /// `#doc`, or a thread's doc: `#doc:<thread>`.
        case doc
        /// chat.doc-canvas: the doc's Canvas tab (an agent's open_canvas).
        case canvas
        /// `#f<id>`
        case file(String)
        /// `#app:room/<name>`, `#app:<connection>/<tool>?a=b` (its default args, web apps/model.ts appRouteTarget); no
        /// tool: the room's apps.
        case app(connection: String, tool: String?, args: [String: String] = [:])
    }

    init(roomID: String, thread: String? = nil, message: Int? = nil, target: Target? = nil, from: String? = nil) {
        self.roomID = roomID
        self.thread = thread
        self.message = message
        self.target = target
        self.from = from
    }

    init?(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        // https://chat.decocms.com/b/<id> → ["b", id]; cx.deco.ios://b/<id> → host "b", path [id].
        let id: String?
        if url.scheme == "cx.deco.ios", url.host == "b" { id = parts.first }
        else if url.host?.hasSuffix("chat.decocms.com") == true, parts.first == "b", parts.count > 1 { id = parts[1] }
        else { id = nil }
        guard let id, !id.isEmpty else { return nil }
        roomID = id
        threads = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "threads" } == true
        let fragment = url.fragment ?? ""
        var fragmentThread: String?
        if let match = fragment.wholeMatch(of: /m(\d+)/) {
            message = Int(match.1)
        } else if let match = fragment.wholeMatch(of: /e([\w-]+)/) {
            fragmentThread = String(match.1)
        } else if let match = fragment.wholeMatch(of: /doc(?::([\w-]+))?/) {
            target = .doc
            fragmentThread = match.1.map(String.init)
        } else if let match = fragment.wholeMatch(of: /f([a-z0-9]+)/) {
            target = .file(String(match.1))
        } else if let match = fragment.wholeMatch(of: /app:(room|[a-f0-9]{12})(?:\/([\w.-]{1,100}))?(?:\?(.+))?/),
                  let args = match.3.map({ AppArgs.parse(String($0)) }) ?? [:], match.2 != nil || args.isEmpty {
            target = .app(connection: String(match.1), tool: match.2.map(String.init), args: args)
        }
        thread = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "t" }?.value ?? fragmentThread
    }
}

/// A mention link (mentions-as-links, decocms/chat shared/inline/urls.ts): `/u/<uid or handle>` a person,
/// `/a/<id>` an agent. Tapped, it opens the profile in the app.
enum ProfileLink: Hashable {
    case person(String), agent(String)

    init?(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard url.host?.hasSuffix("chat.decocms.com") == true, parts.count == 2, !parts[1].isEmpty else { return nil }
        switch parts[0] {
        case "u": self = .person(parts[1])
        case "a": self = .agent(parts[1])
        default: return nil
        }
    }
}

/// A room you may not be in yet: asks the server where you stand
/// (`/auth/room/:id`) and offers what fits — ask for access, accept an invite,
/// or say the room doesn't exist (auth.access-request, auth.invite-accept,
/// auth.room-missing). A member goes straight in.
struct RoomGate: View {
    let link: RoomLink
    let api: ChatAPI
    let auth: AuthModel
    let known: Book?
    /// Your read point in the room as it opens (HomeModel.readPoint): where its unread line goes.
    var readFrom: Int?
    var waits: [Me.Wait] = []
    var unreadCounts: [String: Int] = [:]
    var notificationLevel = "mentions"
    let onJoined: () async -> Void

    @State private var access: RoomAccess?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        if let known {
            RoomView(book: known, auth: auth, api: api, link: link, readFrom: readFrom,
                     waits: waits.filter { $0.book_id == known.id }, unreadCounts: unreadCounts,
                     notificationLevel: notificationLevel)
        } else if access?.state == .member {
            RoomView(book: Book(id: link.roomID, title: access?.title ?? "", updatedAt: 0), auth: auth, api: api, link: link,
                     readFrom: readFrom)
        } else {
            gate
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .task { await load() }
        }
    }

    @ViewBuilder private var gate: some View {
        VStack(spacing: 14) {
            switch access?.state {
            case nil:
                if let error {
                    Text(verbatim: error).foregroundStyle(Theme.destructive)
                    Button("Tentar de novo") { Task { await load() } }
                } else {
                    Spinner()
                }
            case .missing, .out:
                Image(systemName: "questionmark.square.dashed").font(.inter(.largeTitle)).foregroundStyle(Theme.mutedForeground)
                Text("Sala não encontrada").font(.inter(.title3).weight(.semibold))
                    .accessibilityIdentifier(A11y.Gate.missing)
                Text("O link pode estar errado, ou a sala foi apagada.")
                    .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            case .ask:
                title
                Text("Você ainda não está nesta sala.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                primary("Pedir acesso", id: A11y.Gate.ask, failure: String(localized: "Não deu para pedir acesso.")) {
                    if !HomeModel.usesSampleData { try await api.requestAccess(link.roomID) }
                    access = RoomAccess(state: .asked, title: access?.title, inviter: nil)
                }
            case .asked:
                title
                Label("Pedido enviado", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
                    .accessibilityIdentifier(A11y.Gate.asked)
                Text("Você entra quando alguém da sala liberar.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            case .invited:
                title
                if let inviter = access?.inviter {
                    Text("\(inviter) te convidou.").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                }
                primary("Entrar na sala", id: A11y.Gate.accept, failure: String(localized: "Não deu para entrar na sala.")) {
                    if !HomeModel.usesSampleData { try await api.answerInvite(link.roomID, yes: true) }
                    await onJoined()
                    access = RoomAccess(state: .member, title: access?.title, inviter: nil)
                }
                Button("Recusar", role: .destructive) {
                    Task {
                        try? await api.answerInvite(link.roomID, yes: false)
                        access = RoomAccess(state: .missing, title: nil, inviter: nil)
                        await onJoined()
                    }
                }
                .accessibilityIdentifier(A11y.Gate.decline)
            case .member:
                Spinner()
            }
            if let error, access != nil { Text(verbatim: error).font(.inter(.footnote)).foregroundStyle(Theme.destructive) }
        }
        .multilineTextAlignment(.center)
        .padding(32)
    }

    private var title: some View {
        Text(access?.title ?? String(localized: "Sala")).font(.inter(.title3).weight(.semibold))
    }

    /// `failure`: the action's "Não deu para <ação>.", under the button when it did not go.
    private func primary(_ label: LocalizedStringKey, id: String, failure: String,
                         _ action: @escaping () async throws -> Void) -> some View {
        Button {
            Task {
                busy = true
                do { try await action(); error = nil } catch { self.error = ErrorText.say(error, failure, context: "gate") }
                busy = false
            }
        } label: {
            Text(label).font(.inter(.body).weight(.semibold)).frame(minWidth: 200, minHeight: 48)
                .background(Capsule().fill(Theme.primary)).foregroundStyle(Theme.primaryForeground)
        }
        .disabled(busy)
        .accessibilityIdentifier(id)
    }

    private func load() async {
        if HomeModel.usesSampleData {
            access = RoomAccess.samples[link.roomID] ?? RoomAccess(state: .missing, title: nil, inviter: nil)
            return
        }
        do { access = try await api.access(link.roomID); error = nil } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para abrir a sala."), context: "access")
        }
    }
}

extension RoomAccess {
    /// For the UI tests: one room per state.
    static let samples: [String: RoomAccess] = [
        "askroom0001": RoomAccess(state: .ask, title: "Sala do time", inviter: nil),
        "invited0001": RoomAccess(state: .invited, title: "Lançamento", inviter: "Rafael"),
        "5eb8262ac56f": RoomAccess(state: .member, title: "deco.chat iOS (Swift)", inviter: nil),
        "dm0123456789abcdef0123": RoomAccess(state: .member, title: "Rafael Valls", inviter: nil),
    ]
}
