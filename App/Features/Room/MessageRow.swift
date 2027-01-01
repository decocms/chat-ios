import AVFoundation
import AVKit
import SwiftUI

enum RowAttention: Equatable {
    case mention, wait

    private static let tag = try? NSRegularExpression(pattern: #"(?<![\w@])@[A-Za-z0-9][A-Za-z0-9._-]*"#)
    /// shared/inline/mention.ts LINK: `[@label](http…)`.
    private static let link = try? NSRegularExpression(pattern: #"\[(@(?:[^\]\\\n]|\\.){1,64})\]\((https?://[^\s)]+)\)"#)

    /// web shared/threadForYou.ts `mentionedIn`: who the message's refs name (as the server resolved them); with no refs
    /// stored, a person link to the reader's uid (`[@label](https://chat.decocms.com/u/<uid>)`, whatever its label), or
    /// an older message's @tags (the reader's @handle or email's local part).
    static func mentions(_ line: Message, reader: String, handle: String?, uid: String?, origin: URL? = nil) -> Bool {
        if let people = line.mentions { return people.contains(reader) }
        let text = line.text
        guard text.contains("@") else { return false }
        let range = NSRange(text.startIndex..., in: text)
        if let uid, !uid.isEmpty, text.contains("[@"), let link {
            let ours = Set(["https://chat.decocms.com", origin.flatMap { u in u.host.map { "\(u.scheme ?? "https")://\($0)" + (u.port.map { ":\($0)" } ?? "") } }].compactMap { $0 })
            for match in link.matches(in: text, range: range) {
                guard let r = Range(match.range(at: 2), in: text), let url = URL(string: String(text[r])),
                      let host = url.host, let scheme = url.scheme else { continue }
                let at = "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
                if ours.contains(at), url.path == "/u/\(uid)" { return true }
            }
        }
        let names = Set([handle, reader.split(separator: "@").first.map(String.init)].compactMap { $0?.lowercased() }.filter { !$0.isEmpty })
        guard let tag else { return false }
        return tag.matches(in: text, range: range).contains { match in
            guard let r = Range(match.range, in: text) else { return false }
            let name = text[r].dropFirst().lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return names.contains(name)
        }
    }

    static func unanswered(_ messages: [Message], reader: String?, thread: String, room: String,
                           waits: [Me.Wait], handle: String?, uid: String?, origin: URL? = nil,
                           sendingThread: String?) -> [Int: Self] {
        guard let reader, !reader.isEmpty, sendingThread != thread else { return [:] }
        let pending = Set(waits.filter { $0.book_id == room }.map(\.ref))
        var marks: [Int: Self] = [:]
        for line in messages.reversed() where line.thread == thread && line.id > 0 && !line.deleted {
            if line.author == reader {
                if line.kind?.isEmpty != false { break }
                continue
            }
            guard !line.quiet, line.tag != "call",
                  !line.reactions.values.contains(where: { $0.contains(reader) }) else { continue }
            if pending.contains("m\(line.id)") {
                marks[line.id] = .wait
            } else if mentions(line, reader: reader, handle: handle, uid: uid, origin: origin) {
                marks[line.id] = .mention
            }
        }
        return marks
    }
}

struct MessageRow: View {
    let model: RoomModel
    var api: ChatAPI = ChatAPI(origin: URL(string: "https://chat.decocms.com")!, token: { "" })
    /// chat.notices: how many reminder runs this line stands for.
    var runs = 1
    let message: Message
    let grouped: Bool
    var attention: RowAttention? = nil
    /// chat.under-row: who saw up to here (RoomModel.seenFaces), drawn at the right of the row under the message.
    var seen: [RoomModel.SeenFace] = []
    let onReply: () -> Void
    let onQuote: (Int) -> Void
    let onPerson: (String) -> Void
    /// An agent's or a bot's face or name: its own card (profile.agent-card, profile.bot-card).
    var onAgent: (Message) -> Void = { _ in }
    var onThread: (String) -> Void = { _ in }
    /// room-sidebar.thread-card-news: the "N novas" of a thread's card (0: no pill). RoomView knows the read point.
    var cardNews: (Epic) -> Int = { _ in 0 }
    var onFile: (Message.File) -> Void = { _ in }
    var onEmoji: () -> Void = {}
    var onForward: () -> Void = {}
    var onJoinCall: () -> Void = {}
    /// chat.call-lines: "Recusar" on the line of a DM's call that rings you.
    var onDeclineCall: () -> Void = {}
    @State private var confirmDelete = false
    /// The ring ends at its time even when no word comes (web CallLine.svelte `now`).
    @State private var ringNow = Date().timeIntervalSince1970 * 1000
    @State private var dragX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    static let quickReactions = ["👍", "❤️", "😂", "🎉", "👀", "✅"]

    /// A follow-up of the same author within 5 minutes, on the same day, joins the row above (no face, no name). A reply
    /// always starts its own group: its quote sits on top of its name (web model.ts). The room's timeline and the
    /// triage's thread (TriageFocusView) group the same way.
    static func joins(_ message: Message, after previous: Message?) -> Bool {
        message.replyTo == nil && previous.map { $0.author == message.author && $0.isAgent == message.isAgent
            && $0.agentName == message.agentName && message.ts - $0.ts < 5 * 60 * 1000
            // In the Inbox, chat's notice and chat's summary are two lines, each with its mark.
            && SmartInbox.isNotice(author: $0.author, clientID: $0.clientID)
                == SmartInbox.isNotice(author: message.author, clientID: message.clientID)
            && Calendar.current.isDate($0.date, inSameDayAs: message.date) } ?? false
    }

    var body: some View {
        if message.tag == "call" {
            if let ring = callRinging { ringingLine(ring) } else { callLine }
        } else if message.quiet || message.tag == "reminder" || message.tag == "issue" {
            // Reminders and notices from chat: one discreet line (chat.notices).
            Text(runs > 1 ? "\(String.strippingMarkdownForPreview(message.text)) · rodou \(runs)×"
                          : String.strippingMarkdownForPreview(message.text))
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 6)
                .accessibilityIdentifier(A11y.Room.message(message.id))
        } else {
            row
        }
    }

    /// chat's summary of the day, in your smart Inbox (web InteractiveBody `brief`).
    private var brief: InboxBrief? {
        message.author == OfficialChat.author && SmartInbox.isID(model.book.id) ? InboxBrief.of(message.card) : nil
    }

    /// Yours: on the right, in the accent's bubble, without a face or a name (WhatsApp).
    private var mine: Bool { model.isMine(message) }
    /// A DM has two people: no faces and no names, as WhatsApp's.
    private var dm: Bool { model.book.isDM }

    private var row: some View {
        HStack(alignment: .top, spacing: 6) {
            if mine {
                Spacer(minLength: 56)
            } else if !dm {
                if grouped { Color.clear.frame(width: 28, height: 1) } else { faceButton(size: 28) }
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                bubble
                MessageFooter(message: message, model: model, api: api)
                // chat.under-row (web Message.svelte data-reaction-row): one 24pt row right under the message, chips
                // on the left and the faces of who saw it on the right, on the same middle; faces alone use the same
                // row, right-aligned, so they never sit on the next message. 8pt under an image or choices.
                if !message.reactions.isEmpty || !seen.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        if !message.reactions.isEmpty { reactions }
                        if !seen.isEmpty {
                            Spacer(minLength: 0)
                            SeenFaces(faces: seen, model: model)
                        }
                    }
                    .frame(minHeight: 24)
                    .padding(.top, message.files.isEmpty && message.options == nil ? 0 : 4)
                }
                // room-sidebar.thread-cards: the thread this message started.
                if let epic = model.epics.first(where: { $0.fromMsg == message.id }) {
                    threadCard(epic)
                }
            }
            if !mine { Spacer(minLength: 40) }
        }
        .padding(.horizontal, 10)
        // chat.under-row (web Message.svelte): a new group starts 24pt under the previous message's last line, its text
        // or its under-row (web mt-5 + pt-1, with this row's 2pt foot); a follow-up of the same author has no gap of
        // its own (web pt-0), only that 2pt foot, so two bubbles never fuse.
        .padding(.top, grouped ? 0 : 22)
        .padding(.bottom, 2)
        .offset(x: -dragX)
        .overlay(alignment: .trailing) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(Theme.mutedForeground)
                .opacity(Double(min(dragX / 60, 1)))
                .padding(.trailing, 8)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        // Swipe left to reply (chat.swipe-reply). Horizontal only, so the
        // timeline still scrolls: a SwiftUI drag on every row took the scroll
        // on iOS 18+, so there it's a pan that begins only when the move is sideways.
        .swipeToReply(enabled: !model.book.isChatChannel, dragX: $dragX) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onReply()
        } settle: {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.25)) { dragX = 0 }
        }
        .background {
            // chat.scroll-anchor: the message a link pointed to, lit for a moment.
            if model.focus == message.id { Color(hex: 0xFFE89A).opacity(0.35) }
            else if let attention {
                // web Message.svelte: border-l-2 + a 10% tint, orange for a wait on you, purple for a mention.
                let tint = attention == .wait ? Theme.warning : Theme.special
                tint.opacity(0.13).overlay(alignment: .leading) { tint.frame(width: 2) }
            }
        }
        .liftedPreview(top: grouped ? 0 : 6, fill: Theme.wallpaper)
        // chat.message-actions (web MessageActions.svelte): reagir, responder, copiar, criar ou abrir a thread,
        // selecionar/encaminhar, histórico (dono da sala), editar (as suas) e apagar (as suas e as dos seus agents).
        .contextMenu {
            MessageMenu(
                canReply: !model.book.isChatChannel,
                canThread: !model.book.isChatChannel && model.thread == RoomModel.main && model.threadStarted(by: message) == nil,
                threadOpen: !model.book.isChatChannel && model.threadStarted(by: message) != nil,
                hasHistory: !model.book.isChatChannel && model.canSeeHistory(message),
                canEdit: !model.book.isChatChannel && model.isMine(message) && !message.deleted,
                canDelete: model.canDelete(message),
                act: act
            )
            .equatable()
        }
        .confirmationDialog("Apagar mensagem?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { Task { await model.delete(message) } }
                .accessibilityIdentifier(A11y.Room.confirmDelete)
        }
        .overlay(alignment: .leading) {
            // Selection mode only: a tap anywhere on the row picks it. Outside it
            // there is no tap catcher, so the long-press menu stays reachable.
            if model.selecting {
                ZStack(alignment: .leading) {
                    Color.clear.contentShape(Rectangle())
                    Image(systemName: model.selected.contains(message.id) ? "checkmark.circle.fill" : "circle")
                        .font(.inter(.title3)).foregroundStyle(model.selected.contains(message.id) ? Theme.link : Theme.mutedForeground)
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

    /// WhatsApp's bubble: the quote, the name (others, in a room), the message, and the time with ✓✓ in its corner.
    /// The first of a run has the tail, on the top corner by the sender's side.
    private var bubble: some View {
        VStack(alignment: .trailing, spacing: 2) {
            VStack(alignment: .leading, spacing: 4) {
                if let quoted = message.replyTo {
                    quote(quoted)
                }
                if !grouped, !mine, !dm {
                    HStack(spacing: 6) {
                        // The name opens the same card as the face (web CardPopover on the author's name).
                        Text(model.name(of: message)).font(.inter(size: 14, weight: .semibold))
                            .foregroundStyle(message.isAgent && !message.isBot ? Theme.agentName(message.via) : Theme.person(message.author))
                            .onTapGesture(perform: openCard)
                        if message.isBot {
                            BotTag().accessibilityIdentifier(A11y.Room.botTag(message.id))
                        }
                    }
                }
                // "via Decochat for iOS": the app it was sent from, when its author shows it.
                if !grouped, let via = message.viaLine {
                    Text(verbatim: via).font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1).truncationMode(.tail)
                        .accessibilityIdentifier(A11y.Room.sentVia(message.id))
                }
                content
            }
            HStack(spacing: 3) {
                chatMark
                Text(message.date, format: .dateTime.hour().minute())
                if mine { checks }
            }
            .font(.inter(size: 11)).monospacedDigit().foregroundStyle(Theme.mutedForeground)
            // Contain: else this id would hide the ✓✓'s own.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.stamp(message.id))
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 5)
        .background(Bubble(tail: grouped ? nil : mine ? .trailing : .leading).fill(mine ? Theme.bubbleMine : Theme.bubble)
            .shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.bubble(message.id))
    }

    /// inbox.chat-room (web Message.svelte chatMark): in the Inbox, chat's notice has "Aviso oficial"; chat's other
    /// lines there (the summary) have "só você vê" with a lock.
    @ViewBuilder private var chatMark: some View {
        switch SmartInbox.mark(roomID: model.book.id, author: message.author, clientID: message.clientID, tag: message.tag) {
        case .notice:
            DecoBadge("Aviso oficial", tone: .lime, icon: "bell", size: .sm)
                .accessibilityIdentifier(A11y.Room.chatNotice(message.id))
        case .mine:
            DecoBadge("só você vê", tone: .muted, icon: "lock", size: .sm)
                .accessibilityIdentifier(A11y.Room.chatPrivate(message.id))
        case nil:
            EmptyView()
        }
    }

    /// ✓✓ on yours: the accent once someone read it (chat.receipts), grey before.
    private var checks: some View {
        let read = !model.readers(of: message).isEmpty
        return HStack(spacing: -6) {
            Image(systemName: "checkmark")
            Image(systemName: "checkmark")
        }
        .font(.inter(size: 9, weight: .bold))
        .foregroundStyle(read ? Theme.unread : Theme.mutedForeground)
        .accessibilityLabel(read ? Text("Lida") : Text("Enviada"))
        .accessibilityIdentifier(read ? A11y.Room.checksRead(message.id) : A11y.Room.checksSent(message.id))
    }

    private func act(_ action: MessageMenu.Action) {
        // The menu may have been open for a while: act on the message as it is now.
        let message = model.message(self.message.id) ?? self.message
        switch action {
        case let .react(emoji): model.react(message.id, emoji)
        case .emoji: onEmoji()
        case .reply: onReply()
        case .copyText: UIPasteboard.general.string = message.text
        case .copyLink: UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)#m\(message.id)"
        case .thread: Task { await model.createThread(from: message) }
        case .openThread: if let epic = model.threadStarted(by: message) { model.open(epic.id) }
        case .select: model.selecting = true; model.selected = [message.id]
        case .forward: onForward()
        case .history: Task { await model.askHistory(message) }
        case .edit: model.startEditing(message)
        case .delete: confirmDelete = true
        }
    }

    @ViewBuilder private var content: some View {
        if message.deleted {
            Text("Mensagem apagada").italic().foregroundStyle(Theme.mutedForeground)
        } else if let note = model.typing[message.id], message.text.isEmpty {
            // An agent's placeholder until its text arrives.
            HStack(spacing: 6) { Spinner().controlSize(.mini); Text(note) }
                .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
        } else {
            MessageFold(enabled: model.editing?.id != message.id && !model.selecting && brief == nil) {
            VStack(alignment: .leading, spacing: 4) {
                if let id = message.poll, let poll = model.polls[id] {
                    PollView(poll: poll, model: model)
                }
                // chat's summary of the day in your Inbox (web InteractiveBody): InboxBriefView draws it, with its own
                // greeting; its card and its text are for the other clients (web Message.svelte briefMessage).
                if let brief {
                    InboxBriefView(message: message, brief: brief, room: model.book.id, api: api) { book, thread in
                        let query = thread == RoomModel.main ? "" : "?t=\(thread)"
                        if let url = URL(string: "https://chat.decocms.com/b/\(book)\(query)") { openURL(url) }
                    }
                } else if message.author == OfficialChat.author, SmartInbox.isID(model.book.id), let track = BroadcastTrack.of(message.card) {
                    BroadcastTrackCard(track: track, api: api) { book, thread in
                        if let url = URL(string: "https://chat.decocms.com/b/\(book)?t=\(thread)") { openURL(url) }
                    }
                } else if message.card != nil {
                    CardView(message: message, model: model, api: api)
                }
                if !message.text.isEmpty, brief == nil {
                    MarkdownText(text: message.text)
                }
                if let choices = message.options {
                    ChoicesView(message: message, choices: choices, model: model)
                }
                ForEach(message.files, id: \.id) { file in
                    if file.embed == true {
                        EmbedView(file: file, model: model, api: api)
                    } else if file.type.hasPrefix("audio/") {
                        AudioChip(file: file, room: model.book.id, api: api)
                    } else if file.type.hasPrefix("video/") {
                        VideoChip(file: file, room: model.book.id, api: api) { onFile(file) }
                    } else if AppShareLink.appName(file.name, type: file.type) != nil {
                        HStack(spacing: 6) {
                            FileChip(file: file, room: model.book.id) { onFile(file) }
                            AppShareButton(file: file.id, model: model, api: api, placement: "message")
                        }
                    } else {
                        FileChip(file: file, room: model.book.id) { onFile(file) }
                    }
                }
                // rich-text.tweet-cards: a card for each post on X the text links to (at most 2), not while editing.
                if !message.text.isEmpty, model.editing?.id != message.id {
                    ForEach(Tweets.ids(message.text), id: \.self) { TweetCard(id: $0, api: api) }
                }
                if message.edited {
                    Text("(editada)").font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground)
                }
            }
            }
        }
    }

    /// The card of the thread this message started (web ThreadCards.svelte). A broadcast's card in its recipient's DM
    /// also carries "Marcar como feito" (or "Ciente") while it is pending (web #1449): the same command as the thread's
    /// card (RoomModel.markBroadcastDone), drawn done at once. A tap elsewhere on the card still opens the thread.
    @ViewBuilder
    private func threadCard(_ epic: Epic) -> some View {
        let broadcast = Broadcast.card(epic, me: model.me)
        VStack(alignment: .leading, spacing: 0) {
            Button { onThread(epic.id) } label: {
                HStack(spacing: 12) {
                    // A broadcast's thread has no owner: its sender's face.
                    let face = epic.broadcast?.sender ?? epic.owner ?? message.author
                    Avatar(email: face, name: model.displayName(face), photoVersion: model.avatars[face], size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        // room-sidebar.thread-card-news (web ThreadCards.svelte): "N novas" at the end of the title
                        // line, only on a thread you follow; the DS badge (lime, sm) with lime text.
                        let news = cardNews(epic)
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                            Text(epic.title).font(.inter(size: 14, weight: .medium)).foregroundStyle(Theme.foreground)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if news > 0 {
                                DecoBadge(Text(verbatim: ThreadCardNews.label(news)).foregroundStyle(Theme.brandLimeText),
                                          tone: .lime, size: .sm)
                                    .fixedSize()
                                    .accessibilityIdentifier(A11y.Room.threadCardNews(epic.id))
                            }
                        }
                        // A broadcast's thread (in a DM, this card is the way into it): its own line.
                        if let broadcast {
                            Text(Broadcast.threadCardLine(broadcast)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .accessibilityIdentifier(A11y.Room.broadcastCard + ".line")
                        }
                        Text(threadLine(epic)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer(minLength: 0)
                    DecoIcon("arrow-right", size: 14).foregroundStyle(Theme.mutedForeground)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(A11y.Room.threadCard(epic.id))
            // Its recipient's button, under the card's lines (beside the card's button, not in it). The sender has none.
            if let broadcast, broadcast.mine, !broadcast.done {
                Button {
                    Task { await model.markBroadcastDone(epic.id) }
                } label: {
                    Label(Broadcast.doneLabel(broadcast.mode), image: "Icon-check").font(.inter(.subheadline).weight(.medium))
                }
                .buttonStyle(.deco)
                .controlSize(.small)
                .padding(.leading, 56)
                .padding(.bottom, 12)
                .accessibilityIdentifier(A11y.Room.broadcastCardDone(epic.id))
            }
            if let broadcast, broadcast.mine, !broadcast.done, model.broadcastFailed == epic.id {
                FailureLine(text: BroadcastCardView.failure) { Task { await model.markBroadcastDone(epic.id) } }
                    .padding(.leading, 56).padding(.bottom, 12)
            }
        }
        .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.card))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14))
        // web ThreadCards.svelte ThreadMenu: the link; "Renomear thread" and the read item; "Não tenho interesse"; "Deletar thread" (via "card"), after a
        // divider. No status nor Webhooks on the card. Over the row's own menu.
        .contextMenu {
            Button {
                UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)?t=\(epic.id)"
            } label: { Label("Copiar link da thread", image: "Icon-link-01") }
            .accessibilityIdentifier(A11y.Room.threadCardCopyLink(epic.id))
            ThreadMenuItems(model: model, id: epic.id, renamable: model.canRename(epic),
                            renameID: A11y.Room.threadCardRename(epic.id), readID: A11y.Room.threadCardRead(epic.id))
            if model.canDismiss(epic) {
                Button { Task { await model.dismissThread(epic.id) } } label: {
                    Label("Não tenho interesse", image: "Icon-bell-off-01")
                }
                .accessibilityIdentifier(A11y.Room.threadCardDismiss(epic.id))
            }
            if model.canKill(epic) {
                Divider()
                Button(role: .destructive) { Task { await model.killThread(epic.id, via: "card") } } label: {
                    Label("Deletar thread", image: "Icon-trash-01")
                }
                .accessibilityIdentifier(A11y.Room.threadCardKill(epic.id))
            }
        }
    }

    /// "✓ concluído · 2/5 tarefas · 3 respostas" (web ThreadCards).
    private func threadLine(_ epic: Epic) -> String {
        var parts: [String] = []
        // A broadcast's state is on its own line (web ThreadCards): no "concluído" nor tasks here.
        if epic.isDone, epic.broadcast == nil { parts.append(String(localized: "✓ concluído")) }
        if !epic.tasks.isEmpty, epic.broadcast == nil { parts.append(String(localized: "\(epic.tasksDone)/\(epic.tasks.count) tarefas")) }
        let replies = model.counts[epic.id] ?? 0
        parts.append(replies == 1 ? String(localized: "1 resposta") : String(localized: "\(replies) respostas"))
        return parts.joined(separator: " · ")
    }

    /// A face or a name: the person's card (profile.person-card), an agent's or a bot's own card (web CardPopover).
    private func openCard() {
        if (message.isAgent || message.isBot) && message.author != OfficialChat.author { onAgent(message) } else { onPerson(message.author) }
    }

    /// A tap on a face opens the person's card (profile.person-card).
    private func faceButton(size: CGFloat) -> some View {
        Button(action: openCard) { face(size: size) }
            .buttonStyle(.plain)
            .accessibilityLabel(model.displayName(message.author))
            .accessibilityIdentifier(A11y.Room.avatar(message.id))
    }

    /// A person's round face; an agent's tile in its model's colour with the face of the person it works for on the
    /// corner (web Message.svelte). At 28 (stacked) the tile scales: corner 10, ✻ 14, the person's face 14, 4 out.
    @ViewBuilder private func face(size: CGFloat) -> some View {
        let small = size < 40
        if message.author == OfficialChat.author {
            OfficialChatFace(size: size)
        } else if message.isBot {
            HookFace(path: message.botPicturePath(room: model.book.id), size: size)
        } else if message.isAgent {
            // The agent's own picture in its tile when it has one (agent-avatar), else its colour and ✻.
            HookFace(path: model.agentPicturePath(message), size: size) {
                AgentTile(via: message.via, size: size)
            }
            .overlay(alignment: .bottomTrailing) {
                Avatar(email: message.author, name: model.displayName(message.author),
                       photoVersion: model.avatars[message.author], size: small ? 14 : 20)
                    .overlay(Circle().stroke(Theme.background, lineWidth: small ? 1.5 : 2))
                    .offset(x: small ? 4 : 6, y: small ? 4 : 6)
            }
        } else {
            Avatar(email: message.author, name: model.displayName(message.author),
                   photoVersion: model.avatars[message.author], size: size)
        }
    }

    /// The message it answers, as WhatsApp's: a tinted block in the bubble with a bar in its author's colour, the name and
    /// the start of its text. A tap scrolls there (chat.reply).
    private func quote(_ id: Int) -> some View {
        let original = model.message(id)
        let color = original.map { $0.isAgent && !$0.isBot ? Theme.agentName($0.via) : Theme.person($0.author) } ?? Theme.mutedForeground
        return Button { onQuote(id) } label: {
            HStack(spacing: 0) {
                Rectangle().fill(color).frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(original.map { model.name(of: $0) } ?? String(localized: "Mensagem"))
                        .font(.inter(size: 13, weight: .semibold)).foregroundStyle(color).lineLimit(1)
                    Text(original.map { String.quotePreview($0.text) } ?? String(localized: "mensagem anterior"))
                        .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                Spacer(minLength: 0)
            }
            .background(Theme.foreground.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(A11y.Room.quote(message.id))
    }

    /// Emoji chips with counts; yours highlighted; a tap toggles (chat.reactions).
    private var reactions: some View {
        HStack(spacing: 4) {
            ForEach(message.reactions.keys.sorted(), id: \.self) { emoji in
                let who = message.reactions[emoji] ?? []
                let mine = model.me.map(who.contains) ?? false
                Button { model.react(message.id, emoji) } label: {
                    HStack(spacing: 6) {
                        Text(emoji).font(.inter(size: 15))
                        Text(verbatim: "\(who.count)").font(.inter(.caption).weight(.medium)).monospacedDigit()
                            .foregroundStyle(mine ? Theme.unread : Theme.mutedForeground)
                    }
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Capsule().fill(mine ? Theme.unread.opacity(0.15) : Theme.muted))
                    .overlay(Capsule().stroke(mine ? Theme.unread.opacity(0.6) : .clear))
                }
                .buttonStyle(.plain)
                // system.unconfirmed: a refused toggle rolled back; the chip shakes (web optimisticReactions.ts).
                .modifier(ChipShake(on: model.shakingReactions[ReactionOverlay.Key(id: message.id, emoji: emoji)] != nil))
                .contextMenu { ForEach(who, id: \.self) { Text(model.displayName($0.replacingOccurrences(of: "#agent", with: ""))) } }
                .accessibilityLabel(mine ? "\(emoji) \(who.count), sua reação" : "\(emoji) \(who.count)")
                .accessibilityIdentifier(A11y.Room.reaction(message.id, emoji))
            }
        }
    }
}

