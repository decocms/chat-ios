import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The room's side panes (room-shell.panes). On a phone each replaces the chat
/// under the top bar, and ← goes back to it (room-shell.phone-sheet).
enum RoomPane: String, Identifiable, CaseIterable {
    case doc, canvas, tasks, people, agents, sandboxes, files, apps, pins, decisions, reminders, search
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .doc: "Doc"
        case .canvas: "Canvas"
        case .tasks: "Tarefas"
        case .people: "Pessoas"
        case .agents: "Agents"
        case .sandboxes: "Agents na nuvem"
        case .files: "Arquivos"
        case .apps: "Apps"
        case .pins: "Fixados"
        case .decisions: "Decisões"
        case .reminders: "Lembretes"
        case .search: "Buscar na sala"
        }
    }

    var icon: String {
        switch self {
        case .doc: "doc.text"
        case .canvas: "scribble.variable"
        case .tasks: "checklist"
        case .people: "person.2"
        case .agents: "sparkles"
        case .sandboxes: "cloud"
        case .files: "paperclip"
        case .apps: "square.grid.2x2"
        case .pins: "pin"
        case .decisions: "checkmark.seal"
        case .reminders: "alarm"
        case .search: "magnifyingglass"
        }
    }
}

struct RoomPaneView: View {
    let pane: RoomPane
    let model: RoomModel
    let api: ChatAPI
    let auth: AuthModel
    var app: RoomLink.Target?
    /// Puts another pane in this one's place (Doc's Canvas).
    var switchTo: (RoomPane) -> Void = { _ in }
    let openThread: (String, Int?) -> Void

    var body: some View {
        Group {
            switch pane {
            case .doc: DocPane(model: model, api: api, openThread: openThread, openCanvas: { switchTo(.canvas) })
            case .canvas: CanvasPane(model: model, api: api)
            case .tasks: TasksPane(model: model)
            case .people: PeoplePane(model: model, api: api)
            case .agents: AgentsPane(model: model, api: api)
            case .sandboxes: SandboxesPane(model: model, api: api)
            case .files: FilesPane(model: model, api: api)
            case .apps: AppsPane(model: model, api: api, auth: auth, linked: app)
            case .pins: PinsPane(model: model)
            case .decisions: DecisionsPane(model: model, openThread: openThread)
            case .reminders: RemindersPane(model: model, api: api, openThread: openThread)
            case .search: RoomSearchPane(model: model, api: api, openThread: openThread)
            }
        }
        .navigationTitle(pane.title)
        .navigationBarTitleDisplayMode(.inline)
        .background(Theme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.view(pane.rawValue))
    }
}

/// The room's or the open thread's doc (documents.*): rendered, editable,
/// with its versions, full screen, mermaid diagrams, room apps and cards.
struct DocPane: View {
    let model: RoomModel
    let api: ChatAPI
    var openThread: (String, Int?) -> Void = { _, _ in }
    /// chat.doc-canvas: the room's pane becomes the doc's Canvas (a tab beside Doc: the foot bar's Doc comes back).
    var openCanvas: () -> Void = {}
    @State private var editing = false
    @State private var text = ""
    @State private var full = false
    /// documents.edit, live (chat-android DocsModel): the shared editor until the room refuses it.
    @State private var live = true
    @State private var liveStatus = LiveDocStatus.connecting
    @State private var synced = false
    /// Typed here since the editor opened: an edit the room may not have confirmed.
    @State private var typed = false
    /// An edit the room did not confirm when "Pronto" was hit, kept to review: Usar, Copiar or Descartar.
    @State private var unsaved: String?
    @State private var copied = false
    /// When a link or a code block's Copiar last took a tap: that tap doesn't also edit.
    @State private var claimedAt = Date.distantPast
    @Environment(\.openURL) private var openURL

    /// documents.edit: the pencil, or a tap on the doc's text (msg 831557c7).
    private func startEditing() {
        guard !editing, let doc = model.docs[model.docKey] else { return }
        let tappedAt = Date.now
        Task {
            // A link or Copiar may take the same tap a moment before or after this; then it is theirs.
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard abs(claimedAt.timeIntervalSince(tappedAt)) > 0.6 else { return }
            openEditor(doc)
        }
    }

    /// documents.edit: the shared live editor (as ⋮ > Editar), the plain one if the room refuses it.
    private func openEditor(_ doc: String) {
        text = doc
        live = true; liveStatus = .connecting; synced = false; typed = false
        editing = true
    }

