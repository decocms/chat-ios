import SwiftUI

/// The phone's threads panel (web #1481, deco.chat msgs 3364, 3381): the foot bar's Threads opens it in the chat's
/// place under the top bar, as Doc and the ⋮ panes, and the foot bar stays with Threads open. The room's main, then its
/// threads in the home's Pra você rows (`InboxRow`'s shape: the face, the title and the time, "Name: text" and the
/// number), under a full-width "Pra você | Todas" (44pt; no "Não lidas"). A done thread stays in Todas, muted. No
/// Fixados on a phone (msg 3381). No manual order (web chat#961, #1090: room-sidebar.reorder is gone): the rows follow
/// web conversationOrder, the newest first (decocms/chat#1523), or as ⇅ "Ordenar e mostrar" says (ListPrefs, kept per
/// room and per person; "Notificações primeiro" is decocms/chat#1545's red-first order); the open thread keeps its
/// place (HeldRow) and no filter hides it. The room's main stays on top, outside the order and the filter. Pra você is the server's list
/// for this room (RoomModel `threadsForYou`, web RoomScene's room inbox). The list loads as it scrolls: the foot grows
/// it by a page from the room's local copy, then Pra você's next server page; with nothing left the foot is gone. A long press marks a thread done or reopens it, copies its
/// link and, for who may, deletes it. Then @vibe's suggestions and the drafts of removed threads.
struct ThreadsPanel: View {
    let model: RoomModel
    /// The thread to open, and its place in the rows on screen (nil: main, or not a row).
    let open: (String, Int?) -> Void
    @State private var tab: Tab = .all
    @State private var preview: Int?
    @State private var limit = ThreadsPanel.page
    /// ⇅ "Ordenar e mostrar" of this room's list.
    @State private var prefs: ListPrefs

    init(model: RoomModel, open: @escaping (String, Int?) -> Void) {
        self.model = model
        self.open = open
        _prefs = State(initialValue: ListPrefs.load(user: model.me, list: .room(model.book.id)))
    }

    /// A page of rows (the web's INBOX_PAGE grows by a page; a phone's screen holds about ten of these).
    static let page = 20

