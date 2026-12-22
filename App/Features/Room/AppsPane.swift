import SwiftUI
import WebKit

/// Apps (apps.*): "Esta sala" (room apps, `apps/<name>.html`) and the room's
/// MCP connections with their apps and tools. Conectar app, Entrar, Remover.
struct AppsPane: View {
    let model: RoomModel
    let api: ChatAPI
    let auth: AuthModel
    /// The app a link points to: open once it's in the list (navigation.deep-links).
    @State var linked: RoomLink.Target?
    @State private var connections: [Connection] = []
    @State private var open: AppSource?
    @State private var connecting = false
    @State private var removing: Connection?
    @State private var error: String?
    /// apps.signin: the connection's sign-in page, open in the app's own web view.
    @State private var signingIn: SigninPage?

    /// Newest file per app name (web apps/model.ts roomApps).
    private var roomApps: [(name: String, file: Attachment)] {
        var seen = Set<String>()
        return model.files.filter { $0.type == "text/html" && $0.name.range(of: #"^apps/[\w.-]+\.html$"#, options: [.regularExpression, .caseInsensitive]) != nil }
            .sorted { $0.ts > $1.ts }
            .compactMap { file in
                let name = String(file.name.dropFirst(5).dropLast(5))
                return seen.insert(name).inserted ? (name, file) : nil
            }
    }

    var body: some View {
        List {
            if let open {
                Section {
                    AppFrame(host: AppHost(source: open, model: model, api: api), allowsSharing: true).id(open.id)
                    Button("Fechar app") { self.open = nil }.font(.inter(.caption))
                }
            }
            Section("Esta sala") {
                if roomApps.isEmpty { Text("Nenhum app nesta sala ainda.").foregroundStyle(Theme.mutedForeground) }
                ForEach(roomApps, id: \.file.id) { app in
                    HStack {
                        Button { open = .room(name: app.name, fileID: app.file.id) } label: {
                            Label(app.name, image: "Icon-grid-01")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Apps.room(app.name))
                        if AppShareLink.appName(app.file.name, type: app.file.type) != nil {
                            AppShareButton(file: app.file.id, model: model, api: api, placement: "apps")
                        }
                    }
                }
            }
            ForEach(connections) { connection in
                Section {
                    if !connection.signed_in {
                        Button("Entrar em \(connection.host)") { Task { await signIn(connection) } }
                            .accessibilityIdentifier(A11y.Apps.signin(connection.id))
                    } else {
                        Text("Você entrou em \(connection.host) com a sua conta.").font(.inter(.caption))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    ForEach(connection.apps) { app in
                        Button { open = .connection(id: connection.id, tool: app.tool, title: app.title ?? app.tool) } label: {
                            VStack(alignment: .leading) {
                                Label(app.title ?? app.tool, systemImage: "app.connected.to.app.below.fill")
                                if let description = app.description {
                                    Text(description).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(2)
                                }
                            }
                        }
                        .accessibilityIdentifier(A11y.Apps.app(connection.id, app.tool))
                    }
                    DisclosureGroup("\(connection.tools.count) tools") {
                        ForEach(connection.tools) { tool in
                            VStack(alignment: .leading) {
                                Text(tool.name).font(.inter(.caption, design: .monospaced))
                                if let d = tool.description { Text(d).font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground) }
                            }
                        }
                    }
                    .disclosureGroupStyle(.deco)
                    if connection.mine {
                        Button("Remover conexão", role: .destructive) { removing = connection }
                            .accessibilityIdentifier(A11y.Apps.remove(connection.id))
                    }
                } header: {
                    Text("\(connection.title) · \(connection.scope == "room" ? String(localized: "da sala") : String(localized: "só minha"))")
                }
            }
            if let error { FailureLine(text: error) }
        }
        .toolbar {
            if !model.book.isChatChannel {
                Button { connecting = true } label: { DecoIcon("plus", size: 20) }
                    .accessibilityLabel("Conectar app").accessibilityIdentifier(A11y.Apps.connect)
            }
        }
        .sheet(item: $signingIn) { page in
            SigninWeb(page: page, api: api) { callback in
                signingIn = nil
                Task {
                    if let callback, !(await api.finishConnectionSignin(callback)) {
                        error = String(localized: "Não deu para entrar nessa conexão.")
                    }
                    await load()
                }
            }
        }
        .sheet(isPresented: $connecting) {
            ConnectSheet(model: model, api: api) { connection, needsSignIn in
                connecting = false
                Task {
                    await load()
                    if needsSignIn, let connection { await signIn(connection) }
                }
            }
        }
        .confirmationDialog("Remover conexão?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { connection in
            Button("Remover conexão", role: .destructive) {
                Task {
                    if !HomeModel.usesSampleData { try? await api.removeConnection(model.book.id, connection.id) }
                    connections.removeAll { $0.id == connection.id }
                }
            }
            .accessibilityIdentifier(A11y.Apps.confirmRemove)
        }
        .task {
            openLinked()
            await model.fetchFiles()
            await load()
            openLinked()
            if case .app(_, .some, _) = linked { error = String(localized: "App não encontrado nesta sala.") }
        }
        // The socket says `conns` when connections change.
        .onChange(of: model.connectionsVersion) { _, _ in Task { await load() } }
    }

    private func openLinked() {
        guard case let .app(connection, tool?, args) = linked else { return }
        if connection == "room" {
            open = roomApps.first { $0.name == tool }.map { .room(name: $0.name, fileID: $0.file.id) }
        } else if let app = connections.first(where: { $0.id == connection })?.apps.first(where: { $0.tool == tool }) {
            open = .connection(id: connection, tool: tool, title: app.title ?? tool, args: args)
        }
        if open != nil { linked = nil }
    }

    private func load() async {
        guard !model.book.isChatChannel else { return }
        if HomeModel.usesSampleData {
            if connections.isEmpty {
                connections = [Connection(id: "abc123abc123", title: "deco Studio", host: "studio.decocms.com", scope: "room", mine: true,
                                          signed_in: false, apps: [.init(tool: "board", title: "Quadro", description: "Tarefas do Studio")],
                                          tools: [.init(name: "TASK_LIST", description: "Lista tarefas")])]
            }
            return
        }
        do { connections = try await api.connections(model.book.id); error = nil } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para carregar os apps."), context: "connections")
        }
    }

    /// apps.signin (Android AppsPaneModel.signIn): the server's sign-in redirect, read as you, opens in the app's web
    /// view; its callback is finished with your Bearer (so it needs no deco.chat session in Safari), then the list is
    /// read again.
    private func signIn(_ connection: Connection) async {
        guard !HomeModel.usesSampleData else {
            connections = connections.map { c in
                c.id == connection.id ? Connection(id: c.id, title: c.title, host: c.host, scope: c.scope, mine: c.mine,
                                                   signed_in: true, apps: c.apps, tools: c.tools) : c
            }
            return
        }
        do {
            signingIn = SigninPage(connection: connection, url: try await api.connectionSignin(model.book.id, id: connection.id))
        } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para entrar nessa conexão."), context: "connection.signin")
        }
    }
}

