import PhotosUI
import SwiftUI

/// "O que vamos resolver?" (home.ask-router): type what you need; the server
/// suggests where it goes, and you confirm before it is sent.
struct AskBar: View {
    let model: HomeModel
    let confirm: (String, RouteSuggestion) -> Void
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error { Text(error).font(.caption).foregroundStyle(Theme.destructive) }
            HStack(spacing: 8) {
                TextField("O que vamos resolver?", text: $text, axis: .vertical)
                    .lineLimit(1 ... 4)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().stroke(Theme.border))
                    .accessibilityIdentifier(A11y.Home.ask)
                Button {
                    Task { await route() }
                } label: {
                    Group {
                        if busy { ProgressView().tint(Theme.primaryForeground) } else { Image(systemName: "arrow.up") }
                    }
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(text.isEmpty ? Theme.muted : Theme.primary))
                    .foregroundStyle(text.isEmpty ? Theme.mutedForeground : Theme.primaryForeground)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                .accessibilityLabel("Encontrar destino")
                .accessibilityIdentifier(A11y.Home.askSend)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private func route() async {
        busy = true
        defer { busy = false }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let suggestion = HomeModel.usesSampleData ? RouteSuggestion.sample : try await model.api.route(value)
            error = nil
            confirm(value, suggestion)
            text = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The ask router's answer: the suggested room/thread, alternatives, or a new room.
struct RouteSheet: View {
    let text: String
    let suggestion: RouteSuggestion
    let api: ChatAPI
    let sent: (String, String?) -> Void
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section { Text(text).font(.body) } header: { Text("Sua mensagem") }
                Section {
                    ForEach([suggestion.pick].compactMap { $0 } + suggestion.alternatives, id: \.self) { pick in
                        Button { Task { await send(to: pick) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pick.book_title).font(.body.weight(pick == suggestion.pick ? .semibold : .regular))
                                Text(pick.epic_title ?? String(localized: "Conversa principal")).font(.caption)
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                        .accessibilityIdentifier(A11y.Home.routePick(pick.book_id))
                    }
                    Button { Task { await newRoom() } } label: {
                        Label("Sala nova: \(suggestion.new_room_title)", systemImage: "plus.bubble")
                    }
                    .accessibilityIdentifier(A11y.Home.routeNew)
                } header: {
                    Text("Mandar pra")
                } footer: {
                    if let reason = suggestion.reason { Text(reason) }
                }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .disabled(busy)
            .navigationTitle("Onde mandar?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func send(to pick: RouteSuggestion.Pick) async {
        busy = true
        defer { busy = false }
        do {
            if !HomeModel.usesSampleData {
                try await api.post(pick.book_id, text: text, thread: pick.epic_id ?? RoomModel.main, routed: true)
            }
            sent(pick.book_id, pick.epic_id)
        } catch { self.error = error.localizedDescription }
    }

    private func newRoom() async {
        busy = true
        defer { busy = false }
        do {
            let id = HomeModel.usesSampleData ? "5eb8262ac56f" : try await api.startRoom(text).id
            sent(id, nil)
        } catch { self.error = error.localizedDescription }
    }
}

/// "O que é e com quem?" (home.new-room): one sentence makes the room, titles it,
/// invites who it names, and opens it.
struct NewRoomSheet: View {
    let api: ChatAPI
    let opened: (String) -> Void
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ex.: lançar o app iOS com a ana@empresa.com", text: $text, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .accessibilityIdentifier(A11y.Home.newRoomText)
                } header: {
                    Text("O que é e com quem?")
                } footer: {
                    Text("A sala ganha um título, convida quem você citar e já liga o seu Claude.")
                }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Nova sala")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Criar") { Task { await create() } }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                        .accessibilityIdentifier(A11y.Home.newRoomCreate)
                }
            }
        }
    }

    private func create() async {
        busy = true
        defer { busy = false }
        do {
            let id = HomeModel.usesSampleData ? "5eb8262ac56f" : try await api.startRoom(text).id
            opened(id)
        } catch { self.error = error.localizedDescription }
    }
}

