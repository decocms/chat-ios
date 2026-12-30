import SwiftUI

/// web threadInbox.ts `waitAsk` / `inboxAsk`: what a thread's waits ask of you. The kind is the wait's ref (b, a, m, t,
/// c), else a thread of yours that waits to be closed or stood still (an urgent `e` wait: close, stale); `u` (unread
/// only) and a calm `e` ask nothing. Questions and blockers are high, requests, reviews and broadcasts medium, close
/// and stale low; the most urgent one shows (then the newest), with how many more (`more`). No pill: the priority only
/// orders (web ThreadInbox.svelte askView, chat#1355).
struct InboxRequest {
    enum Kind { case blocked, question, ask, review, broadcast, stale, close }

    let wait: Me.Wait
    let kind: Kind
    var more = 0

    var rank: Int {
        switch kind {
        case .blocked, .question: 0
        case .ask, .review, .broadcast: 1
        case .stale, .close: 2
        }
    }

    init?(_ wait: Me.Wait) {
        switch wait.ref.prefix(1) {
        case "b": kind = .blocked
        case "a": kind = .question
        case "m": kind = .ask
        case "t": kind = .review
        case "c": kind = .broadcast
        default:
            guard Self.urgentThreadWait(wait) else { return nil }
            kind = wait.author == "ai" ? .stale : .close
        }
        self.wait = wait
    }

