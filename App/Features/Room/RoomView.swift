import SwiftUI

@MainActor
@Observable
final class RoomModel {
    let book: Book
    private(set) var title: String
    private(set) var me: String?
    private(set) var names: [String: String] = [:]
    /// The main thread, oldest first.
    private(set) var messages: [Message] = []
    private(set) var loaded = false
    private(set) var connected = true
    var sendError: String?

    private var socket: RoomSocket?

    init(book: Book) {
        self.book = book
        title = book.title
    }

    func start(auth: AuthModel) {
        if HomeModel.usesSampleData {
            apply(.state(title: book.title, me: "gui@deco.cx", messages: Message.samples, names: ["gui@deco.cx": "Gui"]))
            return
        }
        guard socket == nil else { return }
        let socket = RoomSocket(origin: auth.origin, roomID: book.id, token: auth.accessToken)
        socket.onEvent = { [weak self] in self?.apply($0) }
        socket.onConnected = { [weak self] in self?.connected = $0 }
        self.socket = socket
        socket.start()
    }

    func stop() {
        socket?.stop()
        socket = nil
    }

    func apply(_ event: RoomEvent) {
        switch event {
        case let .state(title, me, messages, names):
            if let title { self.title = title }
            self.me = me
            self.names = names
            self.messages = messages.filter { $0.thread == "main" }.sorted { $0.id < $1.id }
            loaded = true
        case let .message(message):
            guard message.thread == "main", !messages.contains(where: { $0.id == message.id }) else { return }
            messages.append(message)
        case let .edited(id, text, deleted):
            guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
            messages[index].text = deleted ? "Mensagem apagada" : text
        case .reply:
            break
        }
    }

    func name(of message: Message) -> String {
        let person = names[message.author] ?? message.author.split(separator: "@").first.map(String.init) ?? message.author
        guard message.isAgent else { return person }
        return "\(message.agentName ?? message.via ?? "agent") de \(person)"
    }

    /// Sends over the socket; the message comes back as a `msg` event like
    /// everyone else's, so nothing is appended here (no duplicates, no lies).
    func send(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if HomeModel.usesSampleData {
            messages.append(Message(id: (messages.last?.id ?? 0) + 1, author: me ?? "", ts: Date().timeIntervalSince1970 * 1000, text: text))
            return true
        }
        do {
            guard let socket else { throw SocketError.offline }
            try await socket.send("msg", ["thread": "main", "text": text, "client_id": UUID().uuidString])
            sendError = nil
            return true
        } catch {
            sendError = error.localizedDescription
            return false
        }
    }
}

struct RoomView: View {
    let auth: AuthModel
    @State private var model: RoomModel
    @State private var draft = ""
    @State private var sending = false
    @FocusState private var composerFocused: Bool

    init(book: Book, auth: AuthModel) {
        self.auth = auth
        _model = State(initialValue: RoomModel(book: book))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !model.loaded {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? model.messages[index - 1] : nil
                        MessageRow(message: message, name: model.name(of: message),
                                   grouped: previous.map { $0.author == message.author && $0.isAgent == message.isAgent
                                       && message.ts - $0.ts < 5 * 60 * 1000 } ?? false)
                            .id(message.id)
                    }
                }
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier(A11y.Room.timeline)
            .onChange(of: model.messages.last?.id) { _, last in
                guard let last else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.connected {
                ToolbarItem(placement: .topBarTrailing) {
                    Image(systemName: "wifi.slash").foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Reconectando")
                        .accessibilityIdentifier(A11y.Room.offline)
                }
            }
        }
        .onAppear { model.start(auth: auth) }
        .onDisappear { model.stop() }
    }

    private var composer: some View {
        VStack(spacing: 4) {
            if let error = model.sendError {
                Text(error).font(.caption).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.sendError)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Mensagem", text: $draft, axis: .vertical)
                    .lineLimit(1 ... 6)
                    .focused($composerFocused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border))
                    .accessibilityIdentifier(A11y.Room.composer)
                Button {
                    Task {
                        sending = true
                        let text = draft
                        draft = ""
                        if await !model.send(text) { draft = text }
                        sending = false
                    }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(canSend ? Theme.primary : Theme.muted))
                        .foregroundStyle(canSend ? Theme.primaryForeground : Theme.mutedForeground)
                }
                .disabled(!canSend)
                .accessibilityLabel("Enviar")
                .accessibilityIdentifier(A11y.Room.send)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private var canSend: Bool { !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

private struct MessageRow: View {
    let message: Message
    let name: String
    let grouped: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if grouped {
                Color.clear.frame(width: 32, height: 1)
            } else {
                Avatar(email: message.author, name: name, isAgent: message.isAgent)
            }
            VStack(alignment: .leading, spacing: 2) {
                if !grouped {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground)
                        Text(message.date, format: .dateTime.hour().minute())
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                Text(Self.markdown(message.text))
                    .font(.body).foregroundStyle(Theme.foreground)
                    .textSelection(.enabled)
                    .tint(Color(hex: 0x216BF2))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, grouped ? 2 : 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Room.message(message.id))
    }

    /// Inline Markdown (bold, italics, code, links), keeping line breaks.
    /// ponytail: block Markdown (lists, code blocks, tables) with the rich-text epic.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

extension Message {
    static let samples: [Message] = {
        let now = Date().timeIntervalSince1970 * 1000
        return [
            Message(id: 1, author: "gui@deco.cx", ts: now - 600_000, text: "pode começar a implementar o app ios, pls? baseado no chat-ux"),
            Message(id: 2, author: "gui@deco.cx", ts: now - 540_000, text: "Plano: começo pelo épico 1 (Base), login com escopo `person`.",
                    kind: "agent", via: "Claude Opus 5.5", agentName: "claude-2"),
            Message(id: 3, author: "rafael@deco.cx", ts: now - 300_000, text: "faz mais **simétrico** aí"),
        ]
    }()
}
