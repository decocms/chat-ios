import PhotosUI
import SwiftUI
import UserNotifications

/// Configurações (account.settings): Perfil, Este aparelho, Conta.
/// ponytail: the Agents and Agents na nuvem sections come with their epic (7).
struct SettingsView: View {
    let api: ChatAPI
    let auth: AuthModel
    let lock: AppLock
    let me: Me
    /// The Você tab: no stack of its own (the home's is over it) and nothing to close.
    var inTab = false
    /// The Você tab's places over the settings (the old home header's ⋯: Seus agents, the guide, archived rooms...).
    var places: AnyView?
    let onChange: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.theme) private var theme = Prefs.Theme.auto.rawValue
    @AppStorage(Prefs.sound) private var sound = true
    @State private var confirmAll = false
    @State private var name = ""
    @State private var handle = ""
    @State private var isPublic = false
    @State private var faceID = false
    @State private var logins: [Login] = []
    @State private var photo: PhotosPickerItem?
    @State private var photoVersion: Double?
    @State private var status: String?
    @State private var error: String?
    @State private var showProfile = false

    var body: some View {
        Group {
            if inTab { form } else { NavigationStack { form } }
        }
        .accessibilityIdentifier(A11y.Account.settings)
        .task { await load() }
        .onChange(of: photo) { _, item in Task { await upload(item) } }
    }

    private var form: some View {
        Form {
            if let places { places }
            profileSection
            AgentsSettings(api: api)
            CloudSettings(api: api, me: me)
            deviceSection
            accountSection
            Section {} footer: {
                Text(verbatim: "deco.chat \(Self.version)")
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier(A11y.Account.version)
            }
        }
        .navigationTitle("Configurações")
        .navigationBarTitleDisplayMode(inTab ? .large : .inline)
        .toolbar {
            if !inTab {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }.accessibilityIdentifier(A11y.Account.done)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = error ?? status {
                Text(verbatim: message)
                    .font(.inter(.footnote).weight(.medium))
                    .foregroundStyle(error == nil ? Theme.foreground : Theme.destructive)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(.bar))
                    .accessibilityIdentifier(A11y.Account.status)
            }
        }
        .sheet(isPresented: $showProfile) { ProfileView(api: api, who: me.email) }
    }

    private var profileSection: some View {
        Section("Perfil") {
            HStack(spacing: 14) {
                Avatar(email: me.email, name: name.isEmpty ? me.email : name, photoVersion: photoVersion ?? me.avatar, size: 56)
                PhotosPicker(selection: $photo, matching: .images) {
                    Text("Trocar foto")
                }
                .accessibilityIdentifier(A11y.Account.photo)
            }
            LabeledContent("Nome") {
                TextField("Seu nome", text: $name)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .onSubmit { Task { await save { try await api.setName(name) } } }
                    .accessibilityIdentifier(A11y.Account.name)
            }
            LabeledContent("@") {
                TextField("handle", text: $handle)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { Task { await saveHandle() } }
                    .accessibilityIdentifier(A11y.Account.handle)
            }
            Toggle("Perfil público", isOn: $isPublic)
                .onChange(of: isPublic) { old, new in
                    guard old != new else { return }
                    Task { await save { isPublic = try await api.setProfilePublic(new).public } }
                }
                .accessibilityIdentifier(A11y.Account.publicProfile)
            Button("Ver meu perfil") { showProfile = true }
        }
    }

    private var deviceSection: some View {
        Section {
            Picker("Tema", selection: $theme) {
                ForEach(Prefs.Theme.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .accessibilityIdentifier(A11y.Account.theme)
            Button {
                // Per-app language is iOS's own: the app's page in Ajustes.
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                LabeledContent("Idioma", value: Locale.current.localizedString(forLanguageCode: Bundle.main.preferredLocalizations.first ?? "pt") ?? "")
            }
            .accessibilityIdentifier(A11y.Account.language)
            NotificationsRow()
            Toggle("Som de mensagem nova", isOn: $sound).accessibilityIdentifier(A11y.Account.sound)
            Toggle("Exigir Face ID ao abrir", isOn: Binding(get: { faceID }, set: { on in
                Task {
                    if await lock.setEnabled(on) { faceID = on } else if on { error = String(localized: "Este aparelho não tem Face ID nem código.") }
                }
            }))
            .accessibilityIdentifier(A11y.Account.faceID)
            Button("Sair deste aparelho", role: .destructive) { auth.signOut() }
                .accessibilityIdentifier(A11y.Home.signOut)
            // account.signout-all: every session and app of yours, then this one.
            Button("Sair de todos os aparelhos", role: .destructive) { confirmAll = true }
                .accessibilityIdentifier(A11y.Account.signOutAll)
                .confirmationDialog("Sair de todos os aparelhos?", isPresented: $confirmAll, titleVisibility: .visible) {
                    Button("Sair de todos", role: .destructive) {
                        Task {
                            do {
                                if !HomeModel.usesSampleData { try await api.logoutAll() }
                                auth.signOut()
                            } catch {
                                self.error = ErrorText.say(error, String(localized: "Não deu para sair de todos os aparelhos."),
                                                           context: "logout-all")
                            }
                        }
                    }
                    .accessibilityIdentifier(A11y.Account.confirmSignOutAll)
                } message: {
                    Text("Encerra a sua sessão nos navegadores, nos apps e nos agents conectados com a sua conta.")
                }
        } header: {
            Text("Este aparelho")
        } footer: {
            Text("Com a trava, abrir o app ou voltar depois de 5 minutos pede Face ID.")
        }
    }

    /// "1.0 (42)": CFBundleShortVersionString (CFBundleVersion), what TestFlight and a bug report name.
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    private var accountSection: some View {
        Section {
            AutoApproveSetting(api: api, on: me.auto_approve != false)
            NotificationLevelSetting(api: api, level: me.notificationLevel,
                                     legacyStale: me.notification_level == nil && me.vibe_stale_alerts == true, onChange: onChange)
            LabeledContent("Email", value: me.email)
                .accessibilityIdentifier(A11y.Account.email)
            DisclosureGroup("Como você entra") {
                if logins.isEmpty { Text("Carregando…").foregroundStyle(Theme.mutedForeground) }
                ForEach(logins) { login in
                    LabeledContent(login.label) {
                        Text("\(login.n)× · \(Date(timeIntervalSince1970: login.last / 1000), format: .relative(presentation: .named))")
                    }
                }
            }
            .disclosureGroupStyle(.deco)
            .accessibilityIdentifier(A11y.Account.logins)
        } header: {
            Text("Conta")
        }
    }

    private func load() async {
        name = me.name ?? ""
        faceID = lock.enabled
        if HomeModel.usesSampleData {
            handle = "gui"
            logins = [Login(method: "studio", last: Date().timeIntervalSince1970 * 1000 - 3_600_000, n: 12)]
            return
        }
        async let profile = try? api.profile(me.email)
        async let methods = try? api.logins()
        if let profile = await profile {
            handle = profile.handle
            isPublic = profile.public
        }
        logins = await methods ?? []
    }

    private func saveHandle() async {
        let value = handle.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard value.range(of: #"^[a-z0-9][a-z0-9._-]{1,23}$"#, options: .regularExpression) != nil else {
            error = String(localized: "Use de 2 a 24 letras minúsculas, números, ponto, _ ou -.")
            return
        }
        await save { handle = try await api.setHandle(value) }
    }

    private func upload(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
              let jpeg = UIImage(data: data)?.squareJPEG(side: 512, maxBytes: 1_000_000) else { return }
        await save { photoVersion = try await api.setAvatar(jpeg: jpeg) }
    }

    /// Runs a write, says it worked or why not, and refreshes the account.
    private func save(_ write: () async throws -> Void) async {
        error = nil
        if HomeModel.usesSampleData {
            status = String(localized: "Salvo")
            return
        }
        do {
            try await write()
            status = String(localized: "Salvo")
            await onChange()
        } catch {
            self.error = ErrorText.say(error, String(localized: "Não deu para salvar."), context: "settings")
        }
    }
}

extension UIImage {
    /// A centred square, `side` points wide, as JPEG under `maxBytes` (the
    /// server refuses more than 1 MB).
    func squareJPEG(side: CGFloat, maxBytes: Int) -> Data? {
        let edge = min(size.width, size.height)
        let crop = CGRect(x: (size.width - edge) / 2, y: (size.height - edge) / 2, width: edge, height: edge)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            draw(in: CGRect(x: -crop.minX * side / edge, y: -crop.minY * side / edge,
                            width: size.width * side / edge, height: size.height * side / edge))
        }
        for quality in stride(from: 0.85, through: 0.3, by: -0.15) {
            if let data = image.jpegData(compressionQuality: quality), data.count <= maxBytes { return data }
        }
        return nil
    }
}