    /// documents.copy: the whole doc as Markdown; the icon is a check for 1.5 s.
    private func copyDoc() {
        UIPasteboard.general.string = model.docs[model.docKey] ?? ""
        copied = true
        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); copied = false }
    }

    var body: some View {
        Group {
            if editing, live, !HomeModel.usesSampleData {
                // The web's shared editor: others editing now show with their cursors and names.
                VStack(alignment: .leading, spacing: 0) {
                    Text(liveStatus == .connected && synced ? "Ao vivo: quem editar agora aparece com o cursor."
                         : liveStatus == .disconnected ? "Sem conexão: o que você escrever fica guardado."
                         : "Conectando ao editor compartilhado…")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, Spacing.screen).padding(.vertical, Spacing.xs)
                        .accessibilityIdentifier(A11y.Doc.liveStatus)
                    LiveDocEditor(api: api, roomID: model.book.id, key: model.docKey, me: model.me ?? "",
                                  name: model.displayName(model.me ?? ""),
                                  onText: { value, local in text = value; typed = typed || local },
                                  onStatus: { status in liveStatus = status; if status != .connected { synced = false } },
                                  onSynced: { synced = $0 },
                                  onDenied: { live = false })
                        .padding(.horizontal, Spacing.lg)
                }
            } else if editing {
                TextEditor(text: $text)
                    .font(.inter(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .decoInput(multiline: true)
                    .padding(8)
                    .accessibilityIdentifier(A11y.Doc.editor)
            } else {
                ScrollView {
                    if let kept = unsaved { unsavedBox(kept).padding(16) }
                    if let old = model.oldDoc {
                        // documents.versions: the old one, read-only, above the live doc (as the web and Android).
                        OldDocView(old: old, model: model, openThread: openThread).padding([.horizontal, .top], 16)
                        Text("Atual (ao vivo)").font(.caption.weight(.medium)).foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 8)
                    }
                    if let doc = model.docs[model.docKey] {
                        if doc.isEmpty {
                            Text("Este doc ainda está vazio.").foregroundStyle(Theme.mutedForeground).padding(.top, 40)
                        } else {
                            DocContent(text: doc, model: model, api: api, onTapText: startEditing).padding(16)
                                .environment(\.markdownStyle, .doc)
                                // A link still opens and a code block still copies (msg 831557c7), without editing.
                                .environment(\.tapClaimed, { claimedAt = .now })
                                .environment(\.openURL, OpenURLAction { url in
                                    claimedAt = .now
                                    openURL(url)
                                    return .handled
                                })
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier(A11y.Pane.docText)
                        }
                    } else {
                        Spinner().padding(.top, 40)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if editing {
                    Button("Pronto") {
                        Task {
                            // Live and in sync, the room already has it: Pronto only leaves. Typed while not in sync, or
                            // in the plain editor: it is saved as the doc.
                            if !live || HomeModel.usesSampleData {
                                await model.saveDoc(text)
                            } else if typed && !(liveStatus == .connected && synced) {
                                unsaved = text
                            } else {
                                await model.fetchDoc(epic: model.docKey.isEmpty ? nil : model.docKey)
                            }
                            editing = false
                        }
                    }
                    .accessibilityIdentifier(A11y.Doc.done)
                } else {
                    // chat.doc-canvas: the doc's Canvas, the tab next to Doc (web panel Doc · Canvas · Equipe).
                    if !model.book.isConversation {
                        Button { openCanvas() } label: { Image(systemName: RoomPane.canvas.icon) }
                        .accessibilityLabel(Text("Canvas"))
                        .accessibilityIdentifier(A11y.Doc.canvas)
                    }
                    // "Ao vivo" / "vN", only when the doc has versions (web DocumentVersions picker).
                    if !model.docVersions.isEmpty { DocVersionPill(model: model) }
                    // No hover on a phone: Copiar doc is always in sight, beside ⋮ (msg 831557c7).
                    Button(action: copyDoc) { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                        .accessibilityLabel(copied ? Text("Copiado") : Text("Copiar doc"))
                        .accessibilityIdentifier(A11y.Doc.copy)
                        .disabled(model.docs[model.docKey] == nil)
                    Menu {
                        Button { openEditor(model.docs[model.docKey] ?? "") } label: { Label("Editar", image: "Icon-pencil-01") }
                            .accessibilityIdentifier(A11y.Doc.edit)
                        Button { full = true } label: { Label("Expandir", systemImage: "arrow.up.left.and.arrow.down.right") }
                            .accessibilityIdentifier(A11y.Doc.expand)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(Text("Mais opções"))
                    .accessibilityIdentifier(A11y.Doc.menu)
                }
            }
        }
        .fullScreenCover(isPresented: $full) {
            NavigationStack {
                ScrollView { DocContent(text: model.docs[model.docKey] ?? "", model: model, api: api).padding(16).environment(\.markdownStyle, .doc) }
                    .toolbar {
                        Button("Sair da tela cheia") { full = false }.accessibilityIdentifier(A11y.Doc.exitFull)
                    }
            }
        }
        .task(id: model.docs[model.docKey]) {
            // The server cuts a version after ~10 s of quiet and does not broadcast the list: read it again once the doc
            // on screen has been still that long (the web reads it again each time its picker opens).
            guard model.docs[model.docKey] != nil, !HomeModel.usesSampleData else { return }
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            await model.fetchDocVersions()
        }
        .task(id: model.docKey) {
            model.closeOldDoc()
            await model.fetchDoc(epic: model.docKey.isEmpty ? nil : model.docKey)
            await model.fetchDocVersions()
            await model.fetchFiles()
        }
    }
}

extension DocPane {
    /// documents.edit: an edit the room did not confirm, kept to review (chat-android DocPane `Unsaved`): Usar (save
    /// it as the doc), Copiar, Descartar.
    func unsavedBox(_ kept: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Uma edição não foi salva").font(.inter(size: 14, weight: .semibold))
            Text(verbatim: kept).font(.inter(.footnote)).lineLimit(6)
            HStack(spacing: Spacing.xs) {
                Button("Usar") { Task { await model.saveDoc(kept); unsaved = nil } }
                    .accessibilityIdentifier(A11y.Doc.unsavedUse)
                Button("Copiar") { UIPasteboard.general.string = kept }
                    .accessibilityIdentifier(A11y.Doc.unsavedCopy)
                Button("Descartar", role: .destructive) { unsaved = nil }
                    .accessibilityIdentifier(A11y.Doc.unsavedDiscard)
            }
            .buttonStyle(.deco(.ghost)).controlSize(.small)
        }
        .padding(Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.destructive, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Doc.unsaved)
    }
}

/// A doc's blocks: Markdown, with ```mermaid diagrams, ```card cards and
/// [[app:<connection>/<tool>?a=b|m]] markers (DocAppMarker) drawn as what they are.
struct DocContent: View {
    let text: String
    let model: RoomModel
    let api: ChatAPI
    /// A tap on the doc's text (not on a diagram, card or app): the pane starts editing.
    var onTapText: (() -> Void)?

    enum Part: Equatable {
        case markdown(String), mermaid(String), card(String), app(DocAppMarker)
    }

    static func parts(_ text: String) -> [Part] {
        var parts: [Part] = []
        var buffer: [String] = []
        var fence: (kind: String, lines: [String])?
        func flush() { if !buffer.isEmpty { parts.append(.markdown(buffer.joined(separator: "\n"))); buffer = [] } }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var open = fence {
                if trimmed == "```" {
                    parts.append(open.kind == "mermaid" ? .mermaid(open.lines.joined(separator: "\n")) : .card(open.lines.joined(separator: "\n")))
                    fence = nil
                } else {
                    open.lines.append(line)
                    fence = open
                }
            } else if trimmed == "```mermaid" || trimmed == "```card" {
                flush()
                fence = (String(trimmed.dropFirst(3)), [])
            } else if var marker = DocAppMarker.parse(trimmed) {
                flush()
                marker.occurrence = parts.reduce(0) { count, part in if case .app = part { count + 1 } else { count } }
                parts.append(.app(marker))
            } else {
                buffer.append(line)
            }
        }
        if let open = fence { buffer.append("```\(open.kind)"); buffer += open.lines }
        flush()
        return parts
    }

    var body: some View {
        // Web DocumentPreview: prose sizes (h1 20, h2 17, text 15), 12 between blocks.
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(Self.parts(text).enumerated()), id: \.offset) { _, part in
                switch part {
                case let .markdown(text):
                    // A long press selects the text, to copy or share (msg 831557c7); a tap edits.
                    MarkdownText(text: text)
                        .textSelection(.enabled)
                        .contentShape(Rectangle())
                        .simultaneousGesture(TapGesture().onEnded { onTapText?() })
                case let .mermaid(source): MermaidView(source: source).frame(height: 260)
                    .accessibilityIdentifier(A11y.Doc.mermaid)
                case let .card(json):
                    CardView(message: Message(id: 0, author: "", ts: 0, text: "", kind: "agent").withCard(json), model: model, api: api)
                        .accessibilityIdentifier(A11y.Doc.card)
                case let .app(marker): DocApp(marker: marker, doc: text, model: model, api: api)
                }
            }
        }
    }
}

extension Message {
    func withCard(_ json: String) -> Message {
        var copy = self
        copy.card = json
        return copy
    }
}

/// documents.mermaid: the diagram drawn by mermaid in a web view.
struct MermaidView: View {
    let source: String

    var body: some View {
        let escaped = source.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        WebHTML(html: """
        <html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{margin:0;font-family:-apple-system;background:transparent}@media (prefers-color-scheme:dark){body{color:#eee}}</style>
        <script src="https://cdn.jsdelivr.net/npm/mermaid@11.4.1/dist/mermaid.min.js"></script></head>
        <body><pre class="mermaid">\(escaped)</pre><script>mermaid.initialize({startOnLoad:true,theme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'default'})</script></body></html>
        """)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
    }
}