/// "Nova mensagem" (dms.new-message): someone from your rooms, or any email.
/// The DM opens at once, or the message goes as a request. The "+" on a person
/// adds them to a group instead (dms.group): with two or more, "Criar grupo com
/// N pessoas" makes a private group conversation and opens it.
struct NewMessageSheet: View {
    let model: HomeModel
    let opened: (String) -> Void
    @State private var query = ""
    @State private var text = ""
    @State private var sentTo: String?
    @State private var error: String?
    /// The people picked for a group, in the order they were added.
    @State private var picked: [Me.Person] = []
    @State private var creating = false
    @Environment(\.dismiss) private var dismiss

    /// The server's bounds (shared/schemas.ts GroupBody): 2 to 20 people, you not counted.
    static let groupMin = 2
    static let groupMax = 20

    private var people: [Me.Person] {
        let all = model.me?.people ?? []
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { ($0.name ?? "").range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            || $0.email.localizedCaseInsensitiveContains(q) }
    }

    private var typedEmail: String? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil ? q : nil
    }

    var body: some View {
        NavigationStack {
            List {
                if !picked.isEmpty { groupSection }
                TextField("Nome ou email", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier(A11y.Home.newMessageSearch)
                if let sentTo {
                    Label("Pedido enviado pra \(sentTo). A conversa abre quando aceitarem.", systemImage: "paperplane")
                        .accessibilityIdentifier(A11y.Home.requestSent)
                }
                if let email = typedEmail, !people.contains(where: { $0.email == email }) {
                    Section("Escrever pra") {
                        TextField("Primeira mensagem (opcional)", text: $text)
                        Button("Escrever pra \(email)") { Task { await write(email) } }
                            .accessibilityIdentifier(A11y.Home.writeTo)
                    }
                }
                Section("Pessoas das suas salas") {
                    ForEach(people) { person in personRow(person) }
                }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Nova mensagem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }

    /// A tap on the person opens the DM in one step; the "+" adds them to the group.
    private func personRow(_ person: Me.Person) -> some View {
        let isPicked = picked.contains { $0.email == person.email }
        return HStack(spacing: 10) {
            Button { Task { await write(person.email) } } label: {
                HStack(spacing: 10) {
                    Avatar(email: person.email, name: person.name ?? person.email, photoVersion: person.avatar, size: 34)
                    VStack(alignment: .leading) {
                        Text(person.name ?? person.email).foregroundStyle(Theme.foreground)
                        Text(person.email).font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier(A11y.Home.person(person.email))
            Button { toggle(person) } label: {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isPicked ? Theme.primary : Theme.mutedForeground)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .disabled(!isPicked && picked.count >= Self.groupMax)
            .accessibilityLabel(isPicked ? "Tirar \(person.name ?? person.email) do grupo" : "Adicionar \(person.name ?? person.email) ao grupo")
            .accessibilityIdentifier(A11y.Home.addToGroup(person.email))
        }
    }

    /// The chips of the people picked, and the button that makes the group.
    @ViewBuilder private var groupSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(picked) { person in
                        Button { toggle(person) } label: {
                            HStack(spacing: 4) {
                                Text(person.name ?? person.email).lineLimit(1)
                                Image(systemName: "xmark").font(.caption2.weight(.bold))
                            }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Capsule().fill(Theme.muted))
                            .foregroundStyle(Theme.foreground)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Tirar \(person.name ?? person.email) do grupo")
                        .accessibilityIdentifier(A11y.Home.groupChip(person.email))
                    }
                }
            }
            Button { Task { await createGroup() } } label: {
                HStack {
                    Label(picked.count < Self.groupMin ? String(localized: "Criar grupo")
                          : String(localized: "Criar grupo com \(picked.count) pessoas"), systemImage: "person.3")
                        .font(.body.weight(.semibold))
                    Spacer()
                    if creating { ProgressView() }
                }
            }
            .disabled(picked.count < Self.groupMin || creating)
            .accessibilityIdentifier(A11y.Home.createGroup)
        } footer: {
            if picked.count < Self.groupMin {
                Text("Adicione mais uma pessoa para criar o grupo privado.")
                    .accessibilityIdentifier(A11y.Home.groupHint)
            }
        }
    }

    private func toggle(_ person: Me.Person) {
        if let index = picked.firstIndex(where: { $0.email == person.email }) {
            picked.remove(at: index)
        } else if picked.count < Self.groupMax {
            picked.append(person)
        }
    }

    private func write(_ email: String) async {
        do {
            let id: String?
            if HomeModel.usesSampleData {
                id = model.me?.people?.contains { $0.email == email } == true ? "dm0123456789abcdef0123" : nil
            } else {
                id = try await model.api.connect(email, text: text.isEmpty ? nil : text)
            }
            if let id { opened(id) } else { sentTo = email }
            await model.load()
        } catch { self.error = error.localizedDescription }
    }

    /// POST /api/groups, then /api/me again before it opens: the room opens with a DM's bar
    /// only once the list knows it is a group.
    private func createGroup() async {
        creating = true
        defer { creating = false }
        do {
            let id = HomeModel.usesSampleData ? Me.sampleGroupID : try await model.api.openGroup(picked.map(\.email)).id
            await model.load()
            opened(id)
        } catch { self.error = error.localizedDescription }
    }
}

/// "Editar sala…" (navigation.edit-room): name, icon and one of seven colours.
struct EditRoomSheet: View {
    let book: Book
    let model: HomeModel
    let auth: AuthModel
    @State private var title = ""
    @State private var tint: String?
    @State private var photo: PhotosPickerItem?
    @State private var error: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        RoomIcon(book: book, size: 56)
                        PhotosPicker("Trocar ícone", selection: $photo, matching: .images)
                    }
                    TextField("Nome da sala", text: $title).accessibilityIdentifier(A11y.Home.editTitle)
                }
                Section("Cor") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7)) {
                        swatch(nil)
                        ForEach(Tint.allCases) { swatch($0) }
                    }
                }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Editar sala")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { Task { await save() } }.disabled(busy)
                        .accessibilityIdentifier(A11y.Home.editSave)
                }
            }
        }
        .onAppear { title = book.title; tint = book.tint }
    }

    private func swatch(_ value: Tint?) -> some View {
        Button { tint = value?.rawValue } label: {
            Circle().fill(value?.color ?? Theme.muted)
                .overlay(Circle().stroke(Theme.foreground, lineWidth: tint == value?.rawValue ? 2.5 : 0).padding(-3))
                .overlay { if value == nil { Image(systemName: "slash.circle").foregroundStyle(Theme.mutedForeground) } }
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value.map { Text($0.label) } ?? Text("Sem cor"))
    }

    private func save() async {
        busy = true
        defer { busy = false }
        await model.run {
            let api = model.api
            if title != book.title, !title.isEmpty {
                try await RoomSocket.once(origin: auth.origin, roomID: book.id, token: auth.accessToken, "title", ["title": title])
            }
            if tint != book.tint { try await api.setTint(book.id, tint) }
            if let photo, let data = try await photo.loadTransferable(type: Data.self),
               let png = UIImage(data: data)?.squarePNG(side: 256, maxBytes: 250_000) {
                _ = try await api.setIcon(book.id, png: png)
            }
        }
        if model.error == nil { dismiss() } else { error = model.error }
    }
}

extension UIImage {
    /// A centred square PNG under `maxBytes` (room icons: the server takes 256 KB).
    func squarePNG(side: CGFloat, maxBytes: Int) -> Data? {
        var edge = side
        while edge >= 64 {
            let length = min(size.width, size.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: edge, height: edge), format: format).image { _ in
                draw(in: CGRect(x: -(size.width - length) / 2 * edge / length, y: -(size.height - length) / 2 * edge / length,
                                width: size.width * edge / length, height: size.height * edge / length))
            }
            if let data = image.pngData(), data.count <= maxBytes { return data }
            edge /= 1.4
        }
        return nil
    }
}