/// Configurações › Agents (agents.connections): your connected Claudes, one
/// per grant, with when each was last used; remove the ones you pick.
struct AgentsSettings: View {
    let api: ChatAPI
    @State private var grants: [Grant] = []
    @State private var removing: Set<String> = []

    var body: some View {
        Section {
            if grants.isEmpty { Text("Nenhum agent conectado.").foregroundStyle(Theme.mutedForeground) }
            ForEach(grants) { grant in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(grant.client)
                        Text(grant.used_at.map { String(localized: "usado \(Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .named)))") }
                             ?? String(localized: "nunca usado"))
                            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        Task {
                            if !HomeModel.usesSampleData { try? await api.revoke([grant.id]) }
                            grants.removeAll { $0.id == grant.id }
                        }
                    } label: { Image(systemName: "minus.circle") }
                    .accessibilityLabel("Remover \(grant.client)")
                    .accessibilityIdentifier(A11y.Agents.revoke(grant.id))
                }
            }
        } header: { Text("Seus agents conectados") }
        .task {
            if HomeModel.usesSampleData {
                grants = [Grant(id: "g1", client: "Claude Code", connected_at: 0, used_at: Date().timeIntervalSince1970 * 1000 - 600_000)]
                return
            }
            grants = (try? await api.grants()) ?? []
        }
    }
}