    enum Tab: String, CaseIterable, Identifiable {
        // The web's room chips (decocms/chat#1402): no "Done"; a done thread stays in Todas, muted, and its menu reopens it.
        case mine, all
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .mine: "Pra você"
            case .all: "Todas"
            }
        }
    }

    private func unread(_ thread: String) -> Bool { model.isBold(thread) }

    /// web InboxList: newest first (bold moves nothing), then ⇅'s filter and order (ListArrange); the open thread at
    /// the place it had when it opened, also when Pra você or the filter would leave it out now (web InboxList
    /// `heldRow`).
    private func rows(_ tab: Tab) -> [Epic] {
        let recent = model.threadsByLatestActivity(tab == .mine ? model.threadsForYou : model.epics)
        // Who wrote last matters only to "Esperando resposta"; the rest skips the walk over the messages.
        let last = prefs.show == .them ? model.lastByThread() : [:]
        let open = model.thread == RoomModel.main ? nil : model.thread
        let list = ListArrange.apply(recent, prefs: prefs, list: listKey, id: \.id, keep: open) { facts($0, last: last[$0.id]) }
        let held = model.heldRow?.id == model.thread ? model.heldRow : nil
        return HeldRow.apply(list, all: model.epics, held: held)
    }

    private var listKey: ListPrefs.List { .room(model.book.id) }

    /// What ⇅ reads of a thread: its red number or @ (none once done), whether it waits on you (that, or an ask of you
    /// in it), whether you wrote its last line, and done.
    private func facts(_ epic: Epic, last: Message?) -> RowFacts {
        let badge = !epic.isDone && (model.unreadForYou(in: epic.id) > 0 || model.mentioned(in: epic.id))
        let asks = model.waits.contains { ($0.thread ?? RoomModel.main) == epic.id && InboxRequest($0) != nil }
        let mine = last.map { $0.author == model.me && !$0.isAgent } ?? false
        return RowFacts(badge: badge, waitsOnYou: badge || (!epic.isDone && asks), youWroteLast: mine, done: epic.isDone)
    }

    var body: some View {
        let all = rows(tab)
        let shown = all.prefix(limit)
        let last = model.lastByThread()
        VStack(spacing: 0) {
            // "Pra você | Todas", then the list's icons: ⇅ (no Não lidas, Fixados or search on a phone's panel).
            HStack(spacing: 6) {
                Segmented(tab: $tab, count: { rows($0).count })
                ListSortButton(prefs: $prefs, list: listKey)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            ListSortActiveLine(prefs: $prefs, list: listKey)
                .padding(.horizontal, 16).padding(.bottom, 6)
            List {
                if model.mutationError != nil {
                    MutationStatus(model: model).listRowBackground(Theme.background).listRowSeparator(.hidden)
                }
                Button { open(RoomModel.main, nil) } label: {
                    ThreadRow(model: model, title: model.title, last: last[RoomModel.main], at: nil,
                              fallback: String(localized: "Conversa principal"), unread: unread(RoomModel.main),
                              waits: model.unreadForYou(in: RoomModel.main), mention: false, level: nil, muted: false,
                              room: true, id: RoomModel.main)
                }
                .modifier(PanelRow(selected: model.thread == RoomModel.main))
                .accessibilityIdentifier(A11y.Room.thread(RoomModel.main))

                if all.isEmpty, prefs.show != .all {
                    // ⇅'s filter left nothing: say so, with the way back.
                    ListSortEmpty(show: prefs.show) { prefs.show = .all }
                        .listRowBackground(Theme.background).listRowSeparator(.hidden)
                } else if all.isEmpty {
                    Text("Nenhuma thread aqui.").font(.subheadline).foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.background).listRowSeparator(.hidden)
                }
                ForEach(shown, id: \.id) { threadRow($0, last: last[$0.id]) }
                if shown.count < all.count || (tab == .mine && model.forYouHasMore) {
                    // The list's foot: in view, the next page (no "Mostrar mais", msg 3381): the rows already here,
                    // then Pra você's preview or server page (web InboxList). It looks again as each page lands, so a
                    // short list fills the screen; with nothing left it is gone and never loops.
                    ProgressView().frame(maxWidth: .infinity)
                        .listRowBackground(Theme.background).listRowSeparator(.hidden)
                        .task(id: "\(limit)-\(all.count)") {
                            if shown.count < all.count { limit += Self.page } else { await model.moreForYou() }
                        }
                        .accessibilityIdentifier(A11y.Room.threadsMore)
                }

                if !model.suggestions.isEmpty {
                    Section("Sugestões do chat") {
                        ForEach(Array(model.suggestions.enumerated()), id: \.offset) { i, suggestion in
                            Button { preview = i } label: {
                                Label(suggestion.title, systemImage: "sparkles").foregroundStyle(Theme.foreground)
                            }
                            .listRowBackground(Theme.background)
                            .accessibilityIdentifier(A11y.Room.suggestion(i))
                        }
                    }
                }

                // composer.drafts: what you wrote in threads that are gone.
                if !model.orphanDrafts.isEmpty {
                    Section("Rascunhos de conversas removidas") {
                        ForEach(model.orphanDrafts, id: \.thread) { orphan in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(orphan.text).font(.subheadline).lineLimit(3)
                                HStack(spacing: 16) {
                                    Button("Revisar rascunho") {
                                        let current = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
                                        model.draft = current.isEmpty ? orphan.text : current + "\n\n" + orphan.text
                                        model.discardDraft(orphan.thread)
                                        open(model.thread, nil)
                                    }
                                    Button("Copiar") { UIPasteboard.general.string = orphan.text }
                                    Button("Descartar", role: .destructive) { model.discardDraft(orphan.thread) }
                                }
                                .font(.caption.weight(.semibold)).buttonStyle(.borderless)
                            }
                            .listRowBackground(Theme.background)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.orphan(orphan.thread))
                        }
                    }
                }
            }
            .listStyle(.plain)
            // inbox.send-to-top: a thread with a new message slides to its place (web room-sidebar/InboxList.svelte,
            // flipList.ts); another tab or room takes its rows at once.
            .rowSlide(shown.map(\.id), scope: "\(model.book.id)|\(tab)")
            .scrollContentBackground(.hidden)
        }
        .background(Theme.background)
        .onChange(of: tab) { _, _ in limit = Self.page }
        .onChange(of: prefs) { _, now in
            ListPrefs.save(now, user: model.me, list: listKey)
            limit = Self.page
        }
        // Pra você shown: read the server's list again (web application/inbox.ts `refresh`).
        .task(id: tab) { if tab == .mine { await model.readForYou() } }
        .onChange(of: model.book.id) { _, _ in
            limit = Self.page
            prefs = ListPrefs.load(user: model.me, list: listKey)
        }
        .onChange(of: model.me) { _, _ in prefs = ListPrefs.load(user: model.me, list: listKey) }
        // "Deletar thread"'s notice (and its Desfazer) at the panel's foot, over the list.
        .overlay(alignment: .bottom) {
            if model.noticeOfKill, let notice = model.notice {
                NoticePill(text: notice, undo: model.noticeUndo == nil ? nil : { Task { await model.undoKill() } },
                           id: A11y.Room.threadsNotice, undoID: A11y.Room.threadsNoticeUndo)
                    .padding(.bottom, 12)
            }
        }
        .accessibilityIdentifier(A11y.Room.threadsPanel)
        .sheet(item: Binding(get: { preview.map(SuggestionIndex.init) }, set: { preview = $0?.id })) { index in
            if model.suggestions.indices.contains(index.id) {
                SuggestionPreview(suggestion: model.suggestions[index.id], model: model) { preview = nil }
            }
        }
    }

    private func threadRow(_ epic: Epic, last: Message?) -> some View {
        Button { open(epic.id, rows(tab).firstIndex { $0.id == epic.id }) } label: {
            ThreadRow(model: model, title: epic.title, last: last, at: epic.last ?? epic.created,
                      fallback: epic.tasks.isEmpty ? nil : String(localized: "\(epic.tasksDone)/\(epic.tasks.count) tarefas"),
                      unread: unread(epic.id), waits: model.unreadForYou(in: epic.id),
                      mention: model.mentioned(in: epic.id), level: model.notificationLevel, muted: epic.isDone,
                      room: false, id: epic.id, owner: epic.owner,
                      first: epic.fromMsg.flatMap(model.message) ?? model.messages(in: epic.id).first)
        }
        .modifier(PanelRow(selected: model.thread == epic.id))
        .accessibilityIdentifier(A11y.Room.thread(epic.id))
        // room-sidebar.thread-menu: done/reopen and the link; then, for who may, "Deletar thread"
        // (room-sidebar.kill-thread), last, after a divider, as on the web.
        .contextMenu {
            if epic.isDone {
                Button { Task { await model.setStatus(epic.id, "todo") } } label: { Label("Reabrir", systemImage: "arrow.uturn.backward") }
            } else {
                Button { Task { await model.setStatus(epic.id, "done") } } label: { Label("Marcar como feita", systemImage: "checkmark.circle") }
                    .accessibilityIdentifier(A11y.Room.threadDone(epic.id))
            }
            Button {
                UIPasteboard.general.string = "https://chat.decocms.com/b/\(model.book.id)?t=\(epic.id)"
            } label: { Label("Copiar link da thread", systemImage: "link") }
            .accessibilityIdentifier(A11y.Room.threadCopyLink(epic.id))
            // web ThreadMenu `ondismiss`: after the link, before the kill.
            if model.canDismiss(epic) {
                Button { Task { await model.dismissThread(epic.id) } } label: {
                    Label("Não tenho interesse", systemImage: "bell.slash")
                }
                .accessibilityIdentifier(A11y.Room.threadDismiss(epic.id))
            }
            if model.canKill(epic) {
                Divider()
                Button(role: .destructive) { Task { await model.killThread(epic.id, via: "menu") } } label: {
                    Label("Deletar thread", systemImage: "trash")
                }
                .accessibilityIdentifier(A11y.Room.killThread(epic.id))
            }
        }
    }
}

