import SwiftUI

struct MessageRow: View {
    let model: RoomModel
    var api: ChatAPI = ChatAPI(origin: URL(string: "https://chat.decocms.com")!, token: { "" })
    /// chat.notices: how many reminder runs this line stands for.
    var runs = 1
    let message: Message
    let grouped: Bool
    let onReply: () -> Void
    let onQuote: (Int) -> Void
    let onPerson: (String) -> Void
    var onThread: (String) -> Void = { _ in }
    var onFile: (Message.File) -> Void = { _ in }
    var onEmoji: () -> Void = {}
    var onForward: () -> Void = {}
    @State private var confirmDelete = false
    @State private var dragX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let quickReactions = ["👍", "❤️", "😂", "🎉", "👀", "✅"]

    var body: some View {
        if message.tag == "call" {
            // chat.call-lines
            Label(Self.callLine(message, name: model.displayName(message.author)), systemImage: "phone")
                .font(.caption).foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .accessibilityIdentifier(A11y.Interactive.call(message.id))
        } else if message.quiet || message.tag == "reminder" || message.tag == "issue" {
            // Reminders, @vibe notes: one discreet line (chat.notices).
            Text(runs > 1 ? "\(String.strippingMarkdownForPreview(message.text)) · rodou \(runs)×"
                          : String.strippingMarkdownForPreview(message.text))
                .font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 6)
                .accessibilityIdentifier(A11y.Room.message(message.id))
        } else {
            row
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: 10) {
            if grouped {
                Color.clear.frame(width: 32, height: 1)
            } else {
                // A tap on a face opens the person's card (profile.person-card).
                Button { onPerson(message.author) } label: {
                    Avatar(email: message.author, name: model.displayName(message.author), isAgent: message.isAgent,
                           photoVersion: model.avatars[message.author])
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.displayName(message.author))
                .accessibilityIdentifier(A11y.Room.avatar(message.id))
            }
            VStack(alignment: .leading, spacing: 4) {
                if !grouped {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(model.name(of: message)).font(.subheadline.weight(.semibold))
                            .foregroundStyle(message.isAgent ? Theme.brandGreenText : Theme.foreground)
                        Text(message.date, format: .dateTime.hour().minute())
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
                if let quoted = message.replyTo {
                    quote(quoted)
                }
                content
                if !message.reactions.isEmpty {
                    reactions
                }
                MessageFooter(message: message, model: model)
                // room-sidebar.thread-cards: the thread this message started.
                if let epic = model.epics.first(where: { $0.fromMsg == message.id }) {
                    Button { onThread(epic.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.text.bubble.right").foregroundStyle(Theme.brandGreenText)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(epic.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground).lineLimit(1)
                                Text((model.counts[epic.id] ?? 0) == 1 ? LocalizedStringKey("1 resposta") : LocalizedStringKey("\(model.counts[epic.id] ?? 0) respostas")).font(.caption).foregroundStyle(Theme.mutedForeground)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.mutedForeground)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Room.threadCard(epic.id))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, grouped ? 2 : 10)
        .contentShape(Rectangle())
        .offset(x: dragX)
        .overlay(alignment: .leading) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(Theme.mutedForeground)
                .opacity(Double(min(dragX / 60, 1)))
                .padding(.leading, 8)
        }
        // Swipe right to reply (chat.swipe-reply). Horizontal only, so the
        // timeline still scrolls.
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    dragX = max(0, min(value.translation.width, 90))
                }
                .onEnded { _ in
                    if dragX >= 60 {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onReply()
                    }
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.25)) { dragX = 0 }
                }
        )
        // chat.message-actions: reagir, responder, copiar, criar thread,
        // selecionar/encaminhar, editar e apagar (as suas).
        .contextMenu {
            ControlGroup {
                ForEach(Self.quickReactions.prefix(3), id: \.self) { emoji in
                    Button(emoji) { model.react(message.id, emoji) }
                }
                Button { onEmoji() } label: { Image(systemName: "face.smiling") }
            }
            Button { onReply() } label: { Label("Responder", systemImage: "arrowshape.turn.up.left") }
                .accessibilityIdentifier(A11y.Room.actionReply)
            Button { UIPasteboard.general.string = message.text } label: { Label("Copiar texto", systemImage: "doc.on.doc") }
            Button {
                UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)#m\(message.id)"
            } label: { Label("Copiar link", systemImage: "link") }
            if model.thread == RoomModel.main, !model.epics.contains(where: { $0.fromMsg == message.id }) {
                Button { Task { await model.createThread(from: message) } } label: {
                    Label("Criar thread", systemImage: "bubble.left.and.text.bubble.right")
                }
                .accessibilityIdentifier(A11y.Room.actionThread)
            }
            Button { model.selecting = true; model.selected = [message.id] } label: {
                Label("Selecionar", systemImage: "checkmark.circle")
            }
            .accessibilityIdentifier(A11y.Room.actionSelect)
            Button { onForward() } label: { Label("Encaminhar", systemImage: "arrowshape.turn.up.right") }
                .accessibilityIdentifier(A11y.Room.actionForward)
            if message.edited || message.deleted {
                Button { Task { await model.askHistory(message) } } label: { Label("Histórico", systemImage: "clock.arrow.circlepath") }
                    .accessibilityIdentifier(A11y.Interactive.actionHistory)
            }
            if model.isMine(message), !message.deleted {
                Button { model.startEditing(message) } label: { Label("Editar", systemImage: "pencil") }
                    .accessibilityIdentifier(A11y.Room.actionEdit)
                Button(role: .destructive) { confirmDelete = true } label: { Label("Apagar", systemImage: "trash") }
                    .accessibilityIdentifier(A11y.Room.actionDelete)
            }
        }
        .confirmationDialog("Apagar mensagem?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { Task { await model.delete(message) } }
                .accessibilityIdentifier(A11y.Room.confirmDelete)
        }
        .background {
            // chat.scroll-anchor: the message a link pointed to, lit for a moment.
            if model.focus == message.id { Color(hex: 0xFFE89A).opacity(0.35) }
        }
        .overlay(alignment: .leading) {
            // Selection mode only: a tap anywhere on the row picks it. Outside it
            // there is no tap catcher, so the long-press menu stays reachable.
            if model.selecting {
                ZStack(alignment: .leading) {
                    Color.clear.contentShape(Rectangle())
                    Image(systemName: model.selected.contains(message.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(model.selected.contains(message.id) ? Color(hex: 0x216BF2) : Theme.mutedForeground)
                        .padding(.leading, 2)
                }
                .onTapGesture {
                    if model.selected.contains(message.id) { model.selected.remove(message.id) } else { model.selected.insert(message.id) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.message(message.id))
    }

    @ViewBuilder private var content: some View {
        if message.deleted {
            Text("Mensagem apagada").italic().foregroundStyle(Theme.mutedForeground)
        } else if let note = model.typing[message.id], message.text.isEmpty {
            // An agent's placeholder until its text arrives.
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(note) }
                .font(.subheadline).foregroundStyle(Theme.mutedForeground)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let id = message.poll, let poll = model.polls[id] {
                    PollView(poll: poll, model: model)
                }
                if message.card != nil {
                    CardView(message: message, model: model, api: api)
                }
                if !message.text.isEmpty {
                    MarkdownText(text: message.text)
                        .padding(message.isAgent ? 10 : 0)
                        .background {
                            // Agents get a bubble of their own (chat.agent-style).
                            if message.isAgent { RoundedRectangle(cornerRadius: 12).fill(Theme.muted) }
                        }
                }
                if let choices = message.options {
                    ChoicesView(message: message, choices: choices, model: model)
                }
                ForEach(message.files, id: \.id) { file in
                    if file.embed == true {
                        EmbedView(file: file, room: model.book.id, api: api)
                    } else {
                        FileChip(file: file, room: model.book.id) { onFile(file) }
                    }
                }
                if message.edited {
                    Text("(editada)").font(.caption2).foregroundStyle(Theme.mutedForeground)
                }
            }
        }
    }

    /// The message it answers; a tap scrolls there (chat.reply).
    private func quote(_ id: Int) -> some View {
        let original = model.message(id)
        return Button { onQuote(id) } label: {
            HStack(spacing: 6) {
                Rectangle().fill(Theme.border).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(original.map { model.name(of: $0) } ?? String(localized: "Mensagem")).font(.caption.weight(.semibold))
                    Text(original.map { String.strippingMarkdownForPreview($0.text) } ?? String(localized: "mensagem anterior"))
                        .font(.caption).lineLimit(1)
                }
                .foregroundStyle(Theme.mutedForeground)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(A11y.Room.quote(message.id))
    }

    /// Emoji chips with counts; yours highlighted; a tap toggles (chat.reactions).
    private var reactions: some View {
        HStack(spacing: 6) {
            ForEach(message.reactions.keys.sorted(), id: \.self) { emoji in
                let who = message.reactions[emoji] ?? []
                let mine = model.me.map(who.contains) ?? false
                Button { model.react(message.id, emoji) } label: {
                    Text("\(emoji) \(who.count)").font(.caption.weight(.medium)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(mine ? Theme.highlight : Theme.muted))
                        .overlay(Capsule().stroke(mine ? Color(hex: 0x216BF2) : .clear))
                }
                .buttonStyle(.plain)
                .contextMenu { ForEach(who, id: \.self) { Text(model.displayName($0.replacingOccurrences(of: "#agent", with: ""))) } }
                .accessibilityLabel(mine ? "\(emoji) \(who.count), sua reação" : "\(emoji) \(who.count)")
                .accessibilityIdentifier(A11y.Room.reaction(message.id, emoji))
            }
        }
    }
}

/// A file under a message (chat.attachments): images as a preview, the rest as
/// a card; a tap opens the viewer.
struct FileChip: View {
    let file: Message.File
    let room: String
    let open: () -> Void
    @State private var image: UIImage?

    var body: some View {
        Button(action: open) {
            if file.type.hasPrefix("image/") {
                Group {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 10).fill(Theme.muted).overlay(ProgressView())
                    }
                }
                .frame(maxWidth: 240, maxHeight: 240)
                .frame(width: 240, height: image.map { min(240, 240 * $0.size.height / max($0.size.width, 1)) } ?? 160)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                HStack(spacing: 10) {
                    Image(systemName: file.type.hasPrefix("audio/") ? "waveform" : file.type.contains("pdf") ? "doc.richtext" : "doc")
                        .font(.title3).frame(width: 30)
                    Text(file.name).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: file.type.hasPrefix("audio/") ? "play.circle.fill" : "chevron.right")
                        .foregroundStyle(Theme.mutedForeground)
                }
                .padding(10)
                .frame(maxWidth: 280)
                .background(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.foreground)
        .accessibilityLabel(file.name)
        .accessibilityIdentifier(A11y.Room.file(file.id))
        .task(id: file.id) {
            guard file.type.hasPrefix("image/") else { return }
            let path = "/api/books/\(room)/files/\(file.id)"
            image = RemoteImages.shared.cached(path)
            if image == nil { image = await RemoteImages.shared.load(path) }
        }
    }
}

extension MessageRow {
    /// The web's call lines (shared/call.ts): started, missed, lasted N min.
    static func callLine(_ message: Message, name: String) -> String {
        let text = message.text
        if text.contains("iniciou uma call") || text.contains("started a call") { return String(localized: "\(name) iniciou uma call.") }
        if text.contains("não atendida") || text.contains("missed") { return String(localized: "\(name) não atendeu.") }
        if let range = text.range(of: #"\d+ min"#, options: .regularExpression) { return String(localized: "Call de \(String(text[range]))") }
        return text
    }
}