/// documents.embedded-apps + apps.default-args (web documents/DocumentApp.svelte): the app a doc marker names, a room
/// app (`room/<name>`) or a connection's, inside the doc with its default args, and a Tamanho picker whose choice is
/// written into the marker (`|p`, `|m`, `|g`).
struct DocApp: View {
    let marker: DocAppMarker
    /// The doc it sits in: a new size rewrites its marker there.
    let doc: String
    let model: RoomModel
    let api: ChatAPI
    @State private var host: AppHost?
    @State private var picked: String?

    /// Web DocumentApp heights: P 240, M 420, G 680.
    static func height(_ size: String) -> CGFloat { size == "p" ? 240 : size == "g" ? 680 : 420 }

    private var size: String { picked ?? marker.size }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Picker("Tamanho", selection: Binding(get: { size }, set: { resize($0) })) {
                Text("P").tag("p")
                Text("M").tag("m")
                Text("G").tag("g")
            }
            .pickerStyle(.segmented).frame(width: 150)
            .accessibilityIdentifier(A11y.Doc.appSize)
            // documents.embedded-apps: on the MCP Apps bridge, as in the Apps pane.
            if let host {
                AppFrame(host: host).id(size)
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Theme.muted).frame(height: Self.height(size)).overlay(Spinner())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Doc.app(marker.connection == "room" ? marker.tool : "\(marker.connection)/\(marker.tool)"))
        .onChange(of: size) { _, now in host?.maxHeight = Self.height(now); host?.height = Self.height(now) }
        .task(id: model.files.count) {
            guard host == nil else { return }
            let source: AppSource
            if marker.connection.lowercased() == "room" {
                let name = marker.tool
                let file = model.files.filter { $0.name == "apps/\(name).html" || $0.name == "\(name).html" }.max { $0.ts < $1.ts }
                guard let id = file?.id ?? (HomeModel.usesSampleData ? "sample" : nil) else { return }
                source = .room(name: name, fileID: id)
            } else {
                source = .connection(id: marker.connection, tool: marker.tool, title: marker.tool, args: marker.args)
            }
            let made = AppHost(source: source, model: model, api: api)
            made.maxHeight = Self.height(size)
            made.height = Self.height(size)
            host = made
        }
    }

    /// The size shows at once and goes into the doc's marker (web resizeDocumentApp); a doc that changed under it keeps
    /// the size only here.
    private func resize(_ size: String) {
        picked = size
        // Only the doc as it is now (not an old version open beside it).
        guard doc == model.docs[model.docKey], let next = marker.resized(in: doc, to: size), next != doc else { return }
        Task { await model.saveDoc(next) }
    }
}

/// Tarefas (tasks.*): the thread's tasks with owner, due and a done box;
/// Nova tarefa, tap to edit, swipe to delete.
struct TasksPane: View {
    let model: RoomModel
    @State private var newTitle = ""
    @State private var editing: Epic.Task?

    var body: some View {
        List {
            if let epic = model.epic {
                Section {
                    ForEach(epic.tasks) { task in
                        HStack(spacing: 10) {
                            Button { Task { await model.toggle(task, in: epic.id) } } label: {
                                // In doing: the agent's mark turns where the box was; a tap still marks it done.
                                if task.isDoing {
                                    DoingMark(kind: task.doing?.kind)
                                } else {
                                    CheckboxMark(checked: task.done, size: 20)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(task.done ? "Feita" : "Marcar como feita")
                            .accessibilityIdentifier(A11y.Tasks.toggle(task.id))
                            Button { editing = task } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title).strikethrough(task.done).foregroundStyle(Theme.foreground)
                                    HStack(spacing: 8) {
                                        // Who is on it and since when, in place of the owner (web TaskList.svelte).
                                        if task.isDoing {
                                            doingLine(task)
                                        } else if let owner = task.owner {
                                            Label(model.displayName(owner), image: "Icon-user-01")
                                        }
                                        if let due = task.due { Label(due, systemImage: "calendar") }
                                    }
                                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Tasks.row(task.id))
                        }
                        // A light wash of the agent's colour behind a task it is doing now.
                        .listRowBackground(task.isDoing ? AnyView(Color(uiColor: .secondarySystemGroupedBackground)
                            .overlay(Theme.agentTile(task.doing?.kind).opacity(0.1))) : nil)
                        .swipeActions { Button("Apagar", role: .destructive) { Task { await model.deleteTask(task, in: epic.id) } } }
                    }
                    HStack {
                        TextField("Nova tarefa", text: $newTitle).onSubmit { add(epic) }
                            .accessibilityIdentifier(A11y.Tasks.new)
                        Button("Adicionar") { add(epic) }.disabled(newTitle.isEmpty)
                            .accessibilityIdentifier(A11y.Tasks.add)
                    }
                } header: {
                    Text("\(epic.tasksDone)/\(epic.tasks.count) feitas")
                        .accessibilityIdentifier(A11y.Tasks.progress)
                }
            } else {
                Text("Abra uma thread pra ver as tarefas dela.").foregroundStyle(Theme.mutedForeground)
            }
        }
        .sheet(item: $editing) { task in
            if let epic = model.epic { TaskEditor(task: task, epic: epic, model: model) }
        }
    }

    /// "Claude de Ana fazendo agora · há 4 min": who in the agent's text colour, the time ticking every 30 s. No time
    /// (doing from before the server kept it): who alone.
    private func doingLine(_ task: Epic.Task) -> some View {
        let doing = task.doing
        let who: String = if let name = doing?.name, let by = doing?.by {
            String(localized: "\(model.agentLabel(name, of: by)) fazendo agora")
        } else if let by = doing?.by {
            String(localized: "\(model.displayName(by)) fazendo agora")
        } else {
            String(localized: "Fazendo agora")
        }
        return TimelineView(.periodic(from: .now, by: 30)) { context in
            let since = doing.map { Self.since($0.at, now: context.date) }
            (Text(verbatim: who).fontWeight(.medium).foregroundColor(Theme.agentName(doing?.kind))
                + Text(verbatim: since.map { " · \($0)" } ?? ""))
        }
    }

    /// web features/tasks/doing.ts `doingSince`: "agora", "há N min", "há N h", "há N dias".
    static func since(_ at: Double, now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince1970 * 1000 - at) / 60_000)
        return minutes < 1 ? String(localized: "agora")
            : minutes < 60 ? String(localized: "há \(minutes) min")
            : minutes < 1440 ? String(localized: "há \(minutes / 60) h")
            : String(localized: "há \(minutes / 1440) dias")
    }

    private func add(_ epic: Epic) {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        newTitle = ""
        Task { await model.addTask(title, to: epic.id) }
    }
}

/// A task in doing: the agent's mark (✻ for Claude) in its colour, turning once every 2 s; still under Reduce Motion.
private struct DoingMark: View {
    let kind: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mark = Text(verbatim: Theme.agentMark(kind)).font(.inter(size: 17, weight: .semibold))
            .foregroundStyle(Theme.agentName(kind))
        Group {
            if reduceMotion {
                mark
            } else {
                TimelineView(.animation) { context in
                    mark.rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 2) / 2 * 360))
                }
            }
        }
        .frame(width: 20, height: 20)
    }
}

