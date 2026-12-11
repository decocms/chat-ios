import SwiftUI

/// What waits on you across rooms (inbox.global): asks, reviews, mentions, with
/// Tudo / Pedidos / Revisões / Menções. Each item answers inline, resolves with a
/// 5 s undo, and a task in review is approved or sent back from here.
struct InboxList: View {
    let model: HomeModel
    let auth: AuthModel
    let open: (InboxItem) -> Void
    @State private var kind: Kind = .all
    @State private var replying: String?
    @State private var reply = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Kind: String, CaseIterable, Identifiable {
        case all, toDo, ask, review, mention
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .all: "Tudo"
            case .toDo: "Pra fazer"
            case .ask: "Pedidos"
            case .review: "Revisões"
            case .mention: "Menções"
            }
        }
    }

    private var items: [InboxItem] {
        model.inboxItems.filter { item in
            switch kind {
            case .all: true
            case .toDo: item.isToDo
            case .ask: item.kind == .ask
            case .review: item.kind == .review
            case .mention: item.kind == .mention
            }
        }
    }

    var body: some View {
        List {
            Picker("Filtro", selection: $kind) {
                ForEach(Kind.allCases) { filter in
                    if filter == .toDo {
                        Text("Pra fazer \(model.inboxItems.filter(\.isToDo).count)").tag(filter)
                            .accessibilityIdentifier(A11y.Inbox.toDo)
                    } else {
                        Text(filter.label).tag(filter)
                    }
                }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.background)
            .accessibilityIdentifier(A11y.Inbox.filter)

            if items.isEmpty {
                // Caught up (the web's Inbox at zero).
                VStack(spacing: 4) {
                    Text("Tudo em dia.").font(.headline).foregroundStyle(Theme.foreground)
                    Text("Quando alguém precisar de você, aparece aqui.").font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.top, 24)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(A11y.Inbox.empty)
                .listRowSeparator(.hidden).listRowBackground(Theme.background)
            }
            ForEach(items) { item in
                row(item)
                    .listRowBackground(Theme.background)
                    .swipeActions(edge: .trailing) {
                        if item.isThreadToClose {
                            closeThread(item)
                        } else {
                            Button { withAnimation(reduceMotion ? nil : .default) { model.resolve(item) } } label: {
                                Label("Resolver", systemImage: "checkmark")
                            }
                            .tint(Color(hex: 0x009A41))
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await model.loadInbox() }
        .accessibilityIdentifier(A11y.Inbox.list)
        .overlay(alignment: .bottom) {
            if model.resolving != nil {
                HStack {
                    Text("Resolvido").font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Desfazer") { withAnimation(reduceMotion ? nil : .default) { model.undoResolve() } }
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier(A11y.Inbox.undo)
                }
                .padding(.horizontal, 16).frame(height: 48)
                .background(Capsule().fill(Theme.primary)).foregroundStyle(Theme.primaryForeground)
                .padding(16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func row(_ item: InboxItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open(item) } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(item)).foregroundStyle(Theme.destructive).frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.room).font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedForeground)
                        if let author = item.author {
                            Text(author).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground)
                        }
                        Text(String.strippingMarkdownForPreview(item.text)).font(.subheadline)
                            .foregroundStyle(Theme.foreground).lineLimit(3)
                    }
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if item.isThreadToClose {
                    closeThread(item)
                        .buttonStyle(.bordered)
                } else if case let .task(task) = item {
                    // inbox.task-review
                    Button("Aprovar") { Task { await model.review(task, status: "done", auth: auth) } }
                        .buttonStyle(.borderedProminent).tint(Color(hex: 0x009A41))
                        .accessibilityIdentifier(A11y.Inbox.approve(item.id))
                    Button("Reprovar") { Task { await model.review(task, status: "todo", auth: auth) } }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(A11y.Inbox.reject(item.id))
                } else {
                    Button("Responder") { replying = item.id; reply = "" }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(A11y.Inbox.reply(item.id))
                }
                if !item.isThreadToClose {
                    Button(kind == .toDo && item.canResolveAsDone ? LocalizedStringKey("Feito") : "Resolver") { withAnimation(reduceMotion ? nil : .default) { model.resolve(item) } }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(A11y.Inbox.resolve(item.id))
                }
            }
            .controlSize(.small)

            if replying == item.id {
                // inbox.reply-inline: answer in the item's thread, and resolve with it.
                HStack(spacing: 8) {
                    TextField("Responder em \(item.room)", text: $reply, axis: .vertical)
                        .lineLimit(1 ... 4)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
                        .accessibilityIdentifier(A11y.Inbox.replyField)
                    Button {
                        Task {
                            if await model.reply(item, text: reply, resolve: true) { replying = nil }
                        }
                    } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Enviar e resolver")
                        .accessibilityIdentifier(A11y.Inbox.send)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Inbox.item(item.id))
    }

    private func closeThread(_ item: InboxItem) -> some View {
        Button("Marcar como feita") { Task { await model.markThreadDone(item) } }
            .disabled(model.closingThreads.contains(item.id))
            .accessibilityIdentifier(A11y.Inbox.closeThread(item.id))
    }

    private func icon(_ item: InboxItem) -> String {
        switch item.kind {
        case .ask: "hand.raised.fill"
        case .review: "checkmark.seal"
        case .mention: "at"
        }
    }
}
