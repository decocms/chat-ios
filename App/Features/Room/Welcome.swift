import SwiftUI

/// onboarding.welcome: the first time you open a room someone else made, four
/// steps — who called you, each brings their own agent, the context is
/// everyone's, and the line that connects your agent. Once per account on this
/// device (web `vb.welcomed.<account>`; Android RoomStart.kt).
enum Welcome {
    /// `beenHere`: you already wrote in this room, so it is not your first (no tour over a room you know;
    /// decocms/chat-desktop#376 `been_here`).
    static func shows(book: Book, me: String?, beenHere: Bool = false) -> Bool {
        guard let me, let owner = book.owner, !owner.isEmpty, !book.isConversation, !beenHere,
              owner.caseInsensitiveCompare(me) != .orderedSame else { return false }
        return !welcomed(me)
    }

    static func done(_ me: String?) {
        if let me { UserDefaults.standard.set(true, forKey: "welcomed.\(me)") }
    }

    private static func welcomed(_ me: String) -> Bool {
        UserDefaults.standard.bool(forKey: "welcomed.\(me)") || UserDefaults.standard.bool(forKey: "welcomed.\(me.lowercased())")
    }

    static let carriedKey = "welcomed.carried"

    /// At launch, once (decocms/chat-desktop#376 `seen_on_start`): an account this app knew before this check existed
    /// (the account's copy on the device, AccountCopy, or the copy before it, me.json) has seen rooms already and counts
    /// as welcomed, as on the web, where the mark was set on the first room you ever opened. Without it, everyone who
    /// updated would get the welcome in rooms they have been in for months. A fresh install still gets it in the first
    /// room of someone else's. Runs before the home writes a copy of its own.
    static func carryOnStart(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: carriedKey) else { return }
        defaults.set(true, forKey: carriedKey)
        struct Saved: Decodable { var account: String?; var email: String? }
        for file in ["account.json", "me.json"] {
            guard let data = LocalCache.read(file), let saved = try? JSONDecoder().decode(Saved.self, from: data),
                  let account = (saved.account ?? saved.email)?.lowercased(), !account.isEmpty else { continue }
            defaults.set(true, forKey: "welcomed.\(account)")
            return
        }
    }
}

struct WelcomeSheet: View {
    let inviter: String
    let room: String
    let roomID: String
    let close: () -> Void
    @State private var step = 0
    @State private var copied = false

    private var prompt: String { AgentsPane.prompt(room: roomID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: ["hand.wave", "person.crop.circle.badge.plus", "square.stack.3d.up", "terminal"][step])
                .font(.inter(size: 34, weight: .medium))
                .foregroundStyle(Theme.brandGreenText)
                .frame(height: 44)
            Text(title).font(.inter(.title2).weight(.bold))
            Text(text).font(.inter(.body)).foregroundStyle(Theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            if step == 3 {
                Text(prompt).font(.inter(.footnote, design: .monospaced))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted))
                    .textSelection(.enabled)
                Button { UIPasteboard.general.string = prompt; copied = true } label: {
                    Label(copied ? "Copiado" : "Copiar", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .accessibilityIdentifier(A11y.Room.welcomeCopy)
            }
            Spacer(minLength: 0)
            HStack {
                Button(step == 0 ? "Pular" : "Voltar") { if step == 0 { close() } else { withAnimation { step -= 1 } } }
                    .accessibilityIdentifier(A11y.Room.welcomeBack)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0 ..< 4) { i in
                        Circle().fill(i == step ? Theme.foreground : Theme.mutedForeground.opacity(0.35)).frame(width: 7, height: 7)
                    }
                }
                .accessibilityLabel("\(step + 1) de 4")
                Spacer()
                Button(step == 3 ? "Entrar na sala" : "Próximo") { if step == 3 { close() } else { withAnimation { step += 1 } } }
                    .buttonStyle(.deco)
                    .accessibilityIdentifier(A11y.Room.welcomeNext)
            }
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.welcome)
    }

    private var title: LocalizedStringKey {
        switch step {
        case 0: "Bem-vindo ao deco.chat"
        case 1: "Cada um traz o seu agent"
        case 2: "O contexto é de todo mundo"
        default: "Conecte o seu agent"
        }
    }

    private var text: String {
        switch step {
        case 0:
            // Name the room only when it adds something ("Gimenes te chamou pra Gimenes" would not).
            let called = room.isEmpty || room.caseInsensitiveCompare(inviter) == .orderedSame
                ? String(localized: "\(inviter) te chamou pra cá.")
                : String(localized: "\(inviter) te chamou pra \(room).")
            return called + " " + String(localized: "Aqui o chat, as tarefas e o doc do projeto ficam juntos, e o agent de cada um trabalha com o mesmo contexto.")
        case 1:
            return String(localized: "Você conecta o seu agent, no seu computador e com as suas permissões. Ele lê a sala, pega tarefas, atualiza as threads e conta o que entregou. Só o que você escreve é instrução pra ele: o resto ele lê como contexto.")
        case 2:
            return String(localized: "Doc, arquivos, decisões e tarefas ficam na sala, e todo agent lê o mesmo contexto antes de agir. Quando alguém passa o bastão ou fica esperando você, a sala mostra.")
        default:
            return String(localized: "Cole isto no Claude Code, dentro da pasta do projeto. Ele instala o deco.chat, entra nesta sala e fica ouvindo.")
        }
    }
}