struct TaskEditor: View {
    let task: Epic.Task
    let epic: Epic
    let model: RoomModel
    @State private var title = ""
    @State private var owner: String?
    @State private var due = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Título", text: $title).accessibilityIdentifier(A11y.Tasks.title)
                Picker("Responsável", selection: $owner) {
                    Text("Ninguém").tag(String?.none)
                    ForEach(model.members, id: \.self) { Text(model.displayName($0)).tag(String?.some($0)) }
                }
                .accessibilityIdentifier(A11y.Tasks.owner)
                TextField("Prazo (ex.: sexta)", text: $due).accessibilityIdentifier(A11y.Tasks.due)
                Button("Apagar task", role: .destructive) {
                    Task { await model.deleteTask(task, in: epic.id); dismiss() }
                }
                .accessibilityIdentifier(A11y.Tasks.delete)
            }
            .navigationTitle("Tarefa").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        Task {
                            await model.updateTask(task, in: epic.id, title: title, owner: owner, due: due.isEmpty ? nil : due)
                            dismiss()
                        }
                    }
                    .accessibilityIdentifier(A11y.Tasks.save)
                }
            }
        }
        .onAppear { title = task.title; owner = task.owner; due = task.due ?? "" }
    }
}

/// Pessoas (people.*): members by Online / Offline / Convidados, their agents
/// as one chip each (design "B", decocms/chat#1374: a tap opens "Agents de <Nome>"),
/// invite by email, cancel or resend an invite, remove, access requests, the
/// company switch, and a DM from a member.
struct PeoplePane: View {
    let model: RoomModel
    let api: ChatAPI
    /// `GET /api/books/:id/agents` whole: everyone's processes, and your agents with their plan usage.
    @State private var agents: AgentsRoom?
    /// Whose agents' sheet is open.
    @State private var team: TeamOf?
    @State private var email = ""
    @State private var org: RoomOrg?
    @State private var removing: String?
    @State private var canceling: String?
    @State private var status: String?
    @State private var error: String?

    private var online: [String] { model.members.filter { model.online.contains($0) } }
    private var offline: [String] { model.members.filter { !model.online.contains($0) } }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("email@empresa.com", text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier(A11y.Pane.inviteEmail)
                    Button("Convidar") { Task { await invite(email) } }
                        .disabled(!email.contains("@"))
                        .accessibilityIdentifier(A11y.Pane.invite)
                }
                if let domain = org?.domain, !model.book.isConversation {
                    Toggle("Aberta pra @\(domain)", isOn: Binding(get: { org?.org != nil }, set: { on in
                        Task { await run(String(localized: "Não deu para mudar a sala.")) { org = try await api.setOrgOpen(model.book.id, on) } }
                    }))
                    .accessibilityIdentifier(A11y.Pane.orgOpen)
                }
                if let status { Text(status).font(.inter(.footnote)).foregroundStyle(Theme.success) }
                if let error { FailureLine(text: error) }
            }
            if !model.requests.isEmpty {
                Section("Pedindo pra entrar — \(model.requests.count)") {
                    ForEach(model.requests) { request in
                        HStack {
                            Text(request.name ?? request.email)
                            Spacer()
                            Button("Liberar") { Task { await run(String(localized: "Não deu para liberar o acesso.")) { try await api.answerAccess(model.book.id, email: request.email, ok: true) } } }
                                .buttonStyle(.deco).controlSize(.small)
                                .accessibilityIdentifier(A11y.Pane.allow(request.email))
                            Button("Recusar") { Task { await run(String(localized: "Não deu para recusar o pedido.")) { try await api.answerAccess(model.book.id, email: request.email, ok: false) } } }
                                .buttonStyle(.deco(.outline)).controlSize(.small)
                        }
                    }
                }
            }
            Section("Online — \(online.count)") { ForEach(online, id: \.self) { person($0, online: true) } }
            Section("Offline — \(offline.count)") { ForEach(offline, id: \.self) { person($0, online: false) } }
            let guests = model.pending + model.invited
            if !guests.isEmpty {
                Section("Convidados — \(guests.count)") {
                    ForEach(guests, id: \.self) { guest in
                        HStack {
                            Avatar(email: guest, name: guest, size: 30).opacity(0.6)
                            Text(guest).lineLimit(1)
                            Spacer()
                            Menu {
                                Button("Reenviar") { Task { await invite(guest) } }
                                Button("Copiar convite") {
                                    UIPasteboard.general.string = String(localized: "Te convidei pra \(model.title) no deco.chat: https://chat.decocms.com/b/\(model.book.id)")
                                    status = String(localized: "Convite copiado")
                                }
                                Button("Cancelar convite", role: .destructive) { canceling = guest }
                            } label: { Image(systemName: "ellipsis.circle") }
                                .accessibilityLabel(Text("Mais opções"))
                                .accessibilityIdentifier(A11y.Pane.guestMenu(guest))
                        }
                        .accessibilityIdentifier(A11y.Pane.guest(guest))
                    }
                }
            }
            // web PeoplePanel.svelte: the room's channel bots (not in a DM).
            if !model.book.isDM { BotsSection(model: model, api: api) }
        }
        .confirmationDialog("Remover da sala?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { email in
            Button("Remover", role: .destructive) { Task { await run(String(localized: "Não deu para remover a pessoa.")) { try await api.removeMember(model.book.id, email: email) } } }
                .accessibilityIdentifier(A11y.Pane.confirmRemove)
        }
        .confirmationDialog("Cancelar convite?", isPresented: Binding(get: { canceling != nil }, set: { if !$0 { canceling = nil } }),
                            titleVisibility: .visible, presenting: canceling) { email in
            Button("Cancelar convite", role: .destructive) { Task { await run(String(localized: "Não deu para cancelar o convite.")) { try await api.removeMember(model.book.id, email: email) } } }
        }
        .sheet(item: $team) { who in
            TeamAgentsSheet(email: who.email, person: model.displayName(who.email), marks: marks(who.email), mine: who.email == model.me)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            guard !HomeModel.usesSampleData else {
                agents = Self.sampleAgents(me: model.me ?? "gui@deco.cx")
                return
            }
            // The room's one agents read of this open (RoomModel.agentsReads; web agents/room.ts: the panes read the
            // room's store, no read of their own); a failed one is tried again here.
            _ = try? await model.agentsReads.open()
            org = try? await api.org(model.book.id)
        }
        // That read, and each one the room gets after (the /ws-me `agents` notice, your own agent actions).
        .onChange(of: model.agentsRoom, initial: true) { _, read in
            if let read, !HomeModel.usesSampleData { agents = read }
        }
    }

    private func person(_ email: String, online: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 32)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(online ? Theme.success : Theme.border).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Theme.background, lineWidth: 1.5))
                    }
                Text(model.displayName(email)).opacity(online ? 1 : 0.6)
                Spacer()
                TeamChip(email: email, person: model.displayName(email), marks: marks(email)) { team = TeamOf(email: email) }
                    .opacity(online ? 1 : 0.6)
                // Pamela: "Manter o ⋮ no celular": DM and remove stay in ⋮.
                if email != model.me {
                    Menu {
                        Button("Abrir conversa com \(model.displayName(email))") { Task { await openDM(email) } }
                            .accessibilityIdentifier(A11y.Pane.dm(email))
                        if !model.book.isDM {
                            Button("Remover da sala", role: .destructive) { removing = email }
                                .accessibilityIdentifier(A11y.Pane.remove(email))
                        }
                    } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedForeground) }
                        .accessibilityLabel(Text("Mais opções"))
                        .accessibilityIdentifier(A11y.Pane.personMenu(email))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.person(email))
    }

    private struct TeamOf: Identifiable { let email: String; var id: String { email } }

    private func marks(_ email: String) -> [Team.Mark] {
        agents.map { Team.marks($0, acks: model.acks, email: email, me: model.me) } ?? []
    }

    /// The UI tests' room: you with three agents and their plan usage (one working), Rafael with two.
    static func sampleAgents(me: String, now: Double = Date().timeIntervalSince1970 * 1000) -> AgentsRoom {
        func usage(_ five: Double, _ week: Double, fiveLeftH: Double, weekLeftH: Double, account: Bool = false) -> InboxAgents.Usage {
            InboxAgents.Usage(five_hour: .init(pct: five, resets_at: (now + fiveLeftH * Team.hourMs) / 1000),
                       seven_day: .init(pct: week, resets_at: (now + weekLeftH * Team.hourMs) / 1000),
                       at: now - 60_000, account: account ? .init(email: me, plan: "max") : nil)
        }
        let mine: [AgentsRoom.Reading] = [
            .init(id: "a1", process: "p1", usage: usage(64, 38, fiveLeftH: 2, weekLeftH: 90, account: true), name: "claude-2", kind: "claude",
                  machine: "m1", machine_name: "MacBook do Gui", on: true, listening: true, working: true),
            .init(id: "a2", process: nil, usage: usage(22, 31, fiveLeftH: 3, weekLeftH: 100), name: "codex", kind: "codex",
                  machine: "m1", machine_name: "MacBook do Gui", on: true, listening: true),
            .init(id: "a3", process: nil, usage: nil, name: "claude-docs", kind: "claude", machine: "m1", machine_name: "MacBook do Gui", on: false),
        ]
        let ctx = FullAgent.Context(tokens: 36_000, window: 200_000)
        return AgentsRoom(claude_on: true, agents: [
            FullAgent(email: me, who: "claude-opus-5-5", repo: "deco-ios", seen_at: now, listening: true, context: ctx,
                      id: "p1", persona: nil, machine: "m1", delivery: true, name: "claude-2"),
            FullAgent(email: "rafael@deco.cx", who: "claude-opus-5-5", repo: nil, seen_at: now - 30_000, listening: true, context: ctx,
                      id: nil, persona: nil, machine: nil, delivery: nil, name: "claude"),
            FullAgent(email: "rafael@deco.cx", who: "codex", repo: nil, seen_at: now - 600_000, listening: false, context: nil,
                      id: nil, persona: nil, machine: nil, delivery: nil, name: "codex"),
        ], machines: [.init(id: "m1", name: "MacBook do Gui", kind: "herdr-app", online: true, on: true)], personas: nil,
        callable: mine.map { .init(id: $0.id, name: $0.name ?? "", email: me, source: "agent", kind: $0.kind, machine: $0.machine,
                                   on: $0.on ?? false, listening: $0.listening ?? false, process: $0.process) },
        mine: mine)
    }

    private func invite(_ address: String) async {
        let value = address.trimmingCharacters(in: .whitespaces).lowercased()
        await run(String(localized: "Convite não enviado.")) { try await api.invite(model.book.id, email: value) }
        if error == nil {
            UIPasteboard.general.string = String(localized: "Te convidei pra \(model.title) no deco.chat: https://chat.decocms.com/b/\(model.book.id)")
            status = String(localized: "Convite enviado pra \(value). A instrução foi copiada.")
            email = ""
        }
    }

    private func openDM(_ email: String) async {
        await run(String(localized: "Não deu para abrir a conversa.")) {
            if let id = try await api.connect(email), let url = URL(string: "cx.deco.ios://b/\(id)") {
                await UIApplication.shared.open(url)
            }
        }
    }

    /// An action of the pane; `failure`: its "Não deu para <ação>.", shown in the pane when it did not go (its raw
    /// error goes to the log).
    private func run(_ failure: String, _ action: () async throws -> Void) async {
        do {
            if !HomeModel.usesSampleData { try await action() }
            error = nil
        } catch { self.error = ErrorText.say(error, failure, context: "people") }
    }
}

