import SwiftUI
import UIKit

/// A folder on your rail (navigation.folders): its face, name, how many rooms,
/// and, closed or open, what waits and what's new in all of them.
struct FolderRow: View {
    let folder: Me.Folder
    let rooms: [Book]
    let open: Bool
    let model: HomeModel
    /// Favoritos draws the same row behind a star (web PinnedRooms.svelte).
    var glyph = "folder"

    var body: some View {
        let waits = rooms.reduce(0) { $0 + (model.me?.unreadForYou(in: $1.id) ?? 0) }
        let unread = rooms.reduce(0) { total, book in
            if case let .human(count) = book.unread { return total + count }
            return total
        }
        // Agents' news alone has no number and no mark: the folder's name is bold (web waits/badge.ts).
        let hasNews = rooms.contains { $0.unread != .none }
        let color = Tint.color(folder.tint) ?? Theme.mutedForeground
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.18))
                .overlay { Image(systemName: open ? glyph : "\(glyph).fill").font(.inter(.title3)).foregroundStyle(color) }
                .frame(width: 48, height: 48)
                .overlay(alignment: .topTrailing) {
                    if waits > 0, !open {
                        Text(verbatim: "\(waits)").font(.inter(.caption2).weight(.bold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                            .background(Capsule().fill(Theme.destructive))
                            .overlay(Capsule().stroke(Theme.background, lineWidth: 2))
                            .offset(x: 5, y: -5)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name?.isEmpty == false ? folder.name! : String(localized: "Pasta"))
                    .font(.inter(.body).weight(!open && hasNews ? .semibold : .regular))
                    .foregroundStyle(Theme.foreground).lineLimit(1)
                Text(verbatim: Self.roomsLabel(rooms.count)).accessibilityIdentifier(A11y.Home.folderCount(folder.id)).font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 6)
            if open {
                EmptyView()
            } else if unread > 0 {
                Text(verbatim: unread > 99 ? "99+" : "\(unread)")
                    .font(.inter(.footnote).weight(.semibold)).monospacedDigit().foregroundStyle(Theme.background)
                    .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(Theme.unread))
            }
            Image(systemName: "chevron.right").font(.inter(.footnote).weight(.semibold))
                .foregroundStyle(Theme.mutedForeground)
                .rotationEffect(.degrees(open ? 90 : 0))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    /// "1 sala", "3 salas" (was "1 salas").
    static func roomsLabel(_ count: Int) -> String {
        count == 1 ? String(localized: "\(count) sala") : String(localized: "\(count) salas")
    }
}

/// A folder's face: its colour at 18% behind the folder glyph.
struct FolderTile: View {
    let tint: String?
    var size: CGFloat = 48

    var body: some View {
        let color = Tint.color(tint) ?? Theme.mutedForeground
        RoundedRectangle(cornerRadius: size / 4).fill(color.opacity(0.18))
            .overlay { Image(systemName: "folder").font(.inter(size: size * 0.42)).foregroundStyle(color) }
            .frame(width: size, height: size)
    }

    /// A folder colour's dot for the "Cor da pasta ›" menu: a menu draws a symbol in one colour, so it is a drawn image
    /// (the muted grey ring is "Sem cor").
    static func dot(_ tint: Tint?) -> UIImage {
        let edge: CGFloat = 18
        let rect = CGRect(x: 1, y: 1, width: edge - 2, height: edge - 2)
        return UIGraphicsImageRenderer(size: CGSize(width: edge, height: edge)).image { _ in
            if let tint {
                UIColor(tint.color).setFill()
                UIBezierPath(ovalIn: rect).fill()
            } else {
                UIColor.secondaryLabel.setStroke()
                let ring = UIBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                ring.lineWidth = 1.5
                ring.stroke()
            }
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// "Renomear pasta" and "Nova pasta…" (mock pastas-mobile 2): the name is a field in the folder's own row, with the
/// keyboard up. ✓ or Return saves, ✕ cancels. Renaming starts from the name; a new folder starts empty, with the
/// room's name as the hint (saving it empty keeps that name).
struct FolderNameRow: View {
    let folder: Me.Folder
    let initial: String
    let hint: String
    let done: (String) -> Void
    let cancel: () -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                FolderTile(tint: folder.tint)
                TextField(hint, text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { done(name) }
                    .textInputAutocapitalization(.sentences)
                    .padding(.horizontal, 12).frame(height: 44)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.foreground.opacity(0.85), lineWidth: 2))
                    .accessibilityIdentifier(A11y.Home.folderName)
                    .onChange(of: name) { _, now in if now.count > Rail.nameMax { name = String(now.prefix(Rail.nameMax)) } }
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.inter(.callout).weight(.semibold)).foregroundStyle(Theme.mutedForeground)
                        .frame(width: 38, height: 38).overlay(Circle().stroke(Theme.border))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancelar")
                .accessibilityIdentifier(A11y.Home.folderNameCancel)
                Button { done(name) } label: {
                    Image(systemName: "checkmark").font(.inter(.callout).weight(.bold)).foregroundStyle(Theme.background)
                        .frame(width: 38, height: 38).background(Circle().fill(Theme.foreground))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Salvar")
                .accessibilityIdentifier(A11y.Home.folderSave)
            }
            Text("Toque em ✓ ou Concluído para salvar · ✕ cancela")
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.leading, 58)
        }
        .onAppear {
            name = initial
            focused = true
        }
    }
}

