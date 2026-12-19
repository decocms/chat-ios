import SwiftUI

/// Match web waitAsk: only questions, blockers, requests, reviews and broadcasts show a pill. A broadcast (a `c` wait,
/// Broadcast.swift) is a person's ask: medium, its next step "Marcar como feito" or "Marcar como ciente".
struct InboxRequest {
    let wait: Me.Wait
    let high: Bool

    static func best(for item: InboxThread, in waits: [Me.Wait]) -> Self? {
        var best: Self?
        for wait in waits where wait.book_id == item.book_id && wait.thread == item.thread {
            let high: Bool
            switch wait.ref.prefix(1) {
            case "a", "b": high = true
            case "m", "t", "c": high = false
            default: continue
            }
            if let previous = best {
                if previous.high && !high { continue }
                if previous.high == high && previous.wait.ts >= wait.ts { continue }
            }
            best = Self(wait: wait, high: high)
        }
        return best
    }

    /// The message that asks you (web threadInbox.ts `waitAsk` messageId): an `m`, `a` or `b` wait's message; a review
    /// or a broadcast has none.
    var messageID: Int? {
        guard let kind = wait.ref.first, "mab".contains(kind) else { return nil }
        return Int(wait.ref.dropFirst())
    }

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

    /// The ask in words: a broadcast's wait text is machine-readable (`mode|due`), so it reads as its label
    /// ("Comunicado de Ana · prazo sex., 19/12").
    var text: String { Broadcast.waitLabel(wait) ?? wait.text ?? "" }

    var next: String {
        switch wait.ref.prefix(1) {
        case "b": return String(localized: "Responder ao agent no terminal")
        case "a": return String(localized: "Responder ao agent")
        case "t": return String(localized: "Revisar a tarefa")
        case "c":
            return Broadcast.wait(wait)?.mode == .ack
                ? String(localized: "Marcar como ciente") : String(localized: "Marcar como feito")
        default: return String(localized: "Responder")
        }
    }
}

/// Pra você (inbox.threads, web ThreadInbox.svelte): every open thread that is for you across your rooms, unread first,
/// then newest (`HomeModel.forYouRows`).
/// A tap opens the thread at the message that asks you, if one does (web `inboxTarget`); opening it reads it, here and
/// in its room. A long press has "Não tenho interesse" (web ThreadMenu.svelte): the row goes at once. `header`: what
/// waits on you outside a thread (your agent's asks, requests, invites), as over the web's list.
struct InboxList<Header: View>: View {
    let model: HomeModel
    /// The thread, and the message to scroll to and light up (nil: where you left it).
    let open: (InboxThread, Int?) -> Void
    let dismiss: (InboxThread, Int) -> Void
    @ViewBuilder let header: Header

    var body: some View {
        List {
            header
            ForEach(model.forYouRows) { item in
                let request = InboxRequest.best(for: item, in: model.me?.waits ?? [])
                Button { open(item, request?.messageID) } label: { InboxRow(item: item, model: model, request: request) }
                    .contextMenu {
                        if let request {
                            Button(request.next) { open(item, request.messageID) }
                        }
                        Button { dismiss(item, InboxRequest.seenID(item, request, waits: model.me?.waits ?? [])) } label: {
                            Label("Não tenho interesse", systemImage: "bell.slash")
                        }
                        .accessibilityIdentifier(A11y.Inbox.dismiss)
                    } preview: {
                        if let request {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.title).font(.headline)
                                Text(verbatim: request.text).lineLimit(8)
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
                ProgressView().frame(maxWidth: .infinity)
                    .listRowBackground(Theme.background).listRowSeparator(.hidden)
                    // An Inbox-only page advances the cursor without adding rows. A failed read keeps the cursor.
                    .task(id: model.inboxNext) { await model.loadMoreInbox() }
                    .accessibilityIdentifier(A11y.Inbox.more)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.threads.isEmpty && model.inboxNext == nil {
                switch model.inboxState {
                case .loading:
                    ProgressView()
                case .ready:
                    Text("Nada pra você agora.").font(.subheadline).foregroundStyle(Theme.mutedForeground)
                        .accessibilityIdentifier(A11y.Inbox.empty)
                case let .failed(message):
                    ContentUnavailableView {
                        Label("Não deu pra carregar a caixa de entrada", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Tentar de novo") { Task { await model.loadInbox() } }
                    }
                }
            }
        }
        .refreshable { await model.loadInbox() }
        .alert(model.dismissNotice ?? "", isPresented: Binding(
            get: { model.dismissNotice != nil }, set: { if !$0 { model.dismissNotice = nil } }
        )) {}
        .accessibilityIdentifier(A11y.Inbox.list)
    }
}

/// A thread in Pra você, the size of a room's row: who spoke last with the room's tile on the corner, the title and the
/// time, then "room · Name: preview" and the red number.
private struct InboxRow: View {
    let item: InboxThread
    let model: HomeModel

    let request: InboxRequest?

    private var unread: Int { model.me?.unreadCounts(in: item.book_id)[item.thread] ?? 0 }
    private var strong: Bool { unread > 0 }

    var body: some View {
        HStack(spacing: 12) {
            face.overlay(alignment: .bottomTrailing) {
                RoomIcon(book: model.me?.books.first { $0.id == item.book_id }
                    ?? Book(id: item.book_id, title: item.room, updatedAt: 0), size: 20)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Theme.background))
                    .padding(2).background(RoundedRectangle(cornerRadius: 7).fill(Theme.background))
                    .offset(x: 5, y: 5)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.body.weight(strong ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 6)
                    if let request {
                        Text(request.high ? String(localized: "Alta") : String(localized: "Média"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background((request.high ? Theme.destructive : Theme.warning).opacity(0.18), in: Capsule())
                            .fixedSize()
                    }
                    Text(RoomRow.when(Date(timeIntervalSince1970: item.ts / 1000)))
                        .font(.footnote.weight(strong ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(strong ? Theme.foreground : Theme.mutedForeground)
                }
                HStack(spacing: 6) {
                    preview.font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(1)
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
    }

    /// A broadcast for you in this thread (a `c` wait): its line says who sent it and when it is due, not the last line.
    private var broadcast: String? {
        (model.me?.waits ?? []).first { $0.book_id == item.book_id && $0.thread == item.thread && $0.ref.hasPrefix("c") }
            .flatMap { Broadcast.waitLabel($0) }
    }

    private var preview: Text {
        let room = Text(item.room).fontWeight(.medium).foregroundStyle(Theme.foreground.opacity(0.7))
        if let broadcast {
            // A DM's room name is empty: the label alone.
            return item.room.isEmpty ? Text(verbatim: broadcast) : room + Text(verbatim: " · ") + Text(verbatim: broadcast)
        }
        // room-sidebar.draft-row: an unsent draft of this thread on this device takes the preview's place.
        if let draft = Drafts.line(Drafts.load(room: item.book_id)[item.thread]) {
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

    /// Who spoke last (an agent: its tile), else whoever opened the thread.
    @ViewBuilder private var face: some View {
        let agent = item.last.map { $0.kind == "agent" } ?? (item.creator_agent != nil)
        if agent {
            AgentTile(via: item.last?.via ?? item.creator_agent?.via, size: 48)
        } else {
            let email = item.last?.author ?? item.creator ?? ""
            Avatar(email: email, name: item.last?.author_name ?? email,
                   photoVersion: email == model.me?.email ? model.me?.avatar : model.me?.people?.first { $0.email == email }?.avatar,
                   size: 48)
        }
    }
}
