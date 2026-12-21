import SwiftUI

/// forward.send: pick where to, see the quote in that room's composer, send.
struct ForwardSheet: View {
    let messages: [Message]
    let from: RoomModel
    let api: ChatAPI
    let done: () -> Void
    @State private var rooms: [Book] = []
    @State private var target: Book?
    @State private var text = ""
    @State private var query = ""
    @State private var error: String?
    @State private var sending = false

    var body: some View {
        NavigationStack {
            Group {
                if let target {
                    Form {
                        Section {
                            TextField("Mensagem", text: $text, axis: .vertical).lineLimit(4 ... 14)
                                .accessibilityIdentifier(A11y.Forward.text)
                        } header: { Text("Pra \(target.title)") }
                        if let error { Text(error).foregroundStyle(Theme.destructive) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Enviar") { Task { await send(to: target) } }.disabled(sending || text.isEmpty)
                                .accessibilityIdentifier(A11y.Forward.send)
                        }
                    }
                } else {
                    List(rooms.filter { !$0.isOfficialChat && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }) { book in
                        Button { target = book; text = quote() } label: {
                            HStack(spacing: 10) { RoomIcon(book: book, size: 30); Text(book.title).foregroundStyle(Theme.foreground) }
                        }
                        .accessibilityIdentifier(A11y.Forward.room(book.id))
                    }
                    .searchable(text: $query, prompt: "Buscar sala")
                }
            }
            .navigationTitle("Encaminhar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { done() } } }
        }
        .task {
            if HomeModel.usesSampleData { rooms = Me.sample.books; return }
            rooms = ((try? await api.me())?.books ?? []).sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    /// The web's forward quote (web/features/forward): where from, then each
    /// message as "> **Name** · time, date", its text and its attachments.
    private func quote() -> String {
        let place = from.epic.map { "\(from.title) › \($0.title)" } ?? from.title
        let blocks = messages.map { message in
            let when = message.date.formatted(.dateTime.hour().minute()) + ", " + message.date.formatted(.dateTime.day().month(.twoDigits).year())
            var lines = ["**\(from.name(of: message))** · \(when)"]
            lines += message.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if !message.files.isEmpty {
                let names = message.files.map(\.name).joined(separator: ", ")
                lines.append(message.files.count == 1 ? String(localized: "Anexo: \(names)") : String(localized: "Anexos: \(names)"))
            }
            return lines.map { "> \($0)" }.joined(separator: "\n")
        }
        return String(localized: "Encaminhado de \(place)") + "\n" + blocks.joined(separator: "\n>\n") + "\n\n"
    }

    /// Copies of the attachments, uploaded to the destination room.
    private func copies(to book: Book) async throws -> [String] {
        var ids: [String] = []
        for file in messages.flatMap(\.files) {
            let data = try await api.file(from.book.id, file.id)
            ids.append(try await api.upload(book.id, data: data, name: file.name, type: file.type).id)
        }
        return ids
    }

    private func send(to book: Book) async {
        sending = true
        defer { sending = false }
        do {
            if !HomeModel.usesSampleData {
                try await api.post(book.id, text: text, thread: RoomModel.main, files: try await copies(to: book))
            }
            from.notice = String(localized: "Encaminhado pra \(book.title)")
            done()
        } catch { self.error = error.localizedDescription }
    }
}
