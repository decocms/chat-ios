import SwiftUI

struct RoomView: View {
    let auth: AuthModel
    @State private var model: RoomModel
    @State private var draft = ""
    @State private var sending = false
    @State private var showThreads = false
    @FocusState private var composerFocused: Bool

    init(book: Book, auth: AuthModel) {
        self.auth = auth
        _model = State(initialValue: RoomModel(book: book))
    }

    var body: some View {
        timeline
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { composer }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { header }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showThreads = true } label: {
                        Image(systemName: "list.bullet.indent")
                            .overlay(alignment: .topTrailing) {
                                if !model.unreadThreads.subtracting([model.thread]).isEmpty {
                                    Circle().fill(Theme.destructive).frame(width: 8, height: 8).offset(x: 4, y: -3)
                                }
                            }
                    }
                    .accessibilityLabel("Threads")
                    .accessibilityIdentifier(A11y.Room.threads)
                }
            }
            .sheet(isPresented: $showThreads) {
                ThreadsSheet(model: model) { thread in
                    model.open(thread)
                    showThreads = false
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .onAppear { model.start(auth: auth) }
            .onDisappear { model.stop() }
    }

    /// The PWA's one-line header: title ▾ and who is here (room-shell.phone-header).
    private var header: some View {
        Button { showThreads = true } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if model.thread == RoomModel.main { RoomIcon(book: model.book, size: 20) }
                    Text(model.threadTitle).font(.headline).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.mutedForeground)
                }
                Text(model.connected ? model.presence : "reconectando…")
                    .font(.caption2)
                    .foregroundStyle(model.connected ? Theme.mutedForeground : Theme.destructive)
                    .accessibilityIdentifier(model.connected ? A11y.Room.presence : A11y.Room.offline)
            }
            .foregroundStyle(Theme.foreground)
        }
        .accessibilityIdentifier(A11y.Room.title)
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !model.loaded {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if model.hasOlder {
                        ProgressView().frame(maxWidth: .infinity).padding(8)
                            .onAppear {
                                let anchor = model.messages.first?.id
                                model.loadOlder()
                                // Keep the line that was on top where it was.
                                if let anchor { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo(anchor, anchor: .top) } }
                            }
                            .accessibilityIdentifier(A11y.Room.older)
                    }
                    let messages = model.messages
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        if previous.map({ !Calendar.current.isDate($0.date, inSameDayAs: message.date) }) ?? true {
                            DaySeparator(date: message.date)
                        }
                        MessageRow(
                            model: model, message: message,
                            grouped: previous.map { $0.author == message.author && $0.isAgent == message.isAgent
                                && $0.agentName == message.agentName && message.ts - $0.ts < 5 * 60 * 1000
                                && Calendar.current.isDate($0.date, inSameDayAs: message.date) } ?? false,
                            onReply: { model.replyingTo = message; composerFocused = true },
                            onQuote: { id in withAnimation { proxy.scrollTo(id, anchor: .center) } }
                        )
                        .id(message.id)
                    }
                    if model.loaded, model.messages.isEmpty {
                        Text("Nada aqui ainda. Escreva a primeira mensagem.")
                            .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.bottom, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier(A11y.Room.timeline)
            .onChange(of: model.messages.last?.id) { _, last in
                guard let last else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last, anchor: .bottom) }
            }
            .onChange(of: model.thread) { _, _ in
                if let last = model.messages.last?.id { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reply = model.replyingTo {
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.brandGreen).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Respondendo a \(model.name(of: reply))").font(.caption.weight(.semibold))
                        Text(String.strippingMarkdownForPreview(reply.text)).font(.caption).lineLimit(1)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button { model.replyingTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Cancelar resposta")
                }
                .frame(height: 34)
                .accessibilityIdentifier(A11y.Room.replyBar)
            }
            if let error = model.sendError {
                Text(error).font(.caption).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.sendError)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(model.epic.map { "Escrever em \($0.title)" } ?? "Mensagem", text: $draft, axis: .vertical)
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

/// "Hoje", "Ontem", else the date (chat.messages).
private struct DaySeparator: View {
    let date: Date

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Capsule().fill(Theme.muted))
            .frame(maxWidth: .infinity)
            .padding(.top, 14).padding(.bottom, 4)
    }

    private var label: String {
        if Calendar.current.isDateInToday(date) { return "Hoje" }
        if Calendar.current.isDateInYesterday(date) { return "Ontem" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "pt_BR")))
    }
}
