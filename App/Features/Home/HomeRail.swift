import SwiftUI

/// A folder on your rail (navigation.folders): its face, name, how many rooms,
/// and, closed or open, what waits and what's new in all of them.
struct FolderRow: View {
    let folder: Me.Folder
    let rooms: [Book]
    let open: Bool
    let model: HomeModel

    var body: some View {
        let waits = rooms.reduce(0) { $0 + (model.me?.unreadForYou(in: $1.id) ?? 0) }
        let unread = rooms.reduce(0) { total, book in
            if case let .human(count) = book.unread { return total + count }
            return total
        }
        let agentOnly = unread == 0 && rooms.contains { $0.unread == .agent }
        let color = Tint.color(folder.tint) ?? Theme.mutedForeground
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.18))
                .overlay { Image(systemName: open ? "folder" : "folder.fill").font(.title3).foregroundStyle(color) }
                .frame(width: 48, height: 48)
                .overlay(alignment: .topTrailing) {
                    if waits > 0, !open {
                        Text(verbatim: "\(waits)").font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                            .background(Capsule().fill(Theme.destructive))
                            .overlay(Capsule().stroke(Theme.background, lineWidth: 2))
                            .offset(x: 5, y: -5)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name?.isEmpty == false ? folder.name! : String(localized: "Pasta"))
                    .font(.body.weight(!open && (unread > 0 || agentOnly) ? .semibold : .regular))
                    .foregroundStyle(Theme.foreground).lineLimit(1)
                Text("\(rooms.count) salas").accessibilityIdentifier(A11y.Home.folderCount(folder.id)).font(.subheadline).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 6)
            if open {
                EmptyView()
            } else if unread > 0 {
                Text(verbatim: unread > 99 ? "99+" : "\(unread)")
                    .font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.background)
                    .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(Theme.unread))
            } else if agentOnly {
                Circle().fill(Theme.unread).frame(width: 10, height: 10).padding(5)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.mutedForeground)
                .rotationEffect(.degrees(open ? 90 : 0))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// "Configurações da pasta": its name and color (yours only).
struct FolderSettingsSheet: View {
    let folder: Me.Folder
    let model: HomeModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var tint: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Nome") {
                    TextField("Nome da pasta", text: $name).accessibilityIdentifier(A11y.Home.folderName)
                }
                Section("Cor") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7)) {
                        swatch(nil)
                        ForEach(Tint.allCases) { swatch($0) }
                    }
                }
            }
            .navigationTitle("Configurações da pasta").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        let name = name.trimmingCharacters(in: .whitespaces)
                        Task { await model.setFolder(folder.id, name: name.isEmpty ? nil : name, tint: tint) }
                        dismiss()
                    }
                    .accessibilityIdentifier(A11y.Home.folderSave)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { name = folder.name ?? ""; tint = folder.tint }
    }

    private func swatch(_ value: Tint?) -> some View {
        Button { tint = value?.rawValue } label: {
            Circle().fill(value?.color ?? Theme.muted)
                .frame(width: 30, height: 30)
                .overlay { if tint == value?.rawValue { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value?.rawValue ?? "sem cor")
    }
}
