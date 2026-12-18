import SwiftUI

/// Pra você (inbox.threads, web ThreadInbox.svelte): every open thread that is for you across your rooms, newest first.
/// A row has no action: opening the thread reads it, here and in its room. `header`: what waits on you outside a thread
/// (your agent's asks, requests, invites), as over the web's list.
struct InboxList<Header: View>: View {
    let model: HomeModel
    let open: (InboxThread) -> Void
    @ViewBuilder let header: Header

    var body: some View {
        List {
            header
            ForEach(model.threads) { item in
                Button { open(item) } label: { InboxRow(item: item, model: model) }
                    .accessibilityIdentifier(A11y.Inbox.item(item.id))
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(Theme.background)
                    .listRowSeparator(.hidden)
            }
            if model.inboxNext != nil {
                ProgressView().frame(maxWidth: .infinity)
                    .listRowBackground(Theme.background).listRowSeparator(.hidden)
                    // Again when a page left this row in view; not after a failed read (the count didn't change).
                    .task(id: model.threads.count) { await model.loadMoreInbox() }
                    .accessibilityIdentifier(A11y.Inbox.more)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.threads.isEmpty {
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
        .accessibilityIdentifier(A11y.Inbox.list)
    }
}

/// A thread in Pra você, the size of a room's row: who spoke last with the room's tile on the corner, the title and the
/// time, then "room · Name: preview" and the red number.
private struct InboxRow: View {
    let item: InboxThread
    let model: HomeModel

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
        guard let last = item.last else { return room }
        let text = Text(" ") + Text(verbatim: .strippingMarkdownForPreview(last.text))
        return room + Text(verbatim: " · ") + Text(verbatim: "\(name(last)):").fontWeight(.medium) + text
    }

    private func name(_ last: InboxThread.Last) -> String {
        if last.kind == "agent" { return last.name ?? "agent" }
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
