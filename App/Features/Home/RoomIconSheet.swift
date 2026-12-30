import PhotosUI
import SwiftUI

// "Ícone da sala" (Pamela, mock 4, deco.chat room b1e9be13fb69, thread 13af137f; decocms/chat#1759, contrast #1769):
// the sheet (web RoomIconDialog.svelte), an idea's tile (IconIdeaTile.svelte) and PNG (images.ts ideaPng), the banner
// of a new room (RoomIconHint.svelte) and Nova sala's row (AppNavigationDialogs.svelte). The rules are RoomIconIdeas.

extension Tint {
    /// web tints.ts `tintInk` (#1769): white only on purple; dark ink on the other room colors, where white does not
    /// reach AA. The same in light and dark (web `--vb-room-tint-foreground` / `--vb-room-tint-ink`).
    static func ink(_ raw: String) -> Color {
        RoomIconIdeas.lightInk(raw) ? Color(hex: 0xFCFCFC) : Color(hex: 0x0D0D0D)
    }
}

/// One idea as a room tile (web IconIdeaTile): the room icon's rounded square, its room color, its emoji or initials.
/// IdeaPng draws the same tile as the PNG that is saved.
struct IconIdeaTile: View {
    let idea: RoomIconIdeas.Idea
    var size: CGFloat = 48

    var body: some View {
        Text(verbatim: idea.text)
            .font(idea.kind == .emoji ? .system(size: size * 0.5)
                  : .inter(size: size * (idea.text.utf16.count > 1 ? 0.36 : 0.44), weight: .semibold))
            .foregroundStyle(Tint.ink(idea.tint))
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3).fill(Tint.color(idea.tint) ?? Theme.muted))
            .accessibilityHidden(true)
    }
}

/// An idea as the 256 px PNG that is saved (web images.ts ideaPng): its emoji at 56 % of the side, or its initials in
/// Inter semibold at 42 % (two letters) or 52 % (one), centred at 54 % of the height, on its room color. The same
/// upload as a picked image (POST /api/books/:id/icon).
enum IdeaPng {
    static let side: CGFloat = 256

    static func png(_ idea: RoomIconIdeas.Idea) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let fill = UIColor(Tint.color(idea.tint) ?? Theme.muted), ink = UIColor(Tint.ink(idea.tint))
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { context in
            fill.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let font: UIFont = idea.kind == .emoji ? .systemFont(ofSize: side * 0.56)
                : UIFont(name: "InterVariable-SemiBold", size: side * (idea.text.utf16.count > 1 ? 0.42 : 0.52))
                ?? .systemFont(ofSize: side * 0.42, weight: .semibold)
            let text = NSAttributedString(string: idea.text, attributes: [.font: font, .foregroundColor: ink])
            let box = text.size()
            text.draw(at: CGPoint(x: (side - box.width) / 2, y: side * 0.54 - box.height / 2))
        }
    }
}

extension ChatAPI {
    /// "Tirar ícone": the room has no icon again (web home/api.ts `icon(id, null)`: POST /api/books/:id/icon with `{}`).
    func removeIcon(_ bookID: String) async throws {
        _ = try await raw("POST", "/api/books/\(bookID)/icon", body: Data("{}".utf8), contentType: "application/json")
    }
}

