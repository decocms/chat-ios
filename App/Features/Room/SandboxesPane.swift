import SwiftUI
import UIKit

/// Agents na nuvem (sandboxes.*): your machines in this room, their state and
/// cost, Ligar / Pausar, Ver log, Terminal, Apagar; Criar sandbox (max 3) and
/// the agent do Studio.
struct SandboxesPane: View {
    /// The room these sandboxes listen to.
    let bookID: String
    let api: ChatAPI
    /// Settings › Agents na nuvem draws it in its own list, under the room picker (web CloudSettings.svelte).
    var embedded = false
    @State private var list: SandboxList?
    @State private var apiKey = ""
    @State private var token = ""
    @State private var removing: String?
    @State private var notice: String?
    @State private var error: String?
    @State private var log: String?
    @State private var terminal: SandboxList.Sandbox?
    @State private var deleting: SandboxList.Sandbox?
    @State private var studioOrg: String?
    @State private var projects: [StudioProject] = []

    private var mine: [SandboxList.Sandbox] { list?.sandboxes ?? [] }

    init(model: RoomModel, api: ChatAPI) {
        self.bookID = model.book.id
        self.api = api
    }

    init(bookID: String, api: ChatAPI, embedded: Bool) {
        self.bookID = bookID
        self.api = api
        self.embedded = embedded
    }

    var body: some View {
        if embedded { sections } else { List { sections } }
    }