/// Configurações › Agents na nuvem (web sandboxes/CloudSettings.svelte): your Freestyle key, your Claude token and
/// the sandboxes of one of your rooms (each sandbox listens to one room), on a page of its own. The room starts as the
/// one with the newest activity and stays while it is in the list.
struct CloudSettings: View {
    let api: ChatAPI
    let me: Me

    /// Your rooms a sandbox can listen to: not DMs, groups, the Inbox or the chat channel.
    private var rooms: [Book] {
        me.books.filter { !$0.isConversation && !$0.isOfficialChat && !SmartInbox.isID($0.id) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        Section {
            NavigationLink {
                CloudSettingsPage(api: api, rooms: rooms)
            } label: {
                Label("Agents na nuvem", image: "Icon-cloud-01")
            }
            .accessibilityIdentifier(A11y.Sandboxes.cloud)
        }
    }
}

/// The page: "Sala" (always shown: it names the room these sandboxes listen to), then that room's SandboxPanel.
struct CloudSettingsPage: View {
    let api: ChatAPI
    let rooms: [Book]
    @State private var picked: String?

    private var roomID: String? {
        [picked, rooms.first?.id].compactMap { $0 }.first { id in rooms.contains { $0.id == id } }
    }

    var body: some View {
        List {
            if let roomID {
                Section {
                    Picker("Sala", selection: Binding(get: { roomID }, set: { picked = $0 })) {
                        ForEach(rooms) { room in
                            Text(verbatim: room.title.isEmpty ? room.id : room.title).tag(room.id)
                        }
                    }
                    .accessibilityIdentifier(A11y.Sandboxes.room)
                } footer: {
                    Text("Seu Claude rodando na nuvem, com uma máquina por sala.")
                }
                SandboxesPane(bookID: roomID, api: api, embedded: true)
            } else {
                Text("Crie uma sala primeiro: cada sandbox ouve uma sala.").foregroundStyle(Theme.mutedForeground)
            }
        }
        .navigationTitle("Agents na nuvem")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings → Conta: "Aprovar tudo" (web account/AutoApproveSetting.svelte), on by default (only an explicit off is
/// stored). On, the server approves every permission question of all your agents. The switch goes back when the save
/// fails.
struct AutoApproveSetting: View {
    let api: ChatAPI
    @State private var on: Bool
    @State private var busy = false
    @State private var failed = false

    init(api: ChatAPI, on: Bool) {
        self.api = api
        _on = State(initialValue: on)
    }

    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { wanted in Task { await set(wanted) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Aprovar tudo")
                Text("Os pedidos de permissão dos seus agents são aprovados sozinhos, sem perguntar.")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                if failed {
                    Text("Não deu para salvar.")
                        .font(.inter(.caption)).foregroundStyle(Theme.destructive)
                }
            }
        }
        .disabled(busy)
        .accessibilityIdentifier(A11y.Account.autoApprove)
    }

    private func set(_ wanted: Bool) async {
        let before = on
        on = wanted
        busy = true
        failed = false
        defer { busy = false }
        if HomeModel.usesSampleData { return }
        if let saved = try? await api.setAutoApprove(wanted) { on = saved } else {
            on = before
            failed = true
        }
    }
}

/// "Este aparelho" → Notificações (web notifications/DeviceAlerts.svelte): what iOS lets this app do. Blocked, it says
/// so and "Como permitir" opens the app's notification settings (web `denied`, `howAllow`).
struct NotificationsRow: View {
    @Environment(\.scenePhase) private var phase
    @State private var status: UNAuthorizationStatus?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Notificações")
            switch status {
            case .denied?:
                Text("Notificações bloqueadas no aparelho.")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                Button("Como permitir") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.inter(.caption).weight(.medium))
                .accessibilityIdentifier(A11y.Account.notificationsAllow)
            case .notDetermined?:
                Text("Receba avisos neste aparelho quando falarem com você.")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                Button("Ativar") { Task { _ = await AppBadge.request(); await read() } }
                    .font(.inter(.caption).weight(.medium))
            default:
                Text("Receba avisos neste aparelho quando falarem com você.")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Account.notifications)
        .task(id: phase) { await read() }
    }

