import SwiftUI

struct MessageRow: View {
    let model: RoomModel
    let message: Message
    let grouped: Bool
    let onReply: () -> Void
    let onQuote: (Int) -> Void
    let onPerson: (String) -> Void
    var onThread: (String) -> Void = { _ in }
    @State private var dragX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let quickReactions = ["👍", "❤️", "😂", "🎉", "👀", "✅"]

    var body: some View {
        if message.quiet {
            // Reminders, @vibe notes: one discreet line (chat.notices).
            Text(String.strippingMarkdownForPreview(message.text))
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
        .contextMenu {
            ControlGroup {
                ForEach(Self.quickReactions.prefix(4), id: \.self) { emoji in
                    Button(emoji) { model.react(message.id, emoji) }
                }
            }
            Button { onReply() } label: { Label("Responder", systemImage: "arrowshape.turn.up.left") }
            Button { UIPasteboard.general.string = message.text } label: { Label("Copiar texto", systemImage: "doc.on.doc") }
            Button {
                UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)#m\(message.id)"
            } label: { Label("Copiar link", systemImage: "link") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.message(message.id))
    }

    @ViewBuilder private var content: some View {
        if message.deleted {
            Text("Mensagem apagada").italic().foregroundStyle(Theme.mutedForeground)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if !message.text.isEmpty {
                    MarkdownText(text: message.text)
                        .padding(message.isAgent ? 10 : 0)
                        .background {
                            // Agents get a bubble of their own (chat.agent-style).
                            if message.isAgent { RoundedRectangle(cornerRadius: 12).fill(Theme.muted) }
                        }
                }
                ForEach(message.files, id: \.id) { file in
                    Label(file.name, systemImage: file.type.hasPrefix("image") ? "photo" : "paperclip")
                        .font(.subheadline).lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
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
                .accessibilityLabel(mine ? "\(emoji) \(who.count), sua reação" : "\(emoji) \(who.count)")
                .accessibilityIdentifier(A11y.Room.reaction(message.id, emoji))
            }
        }
    }
}
