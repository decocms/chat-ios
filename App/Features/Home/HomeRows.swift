import SwiftUI

/// A room or DM in the list (home.chat-list): face or icon, name, who wrote
/// last and what, when, and its marks — unread, waiting on you, an agent at work.
struct RoomRow: View {
    let book: Book
    let model: HomeModel

    private var hasNews: Bool { book.unread != .none }
    private var waits: Int { model.me?.unreadForYou(in: book.id) ?? 0 }
    private var busy: Bool { (book.busyUntil ?? 0) > Date().timeIntervalSince1970 * 1000 }

    /// You wrote the line the row shows (not your agent, and nothing else replaces it).
    private var yours: Bool {
        book.lastBy == model.me?.email && !book.lastAgent && !busy && book.inCall == nil && book.lastText?.isEmpty == false
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            face
                .overlay(alignment: .topTrailing) { waitBadge }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.title(book).isEmpty ? String(localized: "Sem título") : model.title(book))
                        // Unread is the bold title, the only mark when just agents wrote (web waits/badge.ts): the row's
                        // red number or news, never a wait alone (HomeModel.roomUnread, decocms/chat#1517).
                        .font(.body.weight(model.roomUnread(book) ? .semibold : .regular))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    // With news the time takes the badge's colour (web ChatRowEnd, WhatsApp).
                    Text(Self.when(book.updatedDate)).font(.footnote.weight(hasNews ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(hasNews ? Theme.unread : Theme.mutedForeground)
                }
                HStack(alignment: .top, spacing: 5) {
                    if busy {
                        // navigation.room-badges: an agent is working here.
                        Text("✻").font(.subheadline).foregroundStyle(Theme.brandGreenText)
                            .accessibilityLabel("Agent trabalhando")
                            .accessibilityIdentifier(A11y.Home.busy(book.id))
                    }
                    if let call = book.inCall {
                        // navigation.room-badges: a call is on here.
                        Image(systemName: "phone.fill").font(.caption).foregroundStyle(Theme.success)
                            .accessibilityLabel("Call agora: \(call.joined(separator: ", "))")
                            .accessibilityIdentifier(A11y.Home.call(book.id))
                    }
                    if yours {
                        // WhatsApp's ✓✓ before your own line. The list doesn't know who read it: grey, never blue.
                        HStack(spacing: -7) {
                            Image(systemName: "checkmark")
                            Image(systemName: "checkmark")
                        }
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.mutedForeground)
                        .padding(.top, 3)
                        .accessibilityLabel("Enviada")
                        .accessibilityIdentifier(A11y.Home.sentMark(book.id))
                    }
                    Text(book.inCall.map { String(localized: "Na call: \($0.prefix(4).joined(separator: ", "))") }
                         ?? (busy ? String(localized: "Claude está trabalhando…") : book.preview(me: model.me?.email ?? "") ?? ""))
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                        .accessibilityIdentifier(A11y.Home.preview(book.id))
                    Spacer(minLength: 6)
                    marks
                }
            }
            // The list's separator starts under the text, as WhatsApp's.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var face: some View {
        // chat's conversation (the Inbox's row since decocms/chat #1460): chat's mark, not the "ai" member's face.
        if book.isOfficialChat {
            OfficialChatFace(size: 56)
        } else if book.isDM, let me = model.me?.email {
            let peer = book.peer(me: me) ?? me
            Avatar(email: peer, name: model.title(book), photoVersion: book.peerAvatar ?? (peer == me ? model.me?.avatar : nil), size: 56)
                .overlay(alignment: .bottomTrailing) {
                    // dms.list: online / offline.
                    Circle().fill(model.online.contains(peer) ? Theme.success : Theme.border)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                        .accessibilityIdentifier(model.online.contains(peer) ? A11y.Home.online(book.id) : A11y.Home.offline(book.id))
                }
        } else if book.isGroup {
            // dms.group: two of its people's faces, and no presence dot (a DM's).
            GroupAvatar(people: model.groupFaces(book), size: 56)
                .accessibilityIdentifier(A11y.Home.groupFace(book.id))
        } else {
            RoomIcon(book: book, size: 56, round: true)
        }
    }

    /// inbox.wait-badges: the red number of conversations unread for you, on the face (web WaitBadge).
    @ViewBuilder private var waitBadge: some View {
        if waits > 0 {
            CountBadge(count: waits)
                .overlay(Capsule().stroke(Theme.background, lineWidth: 2))
                .offset(x: 5, y: -5)
                .accessibilityIdentifier(A11y.Home.waits(book.id))
        }
    }

    /// The end of the row (web ChatRowEnd): "@" when someone asks you here,
    /// then the unread count; nothing when only agents wrote (the title is bold).
    @ViewBuilder private var marks: some View {
        if (model.me?.waits ?? []).contains(where: { $0.book_id == book.id && $0.ref.hasPrefix("m") }) {
            Text("@").font(.footnote.weight(.bold))
                .foregroundStyle(Theme.background)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Theme.unread))
                .accessibilityLabel("Menciona você")
        }
        if case let .human(count) = book.unread {
            Text(verbatim: count > 99 ? "99+" : "\(count)")
                .font(.footnote.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Theme.background)
                .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                .background(Capsule().fill(Theme.unread))
                .accessibilityIdentifier(A11y.Home.unread(book.id))
        }
    }

    /// A thread row's time, the same in every list of threads (web room-sidebar/inbox.ts `rowAgo`, decocms/chat#1524):
    /// "agora", "5 min", "3 h", "2 d", rounded; no clock, no "Ontem", no date. `ms` is the wire's milliseconds.
    static func ago(_ ms: Double, now: Date = Date()) -> String {
        let minutes = ((now.timeIntervalSince1970 * 1000 - ms) / 60_000).rounded()
        if minutes < 1 { return String(localized: "agora") }
        if minutes < 60 { return "\(Int(minutes)) min" }
        if minutes < 1440 { return "\(Int((minutes / 60).rounded())) h" }
        return "\(Int((minutes / 1440).rounded())) d"
    }

    /// WhatsApp-style: the hour today, "Ontem", the weekday this week, else the date.
    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return String(localized: "Ontem") }
        if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.day().month(.twoDigits).year(.twoDigits))
    }
}