    /// web SandboxPanel.svelte: the two credentials (each "conectado" with Remover, or its command and a field),
    /// then your sandboxes here and Criar sandbox.
    @ViewBuilder private var sections: some View {
        Group {
            if let list {
                credential("key", configured: list.connected)
                credential("token", configured: list.claude)
            }
            if let notice {
                Text(verbatim: notice).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Sandboxes.notice)
            }
            ForEach(mine) { sandbox in
                Section(sandbox.title ?? sandbox.name ?? sandbox.id) {
                    HStack {
                        Text(sandbox.preparing ? String(localized: "Preparando a máquina…") : stateLabel(sandbox.state))
                            .foregroundStyle(sandbox.state == "running" ? Theme.success : Theme.mutedForeground)
                            .accessibilityIdentifier(A11y.Sandboxes.state(sandbox.id))
                        Spacer()
                        if sandbox.provider != "studio" {
                            Text(sandbox.cost_unknown == true || sandbox.rate == nil ? String(localized: "Estimativa indisponível")
                                 : String(localized: "US$\(String(format: "%.2f", sandbox.rate ?? 0))/h · US$\(String(format: "%.2f", sandbox.cost ?? 0))"))
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .accessibilityIdentifier(A11y.Sandboxes.cost(sandbox.id))
                        }
                    }
                    // The machine's own error text is for the log (the warnings standard): one state line.
                    if sandbox.error != nil { Text("Não deu para ligar a máquina.").font(.inter(.caption)).foregroundStyle(Theme.destructive) }
                    if sandbox.provider != "studio" {
                        HStack {
                            Button(sandbox.state == "running" ? "Pausar" : "Ligar") {
                                Task {
                                    await run(sandbox.state == "running" ? String(localized: "Não deu para pausar a máquina.")
                                              : String(localized: "Não deu para ligar a máquina.")) {
                                        try await api.sandbox(sandbox.id, sandbox.state == "running" ? "pause" : "start")
                                    }
                                }
                            }
                            .accessibilityIdentifier(A11y.Sandboxes.power(sandbox.id))
                            Spacer()
                            Button("Ver log") { log = sandbox.log ?? String(localized: "Sem log ainda.") }
                                .accessibilityIdentifier(A11y.Sandboxes.log(sandbox.id))
                            Spacer()
                            Button("Terminal") { terminal = sandbox }.disabled(sandbox.state != "running")
                                .accessibilityIdentifier(A11y.Sandboxes.terminal(sandbox.id))
                        }
                        .buttonStyle(.borderless)
                        // web SandboxPanel: a running machine that is not ready yet can run its setup again.
                        if !sandbox.ready, sandbox.state == "running" {
                            Button("Rodar setup") { Task { await run(String(localized: "Não deu para rodar o setup.")) { try await api.sandbox(sandbox.id, "setup") } } }
                                .accessibilityIdentifier(A11y.Sandboxes.setup(sandbox.id))
                        }
                    }
                    Button("Remover", role: .destructive) { deleting = sandbox }
                }
            }
            Section {
                Button { Task { await run(String(localized: "Não deu para criar o sandbox.")) { try await api.createSandbox(bookID, name: nil) } } } label: {
                    Label("Criar sandbox", image: "Icon-plus")
                }
                .disabled(mine.count >= 3 || list?.connected == false)
                .accessibilityIdentifier(A11y.Sandboxes.create)
                if mine.count >= 3 { Text("No máximo 3 sandboxes seus por sala.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground) }
            }
            if let orgs = list?.studio_orgs, !orgs.isEmpty {
                Section("Agent do Studio") {
                    Picker("Organização", selection: $studioOrg) {
                        Text("Escolha").tag(String?.none)
                        ForEach(orgs) { Text($0.name).tag(String?.some($0.slug)) }
                    }
                    if let studioOrg {
                        Button("Agent da organização") { Task { await run(String(localized: "Não deu para criar o sandbox.")) { try await api.createSandbox(bookID, name: nil, studio: (studioOrg, nil)) } } }
                        ForEach(projects) { project in
                            Button(project.title) { Task { await run(String(localized: "Não deu para criar o sandbox.")) { try await api.createSandbox(bookID, name: nil, studio: (studioOrg, project.id)) } } }
                        }
                    }
                }
            }
            if let error { FailureLine(text: error) }
        }
        .confirmationDialog("Remover credencial?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { kind in
            Button("Remover", role: .destructive) { Task { await write(kind == "key" ? "remove-key" : "remove-token") } }
                .accessibilityIdentifier(A11y.Sandboxes.confirmRemove)
        } message: { kind in
            Text(kind == "key" ? "Os sandboxes continuam no Freestyle, mas o deco.chat não poderá ligar, pausar ou abrir o terminal sem a chave."
                 : "Sandboxes que já têm o token continuam logados até você apagá-los.")
        }
        .onChange(of: studioOrg) { _, org in
            guard let org, !HomeModel.usesSampleData else { return }
            Task { projects = (try? await api.studioProjects(org)) ?? [] }
        }
        .sheet(isPresented: Binding(get: { log != nil }, set: { if !$0 { log = nil } })) {
            NavigationStack {
                ScrollView { Text(log ?? "").font(.inter(.caption, design: .monospaced)).padding().textSelection(.enabled) }
                    .navigationTitle("Log").navigationBarTitleDisplayMode(.inline)
                    .accessibilityIdentifier(A11y.Sandboxes.logView)
            }
        }
        .sheet(item: $terminal) { sandbox in TerminalView(sandbox: sandbox, api: api) }
        .confirmationDialog("Remover sandbox?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { sandbox in
            Button("Remover", role: .destructive) { Task { await run(String(localized: "Não deu para remover o sandbox.")) { try await api.deleteSandbox(sandbox.id) } } }
        } message: { _ in
            Text("A máquina e seus arquivos serão apagados. Esta ação não pode ser desfeita.")
        }
        .task(id: bookID) {
            await load()
            // While a machine prepares, look again every 5 s (as the web).
            while !Task.isCancelled, mine.contains(where: \.preparing), !HomeModel.usesSampleData {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await load()
            }
        }
    }

    /// One credential (web SandboxPanel): its name and "conectado" with Remover (a confirm), or "não configurado"
    /// with the command that makes it, a field and Salvar.
    private func credential(_ kind: String, configured: Bool) -> some View {
        let key = kind == "key"
        let command = key ? "npx freestyle@latest tokens create deco-chat" : "claude setup-token"
        return Section {
            HStack {
                Text(key ? "Chave do Freestyle" : "Token do Claude").fontWeight(.semibold)
                Spacer()
                Text(configured ? "conectado" : "não configurado").foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Sandboxes.credential(kind))
                if configured {
                    Button("Remover") { removing = kind }.buttonStyle(.borderless)
                        .accessibilityIdentifier(A11y.Sandboxes.removeCredential(kind))
                }
            }
            if !configured {
                HStack {
                    Text(verbatim: command).font(.inter(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Copiar") { UIPasteboard.general.string = command; notice = String(localized: "Copiado") }
                        .buttonStyle(.borderless)
                }
                HStack {
                    SecureField(key ? "Chave do Freestyle" : "Token do Claude", text: key ? $apiKey : $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier(key ? A11y.Sandboxes.key : A11y.Sandboxes.token)
                    Button("Salvar") { Task { await write(kind) } }
                        .buttonStyle(.borderless)
                        .disabled((key ? apiKey : token).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier(key ? A11y.Sandboxes.saveKey : A11y.Sandboxes.saveToken)
                }
            }
        } footer: {
            if !configured {
                Text(key ? "Crie sua chave na API do Freestyle." : "Gere um token com claude setup-token e cole aqui.")
            }
        }
    }

    /// web credentials.ts `write`: save or remove the Freestyle key or the Claude token, then read again.
    private func write(_ action: String) async {
        error = nil
        do {
            if HomeModel.usesSampleData {
                if let current = list {
                    let connected = action == "key" ? true : action == "remove-key" ? false : current.connected
                    let claude = action == "token" ? true : action == "remove-token" ? false : current.claude
                    list = SandboxList(connected: connected, claude: claude, studio: current.studio, studio_orgs: current.studio_orgs,
                                       sandboxes: current.sandboxes)
                }
            } else {
                switch action {
                case "key": try await api.setFreestyleKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
                case "token": try await api.setClaudeToken(token.trimmingCharacters(in: .whitespacesAndNewlines))
                case "remove-key": try await api.setFreestyleKey(nil)
                default: try await api.setClaudeToken(nil)
                }
                await load()
            }
            if action == "key" { apiKey = "" }
            if action == "token" { token = "" }
            notice = action.hasPrefix("remove") ? String(localized: "Credencial removida.") : String(localized: "Credencial salva.")
        } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para salvar. Confira a chave."), context: "sandbox.credential")
        }
    }

    private func stateLabel(_ state: String?) -> String {
        switch state {
        case "running": String(localized: "rodando")
        case "paused", "suspended": String(localized: "pausado")
        default: state ?? ""
        }
    }

    private func load() async {
        if HomeModel.usesSampleData {
            list = list ?? SandboxList(connected: true, claude: true, studio: false, studio_orgs: nil, sandboxes: [
                .init(id: "s1", name: "dev", vm_id: "vm1", ready: true, state: "running", error: nil, log: "setup ok\nclaude listening",
                      rate: 0.13, cost: 1.2, cost_unknown: nil, provider: nil, title: nil),
            ])
            return
        }
        do { list = try await api.sandboxes(bookID); error = nil } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para carregar os sandboxes."), context: "sandboxes")
        }
    }

    /// A machine action; `failure`: its "Não deu para <ação>.", shown in the pane when it did not go.
    private func run(_ failure: String, _ action: () async throws -> Void) async {
        do {
            if HomeModel.usesSampleData {
                if let s = list?.sandboxes.first {
                    let next = s.state == "running" ? "paused" : "running"
                    list = SandboxList(connected: true, claude: true, studio: false, studio_orgs: nil, sandboxes: [
                        .init(id: s.id, name: s.name, vm_id: s.vm_id, ready: true, state: next, error: nil, log: s.log, rate: s.rate,
                              cost: s.cost, cost_unknown: nil, provider: nil, title: nil)])
                }
                return
            }
            try await action()
            await load()
        } catch { self.error = ErrorText.say(error, failure, context: "sandbox") }
    }
}