/// Arquivos (files.*): tabs by kind, folders, "n versões" per name, the
/// open thread's files, Enviar arquivo, and the viewer. HTML, Markdown and
/// text open beside the chat (files.side-panel).
struct FilesPane: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var tab = "all"
    @State private var folder: String?
    @State private var viewing: [URL] = []
    @State private var viewIndex = 0
    @State private var text: FileTextView.Opened?
    @State private var uploading = false
    @State private var versionsOf: String?

    static let tabs: [(id: String, label: LocalizedStringKey)] = [("all", "Tudo"), ("img", "Imagens"), ("md", "Markdown"),
                                                                   ("txt", "Texto e CSV"), ("html", "HTML"), ("pdf", "PDF"),
                                                                   ("audio", "Áudios"), ("other", "Outros")]

    static func kind(_ file: Attachment) -> String {
        if file.type.hasPrefix("image/") { return "img" }
        if file.type.hasPrefix("audio/") { return "audio" }
        if file.type == "text/html" { return "html" }
        if file.type == "application/pdf" { return "pdf" }
        if file.name.lowercased().hasSuffix(".md") || file.type == "text/markdown" { return "md" }
        if file.type == "text/plain" || file.type == "text/csv" { return "txt" }
        return "other"
    }

    /// "Gui · 88 KB · há 5 min": who sent it, its size and when (web Files.svelte's line under the name).
    static func byline(_ file: Attachment, name: (String) -> String, now: Date = Date()) -> String {
        var parts: [String] = []
        if !file.author.isEmpty { parts.append(name(file.author)) }
        if file.size > 0 { parts.append(Int64(file.size).formatted(.byteCount(style: .file))) }
        if file.ts > 0 {
            parts.append(Date(timeIntervalSince1970: file.ts / 1000).formatted(.relative(presentation: .named, unitsStyle: .wide)))
        }
        return parts.joined(separator: " · ")
    }

    static func folderOf(_ name: String) -> String? {
        guard let slash = name.lastIndex(of: "/") else { return nil }
        return String(name[..<slash])
    }

    /// In a folder, uploads of the same name are versions of one file; at the
    /// root every upload stands alone (as the web).
    static func grouped(_ files: [Attachment]) -> [(file: Attachment, versions: [Attachment])] {
        var order: [String] = []
        var byName: [String: [Attachment]] = [:]
        for file in files.sorted(by: { $0.ts > $1.ts }) {
            let key = folderOf(file.name) == nil ? file.id : file.name
            if byName[key] == nil { order.append(key) }
            byName[key, default: []].append(file)
        }
        return order.map { (byName[$0]![0], byName[$0]!) }
    }

    private var shown: [Attachment] {
        model.files.filter { (tab == "all" || Self.kind($0) == tab) && Self.folderOf($0.name) == folder }
    }

    private var folders: [String] {
        guard folder == nil else { return [] }
        return Array(Set(model.files.filter { tab == "all" || Self.kind($0) == tab }.compactMap { Self.folderOf($0.name) })).sorted()
    }

    var body: some View {
        List {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Self.tabs, id: \.id) { item in
                        Button { tab = item.id } label: {
                            Text(item.label).font(.inter(.caption).weight(.medium)).padding(.horizontal, 10).frame(height: 28)
                                .background(Capsule().fill(tab == item.id ? Theme.primary : Theme.muted))
                                .foregroundStyle(tab == item.id ? Theme.primaryForeground : Theme.foreground)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Files.tab(item.id))
                    }
                }
            }
            if let epic = model.epic, let files = epic.files, !files.isEmpty, folder == nil {
                Section("Nesta thread") {
                    ForEach(files) { file in
                        Button { open(Attachment(id: file.id, name: file.name, type: file.type, size: 0, author: "", ts: 0)) } label: {
                            Label(file.n > 1 ? "\(file.name) · \(file.n)×" : file.name, image: "Icon-paperclip")
                        }
                    }
                }
            }
            if let folder {
                Button { self.folder = nil } label: { Label("Todas as pastas", image: "Icon-chevron-left") }
                    .accessibilityIdentifier(A11y.Files.up)
                Text(folder).font(.inter(.headline))
            }
            ForEach(folders, id: \.self) { name in
                Button { folder = name } label: { Label(name, image: "Icon-folder") }
                    .accessibilityIdentifier(A11y.Files.folder(name))
            }
            if shown.isEmpty, folders.isEmpty { Text("Nenhum arquivo ainda.").foregroundStyle(Theme.mutedForeground) }
            ForEach(Self.grouped(shown), id: \.file.id) { item in
                let file = item.file
                let pinned = model.pin(ofFile: file.id) != nil
                Button { open(file) } label: {
                    HStack(spacing: 10) {
                        FileThumb(file: file, room: model.book.id)
                        VStack(alignment: .leading, spacing: 2) {
                            Text((file.name as NSString).lastPathComponent).lineLimit(1).foregroundStyle(Theme.foreground)
                            Text(Self.byline(file, name: model.displayName))
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        Spacer()
                        if pinned {
                            Image(systemName: "pin.fill").font(.caption).foregroundStyle(Theme.mutedForeground)
                                .accessibilityLabel("Fixado")
                                .accessibilityIdentifier(A11y.Files.pinned(file.id))
                        }
                        if item.versions.count > 1 {
                            Menu("\(item.versions.count) versões") {
                                ForEach(item.versions) { version in
                                    Button(Date(timeIntervalSince1970: version.ts / 1000).formatted(.dateTime.day().month().hour().minute())) {
                                        open(version)
                                    }
                                }
                            }
                            .font(.inter(.caption))
                            .accessibilityIdentifier(A11y.Files.versions(file.name))
                        }
                    }
                }
                .accessibilityIdentifier(A11y.Pane.file(file.id))
                // pins.add-remove from Arquivos (web Files.svelte: the pin on each tile).
                .contextMenu {
                    Button { Task { await model.togglePin(file: file) } } label: {
                        Label(pinned ? "Desafixar" : "Fixar na lateral", systemImage: pinned ? "pin.slash" : "pin")
                    }
                    .accessibilityIdentifier(A11y.Files.pin(file.id))
                }
                .swipeActions(edge: .leading) {
                    Button { Task { await model.togglePin(file: file) } } label: {
                        Label(pinned ? "Desafixar" : "Fixar na lateral", systemImage: pinned ? "pin.slash" : "pin")
                    }
                    .tint(Theme.link)
                }
            }
        }
        .toolbar {
            Button { uploading = true } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Enviar arquivo").accessibilityIdentifier(A11y.Files.upload)
        }
        .fileImporter(isPresented: $uploading, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case let .success(urls) = result else { return }
            Task {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { continue }
                    let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    if let file = try? await api.upload(model.book.id, data: data, name: url.lastPathComponent, type: type) {
                        model.apply(.fileAdd(file))
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { !viewing.isEmpty }, set: { if !$0 { viewing = [] } })) {
            FileViewer(urls: viewing, index: viewIndex).ignoresSafeArea()
        }
        .navigationDestination(isPresented: Binding(get: { text != nil }, set: { if !$0 { text = nil } })) {
            if let text { FileTextView(file: text, room: model.book.id, api: api) }
        }
        .task { await model.fetchFiles() }
    }

    /// Text-like files read beside the chat; the rest in the viewer, images
    /// with their neighbours so a swipe goes to the next one.
    private func open(_ file: Attachment) {
        Task {
            let message = Message.File(id: file.id, name: (file.name as NSString).lastPathComponent, type: file.type)
            if ["md", "txt", "html"].contains(Self.kind(file)) {
                text = await FileTextView.load(message, room: model.book.id, api: api)
                return
            }
            if Self.kind(file) == "img" {
                let images = model.files.filter { Self.kind($0) == "img" }
                var urls: [URL] = []
                for image in images {
                    if let url = try? await FileDownload.local(Message.File(id: image.id, name: (image.name as NSString).lastPathComponent, type: image.type),
                                                               room: model.book.id, api: api) { urls.append(url) }
                }
                viewIndex = images.firstIndex { $0.id == file.id } ?? 0
                viewing = urls
                return
            }
            if let url = try? await FileDownload.local(message, room: model.book.id, api: api) {
                viewIndex = 0
                viewing = [url]
            }
        }
    }
}

