import SwiftUI

struct RoomView: View {
    let auth: AuthModel
    let api: ChatAPI
    @State private var model: RoomModel
    @State private var sending = false
    @State private var showThreads = false
    @State private var person: String?
    @FocusState private var composerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(book: Book, auth: AuthModel, api: ChatAPI, thread: String = RoomModel.main) {
        self.auth = auth
        self.api = api
        _model = State(initialValue: RoomModel(book: book, thread: thread))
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
            .sheet(item: Binding(get: { person.map(Person.init) }, set: { person = $0?.id })) { who in
                ProfileView(api: api, who: who.id, name: model.displayName(who.id), photoVersion: model.avatars[who.id])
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
                Text(model.connected ? model.presence : String(localized: "reconectando…"))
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
                            onQuote: { id in withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) } },
                            onPerson: { person = $0 }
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
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(last, anchor: .bottom) }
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
            if model.unconfirmed != nil {
                // system.unconfirmed: it may or may not have landed; the person checks.
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Color(hex: 0xC56E00))
                    Text("Ainda sem confirmação da sala.").font(.caption.weight(.medium))
                    Spacer()
                    Button("Conferi a sala") { model.dismissUnconfirmed() }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.checked)
                    Button("Enviar de novo") { Task { await model.resend() } }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier(A11y.Room.resend)
                }
                .accessibilityIdentifier(A11y.Room.unconfirmed)
            }
            if let error = model.sendError {
                Text(error).font(.caption).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.sendError)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(model.epic.map { String(localized: "Escrever em \($0.title)") } ?? String(localized: "Mensagem"), text: $model.draft, axis: .vertical)
                    .lineLimit(1 ... 6)
                    .focused($composerFocused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border))
                    .accessibilityIdentifier(A11y.Room.composer)
                Button {
                    Task {
                        sending = true
                        await model.send()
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

    private var canSend: Bool { !sending && !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

private struct Person: Identifiable {
    let id: String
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
        if Calendar.current.isDateInToday(date) { return String(localized: "Hoje") }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "Ontem") }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
