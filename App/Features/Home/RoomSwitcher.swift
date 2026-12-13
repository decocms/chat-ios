import SwiftUI

/// What a room needs to jump to another without going through the home:
/// the home's list and how to navigate. Set by HomeView.
struct RoomSwitching: Equatable {
    let model: HomeModel
    let open: (String) -> Void
    let home: () -> Void
    /// The same home is the same value: a new one for each redraw of the home would redraw the room, and an open menu in it.
    static func == (a: Self, b: Self) -> Bool { a.model === b.model }
}

extension EnvironmentValues {
    @Entry var roomSwitching: RoomSwitching?
}

/// navigation.room-switcher: Início, your rooms and DMs with the list's marks,
/// the open one highlighted (web RoomSwitcher.svelte; Android RoomSwitcher.kt).
struct RoomSwitcherSheet: View {
    let switching: RoomSwitching
    let current: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rooms = switching.model.rooms
        NavigationStack {
            List {
                Button { go(switching.home) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "house").font(.title3)
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(Theme.muted))
                        Text("Início").font(.body)
                        Spacer()
                        let waits = switching.model.me?.waits?.count ?? 0
                        if waits > 0 {
                            Text("\(waits) esperando").font(.footnote.weight(.semibold)).foregroundStyle(Theme.destructive)
                        }
                    }
                }
                .accessibilityIdentifier(A11y.Home.switcherHome)
                section(rooms.filter { !$0.isConversation }, title: nil)
                section(rooms.filter(\.isConversation), title: "Mensagens diretas")
            }
            .listStyle(.plain)
            .tint(Theme.foreground)
            .navigationTitle("Trocar de sala").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .accessibilityIdentifier(A11y.Home.switcher)
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func section(_ books: [Book], title: LocalizedStringKey?) -> some View {
        if !books.isEmpty {
            Section {
                ForEach(books) { book in
                    Button { go { switching.open(book.id) } } label: { RoomRow(book: book, model: switching.model) }
                        .listRowBackground(book.id == current ? Theme.muted : Theme.background)
                        .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                        .accessibilityAddTraits(book.id == current ? .isSelected : [])
                        .accessibilityIdentifier(A11y.Home.switcherRoom(book.id))
                }
            } header: {
                if let title { Text(title) }
            }
        }
    }

    /// Navigate once the sheet is gone: a path change under a closing sheet is dropped.
    private func go(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { action() }
    }
}