/// The home's list rows (InboxList): 16pt in, 7pt between, no separator, the page's background; the open one marked.
private struct PanelRow: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
            .listRowBackground(selected ? Theme.muted : Theme.background)
            .listRowSeparator(.hidden)
            // The open thread is marked (deco.chat msg 3283).
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "Pra você | Todas", full width and 44pt tall (the final design of the panel's filter, msg 3427 Variant B, without
/// "Não lidas"), each with its count.
private struct Segmented: View {
    @Binding var tab: ThreadsPanel.Tab
    let count: (ThreadsPanel.Tab) -> Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ThreadsPanel.Tab.allCases) { item in
                let on = tab == item
                Button { tab = item } label: {
                    (Text(item.label) + Text(verbatim: " \(count(item))").foregroundStyle(Theme.mutedForeground))
                        .font(.subheadline.weight(on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.foreground : Theme.mutedForeground)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(on ? Theme.background : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .shadow(color: on ? .black.opacity(0.08) : .clear, radius: 1, y: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 44)
        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.threadTabs)
    }
}

/// A thread in the panel, the home's Pra você row (InboxList `InboxRow`): who spoke last (an agent: its tile; the room's
/// main: the room's icon), the title in bold while unread and the time, then "Name: text" and the number.
private struct ThreadRow: View {
    let model: RoomModel
    let title: String
    let last: Message?
    let at: Double?
    let fallback: String?
    let unread: Bool
    let waits: Int
    let mention: Bool
    let level: String?
    let muted: Bool
    let room: Bool
    let id: String
    var owner: String? = nil
    /// The thread's first message (web inbox.ts `origin ?? messages[0]`): its author when there is no owner, and an
    /// agent's tile when an agent opened it.
    var first: Message? = nil

    var body: some View {
        HStack(spacing: 12) {
            face
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.body.weight(unread ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(muted ? Theme.mutedForeground : Theme.foreground)
                    Spacer(minLength: 6)
                    if let when {
                        Text(RoomRow.ago(when))
                            .font(.footnote.weight(unread ? .semibold : .regular)).monospacedDigit()
                            .foregroundStyle(unread ? Theme.foreground : Theme.mutedForeground)
                    }
                }
                HStack(spacing: 6) {
                    preview.font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    Spacer(minLength: 0)
                    // A thread's slot: an @ for a mention, else the number; at "Só menções" only the @ (#1401).
                    CountBadge(count: waits, mention: mention, level: level)
                        .accessibilityIdentifier(A11y.Room.threadWaits(id))
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// The newest of the last line and the thread's own activity, in ms.
    private var when: Double? {
        let ms = { (t: Double) in t < 1e12 ? t * 1000 : t }
        let times = [last?.ts, at].compactMap { $0 }.map(ms)
        return times.max()
    }

    private var preview: Text {
        if let draft = model.draftLine(id) { return .draft(draft) }
        guard let last else { return Text(verbatim: fallback ?? "") }
        let text = Text(verbatim: " " + .strippingMarkdownForPreview(last.text))
        return Text(verbatim: "\(name(last)):").fontWeight(.medium) + text
    }

    private func name(_ last: Message) -> String {
        if last.isAgent { return last.agentName ?? "agent" }
        if last.author == model.me { return String(localized: "Você") }
        return model.displayName(last.author)
    }

    @ViewBuilder private var face: some View {
        if room {
            RoomIcon(book: model.book, size: 48)
        } else {
            // room-sidebar.thread-row: the face is who opened the thread, stable, never who spoke last (web inbox.ts
            // `creator`: the owner, else the first message's author; an agent's first message is its tile). A done
            // thread shows it at 45% (web InboxRow.svelte `done`, opacity-45).
            Group {
                if let first, first.isAgent {
                    AgentTile(via: first.via, size: 48)
                } else {
                    let email = owner.flatMap { $0.isEmpty ? nil : $0 } ?? first?.author ?? ""
                    Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 48)
                }
            }
            .opacity(muted ? 0.45 : 1)
        }
    }
}

private struct SuggestionIndex: Identifiable { let id: Int }

/// A @vibe suggestion's preview: Pedir pro meu agent, or Descartar.
struct SuggestionPreview: View {
    let suggestion: Suggestion
    let model: RoomModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(suggestion.title).font(.title3.weight(.bold))
            if let why = suggestion.why { Text(why).foregroundStyle(Theme.mutedForeground) }
            ForEach(suggestion.tasks, id: \.self) { Label($0, systemImage: "circle") }
            MutationStatus(model: model)
            Spacer()
            HStack {
                // system.unconfirmed: the suggestion leaves at once (RoomModel.answer); a refused one comes back to the
                // list with its error over it (MutationStatus).
                Button("Descartar") { answer(accept: false) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(A11y.Room.suggestionDismiss)
                Spacer()
                Button("Pedir pro meu agent") { answer(accept: true) }
                    .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground)
                    .accessibilityIdentifier(A11y.Room.suggestionAccept)
            }
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    private func answer(accept: Bool) {
        let suggestion = suggestion
        close()
        Task { await model.answer(suggestion, accept: accept) }
    }
}

/// A refused thread or suggestion change's error (web room-sidebar/MutationStatus.svelte): the change itself already
/// rolled back; this stays until the next change.
struct MutationStatus: View {
    let model: RoomModel

    var body: some View {
        if let error = model.mutationError {
            Text(verbatim: String(localized: "Não deu pra enviar agora. Tente de novo.") + " " + error)
                .font(.caption).foregroundStyle(Theme.destructive)
                .accessibilityIdentifier(A11y.Room.mutationStatus)
        }
    }
}

/// The open thread keeps its place in the room's list (web room-sidebar/inbox.ts `heldPlace`, `heldRow`;
/// decocms/chat#1523, Gui thread 000df478: a clicked thread never leaves the list): the place it had in the rows on
/// screen when it opened, read or not, in Pra você or not, until another thread (or main) opens.
struct HeldRow: Equatable {
    let id: String
    let index: Int

    /// web `heldPlace`: main holds nothing; the thread already held keeps its place; else its place in the rows.
    static func place(_ held: HeldRow?, open: String, index: Int?) -> HeldRow? {
        if open.isEmpty || open == RoomModel.main { return nil }
        if held?.id == open { return held }
        return index.map { HeldRow(id: open, index: $0) }
    }

    /// web `heldRow`: the rows with the held one at its place; `all` is every thread of the room.
    static func apply(_ rows: [Epic], all: [Epic], held: HeldRow?) -> [Epic] {
        guard let held, let row = all.first(where: { $0.id == held.id }) else { return rows }
        var out = rows.filter { $0.id != held.id }
        out.insert(row, at: min(held.index, out.count))
        return out
    }
}