/// "Ícone da sala" (navigation.room-icon-picker). From top to bottom: the icon now (or the one picked) with the room's
/// name; "Criar com o seu agent" (a room only: a message to your own agent, which draws three options on your machine
/// and posts them here); three ideas the app draws itself and "Gerar outras"; "Enviar imagem" and "Tirar ícone". A pick
/// is a preview: "Salvar" saves it. In Nova sala (`roomID` nil) there is no room yet: no agent row, no "Tirar ícone",
/// and "Usar este ícone" only keeps the picture for after the room is made.
struct RoomIconSheet: View {
    let api: ChatAPI
    /// The room's name (in Nova sala, the first line of what the person wrote).
    let title: String
    /// The room's color: the first idea's initials use it.
    var tint: String?
    /// The room; nil in Nova sala.
    var room: Book?
    /// Nova sala: the picture already picked.
    var draftImage: UIImage?
    /// You, for which of the room's agents is yours.
    var me: String?
    /// Saves the picked PNG (uploads it; in Nova sala, keeps it). A throw keeps the sheet open and says so.
    let onSave: (Data) async throws -> Void
    /// "Tirar ícone" (a room with an icon only).
    var onRemove: (() async throws -> Void)?
    /// "Pedir opções" went: the caller says "Pedido enviado ao seu agent" where the person is.
    var onSent: (() -> Void)?

    enum Agent: Equatable { case loading, on, off, missing }
    struct Picked: Equatable {
        let key: String
        let png: Data
        let image: UIImage
    }

    @State private var round = 0
    @State private var picked: Picked?
    @State private var photo: PhotosPickerItem?
    @State private var working = false
    @State private var saving = false
    @State private var removing = false
    @State private var agent: Agent = .loading
    @State private var agentBusy = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss

