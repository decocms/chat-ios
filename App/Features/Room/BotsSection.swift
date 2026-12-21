import SwiftUI

/// The room's channel bots in Pessoas (web features/hooks/BotsSection.svelte, botsApi.ts): each with its picture, name
/// and BOT tag, Remover bot (confirmed), and Adicionar bot (a new one: name and https URL; the answer shows its token
/// and signing secret once, to copy). Where a bot card's "Gerenciar" leads (profile.bot-card).
struct BotsSection: View {
    let model: RoomModel
    let api: ChatAPI
    @State private var bots: [RoomBots.Bot]?
    @State private var loadFailed = false
    @State private var error: String?
    @State private var removing: RoomBots.Bot?
    @State private var adding = false

    var body: some View {
        Section {
            if let error { Text(verbatim: error).font(.inter(.caption)).foregroundStyle(Theme.destructive) }
            if loadFailed {
                HStack {
                    Text("Não deu pra carregar os bots.").font(.inter(.caption)).foregroundStyle(Theme.destructive)
                    Button("Tentar de novo") { Task { await load() } }.buttonStyle(.deco(.ghost)).controlSize(.small)
                }
            } else if let bots {
                ForEach(bots, id: \.id) { bot in row(bot) }
            } else {
                Spinner().controlSize(.mini).frame(maxWidth: .infinity)
            }
        } header: {
            HStack {
                Text("Bots")
                Spacer()
                Button { adding = true } label: { Image(systemName: "plus") }
                    .buttonStyle(.decoIcon).controlSize(.mini)
                    .accessibilityLabel(Text("Adicionar bot"))
                    .accessibilityIdentifier(A11y.Pane.addBot)
            }
        }
        .task { await load() }
        .confirmationDialog("Remover bot", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { bot in
            Button("Remover", role: .destructive) { Task { await remove(bot) } }
                .accessibilityIdentifier(A11y.Pane.confirmRemoveBot)
        } message: { bot in
            Text("Remover o bot \(bot.name ?? "") desta sala? Ele para de receber mensagens daqui e as mensagens antigas ficam na sala. Se esta for a última sala do bot, o bot é apagado e o token deixa de valer.")
        }
        .sheet(isPresented: $adding) {
            AddBotSheet(model: model, api: api) { made in
                if let made { bots = (bots ?? []) + [made] }
            }
        }
    }

    private func row(_ bot: RoomBots.Bot) -> some View {
        HStack(spacing: Spacing.md) {
            BotPicture(url: bot.avatar_url)
            Text(verbatim: bot.name ?? bot.id).lineLimit(1)
            BotTag(label: "Bot instalado nesta sala")
            Spacer()
            Button { error = nil; removing = bot } label: { Image(systemName: "xmark") }
                .buttonStyle(.decoIcon).controlSize(.mini).foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel(Text("Remover \(bot.name ?? "")"))
                .accessibilityIdentifier(A11y.Pane.removeBot(bot.id))
        }
        .frame(minHeight: 36)
        .accessibilityIdentifier(A11y.Pane.bot(bot.id))
    }

    private func load() async {
        loadFailed = false
        if HomeModel.usesSampleData {
            bots = bots ?? [RoomBots.Bot(id: "b1", created_by_name: "Gui", created_at: Date().timeIntervalSince1970 * 1000 - 86_400_000,
                                         name: "deploy-bot")]
            return
        }
        do { bots = try await api.bots(model.book.id).bots } catch { loadFailed = true }
    }

    private func remove(_ bot: RoomBots.Bot) async {
        if !HomeModel.usesSampleData {
            do { try await api.removeBot(model.book.id, bot: bot.id) } catch {
                self.error = String(localized: "Não deu pra remover o bot. Tente de novo.")
                return
            }
        }
        bots?.removeAll { $0.id == bot.id }
    }
}

/// A bot's picture (web Avatar subject bot): its image on our origin, else the bolt.
private struct BotPicture: View {
    let url: String?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else {
                Image(systemName: "bolt.fill").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.muted)
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { return }
            image = RemoteImages.shared.cached(url)
            if image == nil { image = await RemoteImages.shared.load(url) }
        }
    }
}

