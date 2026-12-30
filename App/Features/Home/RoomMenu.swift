import SwiftUI

/// What a room menu item asks the home to open: a sheet or a confirmation (HomeView presents them, over a room too).
enum RoomMenuAsk: Equatable {
    case move(Book), edit(Book), broadcast(Book), archive(Book), leave(Book), delete(Book)
}

/// navigation.room-menu (web RoomMenu): the items of a room's menu, the same in the list's long press and on the room's
/// name in its top bar (room-shell.title-menu). Items that only ask (a sheet, a confirmation) go through `ask`; the
/// rest act at once. `reorder`: the list's "Para cima"/"Para baixo", in Minha ordem only.
struct RoomMenuItems<Reorder: View>: View {
    let book: Book
    let model: HomeModel
    let ask: (RoomMenuAsk) -> Void
    @ViewBuilder var reorder: Reorder

    var body: some View {
        // "Mover para pasta" on every room (not DMs nor group conversations), in any list, folders or not yet.
        if !book.isConversation {
            Button { ask(.move(book)) } label: {
                Label {
                    Text("Mover para pasta")
                    if model.me?.folders?.isEmpty ?? true { Text("Você ainda não tem pastas") }
                } icon: { Image(systemName: "folder") }
            }
            .accessibilityIdentifier(A11y.Home.move)
        }
        if !book.isConversation { reorder }
        // One read item, never hidden (deco.chat thread 04b8d09e msg 6266): a read room offers "Marcar como não lida".
        if model.roomUnread(book) {
            Button { Task { await model.markRead(book) } } label: { Label("Marcar como lida", image: "Icon-check-circle") }
                .accessibilityIdentifier(A11y.Home.markRead)
        } else {
            Button { Task { await model.markUnread(book) } } label: { Label("Marcar como não lida", image: "Icon-mail-01") }
                .accessibilityIdentifier(A11y.Home.markUnread)
        }
        // web RoomMenu: the star of the room's top bar, on every room that is not a DM.
        if !book.isConversation {
            let on = book.isFavorite
            Button { Task { await model.favorite(book, !on) } } label: {
                Label(on ? "Tirar dos favoritos" : "Favoritar sala", systemImage: on ? "star.slash" : "star")
            }
            .accessibilityIdentifier(A11y.Home.favorite)
        }
        Button { UIPasteboard.general.string = "https://chat.decocms.com/b/\(book.id)" } label: {
            Label("Copiar link", image: "Icon-link-01")
        }
        if !book.isConversation {
            Button { ask(.edit(book)) } label: { Label("Editar sala…", image: "Icon-pencil-01") }
                .accessibilityIdentifier(A11y.Home.edit)
        }
        // web RoomMenu: "Novo comunicado" with this room's members, in any room that is not a DM, a smart Inbox or a
        // chat channel.
        if !book.isDM, !book.isOfficialChat {
            Button { ask(.broadcast(book)) } label: { Label("Comunicado para a sala", image: "Icon-bell-01") }
                .accessibilityIdentifier(A11y.Home.roomBroadcast)
        }
        Button { ask(.archive(book)) } label: { Label("Arquivar", image: "Icon-archive") }
            .accessibilityIdentifier(A11y.Home.archive)
        if !book.isDM, !book.isChatChannel {
            Button(role: .destructive) { ask(.leave(book)) } label: { Label("Sair da sala", image: "Icon-log-out-01") }
                .accessibilityIdentifier(A11y.Home.leave)
        }
        if book.deletable(by: model.me?.email) {
            Button(role: .destructive) { ask(.delete(book)) } label: { Label("Apagar sala", image: "Icon-trash-01") }
                .accessibilityIdentifier(A11y.Home.delete)
        }
    }
}

extension RoomMenuItems where Reorder == EmptyView {
    init(book: Book, model: HomeModel, ask: @escaping (RoomMenuAsk) -> Void) {
        self.init(book: book, model: model, ask: ask) { EmptyView() }
    }
}
