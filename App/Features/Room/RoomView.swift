import SwiftUI

struct RoomView: View {
    let auth: AuthModel
    let api: ChatAPI
    @State private var model: RoomModel
    @State private var sending = false
    @State private var showThreads = false
    @State private var person: String?
    @State private var pane: RoomPane?
    @FocusState private var composerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(book: Book, auth: AuthModel, api: ChatAPI, thread: String = RoomModel.main, waits: [Me.Wait] = []) {
        self.auth = auth
        self.api = api
        let model = RoomModel(book: book, thread: thread)
        model.waits = waits
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            if let removed = model.lost {
                // room-shell.access-lost
                ContentUnavailableView(removed ? "Você foi removido desta sala." : "Sem acesso a esta sala…",
                                       systemImage: "lock",
                                       description: Text(removed ? "Peça pra alguém da sala te chamar de novo." : "Peça acesso pelo link da sala."))
                    .accessibilityIdentifier(A11y.Room.lost)
            } else {
                timeline
                    .safeAreaInset(edge: .top) { statusBar }
                    .safeAreaInset(edge: .bottom) { composer }
            }
        }
            .background(Theme.background)
            .navigationDestination(item: $pane) { pane in
                RoomPaneView(pane: pane, model: model, api: api) { thread, _ in
                    self.pane = nil
                    model.open(thread)
                }
            }
            .overlay(alignment: .top) {
                if let notice = model.notice {
                    Text(notice).font(.footnote.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(.bar))
                        .padding(.top, 6)
                        .accessibilityIdentifier(A11y.Room.notice)
                        .task { try? await Task.sleep(nanoseconds: 3_000_000_000); model.notice = nil }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { header }
                // room-shell.top-bar: Doc and Pessoas in sight, the rest under ⋮.
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { pane = .doc } label: { Image(systemName: "doc.text") }
                        .accessibilityLabel("Doc")
                        .accessibilityIdentifier(A11y.Pane.doc)
                    Button { pane = .people } label: { Image(systemName: "person.2") }
                        .accessibilityLabel("Pessoas")
                        .accessibilityIdentifier(A11y.Pane.people)
                    Menu {
                        Button { showThreads = true } label: { Label("Threads", systemImage: "list.bullet.indent") }
                            .accessibilityIdentifier(A11y.Room.threads)
                        ForEach([RoomPane.files, .pins, .decisions, .reminders, .search]) { item in
                            Button { pane = item } label: { Label(item.title, systemImage: item.icon) }
                                .accessibilityIdentifier(A11y.Pane.open(item.rawValue))
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .overlay(alignment: .topTrailing) {
                                if !model.unreadThreads.subtracting([model.thread]).isEmpty {
                                    Circle().fill(Theme.destructive).frame(width: 8, height: 8).offset(x: 4, y: -3)
                                }
                            }
                    }
                    .accessibilityLabel("Mais")
                    .accessibilityIdentifier(A11y.Pane.more)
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
                        RoomSkeleton()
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
                            onPerson: { person = $0 },
                            onThread: { model.open($0) }
                        )
                        .id(message.id)
                    }
                    if model.loaded, model.thread == RoomModel.main, model.epics.isEmpty, !model.book.isDM {
                        StartChecklist()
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

extension RoomView {
    /// room-sidebar.status: a thread's status pill; the menu changes it.
    @ViewBuilder var statusBar: some View {
        if let epic = model.epic {
            HStack {
                Menu {
                    ForEach(["todo", "doing", "review", "done"], id: \.self) { status in
                        Button { Task { await model.setStatus(epic.id, status) } } label: {
                            Label(StatusPill.label(status), systemImage: StatusPill.icon(status))
                        }
                    }
                } label: {
                    StatusPill(status: epic.displayStatus)
                }
                .accessibilityIdentifier(A11y.Room.status)
                if !epic.tasks.isEmpty {
                    Text("\(epic.tasksDone)/\(epic.tasks.count) tarefas").font(.caption).foregroundStyle(Theme.mutedForeground)
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.bar)
        }
    }
}

struct StatusPill: View {
    let status: String

    var body: some View {
        Label(Self.label(status), systemImage: Self.icon(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Self.color(status).opacity(0.15)))
            .foregroundStyle(Self.color(status))
    }

    static func label(_ status: String) -> LocalizedStringKey {
        switch status {
        case "doing": "Fazendo"
        case "review": "Requer ação"
        case "done": "Feito"
        case "dismissed": "Descartada"
        default: "A fazer"
        }
    }

    static func icon(_ status: String) -> String {
        switch status {
        case "doing": "circle.lefthalf.filled"
        case "review": "exclamationmark.circle"
        case "done": "checkmark.circle.fill"
        default: "circle"
        }
    }

    static func color(_ status: String) -> Color {
        switch status {
        case "doing": Color(hex: 0x216BF2)
        case "review": Color(hex: 0xC56E00)
        case "done": Color(hex: 0x009A41)
        default: Theme.mutedForeground
        }
    }
}

/// room-shell.skeleton: the room's shape while it loads.
struct RoomSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0 ..< 6, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Theme.muted).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 90, height: 11)
                        RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: [220, 160, 260, 120, 200, 240][i], height: 13)
                        if i % 2 == 0 { RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 140, height: 13) }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel("Carregando a sala")
        .accessibilityIdentifier(A11y.Room.skeleton)
    }
}

/// onboarding.room-start: a room with no threads yet says how to begin; it
/// goes away with the first thread.
struct StartChecklist: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Comece por aqui").font(.subheadline.weight(.semibold))
            Label("Diga o que esta sala quer entregar", systemImage: "1.circle")
            Label("Chame o seu Claude com @claude", systemImage: "2.circle")
            Label("Peça a primeira thread com tarefas", systemImage: "3.circle")
        }
        .font(.subheadline)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .padding(14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Room.start)
    }
}