    static func best(for item: InboxThread, in waits: [Me.Wait]) -> Self? {
        let asks = waits.filter { $0.book_id == item.book_id && $0.thread == item.thread }.compactMap(Self.init)
            .sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.wait.ts > $1.wait.ts }
        guard var first = asks.first else { return nil }
        first.more = asks.count - 1
        return first
    }

    /// Who asks, by name (web `asker`): a request's or a broadcast's person, never the AI.
    var who: String? {
        guard kind == .ask || kind == .broadcast, let author = wait.author, !author.isEmpty, author != "ai" else { return nil }
        if let name = wait.author_name, !name.isEmpty { return name }
        return author.split(separator: "@").first.map(String.init) ?? author
    }

    /// Why the row is here, in place of its preview ("Ana pede algo a você", "Pronta pra fechar").
    var reason: String {
        switch kind {
        case .blocked: String(localized: "Seu agent está parado no terminal")
        case .question: String(localized: "Seu agent pergunta")
        case .ask: who.map { String(localized: "\($0) pede algo a você") } ?? String(localized: "Pedem algo a você")
        case .review: String(localized: "Sua tarefa está em revisão")
        case .broadcast: Broadcast.waitLabel(wait) ?? String(localized: "Comunicado de \(who ?? "")")
        case .stale: String(localized: "Parada há 3 dias")
        case .close: String(localized: "Pronta pra fechar")
        }
    }

    /// What you do next, with " · e mais N" when other asks wait in the thread.
    var next: String {
        let next: String = switch kind {
        case .blocked: String(localized: "Responder ao agent no terminal")
        case .question: String(localized: "Responder ao agent")
        case .ask: who.map { String(localized: "Responder a \($0)") } ?? String(localized: "Responder")
        case .review: String(localized: "Revisar a tarefa")
        case .broadcast:
            Broadcast.wait(wait)?.mode == .ack ? String(localized: "Marcar como ciente") : String(localized: "Marcar como feito")
        case .stale: String(localized: "Decidir o próximo passo")
        case .close: String(localized: "Marcar como feita")
        }
        return more > 0 ? next + " · " + String(localized: "e mais \(more)") : next
    }

    /// The ask in words (web waitAsk `text`): a thread or broadcast wait's text is machine-readable, so none; an agent's
    /// opener ("Seu agent espera você no terminal: …") goes, the reason says it.
    var text: String {
        switch kind {
        case .close, .stale, .broadcast: return ""
        default:
            let text = (wait.text ?? "").replacing(/^(?:Seu|Your) (?:agent|Claude)[^:]{0,60}:\s*/, with: "")
            return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    /// web ThreadInbox.svelte `tip`: the title, the reason, the request and the next step.
    func tip(_ title: String) -> [String] {
        [title, reason] + (text.isEmpty ? [] : ["“\(text)”"]) + [String(localized: "Próxima ação: \(next)")]
    }

    /// The message that asks you (web threadInbox.ts `waitAsk` messageId): an `m`, `a` or `b` wait's message; a review
    /// or a broadcast has none.
    var messageID: Int? {
        guard let kind = wait.ref.first, "mab".contains(kind) else { return nil }
        return Int(wait.ref.dropFirst())
    }

    /// Where the row opens (web threadInbox.ts `inboxTarget`): a task of yours in review opens at the agent's message that
    /// asks for the ok (its about.msg), lit (decocms/chat#1660); every other row at the thread's last read point.
    var opensAt: Int? { kind == .review ? ReviewAsk(wait.about).msg : nil }

    /// What you saw when you said "Não tenho interesse" (web `inboxDismissSeenId`): the ask's message (0 when it has
    /// none), else the thread's last line. A thread of yours that only waits to be closed or stood still (web waitAsk's
    /// "close" and "stale" asks) has an ask with no message: 0, as on the web.
    static func seenID(_ item: InboxThread, _ request: Self?, waits: [Me.Wait]) -> Int {
        if let request { return request.messageID ?? 0 }
        if waits.contains(where: { $0.book_id == item.book_id && $0.thread == item.thread && urgentThreadWait($0) }) {
            return 0
        }
        return item.last?.id ?? 0
    }

    /// shared/threadWait.ts `urgentThreadWait`: an `e` wait (a thread you own, text `status|done/total`) that is ready
    /// to close (status review) or that @vibe called stale (author "ai").
    static func urgentThreadWait(_ wait: Me.Wait) -> Bool {
        guard wait.ref.hasPrefix("e"), let text = wait.text,
              let match = text.wholeMatch(of: /(todo|doing|review)\|\d+\/\d+/) else { return false }
        return match.1 == "review" || wait.author == "ai"
    }
}

/// Pra você (inbox.threads, web ThreadInbox.svelte): every open thread that is for you across your rooms, the newest
/// first, a red number or not (`HomeModel.forYouRows`, decocms/chat#1556).
/// A tap opens the thread at its last read point, under the "N mensagens não lidas" line, as every open does (Gimenes
/// msg 3648; chat.unread-divider), not at the message that asks you; a task of yours in review opens at the agent's
/// ask, lit (`InboxRequest.opensAt`, decocms/chat#1660). Opening it reads it, here and in its room. A long press has the room's thread menu (web ThreadMenu.svelte): "Copiar link da thread", "Não tenho
/// interesse" (the row goes at once) and "Marcar como feita". `header`: what
/// waits on you outside a thread (your agent's asks, requests, invites), as over the web's list.
struct InboxList<Header: View>: View {
    let model: HomeModel
    /// The Threads tab's pill (web HomePanel `threadsPill`, decocms/chat#1564): Pra você, or one of its filters.
    var pill: InboxPill = .all
    /// The thread to open: at its last read point, or at the message to light (a review's ask).
    let open: (InboxThread, Int?) -> Void
    let dismiss: (InboxThread, Int) -> Void
    @ViewBuilder let header: Header

    var body: some View {
        let rows = model.forYouRows(pill)
        List {
            header
            ForEach(rows) { item in
                let request = InboxRequest.best(for: item, in: model.me?.waits ?? [])
                Button { open(item, request?.opensAt) } label: { InboxRow(item: item, model: model, request: request) }
                    // inbox.row-menu: the room's thread menu (web ThreadMenu.svelte via ThreadInbox `onmenu`): the
                    // link, "Não tenho interesse", "Marcar como feita" (done in its room, then out of the list).
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = "https://chat.decocms.com/b/\(item.book_id)?t=\(item.thread)"
                        } label: { Label("Copiar link da thread", image: "Icon-link-01") }
                        .accessibilityIdentifier(A11y.Inbox.copyLink)
                        Button { dismiss(item, InboxRequest.seenID(item, request, waits: model.me?.waits ?? [])) } label: {
                            Label("Não tenho interesse", image: "Icon-bell-off-01")
                        }
                        .accessibilityIdentifier(A11y.Inbox.dismiss)
                        Button { Task { await model.markDone(item) } } label: {
                            Label("Marcar como feita", image: "Icon-check-circle")
                        }
                        .accessibilityIdentifier(A11y.Inbox.markDone)
                    } preview: {
                        // inbox.priority: the web row's tooltip (title, why, the request, the next step).
                        if let request {
                            VStack(alignment: .leading, spacing: 8) {
                                let tip = request.tip(item.title)
                                Text(verbatim: tip[0]).font(.inter(.headline))
                                ForEach(Array(tip.dropFirst().enumerated()), id: \.offset) { _, line in
                                    Text(verbatim: line).lineLimit(8)
                                }
                            }
                            .padding()
                        }
                    }
                    .accessibilityIdentifier(A11y.Inbox.item(item.id))
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden)
            }
            if model.inboxNext != nil {
                Spinner().frame(maxWidth: .infinity)
                    .listRowBackground(Theme.background).listRowSeparator(.hidden)
                    // An Inbox-only page advances the cursor without adding rows. A failed read keeps the cursor.
                    .task(id: model.inboxNext) { await model.loadMoreInbox() }
                    .accessibilityIdentifier(A11y.Inbox.more)
            }
        }
        .listStyle(.plain)
        // inbox.send-to-top: a thread with a new message slides to its place (web InboxList.svelte, flipList.ts).
        .rowSlide(rows.map(\.id), scope: pill.rawValue)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.threads.isEmpty && model.inboxNext == nil {
                switch model.inboxState {
                case .loading:
                    ListSkeleton(face: 36)
                case .ready:
                    empty
                case let .failed(message):
                    // C01: what did not load, never the error's text (the raw error is in the log).
                    EmptyState(title: Text(verbatim: message),
                               icon: "wifi.exclamationmark", tone: .error) {
                        Button("Tentar de novo") { Task { await model.loadInbox() } }
                    }
                }
            }
        }
        .overlay {
            // A pill with nothing to list (web HomePanel `empty`), while Pra você has rows.
            if pill != .all, rows.isEmpty, !model.threads.isEmpty, model.inboxNext == nil { empty }
        }
        .refreshable { await model.loadInbox() }
        .accessibilityIdentifier(A11y.Inbox.list)
    }
}