/// A reaction chip the room refused shakes for its 600 ms (web optimisticReactions.ts REACTION_SHAKE_MS).
private struct ChipShake: ViewModifier {
    let on: Bool
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(ShakeEffect(phase: phase))
            .onChange(of: on) { _, on in
                guard on else { return }
                phase = 0
                withAnimation(.linear(duration: 0.6)) { phase = 4 }
            }
    }
}

private struct ShakeEffect: GeometryEffect {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 4 * sin(phase * .pi * 2), y: 0))
    }
}

/// A message's long-press menu (chat.message-actions). Equatable so an open menu is left alone while the room changes:
/// the row redraws on every event (typing, receipts, a new message), and each time SwiftUI replaced the menu's items,
/// which faded them out and in and dropped the touch that was on them.
private struct MessageMenu: View, Equatable {
    enum Action { case react(String), emoji, reply, copyText, copyLink, thread, openThread, select, forward, history, edit, delete }

    let canReply: Bool
    let canThread: Bool
    /// The message already started a thread: "Abrir thread" instead of "Criar thread" (web Message.svelte, threadOpen).
    let threadOpen: Bool
    let hasHistory: Bool
    let canEdit: Bool
    let canDelete: Bool
    let act: (Action) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.canReply == b.canReply && a.canThread == b.canThread && a.threadOpen == b.threadOpen && a.hasHistory == b.hasHistory && a.canEdit == b.canEdit
            && a.canDelete == b.canDelete
    }

    var body: some View {
        ControlGroup {
            ForEach(MessageRow.quickReactions.prefix(3), id: \.self) { emoji in
                Button(emoji) { act(.react(emoji)) }
            }
            Button { act(.emoji) } label: { Label("Escolher emoji", image: "Icon-face-smile") }
        }
        // Four in one row; the default style fits three and wraps. (iOS drops identifiers in here: tests go by label.)
        .controlGroupStyle(.compactMenu)
        if canReply {
            Button { act(.reply) } label: { Label("Responder", systemImage: "arrowshape.turn.up.left") }
                .accessibilityIdentifier(A11y.Room.actionReply)
        }
        Button { act(.copyText) } label: { Label("Copiar texto", image: "Icon-copy-01") }
            .accessibilityIdentifier(A11y.Room.actionCopyText)
        Button { act(.copyLink) } label: { Label("Copiar link", image: "Icon-link-01") }
            .accessibilityIdentifier(A11y.Room.actionCopyLink)
        if canThread {
            Button { act(.thread) } label: { Label("Criar thread", systemImage: "bubble.left.and.text.bubble.right") }
                .accessibilityIdentifier(A11y.Room.actionThread)
        } else if threadOpen {
            Button { act(.openThread) } label: { Label("Abrir thread", systemImage: "bubble.left.and.text.bubble.right") }
                .accessibilityIdentifier(A11y.Room.actionOpenThread)
        }
        Button { act(.select) } label: { Label("Selecionar", image: "Icon-check-circle") }
            .accessibilityIdentifier(A11y.Room.actionSelect)
        Button { act(.forward) } label: { Label("Encaminhar", systemImage: "arrowshape.turn.up.right") }
            .accessibilityIdentifier(A11y.Room.actionForward)
        if hasHistory {
            Button { act(.history) } label: { Label("Histórico", systemImage: "clock.arrow.circlepath") }
                .accessibilityIdentifier(A11y.Interactive.actionHistory)
        }
        if canEdit {
            Button { act(.edit) } label: { Label("Editar", image: "Icon-pencil-01") }
                .accessibilityIdentifier(A11y.Room.actionEdit)
        }
        if canDelete {
            Button(role: .destructive) { act(.delete) } label: { Label("Apagar", image: "Icon-trash-01") }
                .accessibilityIdentifier(A11y.Room.actionDelete)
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
                        RoundedRectangle(cornerRadius: 10).fill(Theme.muted).overlay(Spinner())
                    }
                }
                .frame(maxWidth: 240, maxHeight: 240)
                .frame(width: 240, height: image.map { min(240, 240 * $0.size.height / max($0.size.width, 1)) } ?? 160)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                // Web AttachmentCard: a tile, the name, the kind.
                HStack(spacing: 12) {
                    Image(systemName: file.type.contains("pdf") ? "doc.richtext" : file.type.contains("html") ? "app" : "doc")
                        .font(.inter(size: 18)).foregroundStyle(Theme.mutedForeground)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.input))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name).font(.inter(size: 15)).lineLimit(1)
                        Text(file.name.split(separator: ".").last.map { $0.uppercased() } ?? "")
                            .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8).padding(.trailing, 4)
                .frame(maxWidth: 448)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.secondaryHover))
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
    /// The call is on: its line still says "iniciou" and someone (not the recorder) is in it (web CallLine.svelte `on`).
    private var callOn: Bool {
        CallPlan.isOngoing(message.text) && model.callPeers.contains { !$0.isRecorder }
    }

    /// web CallLine.svelte `ring`: the room's ring is to me, from this line's author, not over yet, and the call is on.
    private var callRinging: CallRing? {
        guard let ring = model.callRing, let me = model.me, ring.to == me, ring.from == message.author,
              ring.until > ringNow, callOn else { return nil }
        return ring
    }

    /// chat.call-lines (web CallLine.svelte data-call-ringing): while a DM's call rings you, its line is the ringing
    /// block: the caller's face pulsing, the name, "Ligando para você…", then Recusar and Atender (Atender joins, as
    /// "Entrar na call" does).
    private func ringingLine(_ ring: CallRing) -> some View {
        HStack(spacing: 12) {
            Avatar(email: ring.from, name: model.displayName(ring.from), photoVersion: model.avatars[ring.from], size: 40)
                .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.5]) { face, opacity in face.opacity(opacity) } animation: { _ in
                    .easeInOut(duration: 1)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayName(ring.from)).font(.inter(.subheadline).weight(.medium)).foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Text("Ligando para você…").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDeclineCall) {
                Image(systemName: "phone.down.fill").font(.inter(size: 16)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(Circle().fill(Theme.destructive))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Recusar").accessibilityIdentifier(A11y.Call.lineDecline(message.id))
            Button(action: onJoinCall) {
                Image(systemName: "phone.fill").font(.inter(size: 16)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(Circle().fill(Theme.success))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Atender").accessibilityIdentifier(A11y.Call.lineAnswer(message.id))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
        .padding(.horizontal, 12).padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Call.ringing(message.id))
        .task(id: ring.until) {
            let wait = ring.until - Date().timeIntervalSince1970 * 1000 + 50
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000)) }
            if !Task.isCancelled { ringNow = Date().timeIntervalSince1970 * 1000 }
        }
    }

    /// chat.call-lines (web CallLine.svelte): a phone on green (grey when nobody answered), who and what, the time; and
    /// Entrar while the call is on and you're not in it.
    private var callLine: some View {
        HStack(spacing: 12) {
            let missed = CallPlan.isMissed(message.text)
            Image(systemName: "phone.fill").font(.inter(size: 14))
                .foregroundStyle(missed ? Theme.mutedForeground : .white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(missed ? Theme.muted : Theme.success))
                .accessibilityHidden(true)
            (callSentence + Text(verbatim: " ") + Text(message.date, format: .dateTime.hour().minute()).font(.inter(.caption)))
                .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(A11y.Interactive.call(message.id))
            if CallPlan.isOngoing(message.text),
               model.callPeers.contains(where: { !$0.isRecorder && $0.email != model.me }),
               !(CallHub.shared.call?.room == model.book.id && CallHub.shared.inCall) {
                Button("Entrar na call", action: onJoinCall)
                    .font(.inter(.subheadline).weight(.medium)).buttonStyle(.deco(.success))
                    .controlSize(.small)
                    .accessibilityIdentifier(A11y.Call.line(message.id))
            }
        }
        .padding(.horizontal, 28).padding(.top, 12).padding(.vertical, 4)
    }

    private var callSentence: Text {
        let mine = message.author == model.me
        func name(_ email: String) -> Text {
            Text(model.displayName(email).split(separator: " ").first.map(String.init) ?? email)
                .fontWeight(.medium).foregroundStyle(Theme.foreground)
        }
        if CallPlan.isMissed(message.text) {
            return mine ? Text("\(name(model.members.first { $0 != message.author } ?? "")) não atendeu.")
                : Text("Você perdeu uma call de \(name(message.author)).")
        }
        // "Você" in bold too, as web bolds whoever started it.
        let starter = mine ? Text("Você").fontWeight(.medium).foregroundStyle(Theme.foreground) : name(message.author)
        let started = Text("\(starter) iniciou uma call.")
        guard !CallPlan.isOngoing(message.text) else { return started }
        guard let range = message.text.range(of: #"\d+ min"#, options: .regularExpression) else { return Text(verbatim: message.text) }
        return started + Text(verbatim: " · ") + Text("Call de \(String(message.text[range]))")
    }
}