struct SigninPage: Identifiable {
    let connection: Connection
    let url: URL
    var id: String { connection.id }
}

/// apps.signin (Android AppsPane.kt SigninWeb): the connection's own login in a web view, full screen, "Entrar em
/// <host>" with ✕. When the server's OAuth comes back to /api/mcp-oauth/callback on our origin, the page doesn't load
/// it: `done` gets the URL, and the app finishes it with your Bearer. ✕ is `done(nil)`.
struct SigninWeb: View {
    let page: SigninPage
    let api: ChatAPI
    let done: (URL?) -> Void

    var body: some View {
        NavigationStack {
            SigninWebView(url: page.url, isCallback: api.isSigninCallback, done: done)
                .ignoresSafeArea(edges: .bottom)
                .accessibilityIdentifier(A11y.Apps.signinWeb)
                .navigationTitle(Text("Entrar em \(page.connection.host)"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { done(nil) } label: { DecoIcon("x", size: 20) }.accessibilityLabel("Fechar")
                    }
                }
        }
    }
}

private struct SigninWebView: UIViewRepresentable {
    let url: URL
    let isCallback: (URL) -> Bool
    let done: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(isCallback: isCallback, done: done) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_: WKWebView, context _: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let isCallback: (URL) -> Bool
        let done: (URL?) -> Void
        private var finished = false

        init(isCallback: @escaping (URL) -> Bool, done: @escaping (URL?) -> Void) {
            self.isCallback = isCallback
            self.done = done
        }

        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, isCallback(url) else { return decisionHandler(.allow) }
            decisionHandler(.cancel)
            guard !finished else { return }
            finished = true
            done(url)
        }
    }
}

/// apps.connect: an MCP server URL and Quem pode usar.
struct ConnectSheet: View {
    let model: RoomModel
    let api: ChatAPI
    let done: (Connection?, Bool) -> Void
    @State private var url = ""
    @State private var title = ""
    @State private var scope = "me"
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("https://servidor.com/mcp", text: $url).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier(A11y.Apps.url)
                TextField("Nome (opcional)", text: $title)
                Section("Quem pode usar") {
                    RadioGroup(selection: $scope, options: [
                        ("me", Text("Só minha: só eu e meus agents")),
                        ("room", Text("Da sala: todo mundo vê; cada um entra com a própria conta")),
                    ])
                    .padding(.vertical, Spacing.xs)
                }
                if let error { Text(verbatim: error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle("Conectar app").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { done(nil, false) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Conectar") { Task { await connect() } }
                        .disabled(busy || URL(string: url)?.scheme?.hasPrefix("http") != true)
                        .accessibilityIdentifier(A11y.Apps.connectSave)
                }
            }
        }
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        if HomeModel.usesSampleData { done(nil, false); return }
        do {
            let (connection, needs) = try await api.connect(model.book.id, url: url, scope: scope, title: title)
            done(connection, needs)
        } catch { self.error = ErrorText.say(error, String(localized: "Não deu para conectar o app."), context: "connect") }
    }
}
