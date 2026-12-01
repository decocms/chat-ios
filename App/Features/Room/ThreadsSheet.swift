import SwiftUI

/// The phone's thread drawer (room-sidebar.phone-drawer): the room itself, then
/// its threads under Minhas / Abertas / Feitas, each with its task progress and
/// a dot when it has news.
struct ThreadsSheet: View {
    let model: RoomModel
    let open: (String) -> Void
    @State private var tab: Tab = .open

    enum Tab: String, CaseIterable, Identifiable {
        case mine, open, done
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .mine: "Minhas"
            case .open: "Abertas"
            case .done: "Feitas"
            }
        }
    }

    private var threads: [Epic] {
        let epics = model.epics.sorted { $0.created > $1.created }
        switch tab {
        case .mine: return epics.filter { !$0.isDone && ($0.owner == model.me || $0.tasks.contains { $0.owner == model.me }) }
        case .open: return epics.filter { !$0.isDone }
        case .done: return epics.filter(\.isDone)
        }
    }

    private func count(_ tab: Tab) -> Int {
        switch tab {
        case .mine: model.epics.filter { !$0.isDone && ($0.owner == model.me || $0.tasks.contains { $0.owner == model.me }) }.count
        case .open: model.epics.filter { !$0.isDone }.count
        case .done: model.epics.filter(\.isDone).count
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button { open(RoomModel.main) } label: {
                    row(title: model.title, subtitle: Text("Conversa principal"), icon: "number",
                        unread: model.unreadThreads.contains(RoomModel.main), selected: model.thread == RoomModel.main)
                }
                .accessibilityIdentifier(A11y.Room.thread(RoomModel.main))

                Section {
                    Picker("Threads", selection: $tab) {
                        ForEach(Tab.allCases) { tab in (Text(tab.label) + Text(" \(count(tab))")).tag(tab) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier(A11y.Room.threadTabs)

                    if threads.isEmpty {
                        Text(tab == .done ? LocalizedStringKey("Nenhuma thread feita.") : LocalizedStringKey("Nenhuma thread aqui."))
                            .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    }
                    ForEach(threads) { epic in
                        Button { open(epic.id) } label: {
                            row(title: epic.title,
                                subtitle: epic.tasks.isEmpty ? nil : Text("\(epic.tasksDone)/\(epic.tasks.count) tarefas"),
                                icon: epic.isDone ? "checkmark.circle.fill" : "circle",
                                unread: model.unreadThreads.contains(epic.id), selected: model.thread == epic.id,
                                progress: epic.tasks.isEmpty ? nil : Double(epic.tasksDone) / Double(epic.tasks.count))
                        }
                        .accessibilityIdentifier(A11y.Room.thread(epic.id))
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(title: String, subtitle: Text?, icon: String, unread: Bool, selected: Bool,
                     progress: Double? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(icon == "checkmark.circle.fill" ? Color(hex: 0x009A41) : Theme.mutedForeground)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(unread ? .semibold : .regular)).lineLimit(2)
                    .foregroundStyle(Theme.foreground)
                if let subtitle {
                    HStack(spacing: 6) {
                        if let progress {
                            ProgressView(value: progress).tint(Color(hex: 0x009A41)).frame(width: 44)
                        }
                        subtitle.font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
            }
            Spacer()
            if unread { Circle().fill(Theme.destructive).frame(width: 8, height: 8) }
        }
        .padding(.vertical, 2)
        .listRowBackground(selected ? Theme.muted : Theme.background)
    }
}
