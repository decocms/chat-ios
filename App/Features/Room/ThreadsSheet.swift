import SwiftUI

/// The phone's thread drawer (room-sidebar.phone-drawer): the room itself, its
/// threads under Minhas / Abertas / Feitas (sub-threads under their parent),
/// @vibe's suggestions, and Fixados. Each row shows its task progress, a dot for
/// news and what waits on you; a long press marks it done or reopens it, copies its link and, for who may, deletes it.
struct ThreadsSheet: View {
    let model: RoomModel
    let open: (String) -> Void
    @State private var tab: Tab = .recent
    @State private var preview: Int?
    @State private var editing = false

    enum Tab: String, CaseIterable, Identifiable {
        case recent, mine, open, done
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .recent: "Recentes"
            case .mine: "Pra você"
            case .open: "Abertas"
            case .done: "Feitas"
            }
        }
    }

    private func filtered(_ tab: Tab) -> [Epic] {
        let epics = model.epics
        switch tab {
        case .recent: return model.threadsByLatestActivity(epics.filter { !$0.isDone })
        case .mine: return model.threadsForYou
        case .open: return epics.filter { !$0.isDone }
        case .done: return epics.filter(\.isDone)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button { open(RoomModel.main) } label: {
                    row(title: model.title, subtitle: Text("Conversa principal"), icon: "number",
                        unread: model.unreadThreads.contains(RoomModel.main), selected: model.thread == RoomModel.main,
                        waits: model.unreadForYou(in: RoomModel.main))
                }
                .accessibilityIdentifier(A11y.Room.thread(RoomModel.main))

                Section {
                    Picker("Threads", selection: $tab) {
                        ForEach(Tab.allCases) { tab in (Text(tab.label) + Text(" \(filtered(tab).count)")).tag(tab) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier(A11y.Room.threadTabs)

                    let filteredThreads = filtered(tab)
                    let threads = tab == .recent ? filteredThreads.map { (epic: $0, depth: 0) } : model.nested(filteredThreads)
                    if threads.isEmpty {
                        Text(tab == .done ? LocalizedStringKey("Nenhuma thread feita.") : LocalizedStringKey("Nenhuma thread aqui."))
                            .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    }
                    ForEach(threads, id: \.epic.id) { item in
                        let epic = item.epic
                        Button { open(epic.id) } label: {
                            row(title: epic.title,
                                subtitle: epic.tasks.isEmpty ? nil : Text("\(epic.tasksDone)/\(epic.tasks.count) tarefas"),
                                icon: epic.isDone ? "checkmark.circle.fill" : StatusPill.icon(epic.displayStatus),
                                unread: model.unreadThreads.contains(epic.id), selected: model.thread == epic.id,
                                progress: epic.tasks.isEmpty ? nil : Double(epic.tasksDone) / Double(epic.tasks.count),
                                waits: model.unreadForYou(in: epic.id), mention: model.mentioned(in: epic.id),
                                level: model.notificationLevel, id: epic.id)
                                .padding(.leading, CGFloat(item.depth) * 18)
                        }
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
                            if model.canKill(epic) {
                                Divider()
                                Button(role: .destructive) { Task { await model.killThread(epic.id, via: "menu") } } label: {
                                    Label("Deletar thread", systemImage: "trash")
                                }
                                .accessibilityIdentifier(A11y.Room.killThread(epic.id))
                            }
                        }
                    }
                    .onMove(perform: editing && tab == .open ? move : nil)
                }

                if !model.suggestions.isEmpty {
                    Section("Sugestões do @vibe") {
                        ForEach(Array(model.suggestions.enumerated()), id: \.offset) { i, suggestion in
                            Button { preview = i } label: {
                                Label(suggestion.title, systemImage: "sparkles").foregroundStyle(Theme.foreground)
                            }
                            .accessibilityIdentifier(A11y.Room.suggestion(i))
                        }
                    }
                }

                if !model.pins.isEmpty {
                    Section("Fixados") { ForEach(model.pins) { PinRow(pin: $0) } }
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
                                        open(model.thread)
                                    }
                                    Button("Copiar") { UIPasteboard.general.string = orphan.text }
                                    Button("Descartar", role: .destructive) { model.discardDraft(orphan.thread) }
                                }
                                .font(.caption.weight(.semibold)).buttonStyle(.borderless)
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(A11y.Room.orphan(orphan.thread))
                        }
                    }
                }
            }
            .listStyle(.plain)
            // The sheet covers the room: "Deletar thread"'s notice (and its Desfazer) shows here too.
            .overlay(alignment: .bottom) {
                if model.noticeOfKill, let notice = model.notice {
                    NoticePill(text: notice, undo: model.noticeUndo == nil ? nil : { Task { await model.undoKill() } },
                               id: A11y.Room.threadsNotice, undoID: A11y.Room.threadsNoticeUndo)
                        .padding(.bottom, 12)
                }
            }
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if tab == .open, model.epics.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editing ? "OK" : "Ordenar") { editing.toggle() }
                            .accessibilityIdentifier(A11y.Room.reorder)
                    }
                }
            }
            .sheet(item: Binding(get: { preview.map(SuggestionIndex.init) }, set: { preview = $0?.id })) { index in
                if model.suggestions.indices.contains(index.id) {
                    SuggestionPreview(suggestion: model.suggestions[index.id], model: model) { preview = nil }
                }
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ids = filtered(.open).map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        Task { await model.reorder(ids + filtered(.done).map(\.id)) }
    }

    private func row(title: String, subtitle: Text?, icon: String, unread: Bool, selected: Bool,
                     progress: Double? = nil, waits: Int = 0, mention: Bool = false, level: String? = nil,
                     id: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(icon == "checkmark.circle.fill" ? Theme.success : Theme.mutedForeground)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(unread ? .semibold : .regular)).lineLimit(2)
                    .foregroundStyle(Theme.foreground)
                if let subtitle {
                    HStack(spacing: 6) {
                        if let progress {
                            ProgressView(value: progress).tint(Theme.success).frame(width: 44)
                        }
                        subtitle.font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
            }
            Spacer()
            // A thread's slot: an @ for a mention, else the number; at "Só menções" only the @ (decocms/chat#1401).
            // The room's main row passes no level and keeps the number.
            let slot = CountBadge.slot(count: waits, mention: mention, level: level)
            CountBadge(count: waits, mention: mention, level: level)
                .accessibilityIdentifier(A11y.Room.threadWaits(id ?? RoomModel.main))
            if unread && slot == nil { Circle().fill(Theme.destructive).frame(width: 8, height: 8) }
        }
        .padding(.vertical, 2)
        .listRowBackground(selected ? Theme.muted : Theme.background)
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
            Spacer()
            HStack {
                Button("Descartar") { Task { await model.answer(suggestion, accept: false); close() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(A11y.Room.suggestionDismiss)
                Spacer()
                Button("Pedir pro meu agent") { Task { await model.answer(suggestion, accept: true); close() } }
                    .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground)
                    .accessibilityIdentifier(A11y.Room.suggestionAccept)
            }
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}