/// Fixados (pins.*): what's pinned, Fixar um link (with an optional name),
/// Desafixar.
struct PinsPane: View {
    let model: RoomModel
    @State private var adding = false
    @State private var url = ""
    @State private var title = ""
    /// "Fixar" with a link that is not http(s): the rule, under the field (the warnings standard, C10).
    @State private var badLink = false

    var body: some View {
        List {
            if model.pins.isEmpty { Text("Nada fixado.").foregroundStyle(Theme.mutedForeground) }
            // web PinnedItems.svelte: the change in flight, then what one that did not go says.
            if model.pinsPending {
                Text("Aguardando confirmação…").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            } else if let issue = model.pinIssue {
                FailureLine(text: issue, retry: model.pinRetry)
            }
            ForEach(model.pins) { pin in
                PinRow(pin: pin, room: model.book.id, files: model.files)
                    .swipeActions { Button("Desafixar", role: .destructive) { Task { await model.unpin(pin) } } }
            }
        }
        .toolbar {
            Button { adding = true } label: { Image(systemName: "pin") }
                .accessibilityLabel("Fixar um link").accessibilityIdentifier(A11y.Files.pinLink)
        }
        // web PinnedItems.svelte data-pin-form: "Link pra fixar" and "Nome (opcional)", each its label above the field.
        .sheet(isPresented: $adding) {
            NavigationStack {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    LabeledField("Link pra fixar") {
                        TextField("Cole um link (site, repo, painel…)", text: $url)
                            .keyboardType(.URL).textContentType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .decoInput()
                            .accessibilityIdentifier(A11y.Files.pinURL)
                            .onChange(of: url) { _, _ in badLink = false }
                        if badLink {
                            Text("Use um link http(s).").font(.inter(.caption)).foregroundStyle(Theme.destructive)
                                .accessibilityIdentifier(A11y.Files.pinURLRule)
                        }
                    }
                    LabeledField("Nome (opcional)") {
                        TextField("", text: Binding(get: { title }, set: { title = String($0.prefix(80)) }))
                            .decoInput()
                            .accessibilityIdentifier(A11y.Files.pinTitle)
                    }
                    Spacer()
                }
                .padding(Spacing.xl)
                .navigationTitle("Fixar um link").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { adding = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fixar") {
                            guard RoomModel.pinnable(url) else { badLink = true; return }
                            adding = false
                            Task { await model.pin(url: url, title: title); url = ""; title = "" }
                        }
                        .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier(A11y.Files.pinSave)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}

/// A pin: links open outside; `live` ones (agents' tunnels) in a frame in
/// the app; files in the viewer; apps in Apps (pins.list, pins.live-frame).
struct PinRow: View {
    let pin: Pin
    var room: String = ""
    /// The room's files, for a file pin's name and "PDF · 2.1 MB" (web pinFileDetail).
    var files: [Attachment] = []

    /// `#app:<connection>/<tool>?<args>` for an app pin's ref; the connection is "room" when the ref has none.
    static func appLink(_ ref: String, room: String) -> URL? {
        let parts = ref.split(separator: "?", maxSplits: 1).map(String.init)
        guard let target = parts.first, let match = target.wholeMatch(of: /(?:([a-f0-9]{12}|room)\/)?([\w.-]{1,100})/),
              let args = parts.count > 1 ? AppArgs.parse(parts[1]) : [:] else { return nil }
        let query = AppArgs.format(args)
        return URL(string: "https://chat.decocms.com/b/\(room)#app:\(match.1.map(String.init) ?? "room")/\(match.2)\(query.isEmpty ? "" : "?" + query)")
    }
    @Environment(\.openURL) private var openURL
    @State private var live = false

    var body: some View {
        Button {
            switch pin.kind {
            case "live": live = true
            case "file": openURL(URL(string: "https://chat.decocms.com/b/\(room)#f\(pin.ref)")!)
            // An app pin, `[<connection>/]<tool>?a=b` (web pins/model.ts pinAppTarget): the app in the Apps pane, with its
            // default args (apps.default-args).
            case "app": if let url = Self.appLink(pin.ref, room: room) { openURL(url) }
            default: if let url = URL(string: pin.ref), url.scheme?.hasPrefix("http") == true { openURL(url) }
            }
        } label: {
            let target = PinTarget.of(pin, files: files)
            HStack(spacing: Spacing.md) {
                // web PinnedItems.svelte: the kind's tile (a globe, the GitHub branch, the live globe on warning/15, the
                // file, the app's tile), the label and its detail, and the marker of where it opens.
                Image(systemName: target.kind == .file ? "doc" : target.kind == .app ? "square.grid.2x2"
                      : target.github ? "arrow.triangle.branch" : "globe")
                    .font(.inter(size: target.kind == .link ? 18 : 16))
                    .foregroundStyle(target.kind == .live ? Theme.warning : Theme.mutedForeground)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: Radius.md).fill(target.kind == .live ? Theme.warning.opacity(0.15) : Theme.muted))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: target.label).font(.inter(size: 14)).foregroundStyle(Theme.foreground).lineLimit(1)
                    if let detail = target.detail {
                        Text(verbatim: detail).font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: target.kind == .link ? "arrow.up.right.square" : "chevron.right")
                    .font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
            }
        }
        .accessibilityIdentifier(A11y.Pane.pin(pin.id))
        .sheet(isPresented: $live) {
            NavigationStack {
                LiveFrame(url: URL(string: pin.ref)!).ignoresSafeArea(edges: .bottom)
                    .navigationTitle(pin.title ?? pin.ref).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Fechar") { live = false } }
            }
        }
    }
}