/// files.inline-video: a video plays right in the message (web Attachments.svelte `<video controls>`): a tile with ▶,
/// fetched with your session on the first tap, then the system player in place, at most 420 × 320 as on the web. Its
/// name under it opens it in the viewer.
struct VideoChip: View {
    let file: Message.File
    let room: String
    let api: ChatAPI
    let open: () -> Void
    @State private var player: AVPlayer?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    Button { Task { await play() } } label: {
                        ZStack {
                            Rectangle().fill(Color.black)
                            if loading { Spinner().foregroundStyle(.white) } else {
                                Image(systemName: "play.fill").font(.inter(.title2)).foregroundStyle(.white)
                                    .frame(width: 52, height: 52).background(Circle().fill(.white.opacity(0.2)))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Tocar"))
                    .accessibilityIdentifier(A11y.Room.videoPlay(file.id))
                }
            }
            .frame(maxWidth: 420).frame(height: 236)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border, lineWidth: 1))
            Button(action: open) {
                Text(file.name).font(.inter(.caption)).underline().foregroundStyle(Theme.foreground).lineLimit(2)
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.file(file.id))
        .onDisappear { player?.pause() }
    }

    private func play() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        guard let url = try? await FileDownload.local(file, room: room, api: api) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let player = AVPlayer(url: url)
        self.player = player
        player.play()
    }
}

