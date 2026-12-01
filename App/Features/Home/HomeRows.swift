import SwiftUI

/// A room or DM in the list (home.chat-list): face or icon, name, who wrote
/// last and what, when, and its marks — unread, waiting on you, an agent at work.
struct RoomRow: View {
    let book: Book
    let model: HomeModel

    var body: some View {
        HStack(spacing: 12) {
            if book.isDM, let me = model.me?.email {
                let peer = book.peer(me: me) ?? me
                Avatar(email: peer, name: model.title(book), photoVersion: book.peerAvatar ?? (peer == me ? model.me?.avatar : nil), size: 44)
                    .overlay(alignment: .bottomTrailing) {
                        // dms.list: online / offline.
                        Circle().fill(model.online.contains(peer) ? Color(hex: 0x009A41) : Theme.border)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                            .accessibilityIdentifier(model.online.contains(peer) ? A11y.Home.online(book.id) : A11y.Home.offline(book.id))
                    }
            } else {
                RoomIcon(book: book, size: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.title(book).isEmpty ? String(localized: "Sem título") : model.title(book))
                        .font(.body.weight(book.unread == .none ? .regular : .semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(Self.when(book.updatedDate)).font(.caption).monospacedDigit()
                        .foregroundStyle(book.unread == .none ? Theme.mutedForeground : Theme.destructive)
                }
                HStack(spacing: 6) {
                    if let busy = book.busyUntil, busy > Date().timeIntervalSince1970 * 1000 {
                        // navigation.room-badges: an agent is working here.
                        Text("✻").foregroundStyle(Theme.brandGreenText).accessibilityIdentifier(A11y.Home.busy(book.id))
                    }
                    Text(book.preview(me: model.me?.email ?? "") ?? "")
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        .accessibilityIdentifier(A11y.Home.preview(book.id))
                    Spacer(minLength: 6)
                    marks
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var marks: some View {
        let waits = model.me?.waitCount(book.id) ?? 0
        if waits > 0 {
            // inbox.wait-badges: what waits on you here.
            Label("\(waits)", systemImage: "hand.raised.fill").labelStyle(.titleAndIcon)
                .font(.caption2.weight(.bold)).monospacedDigit()
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().stroke(Theme.destructive)).foregroundStyle(Theme.destructive)
                .accessibilityIdentifier(A11y.Home.waits(book.id))
        }
        switch book.unread {
        case .none: EmptyView()
        case let .human(count):
            Text(count > 99 ? "99+" : "\(count)")
                .font(.caption.weight(.bold)).monospacedDigit()
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Theme.destructive)).foregroundStyle(.white)
                .accessibilityIdentifier(A11y.Home.unread(book.id))
        case .agent:
            Circle().fill(Theme.destructive).frame(width: 8, height: 8)
                .accessibilityIdentifier(A11y.Home.unread(book.id))
        }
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
    @State private var image: UIImage?

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4)
            .fill(Tint.color(book.tint)?.opacity(0.2) ?? Avatar.color(for: book.id).opacity(0.15))
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Text(String(book.title.first ?? "#")).font(.headline)
                        .foregroundStyle(Tint.color(book.tint) ?? Avatar.color(for: book.id))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size / 4))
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
            Avatar(email: request.email, name: request.name ?? request.email, photoVersion: request.avatar, size: 44)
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
            .buttonStyle(.borderedProminent).tint(Theme.primary).controlSize(.small)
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
                case true?: Text("conectado").font(.caption).foregroundStyle(Color(hex: 0x009A41))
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
                            .buttonStyle(.borderedProminent).tint(Color(hex: 0x009A41))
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