/// A live pin's page (https only), in the app.
struct LiveFrame: UIViewRepresentable {
    let url: URL
    func makeUIView(context _: Context) -> WKWebView { WKWebView() }
    func updateUIView(_ view: WKWebView, context _: Context) {
        if view.url == nil, url.scheme == "https" { view.load(URLRequest(url: url)) }
    }
}

/// Lembretes (reminders.*): name, whose, next run and errors; on/off, Editar, Apagar lembrete (confirmed), and Novo
/// lembrete (a `reminders/<name>.md` file). The form is web RemindersPanel.svelte's: "Nome" and "Texto do lembrete"
/// labelled above their fields; Editar opens it with the name fixed (web `open({ fixed: true })`), and saving writes
/// the same file again.
struct RemindersPane: View {
    let model: RoomModel
    let api: ChatAPI
    var openThread: (String, Int?) -> Void = { _, _ in }
    @State private var creating = false
    /// Editing a reminder: its name is fixed (web ReminderDraft.fixed).
    @State private var fixed = false
    @State private var name = ""
    @State private var text = ""
    @State private var error: String?
    @State private var saving = false
    @State private var deleting: Reminder?

    var body: some View {
        List {
            if model.reminders.isEmpty {
                PaneEmptyAsk(icon: "clock", title: "Nenhum lembrete ainda",
                             description: "Algo que roda num horário. Na hora, o chat posta o texto na sala e seu Claude faz.",
                             ask: String(localized: "Todo dia útil às 8h, posta um resumo do que mudou nesta sala."),
                             model: model, openThread: openThread)
                    .listRowSeparator(.hidden)
            }
            ForEach(model.reminders) { reminder in
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(get: { reminder.enabled }, set: { on in Task { await model.setReminder(reminder, on: on) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.name ?? reminder.text).lineLimit(2)
                            Text("de \(model.displayName(reminder.owner))\(reminder.every.map { " · \($0)" } ?? "")")
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                            // web: "próximo" only for a reminder that is on and reads fine.
                            if let next = reminder.next_at, reminder.enabled, reminder.error == nil {
                                Text("próximo \(Date(timeIntervalSince1970: next / 1000), format: .relative(presentation: .named))")
                                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    // A reminder the server couldn't read can't be switched (web: disabled={!!reminder.error}).
                    .disabled(reminder.error != nil)
                    .accessibilityIdentifier(A11y.Pane.reminderOn(reminder.id))
                    if reminder.error != nil {
                        // The server's own reading error is never shown (the warnings standard): one state line.
                        Label { Text("Não deu para ler o lembrete.") } icon: { DecoIcon("alert-triangle", size: 16) }
                            .font(.inter(.caption)).foregroundStyle(Theme.destructive)
                            .accessibilityIdentifier(A11y.Pane.reminderError(reminder.id))
                    }
                }
                .swipeActions {
                    Button("Apagar lembrete", role: .destructive) { deleting = reminder }
                    if reminder.name != nil { Button("Editar") { edit(reminder) } }
                }
                .contextMenu {
                    if reminder.name != nil {
                        Button { edit(reminder) } label: { Label("Editar", image: "Icon-pencil-01") }
                            .accessibilityIdentifier(A11y.Pane.editReminder)
                    }
                    Button(role: .destructive) { deleting = reminder } label: { Label("Apagar lembrete", image: "Icon-trash-01") }
                        .accessibilityIdentifier(A11y.Pane.reminderDelete(reminder.id))
                }
                .accessibilityIdentifier(A11y.Pane.reminder(reminder.id))
            }
        }
        .toolbar {
            Button { fixed = false; name = ""; text = ""; error = nil; creating = true } label: { DecoIcon("plus", size: 20) }
                .accessibilityLabel("Novo lembrete")
                .accessibilityIdentifier(A11y.Pane.newReminder)
        }
        .confirmationDialog("Apagar este lembrete?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { reminder in
            Button("Apagar lembrete", role: .destructive) { Task { await model.deleteReminder(reminder) } }
                .accessibilityIdentifier(A11y.Pane.confirmDeleteReminder)
        } message: { reminder in
            Text(verbatim: reminder.name.map { "\($0).md" } ?? reminder.text)
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        LabeledField("Nome") {
                            TextField("nome, ex.: relatorio-diario", text: Binding(get: { name }, set: { name = String($0.prefix(60)) }))
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .disabled(fixed)
                                .decoInput()
                                .accessibilityIdentifier(A11y.Pane.reminderName)
                        }
                        LabeledField("Texto do lembrete") {
                            TextField("Diga quando e o quê. Ex.: Todo dia às 8h: puxe os números de ontem e poste aqui o que mudou.",
                                      text: $text, axis: .vertical)
                                .lineLimit(3 ... 10)
                                .decoInput(multiline: true)
                                .accessibilityIdentifier(A11y.Pane.reminderText)
                        }
                        if let error { Text(verbatim: error).font(.inter(size: 14)).foregroundStyle(Theme.destructive) }
                    }
                    .padding(Spacing.xl)
                }
                .navigationTitle(fixed ? "Editar lembrete" : "Novo lembrete").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Salvar") {
                            saving = true
                            Task {
                                error = await model.saveReminder(name: name, text: text, api: api)
                                saving = false
                                if error == nil { creating = false; name = ""; text = "" }
                            }
                        }
                        .disabled(saving)
                        .accessibilityIdentifier(A11y.Pane.saveReminder)
                    }
                }
            }
        }
    }

    /// web RemindersPanel `Editar`: the form with this reminder's name (fixed) and text.
    private func edit(_ reminder: Reminder) {
        guard let reminderName = reminder.name else { return }
        fixed = true
        name = reminderName
        text = reminder.text
        error = nil
        creating = true
    }
}