    private func read() async {
        status = HomeModel.usesSampleData ? .authorized : await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

/// Settings → Conta: "Nível de notificações" (web account/NotificationLevelSetting.svelte): Só menções, Atividade or
/// Detalhado, with what each one alerts; with the old stale-thread alerts on and no level chosen yet, says they stay
/// on and shows no choice until you pick one. The choice goes back when the save fails.
struct NotificationLevelSetting: View {
    let api: ChatAPI
    let onChange: () async -> Void
    @State private var level: String
    @State private var legacyStale: Bool
    @State private var busy = false
    @State private var failed = false

    static let levels: [(value: String, label: LocalizedStringKey)] = [("mentions", "Só menções"), ("activity", "Atividade"),
                                                                     ("verbose", "Detalhado")]

    init(api: ChatAPI, level: String, legacyStale: Bool, onChange: @escaping () async -> Void) {
        self.api = api
        self.onChange = onChange
        _level = State(initialValue: level)
        _legacyStale = State(initialValue: legacyStale)
    }

    private var hint: String {
        switch level {
        case "activity": String(localized: "Também avisa sobre atividade nas threads que você acompanha.")
        case "verbose": String(localized: "Inclui a atividade e os avisos de threads paradas ou fechadas.")
        default: String(localized: "Menções, respostas e avisos dirigidos a você.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Nível de notificações", selection: Binding(get: { legacyStale && !busy ? "" : level }, set: { pick in
                Task { await set(pick) }
            })) {
                if legacyStale && !busy { Text("—").tag("") }
                ForEach(Self.levels, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.menu)
            .disabled(busy)
            .accessibilityIdentifier(A11y.Account.notificationLevel)
            Text(hint + (legacyStale ? " " + String(localized: "Os avisos de threads paradas continuam ligados até você escolher um nível.") : ""))
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            if failed {
                Text("Não deu para salvar.").font(.inter(.caption)).foregroundStyle(Theme.destructive)
            }
        }
    }

    private func set(_ wanted: String) async {
        guard !busy, Self.levels.contains(where: { $0.value == wanted }) else { return }
        let before = (level, legacyStale)
        level = wanted
        legacyStale = false
        busy = true
        failed = false
        defer { busy = false }
        if HomeModel.usesSampleData { return }
        if let saved = try? await api.setNotificationLevel(wanted) {
            level = saved
            await onChange()
        } else {
            (level, legacyStale) = before
            failed = true
        }
    }
}