    private var draft: Bool { room == nil }
    private var busy: Bool { working || saving || removing }
    private var ideas: [RoomIconIdeas.Idea] { RoomIconIdeas.ideas(title: title, tint: tint, round: round) }
    private func key(_ idea: RoomIconIdeas.Idea, _ at: Int) -> String { "\(round):\(at):\(idea.kind.rawValue):\(idea.text):\(idea.tint)" }
    private var hasIcon: Bool { draft ? draftImage != nil : (room?.icon ?? 0) != 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    head
                    if !draft { agentRow }
                    ideasGrid
                    actions
                    if let issue {
                        Text(verbatim: issue).font(.inter(size: 14)).foregroundStyle(Theme.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(A11y.RoomIcon.issue)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Ícone da sala")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.accessibilityIdentifier(A11y.RoomIcon.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if saving { Spinner(size: 16) } else { Text(draft ? "Usar este ícone" : "Salvar") }
                    }
                    .disabled(picked == nil || busy)
                    .accessibilityIdentifier(A11y.RoomIcon.save)
                }
            }
        }
        .accessibilityIdentifier(A11y.RoomIcon.sheet)
        .presentationDragIndicator(.visible)
        .task {
            // The screenshots' test data (DECO_SAMPLE_DATA only): an idea already picked, or a later round.
            if HomeModel.usesSampleData {
                let env = ProcessInfo.processInfo.environment
                if let rounds = env["DECO_SAMPLE_ICON_ROUND"].flatMap(Int.init) { round = rounds }
                if let at = env["DECO_SAMPLE_ICON_PICK"].flatMap(Int.init), ideas.indices.contains(at) { pick(ideas[at], at) }
            }
            await loadAgent()
        }
        .onChange(of: photo) { _, item in Task { await pickPhoto(item) } }
    }

    // MARK: Parts

    /// The icon now (or the one picked) and the room's name, with what the icon is.
    private var head: some View {
        HStack(spacing: 12) {
            Group {
                if let image = picked?.image ?? (draft ? draftImage : nil) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 64 * 0.3))
                } else {
                    RoomIcon(book: room ?? Book(id: "draft", title: title, updatedAt: 0), size: 64)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                Text(name.isEmpty ? String(localized: "Nova sala") : name)
                    .font(.inter(size: 16, weight: .semibold)).lineLimit(1)
                    .accessibilityIdentifier(A11y.RoomIcon.title)
                Text(picked != nil ? "Prévia · salve para usar" : hasIcon ? "Todos da sala veem este ícone" : "Sem ícone por enquanto")
                    .font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.RoomIcon.state)
            }
            Spacer(minLength: 0)
        }
    }

    /// "Criar com o seu agent" (web AppOffer row): a glyph, what it does in one line, and a small button on the right.
    /// It comes first, so it stays the main way.
    private var agentRow: some View {
        HStack(spacing: 12) {
            DecoIcon("stars-01", size: 16)
                .foregroundStyle(Theme.foreground)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: Radius.md).fill(Theme.muted))
            VStack(alignment: .leading, spacing: 2) {
                Text("Criar com o seu agent").font(.inter(size: 14, weight: .medium))
                Text(agent == .missing ? "Nenhum agent seu está conectado. Conecte em Seus agents."
                     : agent == .off ? "Seu agent está desligado nesta sala."
                     : "Ele desenha 3 opções na sua máquina e posta aqui.")
                    .font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if agent == .off || agent == .missing {
                Button { Task { await agentOn() } } label: {
                    HStack(spacing: 6) { if agentBusy { Spinner(size: 12) }; Text("Ligar agent") }
                }
                .buttonStyle(.deco(.outline)).controlSize(.small)
                .disabled(agentBusy || busy)
                .accessibilityIdentifier(A11y.RoomIcon.agentOn)
            } else {
                Button { Task { await askAgent() } } label: {
                    HStack(spacing: 6) { if agentBusy || agent == .loading { Spinner(size: 12) }; Text("Pedir opções") }
                }
                .buttonStyle(.deco).controlSize(.small)
                .disabled(agentBusy || busy || agent == .loading)
                .accessibilityIdentifier(A11y.RoomIcon.agentAsk)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.RoomIcon.agent)
    }

    /// "Ideias pra esta sala": three ideas and "Gerar outras", four across.
    private var ideasGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ideias pra esta sala").font(.inter(size: 12, weight: .medium)).foregroundStyle(Theme.mutedForeground)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Array(ideas.enumerated()), id: \.offset) { at, idea in
                    let on = picked?.key == key(idea, at)
                    Button { pick(idea, at) } label: {
                        VStack(spacing: 6) {
                            IconIdeaTile(idea: idea)
                            Text(idea.kind == .emoji ? "Emoji" : "Iniciais").font(.inter(size: 12))
                                .foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: Radius.md).fill(on ? Theme.accent : Theme.muted))
                        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(on ? Theme.foreground : .clear, lineWidth: 1))
                        .contentShape(RoundedRectangle(cornerRadius: Radius.md))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityLabel(Text(idea.kind == .emoji ? "Emoji \(idea.text)" : "Iniciais \(idea.text)"))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier(A11y.RoomIcon.idea(at))
                }
                Button {
                    round += 1
                    if let picked, picked.key != "file" { self.picked = nil }
                } label: {
                    VStack(spacing: 6) {
                        DecoIcon("refresh-cw-01", size: 20).foregroundStyle(Theme.mutedForeground).frame(width: 48, height: 48)
                        Text("Gerar outras").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: Radius.md).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: Radius.md))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier(A11y.RoomIcon.more)
            }
        }
    }

    /// "Enviar imagem" and, when the room has one, "Tirar ícone".
    private var actions: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                HStack(spacing: 6) {
                    if working, picked == nil { Spinner(size: 12) } else { DecoIcon("image-01", size: 16) }
                    Text("Enviar imagem")
                }
            }
            .buttonStyle(.deco(.outline)).controlSize(.small)
            .disabled(busy)
            .accessibilityIdentifier(A11y.RoomIcon.upload)
            if !draft, hasIcon, onRemove != nil {
                Button { Task { await remove() } } label: {
                    HStack(spacing: 6) {
                        if removing { Spinner(size: 12) } else { DecoIcon("trash-01", size: 16) }
                        Text("Tirar ícone")
                    }
                    .foregroundStyle(Theme.destructive)
                }
                .buttonStyle(.deco(.ghost)).controlSize(.small)
                .disabled(busy)
                .accessibilityIdentifier(A11y.RoomIcon.remove)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Actions

    private func pick(_ idea: RoomIconIdeas.Idea, _ at: Int) {
        let png = IdeaPng.png(idea)
        guard let image = UIImage(data: png) else { issue = String(localized: "Não deu para usar essa imagem."); return }
        issue = nil
        picked = Picked(key: key(idea, at), png: png, image: image)
    }

    /// "Enviar imagem": the app's centred square PNG under the server's 256 KB (as "Editar sala" did).
    private func pickPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        working = true
        defer { working = false; photo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let png = UIImage(data: data)?.squarePNG(side: 256, maxBytes: 250_000),
              let image = UIImage(data: png) else {
            issue = String(localized: "Não deu para usar essa imagem.")
            return
        }
        issue = nil
        picked = Picked(key: "file", png: png, image: image)
    }

    private func save() async {
        guard let picked, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await onSave(picked.png)
            dismiss()
        } catch {
            issue = ErrorText.say(error, String(localized: "Não deu para trocar o ícone."), context: "room.icon")
        }
    }

    private func remove() async {
        guard let onRemove else { return }
        removing = true
        defer { removing = false }
        do {
            try await onRemove()
            dismiss()
        } catch {
            issue = ErrorText.say(error, String(localized: "Não deu para trocar o ícone."), context: "room.icon")
        }
    }

    /// The room's agents (GET /api/books/:id/agents): your switch here, your agents and the roster's tags.
    private func agents() async throws -> (AgentsRoom, AgentRoster) {
        if HomeModel.usesSampleData {
            let sample = PeoplePane.sampleAgents(me: me ?? "gui@deco.cx")
            let off = ProcessInfo.processInfo.environment["DECO_SAMPLE_AGENT_OFF"] != nil
            return (AgentsRoom(claude_on: !off, agents: sample.agents, machines: sample.machines, personas: sample.personas,
                               callable: sample.callable, mine: sample.mine), AgentRoster(roster: nil, roster_removed: nil))
        }
        guard let room else { throw APIError(status: 404, message: "no room") }
        let data = try await api.roomAgentsBody(room.id)
        let decoder = JSONDecoder()
        return (try decoder.decode(AgentsRoom.self, from: data), try decoder.decode(AgentRoster.self, from: data))
    }

    private func loadAgent() async {
        guard !draft else { return }
        if let (room, _) = try? await agents() { agent = room.claude_on ? .on : .off } else { agent = .on }
    }

    /// "Pedir opções" (web services.ts askAgentIcon): your agent that is on here, a listening one first, gets the
    /// request in the room's main thread, in your name. None on: the row says so.
    private func askAgent() async {
        guard let room, let me, !agentBusy else { return }
        agentBusy = true
        defer { agentBusy = false }
        issue = nil
        do {
            let (data, roster) = try await agents()
            let callable = (data.callable ?? []).map {
                RoomIconIdeas.Caller(id: $0.id, name: $0.name, email: $0.email, on: $0.on, listening: $0.listening)
            }
            let seats = (roster.roster ?? []).map { RoomIconIdeas.Seat(agentID: $0.agent_id, handle: $0.handle) }
            guard let tag = RoomIconIdeas.requestAgentTag(callable: callable, roster: seats, me: me) else {
                agent = data.claude_on ? .on : .off
                issue = String(localized: "Seu agent não está ligado nesta sala. Ligue e tente de novo.")
                return
            }
            let text = RoomIconIdeas.requestText(english: WelcomePrompt.english, tag: tag, title: title)
            if !HomeModel.usesSampleData { try await api.post(room.id, text: text, thread: RoomModel.main) }
            onSent?()
            dismiss()
        } catch {
            issue = ErrorText.say(error, String(localized: "Não deu para mandar o pedido ao seu agent."), context: "room.icon.agent")
        }
    }

    /// "Ligar agent" (web rooms.agentOn, POST /claude): your agent on here; then "Pedir opções".
    private func agentOn() async {
        guard let room else { return }
        agentBusy = true
        defer { agentBusy = false }
        issue = nil
        do {
            let on = HomeModel.usesSampleData ? true : try await api.setClaude(room.id, on: true)
            agent = on ? .on : .missing
        } catch {
            issue = ErrorText.say(error, String(localized: "Não deu para ligar o agent."), context: "room.icon.agentOn")
        }
    }
}