/// Buscar na sala (room-shell.room-search): words and/or a person, Mostrar mais.
struct RoomSearchPane: View {
    let model: RoomModel
    let api: ChatAPI
    let openThread: (String, Int?) -> Void
    /// The words of a field outside the pane (the threads panel's top bar, decocms/chat#1564): no field of its own, and
    /// it searches as they change. Nil: the pane's own field.
    var words: String? = nil
    @State private var query = ""
    @State private var from: String?
    @State private var hits: [RoomSearchResult.Hit] = []
    @State private var more = false
    @State private var searched = false
    /// The search that came back, not the field: typing doesn't change the empty line before the answer.
    @State private var searchedTerm = ""
    @State private var searchedPerson = false

    /// Whether `text` has words the server searches: like its Book.search (and the web's searchActive), the text
    /// split on spaces, one-letter words left out.
    static func hasWords(_ text: String) -> Bool {
        text.folding(options: .diacriticInsensitive, locale: nil).split(whereSeparator: \.isWhitespace).contains { $0.utf16.count > 1 }
    }

    /// The line under an empty search: the words searched (trimmed), between typographic quotes; the room when only a
    /// person counts (no words, or one-letter ones); none when neither does, as the web. The words go in as a format
    /// argument, so `%s`, `{q}` or `<b>` show as typed.
    static func emptyLine(term: String, person: Bool, bundle: Bundle = .main) -> String? {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasWords(term) { return String(localized: "Nada encontrado para “\(term)”", bundle: bundle) }
        return person ? String(localized: "Nada encontrado nesta sala", bundle: bundle) : nil
    }

    var body: some View {
        List {
            if words == nil {
                TextField("Palavras", text: $query)
                    .onSubmit { Task { await search(reset: true) } }
                    .submitLabel(.search)
                    .accessibilityIdentifier(A11y.Pane.searchField)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(model.members, id: \.self) { email in
                        Button { from = from == email ? nil : email; Task { await search(reset: true) } } label: {
                            Text(model.displayName(email)).font(.inter(.caption).weight(.medium))
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(Capsule().fill(from == email ? Theme.primary : Theme.muted))
                                .foregroundStyle(from == email ? Theme.primaryForeground : Theme.foreground)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Pane.searchPerson(email))
                    }
                }
            }
            if searched, hits.isEmpty, let line = Self.emptyLine(term: searchedTerm, person: searchedPerson) {
                Text(line)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(2).truncationMode(.tail)
                    .accessibilityIdentifier(A11y.Pane.searchEmpty)
            }
            ForEach(hits) { hit in
                Button { openThread(hit.thread, hit.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.snippet).foregroundStyle(Theme.foreground).lineLimit(3)
                        Text("\(model.displayName(hit.author)) · \(hit.topic ?? String(localized: "principal"))")
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .accessibilityIdentifier(A11y.Pane.searchHit(hit.id))
            }
            if more {
                Button("Mostrar mais") { Task { await search(reset: false) } }
                    .accessibilityIdentifier(A11y.Pane.searchMore)
            }
        }
        .task(id: words) {
            guard let words else { return }
            // As the words change, after a short pause (one search per pause, not per letter).
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            query = words
            await search(reset: true)
        }
    }

    private func search(reset: Bool) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty || from != nil else { return }
        if HomeModel.usesSampleData {
            let all = model.messages.filter { (q.isEmpty || $0.text.localizedCaseInsensitiveContains(q)) && (from == nil || $0.author == from) }
            hits = all.map { RoomSearchResult.Hit(id: $0.id, thread: $0.thread, topic: nil, author: $0.author, snippet: $0.text, ts: $0.ts) }
            more = false
            searched = true
            searchedTerm = q
            searchedPerson = from != nil
            return
        }
        let before = reset ? nil : hits.last?.id
        guard let result = try? await api.roomSearch(model.book.id, query: q, from: from, before: before) else { return }
        hits = reset ? result.messages : hits + result.messages
        more = result.more
        searched = true
        searchedTerm = q
        searchedPerson = from != nil
    }
}


/// A file's 40 pt tile in Arquivos: the image itself for an image (as the web's preview), else its kind's symbol.
struct FileThumb: View {
    let file: Attachment
    let room: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Theme.muted)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: file.type.hasPrefix("image") ? "photo" : file.type.contains("pdf") ? "doc.richtext" : "doc")
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: file.id) {
            guard file.type.hasPrefix("image/"), !HomeModel.usesSampleData else { return }
            let path = "/api/books/\(room)/files/\(file.id)"
            image = RemoteImages.shared.cached(path)
            if image == nil { image = await RemoteImages.shared.load(path) }
        }
    }
}