/// The room menu's "Mover para pasta" (mock pastas-mobile 3): your folders by name and colour with how many rooms,
/// the current one with ✓ and no action, then "Nova pasta…" and, when it is in one, "Remover da pasta".
struct MoveToFolderSheet: View {
    let book: Book
    let model: HomeModel
    @Environment(\.dismiss) private var dismiss
    /// "Nova pasta…": made once the sheet is gone, so the name field (a row, or an alert) comes up over the list.
    @State private var makeNew = false

    var body: some View {
        let shape = model.railShape
        let current = Rail.folder(of: book.id, in: shape)
        let folders = Rail.entries(model.me).compactMap { entry -> Choice? in
            if case let .folder(folder, rooms) = entry { return Choice(folder: folder, count: rooms.count) }
            return nil
        }
        let currentName = folders.first { $0.folder.id == current }.map { Self.label($0.folder) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    RoomIcon(book: book, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Mover para pasta").font(.inter(.headline))
                        Group {
                            if let currentName { Text("\(book.title) · hoje em \(currentName)") } else { Text("\(book.title) · sem pasta") }
                        }
                        .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 10)
                ForEach(folders) { choice in
                    let folder = choice.folder
                    let here = folder.id == current
                    row(tile: AnyView(FolderTile(tint: folder.tint, size: 32)), title: Self.label(folder),
                        sub: here ? String(localized: "Pasta atual") : FolderRow.roomsLabel(choice.count), checked: here) {
                        Task { await model.saveRail(Rail.moveToFolder(shape, room: book.id, folder: folder.id)) }
                        dismiss()
                    }
                    .disabled(here)
                    .accessibilityIdentifier(A11y.Home.moveTo(folder.id))
                }
                if folders.isEmpty {
                    // mock pastas-descoberta-mobile 4c: what a folder is, and that this room goes in the first one.
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 12).fill(Theme.muted)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                            .overlay { Image(systemName: "folder").font(.inter(.title3)).foregroundStyle(Theme.mutedForeground) }
                            .frame(width: 48, height: 48)
                        Text("Você ainda não tem pastas").font(.inter(.headline))
                        Text("Pastas agrupam salas na lista. \(book.title) entra na primeira.")
                            .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28).padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.Home.noFolders)
                }
                Divider().padding(.horizontal, 20).padding(.vertical, 6)
                row(tile: AnyView(actionTile("folder.badge.plus")), title: String(localized: "Nova pasta…")) {
                    makeNew = true
                    dismiss()
                }
                .accessibilityIdentifier(A11y.Home.moveNewFolder)
                if current != nil {
                    row(tile: AnyView(actionTile("rectangle.portrait.and.arrow.right")), title: String(localized: "Remover da pasta")) {
                        Task { await model.saveRail(Rail.takeOut(shape, room: book.id)) }
                        dismiss()
                    }
                    .accessibilityIdentifier(A11y.Home.moveOut)
                }
                Button { dismiss() } label: {
                    Text("Cancelar").font(.inter(.body).weight(.medium)).foregroundStyle(Theme.foreground)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.muted))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.top, 12)
                .accessibilityIdentifier(A11y.Home.moveCancel)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear { if makeNew { model.newFolder(room: book.id) } }
    }

    /// One of your folders in the list, with how many rooms it holds.
    struct Choice: Identifiable {
        let folder: Me.Folder
        let count: Int
        var id: String { folder.id }
    }

    static func label(_ folder: Me.Folder) -> String {
        folder.name?.isEmpty == false ? folder.name! : String(localized: "Pasta")
    }

    private func actionTile(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 8).fill(Theme.muted)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
            .overlay { Image(systemName: symbol).font(.inter(size: 15)).foregroundStyle(Theme.foreground) }
            .frame(width: 32, height: 32)
    }

    private func row(tile: AnyView, title: String, sub: String? = nil, checked: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                tile
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.inter(.body)).foregroundStyle(Theme.foreground).lineLimit(1)
                    if let sub { Text(verbatim: sub).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground) }
                }
                Spacer(minLength: 8)
                if checked { Image(systemName: "checkmark").font(.inter(.body).weight(.semibold)).foregroundStyle(Theme.foreground) }
            }
            .padding(.horizontal, 20).frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "<Nome> excluída · Desfazer" for 5 s after "Excluir pasta" (web FolderMenu's notice).
struct FolderDeletedToast: View {
    let deleted: HomeModel.DeletedFolder
    let model: HomeModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder").foregroundStyle(Theme.background.opacity(0.8))
            Text("\(MoveToFolderSheet.label(deleted.folder)) excluída").lineLimit(1)
                .foregroundStyle(Theme.background)
            Spacer(minLength: 8)
            Button("Desfazer") { withAnimation(.snappy) { model.undoDeleteFolder(deleted) } }
                .font(.inter(.body).weight(.semibold)).foregroundStyle(Theme.background)
                .accessibilityIdentifier(A11y.Home.folderUndo)
        }
        .font(.inter(.subheadline))
        .padding(.horizontal, 16).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.foreground))
        .padding(.horizontal, 12).padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Home.folderDeleted)
        .task(id: deleted.id) {
            try? await Task.sleep(for: .seconds(5))
            if model.deletedFolder == deleted { model.deletedFolder = nil }
        }
    }
}