extension RoomIconSheet {
    /// The sheet for a room: "Salvar" uploads the PNG (POST /api/books/:id/icon), "Tirar ícone" removes it, and /api/me
    /// is read again so the new icon shows everywhere. `sent`: says "Pedido enviado ao seu agent" where you are.
    @MainActor
    static func forRoom(_ book: Book, model: HomeModel, tint: String? = nil, sent: @escaping () -> Void) -> RoomIconSheet {
        let api = model.api, id = book.id
        return RoomIconSheet(api: api, title: book.title, tint: tint ?? book.tint, room: book, me: model.me?.email,
                             onSave: { png in
                                 // The new icon draws at once everywhere, without loading back what was just sent.
                                 if !HomeModel.usesSampleData, let icon = try await api.setIcon(id, png: png), let image = UIImage(data: png),
                                    let path = Book(id: id, title: book.title, updatedAt: 0, icon: icon).iconPath {
                                     RemoteImages.shared.remember(path, image)
                                 }
                                 await model.load()
                             },
                             onRemove: {
                                 if !HomeModel.usesSampleData { try await api.removeIcon(id) }
                                 await model.load()
                             },
                             onSent: sent)
    }
}

/// "Dê uma cara pra esta sala" (room-shell.icon-hint): over the main conversation of a room you made a moment ago that
/// has no icon (RoomIconIdeas.showsHint). Three of its ideas, "Ver opções" (the room's "Ícone da sala") and ✕, which
/// hides it for good for you in this room, on this device.
struct RoomIconHint: View {
    let title: String
    var tint: String?
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        // web: the ideas and the words first; the buttons wrap under them, on the right, on a phone.
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 12) {
                HStack(spacing: -8) {
                    ForEach(Array(RoomIconIdeas.ideas(title: title, tint: tint).enumerated()), id: \.offset) { _, idea in
                        IconIdeaTile(idea: idea, size: 32)
                            .overlay(RoundedRectangle(cornerRadius: 32 * 0.3 + 2).stroke(Theme.card, lineWidth: 2).padding(-1))
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dê uma cara pra esta sala").font(.inter(size: 14, weight: .medium))
                    Text("Escolha um ícone. Todos da sala veem.").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 4) {
                Button("Ver opções", action: open)
                    .buttonStyle(.deco).controlSize(.small)
                    .accessibilityIdentifier(A11y.RoomIcon.hintOpen)
                Button(action: close) { DecoIcon("x", size: 16).foregroundStyle(Theme.mutedForeground) }
                    .buttonStyle(.decoIcon).controlSize(.small)
                    .accessibilityLabel(Text("Fechar"))
                    .accessibilityIdentifier(A11y.RoomIcon.hintClose)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.RoomIcon.hint)
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
        .background(Theme.background)
    }
}

/// Nova sala's "Escolher ícone · opcional" (home.new-room-icon): one low row; once a picture is picked, it and
/// "Trocar ícone".
struct NewRoomIconRow: View {
    let image: UIImage?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 28 * 0.3))
                } else {
                    DecoIcon("image-01", size: 16).foregroundStyle(Theme.mutedForeground)
                        .frame(width: 28, height: 28)
                        .overlay(RoundedRectangle(cornerRadius: Radius.md)
                            .strokeBorder(Theme.subtleForeground, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                }
                Text(image == nil ? "Escolher ícone" : "Trocar ícone").foregroundStyle(Theme.foreground)
                if image == nil { Text("· opcional").foregroundStyle(Theme.mutedForeground) }
                Spacer(minLength: 0)
            }
            .font(.inter(size: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(A11y.RoomIcon.newRoomRow)
    }
}