extension InboxList {
    /// The empty list under each pill (web HomePanel / InboxNav `empty`).
    fileprivate var empty: some View {
        Group {
            switch pill {
            case .unread: Text("Nada novo agora.")
            case .waiting: Text("Nada esperando você agora.")
            case .open: Text("Nenhuma thread aberta.")
            case .all, .dms: Text("Nada pra você agora.")
            }
        }
        .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
        .accessibilityIdentifier(A11y.Inbox.empty)
    }
}

/// A thread in Pra você, the size of a room's row: the room and who opened the thread (ThreadRowIcon), the title and the
/// time, then "room · Name: preview" and the red number.
private struct InboxRow: View {
    let item: InboxThread
    let model: HomeModel

    let request: InboxRequest?

    private var unread: Int { model.me?.unreadCounts(in: item.book_id)[item.thread] ?? 0 }
    private var strong: Bool { model.isBold(item, red: unread) }

    var body: some View {
        HStack(spacing: 12) {
            face
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.inter(.body).weight(strong ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(RoomRow.ago(item.ts))
                        .font(.inter(.footnote).weight(strong ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(strong ? Theme.foreground : Theme.mutedForeground)
                }
                HStack(spacing: 6) {
                    preview.font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    Spacer(minLength: 0)
                    CountBadge(count: unread,
                               mention: model.me?.mentioned(in: item.book_id, thread: item.thread) ?? false,
                               level: model.me?.notificationLevel ?? "mentions")
                        .accessibilityIdentifier(A11y.Inbox.unread(item.id))
                }
            }
            .foregroundStyle(Theme.foreground)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint(request.map { $0.tip(item.title).dropFirst().joined(separator: ". ") } ?? "")
    }

    private var preview: Text {
        let room = Text(item.room).fontWeight(.medium).foregroundStyle(Theme.foreground.opacity(0.7))
        // inbox.priority: a row that waits on you says why in place of the preview (web InboxRow `ask.reason`),
        // before the draft; a broadcast's reason is its label ("Comunicado de Ana · prazo sex., 19/12").
        if let request {
            let reason = Text(verbatim: request.reason).fontWeight(.medium).foregroundStyle(Theme.foreground.opacity(0.8))
            // A DM's room name is empty: the reason alone.
            return item.room.isEmpty ? reason : room + Text(verbatim: " · ") + reason
        }
        // room-sidebar.draft-row: an unsent draft of this thread on this device takes the preview's place.
        if let draft = Drafts.line(room: item.book_id, thread: item.thread) {
            return item.room.isEmpty ? .draft(draft) : room + Text(verbatim: " · ") + .draft(draft)
        }
        guard let last = item.last else { return room }
        let text = Text(" ") + Text(verbatim: .strippingMarkdownForPreview(last.text))
        return room + Text(verbatim: " · ") + Text(verbatim: "\(name(last)):").fontWeight(.medium) + text
    }

    private func name(_ last: InboxThread.Last) -> String {
        if last.kind == "agent" {
            let agent = last.name ?? "agent"
            guard last.author != model.me?.email, !last.author.isEmpty, last.author != "ai" else { return agent }
            let owner = last.author_name ?? last.author.split(separator: "@").first.map(String.init) ?? last.author
            return String(localized: "\(agent) de \(owner)")
        }
        if last.author == model.me?.email { return String(localized: "Você") }
        return last.author_name ?? last.author.split(separator: "@").first.map(String.init) ?? last.author
    }

    /// The room and the person who opened the thread; a DM's row, or a message in a room's main: who spoke last, whole
    /// (an agent: its tile).
    @ViewBuilder private var face: some View {
        let book = model.me?.books.first { $0.id == item.book_id }
        if ThreadIcon.isSplit(thread: item.thread, isDM: book?.isDM ?? item.room.isEmpty) {
            ThreadRowIcon(room: book ?? Book(id: item.book_id, title: item.room, updatedAt: 0),
                          opener: ThreadIcon.opener(owner: item.creator).map {
                              .init(email: $0, name: $0, photoVersion: photo($0))
                          })
        } else if let last = item.last, last.kind == "agent" {
            AgentTile(via: last.via, size: 48)
        } else {
            let email = item.last?.author ?? item.creator ?? ""
            Avatar(email: email, name: item.last?.author_name ?? email, photoVersion: photo(email), size: 48)
        }
    }

    private func photo(_ email: String) -> Double? {
        email == model.me?.email ? model.me?.avatar : model.me?.people?.first { $0.email == email }?.avatar
    }
}