/// chat.attachments: audio plays right in the message — play/pause, where it
/// is, how long. Fetched once with your session, then played from the device.
struct AudioChip: View {
    let file: Message.File
    let room: String
    let api: ChatAPI
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var loading = false
    @State private var progress: Double = 0

    var body: some View {
        HStack(spacing: 10) {
            Button { Task { await toggle() } } label: {
                Group {
                    if loading { Spinner() } else { Image(systemName: playing ? "pause.fill" : "play.fill") }
                }
                .font(.inter(.body)).frame(width: 36, height: 36)
                .background(Circle().fill(Theme.primary)).foregroundStyle(Theme.primaryForeground)
            }
            .accessibilityLabel(playing ? "Pausar" : "Tocar")
            .accessibilityIdentifier(A11y.Room.audioPlay(file.id))
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name).font(.inter(.subheadline)).lineLimit(1)
                // ds.slider (web Slider.svelte): where it plays, and dragging it seeks.
                DecoSlider(value: Binding(get: { progress }, set: { value in
                    progress = value
                    if let player { player.currentTime = value * player.duration }
                }))
                .disabled(player == nil)
                .accessibilityLabel(Text("Posição"))
                Text(time).font(.inter(.caption2)).monospacedDigit().foregroundStyle(Theme.mutedForeground)
            }
        }
        .padding(8).padding(.trailing, 4)
        .frame(maxWidth: 448)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.secondaryHover))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.file(file.id))
        .task(id: playing) {
            while playing, !Task.isCancelled {
                if let player {
                    progress = player.duration > 0 ? player.currentTime / player.duration : 0
                    if !player.isPlaying { playing = false; if progress > 0.98 { progress = 0 } }
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        .onDisappear { player?.pause(); playing = false }
    }

    private var time: String {
        guard let player else { return "–:––" }
        let shown = playing || progress > 0 ? player.currentTime : player.duration
        return String(format: "%d:%02d", Int(shown) / 60, Int(shown) % 60)
    }

    private func toggle() async {
        if let player {
            if playing { player.pause(); playing = false } else { player.play(); playing = true }
            return
        }
        loading = true
        defer { loading = false }
        guard let url = try? await FileDownload.local(file, room: room, api: api),
              let made = try? AVAudioPlayer(contentsOf: url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = made
        made.play()
        playing = true
    }
}

extension View {
    /// What a long press lifts: without a background of its own a view is lifted see-through, its text over its
    /// neighbours'. Opaque, with rounded corners. Goes right before `.contextMenu`.
    func liftedPreview(top: CGFloat = 0, fill: Color = Theme.background) -> some View {
        background(fill)
            .contentShape(.contextMenuPreview, LiftedShape(top: top))
    }

    @ViewBuilder func swipeToReply(enabled: Bool, dragX: Binding<CGFloat>, reply: @escaping () -> Void, settle: @escaping () -> Void) -> some View {
        if !enabled {
            self
        } else if #available(iOS 18, *) {
            gesture(SideSwipe(dragX: dragX, reply: reply, settle: settle))
        } else {
            simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        dragX.wrappedValue = max(0, min(-value.translation.width, 90))
                    }
                    .onEnded { value in
                        let offset = value.translation
                        if offset.width <= -60, -offset.width > abs(offset.height) * 1.5 { reply() }
                        settle()
                    }
            )
        }
    }
}