/// The room's own icon when it has one (as the web's rail), else its initial.
struct RoomIcon: View {
    let book: Book
    var size: CGFloat = 40
    /// A circle, as a face in the WhatsApp-like list; else the web's rounded tile.
    var round = false
    private var radius: CGFloat { round ? size / 2 : size * 0.3 }
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                let marble = Generated.Marble(book.title)
                Canvas { context, size in marble.draw(&context, size: size) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        // The colour picked for the room (the web paints it behind the rail's tile).
        .overlay { if let tint = Tint.color(book.tint) { RoundedRectangle(cornerRadius: radius).strokeBorder(tint, lineWidth: 2) } }
        .task(id: book.icon) {
            guard let path = book.iconPath else { image = nil; return }
            image = RemoteImages.shared.cached(path)
            if image == nil { image = await RemoteImages.shared.load(path) }
        }
        .accessibilityHidden(true)
    }
}

/// The web's six room tints (shared/schemas.ts TINTS, web/styles/tailwind.css).
enum Tint: String, CaseIterable, Identifiable {
    case blue, green, yellow, orange, pink, purple
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: Color(hex: 0x2B8AD9)
        case .green: Color(hex: 0x2FA36B)
        case .yellow: Color(hex: 0xD9B52B)
        case .orange: Color(hex: 0xE07B3A)
        case .pink: Color(hex: 0xDB5C93)
        case .purple: Color(hex: 0x9A5CD0)
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .blue: "Azul"
        case .green: "Verde"
        case .yellow: "Amarelo"
        case .orange: "Laranja"
        case .pink: "Rosa"
        case .purple: "Roxo"
        }
    }

    static func color(_ raw: String?) -> Color? { raw.flatMap(Tint.init(rawValue:))?.color }
}

/// Someone outside your rooms wrote to you (dms.requests): Aceitar / Recusar.
struct RequestRow: View {
    let request: Me.FriendRequest
    let model: HomeModel
    let open: (String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Avatar(email: request.email, name: request.name ?? request.email, photoVersion: request.avatar, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.name ?? request.email).font(.body.weight(.semibold)).lineLimit(1)
                Text(request.msg ?? String(localized: "quer conversar com você")).font(.caption)
                    .foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            Spacer()
            Button("Aceitar") {
                Task {
                    var id: String?
                    await model.run { id = try await model.api.connect(request.email) }
                    if let id { open(id) }
                }
            }
            .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground).controlSize(.small)
            .accessibilityIdentifier(A11y.Home.accept(request.email))
            Button("Recusar") { Task { await model.run { try await model.api.dismissRequest(request.email) } } }
                .buttonStyle(.bordered).controlSize(.small)
                .accessibilityIdentifier(A11y.Home.decline(request.email))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.request(request.email))
    }
}

/// Threads and messages from the server's search (navigation.search).
struct SearchSections: View {
    let result: SearchResult
    let open: (RoomLink) -> Void

    var body: some View {
        if !result.epics.isEmpty {
            Section("Threads") {
                ForEach(result.epics) { epic in
                    Button { open(RoomLink(roomID: epic.room_id, thread: epic.id)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(epic.title).font(.body).foregroundStyle(Theme.foreground)
                            Text(epic.room).font(.caption).foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    .accessibilityIdentifier(A11y.Home.searchThread(epic.id))
                }
            }
        }
        if !result.messages.isEmpty {
            Section("Mensagens") {
                ForEach(result.messages) { hit in
                    Button { open(RoomLink(roomID: hit.room_id, thread: hit.thread)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.snippet).font(.subheadline).foregroundStyle(Theme.foreground).lineLimit(2)
                            Text("\(hit.room) · \(hit.topic ?? String(localized: "principal"))").font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    .accessibilityIdentifier(A11y.Home.searchMessage(hit.id))
                }
            }
        }
    }
}

/// The phone's user center (user-center.box, user-center.agent-ask): your
/// agent's state, and what it is asking you, with Aprovar or Responder.
struct UserCenterBox: View {
    let model: HomeModel
    let auth: AuthModel
    let open: (Me.Wait) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("✻").foregroundStyle(Theme.brandGreenText)
                Text("Seu agent").font(.subheadline.weight(.semibold))
                Spacer()
                switch model.agentConnected {
                case true?: Text("conectado").font(.caption).foregroundStyle(Theme.success)
                case false?: Text("não conectado").font(.caption).foregroundStyle(Theme.mutedForeground)
                case nil: EmptyView()
                }
            }
            ForEach(model.agentAsks) { ask in
                VStack(alignment: .leading, spacing: 6) {
                    Text(ask.room ?? "").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedForeground)
                    Text(String.strippingMarkdownForPreview(ask.text ?? "")).font(.subheadline).lineLimit(3)
                    HStack {
                        Button("Aprovar") { Task { await model.approve(ask, auth: auth) } }
                            .buttonStyle(.borderedProminent).tint(Theme.success)
                            .accessibilityIdentifier(A11y.Home.askApprove(ask.id))
                        Button("Responder") { open(ask) }.buttonStyle(.bordered)
                            .accessibilityIdentifier(A11y.Home.askReply(ask.id))
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.Home.agentAsk(ask.id))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.muted))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.userCenter)
    }
}