/// web BotsSection "Adicionar bot" → Bot novo: "Nome do bot" and "URL do bot" (https), then the token and the signing
/// secret, shown once, to copy.
private struct AddBotSheet: View {
    let model: RoomModel
    let api: ChatAPI
    let done: (RoomBots.Bot?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var busy = false
    @State private var error: String?
    @State private var made: ChatAPI.InstalledBot?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    if let made { madeView(made) } else { form }
                }
                .padding(Spacing.xl)
            }
            .navigationTitle("Adicionar bot").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(made == nil ? "Cancelar" : "Fechar") { dismiss() }
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            LabeledField("Nome do bot") {
                TextField("", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .decoInput().accessibilityIdentifier(A11y.Pane.botName)
            }
            LabeledField("URL do bot") {
                TextField(text: $url, prompt: Text(verbatim: "https://exemplo.com/deco")) { Text("URL do bot") }
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .decoInput(invalid: !url.isEmpty && Self.urlProblem(url))
                    .accessibilityIdentifier(A11y.Pane.botURL)
            }
            if let error { Text(verbatim: error).font(.inter(size: 14)).foregroundStyle(Theme.destructive) }
            Button {
                Task { await install() }
            } label: {
                HStack(spacing: Spacing.sm) {
                    if busy { Spinner().controlSize(.mini) }
                    Text("Adicionar bot")
                }
            }
            .buttonStyle(.deco)
            .disabled(busy)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityIdentifier(A11y.Pane.botSave)
        }
    }

    private func madeView(_ made: ChatAPI.InstalledBot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            Label("Copie agora: o token e o segredo de assinatura aparecem só desta vez. Trate como senha.",
                  systemImage: "exclamationmark.triangle")
                .font(.inter(size: 14)).foregroundStyle(Theme.warning)
                .padding(Spacing.lg).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.warning.opacity(0.1)))
            if let asked = made.asked {
                Text("@\(asked) é de uma pessoa, então o bot ficou @\(made.name ?? "").")
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            if let token = made.token { secret(Text("Token"), token) }
            if let secretValue = made.signing_secret { secret(Text("Segredo de assinatura"), secretValue) }
            Button("Pronto") { dismiss() }.buttonStyle(.deco).frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier(A11y.Pane.botDone)
        }
    }

    private func secret(_ label: Text, _ value: String) -> some View {
        LabeledField(label) {
            HStack {
                Text(verbatim: value).font(.inter(size: 13, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                Button { UIPasteboard.general.string = value } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.decoIcon).controlSize(.small)
                    .accessibilityLabel(Text("Copiar"))
            }
            .decoInput()
        }
    }

    /// web botsApi.ts botUrlProblem: the server takes https on port 443 only.
    static func urlProblem(_ raw: String) -> Bool {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespaces)), url.host != nil else { return true }
        return url.scheme != "https" || (url.port != nil && url.port != 443)
    }

    private func install() async {
        error = nil
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { error = String(localized: "Dê um nome ao bot."); return }
        guard !Self.urlProblem(url) else { error = String(localized: "Use uma URL https (porta 443), como https://exemplo.com/deco."); return }
        busy = true
        defer { busy = false }
        if HomeModel.usesSampleData {
            made = ChatAPI.InstalledBot(id: "b2", name: name, created_at: Date().timeIntervalSince1970 * 1000, avatar_url: nil,
                                        token: "dct_sample", signing_secret: "whsec_sample", asked: nil)
        } else {
            do { made = try await api.installBot(model.book.id, name: name, url: url.trimmingCharacters(in: .whitespaces)) } catch {
                self.error = String(localized: "Não deu pra adicionar o bot. Tente de novo.")
                return
            }
        }
        if let made {
            done(RoomBots.Bot(id: made.id, created_by_name: nil, created_at: made.created_at, name: made.name, avatar_url: made.avatar_url))
        }
    }
}