/// A rounded rectangle a little inside the view's sides, `top` below its top edge (a row's space above it). A message
/// longer than the screen lifts its start only: whole, iOS shrinks it to an unreadable strip to fit beside the menu.
private struct LiftedShape: Shape {
    let top: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: CGRect(x: rect.minX + 12, y: rect.minY + top, width: rect.width - 24, height: min(rect.height - top, 420)),
             cornerRadius: 18, style: .continuous)
    }
}

/// A pan that only begins leftwards and mostly sideways, so a vertical drag
/// stays the scroll view's.
@available(iOS 18, *)
struct SideSwipe: UIGestureRecognizerRepresentable {
    @Binding var dragX: CGFloat
    let reply: () -> Void
    let settle: () -> Void

    func makeCoordinator(converter _: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context _: Context) {
        let x = pan.translation(in: pan.view?.window).x
        switch pan.state {
        case .changed: dragX = max(0, min(-x, 90))
        case .ended:
            if x <= -60 { reply() }
            settle()
        case .cancelled, .failed: settle()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let offset = pan.translation(in: pan.view?.window)
            return offset.x < 0 && -offset.x > abs(offset.y) * 1.5
        }
    }
}

/// A webhook's picture (web HookAvatar): its own image, else a plain tile; no person in the corner.
struct HookFace<Placeholder: View>: View {
    let path: String?
    var size: CGFloat = 40
    @ViewBuilder var placeholder: Placeholder
    @State private var picture = PathImage<UIImage>()

    var body: some View {
        ZStack {
            if let image = picture.image(for: path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size < 40 ? 10 : 14))
        .task(id: path) {
            guard !Task.isCancelled else { return }
            guard let path, !HomeModel.usesSampleData else {
                picture.set(nil, for: nil)
                return
            }
            let images = RemoteImages.shared
            let cached = images.cached(path)
            picture.set(cached, for: path)
            if cached == nil {
                let image = await images.load(path)
                picture.set(image, for: path)
            }
        }
    }
}

extension HookFace where Placeholder == AnyView {
    /// A bot without a picture: a plain tile.
    init(path: String?, size: CGFloat = 40) {
        self.init(path: path, size: size) {
            AnyView(ZStack {
                Theme.muted
                Image(systemName: "bolt.horizontal.fill").foregroundStyle(Theme.mutedForeground)
            })
        }
    }
}

/// A message bubble: rounded, and the first of a run with a small tail out of its top corner on the sender's side.
struct Bubble: Shape {
    enum Side { case leading, trailing }
    let tail: Side?

    func path(in rect: CGRect) -> Path {
        let lead: CGFloat = tail == .leading ? 0 : 12, trail: CGFloat = tail == .trailing ? 0 : 12
        var path = UnevenRoundedRectangle(topLeadingRadius: lead, bottomLeadingRadius: 12, bottomTrailingRadius: 12,
                                          topTrailingRadius: trail, style: .continuous).path(in: rect)
        guard let tail else { return path }
        // The ear: a small triangle out of the square corner, its outer edge slightly curved.
        let x = tail == .leading ? rect.minX : rect.maxX, out: CGFloat = tail == .leading ? -8 : 8
        var ear = Path()
        ear.move(to: CGPoint(x: x, y: rect.minY))
        ear.addLine(to: CGPoint(x: x + out, y: rect.minY))
        ear.addQuadCurve(to: CGPoint(x: x, y: rect.minY + 12), control: CGPoint(x: x + out * 0.15, y: rect.minY + 3))
        ear.closeSubpath()
        path.addPath(ear)
        return path
    }
}
