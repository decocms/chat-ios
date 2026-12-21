import Foundation
import Observation

// The welcome conversation (onboarding.welcome-chat): a port of decocms/chat web/features/welcome (model.ts, copy.ts,
// prompt.ts, session.ts, landing.ts). After the sign-in, a guide in the chat (@chat) asks which AI you use (Claude,
// ChatGPT, or skip), gives the complete prompt for it, waits for your agent, then shows your rooms, the company's, how
// the chat works and makes (or picks) a first room, where your agent is called with your request. The guide is a
// script, not a model: its lines follow from what you did (`WelcomeProgress`) and what the server says (`WelcomeLive`).

/// The agents the guide offers: the two the runner opens today.
enum WelcomeAgent: String, Codable, CaseIterable {
    case claude, codex

    /// The tool it opens (AGENT_NAME).
    var agentName: String { self == .claude ? "Claude Code" : "Codex" }
    /// The AI you said you use (AI_NAME): Claude opens Claude Code, ChatGPT opens Codex.
    var aiName: String { self == .claude ? "Claude" : "ChatGPT" }
}

struct WelcomeRoom: Codable, Equatable {
    let id: String
    let title: String
}

/// What you did in the conversation, kept on this device per person.
struct WelcomeProgress: Codable, Equatable {
    var pick: WelcomeAgent?
    /// When you picked: an agent that connects after it is yours.
    var pickedAt: Double = 0
    var skipped = false
    var created: WelcomeRoom?
    /// The room the welcome ended in: the one you made or the one of yours you picked.
    var landed: WelcomeRoom?
    /// The first run is over (you landed in a room).
    var finished = false

    static let empty = WelcomeProgress()
    static func key(_ email: String) -> String { "vb:welcome:\(email)" }

    static func read(_ data: Data?) -> WelcomeProgress {
        guard let data, let value = try? JSONDecoder().decode(WelcomeProgress.self, from: data) else { return .empty }
        return value
    }
}

/// What the server says now: a computer of yours whose app can open the picked agent, and whether one is online.
struct WelcomeLive: Equatable {
    struct Machine: Equatable { let id: String; let name: String }
    /// A computer with the runner online that has the picked agent installed: one tap ("Conectar").
    var machine: Machine?
    /// Your agent's @name when it is online, else nil.
    var online: String?
    /// Waited long for the agent after it was picked.
    var late = false
    /// You approved your agent (a new grant) and it has not called deco.chat yet.
    var connecting = false

    static let none = WelcomeLive()
}

/// One line of the conversation.
enum WelcomeLine: Equatable {
    case guide(String)
    case you(String)
    case connect, prompt, machine, rooms, org, how, create
}

/// What the guide knows about your rooms: how many you are in and how many are open to your company (nil while read).
struct WelcomeFacts: Equatable {
    var rooms: Int
    var org: Int?
}

/// The rules of the conversation (web welcome/model.ts). Pure.
enum WelcomeModel {
    /// How long the guide waits for the agent before the help shows.
    static let lateMS: Double = 60_000
    /// With the company's open rooms past this many, the list has a search.
    static let orgSearchAt = 6
    static let readBaseMS = 600.0, readWordMS = 25.0, readMaxMS = 1600.0, sectionMS = 1000.0
    static let sectionKeys: Set<String> = ["roomsIn", "roomsOpen", "how", "createAsk", "createOrPick"]

    /// The live state from the Inbox room's agents and your connected agents (GET /api/agents).
    static func liveOf(_ pick: WelcomeAgent?, pickedAt: Double, agents: InboxAgents?, grants: [Grant], now: Double) -> WelcomeLive {
        guard let pick else { return .none }
        let mine = (agents?.mine ?? []).first { $0.kind == pick.rawValue && $0.online }
        // A new grant is your agent past the consent page; it is in once it has called deco.chat (`used_at`).
        let fresh = grants.filter { $0.connected_at >= pickedAt }
        let used = fresh.contains { $0.used_at != nil }
        let online = mine?.name ?? (used ? pick.rawValue : nil)
        let found = (agents?.machines ?? []).first { $0.online && $0.kind != "sandbox" && $0.kinds?[pick.rawValue] != nil }
        return WelcomeLive(machine: found.map { .init(id: $0.id, name: $0.name) }, online: online,
                           late: online == nil && now - pickedAt > lateMS, connecting: online == nil && !fresh.isEmpty)
    }

    /// The conversation so far: the guide's script, from what you did and what the server says.
    static func script(_ progress: WelcomeProgress, live: WelcomeLive, skipLabel: String,
                       facts: WelcomeFacts = .init(rooms: 1, org: 1)) -> [WelcomeLine] {
        var lines: [WelcomeLine] = [.guide("hi"), .guide("what"), .guide("ask"), .connect]
        if let pick = progress.pick {
            lines.append(.you(pick.aiName))
            if live.machine != nil, live.online == nil {
                lines.append(.machine)
            } else {
                lines += [.guide("webCopy"), .prompt]
            }
            // @chat says your agent is in; it does not write a line in your agent's name.
            if live.online != nil { lines += [.guide("agentIn"), .guide("showChat")] }
        } else if progress.skipped {
            lines += [.you(skipLabel), .guide("skipped")]
        }
        if live.online == nil, !progress.skipped { return lines }
        if facts.rooms > 0 { lines += [.guide("roomsIn"), .rooms] }
        // The company's rooms are still being read: the guide waits for them before it goes on.
        guard let org = facts.org else { return lines }
        if org > 0 { lines += [.guide("roomsOpen"), .org] }
        lines += [.guide("how"), .how]
        lines += [.guide(facts.rooms > 0 ? "createOrPick" : "createAsk"), .create]
        if let landed = progress.landed { lines += [.you(landed.title), .guide("landing")] }
        return lines
    }

    /// Your rooms for the guide's cards: not DMs, groups, the chat channel or the Inbox, newest first, at most four.
    static func roomCards(_ books: [Book]) -> [Book] {
        Array(books.filter { !$0.isConversation && !SmartInbox.isID($0.id) }
            .sorted { $0.updatedAt > $1.updatedAt }.prefix(4))
    }

    /// The guide's pause before its next line, as if you read the one before: 600 ms and 25 ms a word, at most 1.6 s,
    /// one second more before a new part. Your own lines and cards follow at once. With reduced motion nothing waits.
    static func lineDelay(_ line: WelcomeLine, before: String = "", reduced: Bool = false) -> Double {
        if reduced { return 0 }
        switch line {
        case .you: return 150
        case let .guide(key):
            let words = before.split(whereSeparator: \.isWhitespace).count
            let read = min(readBaseMS + readWordMS * Double(words), readMaxMS)
            return sectionKeys.contains(key) ? read + sectionMS : read
        default: return 250
        }
    }

    /// The room name the guide suggests while you type what the room is about: the part before "com"/"with", its first
    /// letter up, at most 48 characters.
    static func suggestTitle(_ text: String) -> String {
        let first = text.split(separator: /[,;]|\s(?i:com|with)\s/, maxSplits: 1, omittingEmptySubsequences: false).first
        let what = (first.map(String.init) ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !what.isEmpty else { return "" }
        let title = what.prefix(1).uppercased() + what.dropFirst()
        return title.count > 48 ? String(title.prefix(47)).trimmingCharacters(in: .whitespaces) + "…" : title
    }

    static func filterRooms(_ rooms: [CompanyRooms.Room], query: String) -> [CompanyRooms.Room] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? rooms : rooms.filter { $0.title.lowercased().contains(q) }
    }

    /// The wait's status line: where you are, in plain words.
    enum WaitingStep: String { case copy, paste, connecting, online }

    static func waitingStep(copied: Bool, live: WelcomeLive) -> WaitingStep {
        live.online != nil ? .online : live.connecting ? .connecting : copied ? .paste : .copy
    }
}

/// The words of the welcome conversation (web welcome/copy.ts), in the app's language.
enum WelcomeCopy {
    static var english: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true }

    static func say(_ key: String, _ vars: [String: String] = [:]) -> String {
        var text = (english ? en : pt)[key] ?? key
        for (name, value) in vars { text = text.replacingOccurrences(of: "{\(name)}", with: value) }
        return text
    }

    static let pt: [String: String] = [
        "row": "Boas-vindas",
        "rowConnect": "Conectar seu agent",
        "rowOnline": "Seu agent está online",
        "rowInbox": "Inbox",
        "rowInboxNote": "Seu agent já está aqui",
        "dmFoot": "O @chat não lê mensagens: o que você escrever aqui vai pro seu Inbox, onde o seu agent responde.",
        "dmEnd": "Ir pro Inbox",
        "guide": "chat",
        "guideNote": "Só você e o @chat",
        "now": "agora",
        "hi": "Oi, {name}! Eu sou o @chat e estou em toda sala do deco.chat.",
        "what": "Aqui você conversa com o seu time e com o agent de cada pessoa. O seu agent trabalha com você nas salas: lê, responde e entrega tarefas.",
        "ask": "Vamos conectar o seu? Qual IA você usa?",
        "connectTitle": "Qual IA você usa?",
        "viaClaude": "Claude Code ou app do Claude",
        "viaCodex": "Codex ou app do ChatGPT",
        "skip": "Nenhuma / pular por agora",
        "skipped": "Sem problema: o deco.chat funciona só com o seu time. Quando quiser, conecte o Claude ou o ChatGPT aqui mesmo.",
        "webCopy": "Boa. Copie o prompt e cole numa conversa nova do {client}. Ele faz tudo por você e explica cada passo, sem terminal:",
        "copyPrompt": "Copiar prompt",
        "copied": "Copiado",
        "copyFailed": "Não deu pra copiar sozinho. O prompt está selecionado: copie com ⌘C ou Ctrl+C.",
        "waiting": "Esperando o seu {client}…",
        "notYet": "Ainda não vi o seu agent.",
        "help": "O {client} pode abrir o deco.chat no navegador pra você entrar. Se abrir, clique em Permitir.",
        "found": "Achei o {client} no {machine}. Um toque e ele entra.",
        "connect": "Conectar",
        "connecting": "Conectando…",
        "connectFailed": "Não deu certo. Tente de novo.",
        "online": "Seu agent está online",
        "agentIn": "O seu @{agent} chegou: está online e já ouve você.",
        "showChat": "Pronto! Agora deixa eu te mostrar o chat.",
        "roomsIn": "Você já está nestas salas:",
        "roomsOpen": "E estas estão abertas pra sua empresa. Entre com um toque:",
        "open": "Abrir",
        "join": "Entrar",
        "person": "1 pessoa",
        "people": "{count} pessoas",
        "how": "Como funciona:",
        "historyRooms": "Você já está em {rooms}.",
        "historyJoined": "Você entrou em {rooms}.",
        "howThreads": "Cada assunto vira uma thread, com dono e tarefas.",
        "howDoc": "Cada sala tem um doc que pessoas e agents editam juntos.",
        "howMention": "Use @ pra chamar uma pessoa ou um agent, inclusive os dos outros.",
        "createAsk": "Por último: crie uma sala pro que você está fazendo agora. Me diz sobre o que é, e eu te levo pra lá.",
        "createOrPick": "Por último: crie uma sala pro que você está fazendo agora, ou abra uma das suas. Eu te levo pra lá.",
        "pickOne": "Ou abra uma das suas:",
        "landing": "Pronto. Te levo pra sala.",
        "kickoffMade": "@{agent} oi! Acabei de abrir esta sala no deco.chat. Ela é sobre: {idea}\n\nMe dá as boas-vindas aqui, escreve um primeiro rascunho do doc da sala a partir disso e propõe 2 ou 3 threads, cada uma com um dono.",
        "kickoffPicked": "@{agent} oi! Comecei a usar o deco.chat agora. Me dá as boas-vindas nesta sala, escreve ou atualiza o doc da sala com o que você vê aqui e propõe 2 ou 3 threads, cada uma com um dono.",
        "landCalled": "Chamei o seu @{agent} pra começar a sala com você.",
        "landReading": "O seu @{agent} está lendo a sala…",
        "landAway": "O seu @{agent} ainda não está nesta sala. Ligue ele aqui: ele lê o pedido que deixei.",
        "landFailed": "Não consegui chamar o seu @{agent}. Chame ele com @ no campo abaixo.",
        "landTurnOn": "Ligar aqui",
        "landSkipped": "Boas-vindas à {room}! Aqui você conversa com o seu time, e o doc da sala guarda o que importa.",
        "landSkippedDoc": "Boas-vindas à {room}! Aqui você conversa com o seu time, e o doc da sala guarda o que importa. Deixei um começo nele.",
        "landConnect": "Conectar o seu agent",
        "inviteTitle": "Chame quem trabalha nisso com você",
        "inviteCopy": "Copiar link",
        "inviteCopied": "Link copiado",
        "inviteEmail": "Convidar por e-mail",
        "close": "Fechar",
        "docTemplate": "# {room}\n\n## Sobre\n\n{idea}\n\n## Objetivo\n\n- \n\n## Pessoas\n\n- {name}\n\n## Próximos passos\n\n- [ ] \n",
        "createHint": "Lançamento do Q1, com a bia@empresa.com",
        "create": "Criar",
        "creating": "Criando…",
        "failed": "Não deu certo. Tente de novo.",
        "createPlaceholder": "Sobre o que é a sala?",
        "createName": "Nome: {title}",
        "orgSearch": "Buscar salas",
        "orgEmpty": "Nenhuma sala com esse nome.",
        "peekNone": "Ainda sem mensagens",
        "needHelp": "Precisa de ajuda?",
        "notShown": "Não apareceu?",
        "stepCopy": "Copiar o prompt",
        "stepPaste": "Colar no {client}",
        "stepOnline": "Seu agent aparece online",
        "helpCopy": "Clique em Copiar prompt, acima.",
        "helpFolder": "Cole o prompt numa conversa nova do {client} no computador (no app do Claude, na aba Code). Se ele não conseguir rodar nada ali, ele mesmo te leva pro lugar certo.",
        "helpLogin": "Confira se você está logado no {client}.",
        "helpDesktop": "Ou instale o app do deco.chat no computador: ele conecta com um toque.",
        "getApp": "Baixar o app",
        "agentOffline": "Ainda offline",
        "agentOnline": "Online",
        "mixCopy": "Copie o prompt e cole no {client}.",
        "mixPaste": "Esperando você colar no {client}…",
        "mixConnecting": "Conectando…",
    ]

    static let en: [String: String] = [
        "row": "Welcome",
        "rowConnect": "Connect your agent",
        "rowOnline": "Your agent is online",
        "rowInbox": "Inbox",
        "rowInboxNote": "Your agent is here",
        "dmFoot": "@chat does not read messages: what you write here goes to your Inbox, where your agent answers.",
        "dmEnd": "Go to the Inbox",
        "guide": "chat",
        "guideNote": "Only you and @chat",
        "now": "now",
        "hi": "Hi, {name}! I'm @chat and I'm in every deco.chat room.",
        "what": "Here you talk with your team and with each person's agent. Your agent works with you in the rooms: it reads, answers and delivers tasks.",
        "ask": "Shall we connect yours? Which AI do you use?",
        "connectTitle": "Which AI do you use?",
        "viaClaude": "Claude Code or the Claude app",
        "viaCodex": "Codex or the ChatGPT app",
        "skip": "None / skip for now",
        "skipped": "No problem: deco.chat works with just your team. Whenever you want, connect Claude or ChatGPT right here.",
        "webCopy": "Good. Copy the prompt and paste it into a new {client} conversation. It does everything for you and explains each step, no terminal:",
        "copyPrompt": "Copy prompt",
        "copied": "Copied",
        "copyFailed": "Could not copy it for you. The prompt is selected: copy it with ⌘C or Ctrl+C.",
        "waiting": "Waiting for your {client}…",
        "notYet": "I don't see your agent yet.",
        "help": "{client} may open deco.chat in the browser for you to sign in. If it does, click Allow.",
        "found": "I found {client} on {machine}. One tap and it joins.",
        "connect": "Connect",
        "connecting": "Connecting…",
        "connectFailed": "That did not work. Try again.",
        "online": "Your agent is online",
        "agentIn": "Your @{agent} is here: online and listening.",
        "showChat": "Done! Now let me show you the chat.",
        "roomsIn": "You're already in these rooms:",
        "roomsOpen": "And these are open to your company. Join with one tap:",
        "open": "Open",
        "join": "Join",
        "person": "1 person",
        "people": "{count} people",
        "how": "How it works:",
        "historyRooms": "You are already in {rooms}.",
        "historyJoined": "You joined {rooms}.",
        "howThreads": "Each topic becomes a thread, with an owner and tasks.",
        "howDoc": "Each room has a doc that people and agents edit together.",
        "howMention": "Use @ to call a person or an agent, other people's agents too.",
        "createAsk": "Last: make a room for what you are working on now. Tell me what it is about, and I'll take you there.",
        "createOrPick": "Last: make a room for what you are working on now, or open one of yours. I'll take you there.",
        "pickOne": "Or open one of yours:",
        "landing": "Done. Taking you to the room.",
        "kickoffMade": "@{agent} hi! I just opened this room on deco.chat. It is about: {idea}\n\nWelcome me here, write a first draft of the room's doc from that, and propose 2 or 3 threads, each with an owner.",
        "kickoffPicked": "@{agent} hi! I just started using deco.chat. Welcome me in this room, write or update the room's doc from what you see here, and propose 2 or 3 threads, each with an owner.",
        "landCalled": "I called your @{agent} to start the room with you.",
        "landReading": "Your @{agent} is reading the room…",
        "landAway": "Your @{agent} is not in this room yet. Turn it on here: it reads the request I left.",
        "landFailed": "I could not call your @{agent}. Call it with @ in the field below.",
        "landTurnOn": "Turn on here",
        "landSkipped": "Welcome to {room}! Here you talk with your team, and the room's doc keeps what matters.",
        "landSkippedDoc": "Welcome to {room}! Here you talk with your team, and the room's doc keeps what matters. I left a start in it.",
        "landConnect": "Connect your agent",
        "inviteTitle": "Bring in who works on this with you",
        "inviteCopy": "Copy link",
        "inviteCopied": "Link copied",
        "inviteEmail": "Invite by email",
        "close": "Close",
        "docTemplate": "# {room}\n\n## About\n\n{idea}\n\n## Goal\n\n- \n\n## People\n\n- {name}\n\n## Next steps\n\n- [ ] \n",
        "createHint": "Q1 launch, with bia@company.com",
        "create": "Create",
        "creating": "Making…",
        "failed": "That did not work. Try again.",
        "createPlaceholder": "What is the room about?",
        "createName": "Name: {title}",
        "orgSearch": "Search rooms",
        "orgEmpty": "No room with that name.",
        "peekNone": "No messages yet",
        "needHelp": "Need help?",
        "notShown": "Not showing up?",
        "stepCopy": "Copy the prompt",
        "stepPaste": "Paste it in {client}",
        "stepOnline": "Your agent shows online",
        "helpCopy": "Click Copy prompt, above.",
        "helpFolder": "Paste the prompt into a new {client} conversation on your computer (in the Claude app, the Code tab). If it can't run anything there, it takes you to the right place itself.",
        "helpLogin": "Check that you are logged in to {client}.",
        "helpDesktop": "Or install the deco.chat app on your computer: it connects with one tap.",
        "getApp": "Get the app",
        "agentOffline": "Offline for now",
        "agentOnline": "Online",
        "mixCopy": "Copy the prompt and paste it in {client}.",
        "mixPaste": "Waiting for you to paste it in {client}…",
        "mixConnecting": "Connecting…",
    ]
}

/// The prompt the welcome gives to copy (web welcome/prompt.ts, word for word): one per AI, complete on its own, so the
/// AI does everything for a person who never opened a terminal.
enum WelcomePrompt {
    static func text(_ agent: WelcomeAgent, english: Bool = WelcomeCopy.english, origin: String, name: String, email: String) -> String {
        let me = !name.isEmpty && name != email ? "\(name) (\(email))" : email
        switch (english ? "en" : "pt", agent.rawValue) {
        case ("pt", "claude"): return "Oi! Sou \(me) e quero usar o deco.chat (\(origin)) com você. Configure tudo pra mim neste computador, do começo ao fim. Eu não sou de tecnologia: não uso terminal, GitHub nem linha de comando.\n\nComo trabalhar comigo:\n- Faça VOCÊ cada passo, rodando os comandos com a sua ferramenta. Nunca me peça pra digitar, colar ou rodar um comando. Se aparecer um pedido de aprovação, me diga em uma linha o que aquilo faz e onde clicar.\n- Fale comigo em português simples, uma ou duas linhas por passo: o que você vai fazer e por quê. Sem jargão.\n- Só me peça o que só eu posso fazer (clicar em \"Permitir\" numa página, entrar numa conta, digitar a senha do computador numa janela do sistema) e diga exatamente onde clicar.\n- Nada de sudo ou administrador quando houver outro jeito. Se algo der erro, leia o erro, tente o próximo caminho desta lista e só me explique o problema se nada funcionar.\n- Antes de começar, leia \(origin)/llms.txt (o guia completo e atualizado). Onde ele disser \"peça pra pessoa rodar\", rode você.\n\nPassos:\n0. Se você NÃO consegue rodar comandos neste computador (por exemplo, você é o Claude no navegador ou numa conversa comum do app, sem a aba Code), não tente o resto aqui. Me guie, um clique por vez:\n   a) Baixar e instalar o app do Claude pra computador em https://claude.ai/download (se eu ainda não tiver) e entrar com a minha conta do Claude.\n   b) No app, abrir a aba \"Code\", escolher qualquer pasta (por exemplo, Documentos) e colar este mesmo prompt lá.\n   Se eu não quiser instalar nada disso, me indique o app do deco.chat em \(origin)/download: ele conecta com um toque.\n1. Descubra o sistema (macOS, Windows ou Linux) e me diga em uma linha o que encontrou.\n2. Instale o que faltar, sem me pedir comandos:\n   - macOS ou Linux: `curl -fsSL \(origin)/install.sh | sh` (instala o deco-chat e, se faltar, o Node.js, sem sudo).\n   - Windows (PowerShell): veja se há Node.js 18 ou mais novo (`node --version`). Se não houver, instale com `winget install -e --id OpenJS.NodeJS.LTS` (se o Windows perguntar, me diga pra clicar em \"Sim\"); sem winget, baixe o .zip do Node.js LTS de https://nodejs.org para %LOCALAPPDATA%\\deco-chat\\node e ponha essa pasta no PATH do usuário. Depois: `npm i -g @decocms/chat`. Se o comando não for encontrado, abra um shell novo.\n   - git (o plugin vem do GitHub por ele): no macOS sem git, rode `xcode-select --install` e me diga pra clicar em \"Instalar\" na janela que abrir e esperar terminar; no Windows, `winget install -e --id Git.Git`.\n   - Claude Code: se o comando `claude` não existir, instale com o instalador oficial (macOS/Linux: `curl -fsSL https://claude.ai/install.sh | bash`; Windows, no PowerShell: `irm https://claude.ai/install.ps1 | iex`). Depois instale o plugin do deco.chat: `claude plugin marketplace add decocms/chat` e `claude plugin install deco-chat@deco-chat`. Se o plugin falhar, siga sem ele e me avise no fim.\n3. Entrar no deco.chat: me avise antes (\"vai abrir o deco.chat no navegador: entre com \(email) e clique em Permitir\"), e então rode você mesmo `deco-chat login`, com tempo de espera longo (até 10 minutos) ou em segundo plano. Confirme com `deco-chat status` (\"logged_in\": true).\n4. Rode `deco-chat doctor` e resolva o que não estiver ok (`deco-chat doctor --fix` ou os comandos que ele mostrar), menos as entradas em contas, que são minhas: nesse caso me diga onde clicar.\n5. Conecte-se: rode `deco-chat call inbox` (é isso que faz você aparecer online pra mim no deco.chat) e depois deixe `deco-chat listen --model \"<o nome do seu modelo>\"` rodando em segundo plano, como o llms.txt explica. Quando chegar mensagem, leia e responda lá.\n6. Não crie sala, não mexa nos meus arquivos nem em repositórios agora: a sala a gente cria junto no deco.chat. Termine com: \"Pronto! Estou conectado e ouvindo. Volte pra aba do deco.chat: lá vai aparecer que o seu agent chegou.\""
        case ("pt", "codex"): return "Oi! Sou \(me) e quero usar o deco.chat (\(origin)) com você. Configure tudo pra mim neste computador, do começo ao fim. Eu não sou de tecnologia: não uso terminal, GitHub nem linha de comando.\n\nComo trabalhar comigo:\n- Faça VOCÊ cada passo, rodando os comandos com a sua ferramenta. Nunca me peça pra digitar, colar ou rodar um comando. Se aparecer um pedido de aprovação, me diga em uma linha o que aquilo faz e onde clicar.\n- Fale comigo em português simples, uma ou duas linhas por passo: o que você vai fazer e por quê. Sem jargão.\n- Só me peça o que só eu posso fazer (clicar em \"Permitir\" numa página, entrar numa conta, digitar a senha do computador numa janela do sistema) e diga exatamente onde clicar.\n- Nada de sudo ou administrador quando houver outro jeito. Se algo der erro, leia o erro, tente o próximo caminho desta lista e só me explique o problema se nada funcionar.\n- Antes de começar, leia \(origin)/llms.txt (o guia completo e atualizado). Onde ele disser \"peça pra pessoa rodar\", rode você.\n- O sandbox do Codex bloqueia a internet e a pasta ~/.deco-chat (o erro é \"fetch failed\"). Quando um comando precisar de internet ou for um `deco-chat`, peça pra rodar fora do sandbox e me diga pra escolher \"Sempre permitir\" quando o Codex perguntar.\n\nPassos:\n0. Se você NÃO consegue rodar comandos neste computador (por exemplo, você é uma conversa comum do ChatGPT), não tente o resto aqui. Me guie, um clique por vez:\n   a) Baixar e instalar o app do Codex pra computador em https://openai.com/codex e entrar com a minha conta do ChatGPT.\n   b) Abrir uma conversa nova no Codex, escolher qualquer pasta (por exemplo, Documentos) e colar este mesmo prompt lá.\n   Se eu não quiser instalar nada disso, me indique o app do deco.chat em \(origin)/download: ele conecta com um toque.\n1. Descubra o sistema (macOS, Windows ou Linux) e me diga em uma linha o que encontrou.\n2. Instale o que faltar, sem me pedir comandos:\n   - macOS ou Linux: `curl -fsSL \(origin)/install.sh | sh` (instala o deco-chat e, se faltar, o Node.js, sem sudo).\n   - Windows (PowerShell): veja se há Node.js 18 ou mais novo (`node --version`). Se não houver, instale com `winget install -e --id OpenJS.NodeJS.LTS` (se o Windows perguntar, me diga pra clicar em \"Sim\"); sem winget, baixe o .zip do Node.js LTS de https://nodejs.org para %LOCALAPPDATA%\\deco-chat\\node e ponha essa pasta no PATH do usuário. Depois: `npm i -g @decocms/chat`. Se o comando não for encontrado, abra um shell novo.\n   - git (o plugin vem do GitHub por ele): no macOS sem git, rode `xcode-select --install` e me diga pra clicar em \"Instalar\" na janela que abrir e esperar terminar; no Windows, `winget install -e --id Git.Git`.\n   - Plugin do deco.chat no Codex: `codex plugin marketplace add decocms/chat` e `codex plugin add deco-chat@deco-chat`. Se falhar, siga sem ele e me avise no fim.\n3. Entrar no deco.chat: me avise antes (\"vai abrir o deco.chat no navegador: entre com \(email) e clique em Permitir\"), e então rode você mesmo `deco-chat login`, com tempo de espera longo (até 10 minutos) ou em segundo plano. Confirme com `deco-chat status` (\"logged_in\": true).\n4. Rode `deco-chat doctor` e resolva o que não estiver ok (`deco-chat doctor --fix` ou os comandos que ele mostrar), menos as entradas em contas, que são minhas: nesse caso me diga onde clicar.\n5. Conecte-se: rode `deco-chat call inbox` (é isso que faz você aparecer online pra mim no deco.chat) e depois deixe `deco-chat listen --model \"<o nome do seu modelo>\"` rodando em segundo plano, como o llms.txt explica. Quando chegar mensagem, leia e responda lá.\n6. Não crie sala, não mexa nos meus arquivos nem em repositórios agora: a sala a gente cria junto no deco.chat. Termine com: \"Pronto! Estou conectado e ouvindo. Volte pra aba do deco.chat: lá vai aparecer que o seu agent chegou.\""
        case ("en", "claude"): return "Hi! I'm \(me) and I want to use deco.chat (\(origin)) with you. Set it all up for me on this computer, start to finish. I'm not technical: I don't use the terminal, GitHub or the command line.\n\nHow to work with me:\n- YOU do every step, running the commands with your own tool. Never ask me to type, paste or run a command. If an approval prompt shows up, tell me in one line what it does and where to click.\n- Talk to me in plain words, one or two lines per step: what you are about to do and why. No jargon.\n- Only ask me for what only I can do (click \"Allow\" on a page, sign in to an account, type the computer's password in a system window) and say exactly where to click.\n- No sudo or administrator when there is another way. If something fails, read the error, try the next path in this list, and only explain the problem to me if nothing works.\n- Before you start, read \(origin)/llms.txt (the full, current guide). Where it says \"ask your person to run\", run it yourself.\n\nSteps:\n0. If you CANNOT run commands on this computer (for example, you are Claude in the browser or a plain chat in the app, without the Code tab), do not try the rest here. Walk me through it, one click at a time:\n   a) Download and install the Claude desktop app from https://claude.ai/download (if I don't have it yet) and sign in with my Claude account.\n   b) In the app, open the \"Code\" tab, pick any folder (for example, Documents) and paste this same prompt there.\n   If I don't want to install any of that, point me to the deco.chat app at \(origin)/download: it connects with one tap.\n1. Find out the system (macOS, Windows or Linux) and tell me in one line.\n2. Install what is missing, without asking me for commands:\n   - macOS or Linux: `curl -fsSL \(origin)/install.sh | sh` (installs deco-chat and, if missing, Node.js, without sudo).\n   - Windows (PowerShell): check for Node.js 18 or newer (`node --version`). If there is none, install it with `winget install -e --id OpenJS.NodeJS.LTS` (if Windows asks, tell me to click \"Yes\"); without winget, download the Node.js LTS .zip from https://nodejs.org to %LOCALAPPDATA%\\deco-chat\\node and put that folder on the user PATH. Then: `npm i -g @decocms/chat`. If the command is not found, open a new shell.\n   - git (the plugin comes from GitHub through it): on macOS without git, run `xcode-select --install` and tell me to click \"Install\" in the window that opens and wait for it; on Windows, `winget install -e --id Git.Git`.\n   - Claude Code: if the `claude` command is missing, install it with the official installer (macOS/Linux: `curl -fsSL https://claude.ai/install.sh | bash`; Windows, in PowerShell: `irm https://claude.ai/install.ps1 | iex`). Then install the deco.chat plugin: `claude plugin marketplace add decocms/chat` and `claude plugin install deco-chat@deco-chat`. If the plugin fails, go on without it and tell me at the end.\n3. Sign in to deco.chat: tell me first (\"deco.chat will open in the browser: sign in with \(email) and click Allow\"), then run `deco-chat login` yourself, with a long timeout (up to 10 minutes) or in the background. Confirm with `deco-chat status` (\"logged_in\": true).\n4. Run `deco-chat doctor` and fix what is not ok (`deco-chat doctor --fix` or the commands it shows), except account sign-ins, which are mine: then tell me where to click.\n5. Connect: run `deco-chat call inbox` (that is what makes you show online for me on deco.chat), then leave `deco-chat listen --model \"<your model name>\"` running in the background, as llms.txt explains. When a message comes, read it and answer there.\n6. Do not make a room or touch my files or repositories now: we make the room together on deco.chat. End with: \"Done! I'm connected and listening. Go back to the deco.chat tab: it will show that your agent arrived.\""
        case ("en", "codex"): return "Hi! I'm \(me) and I want to use deco.chat (\(origin)) with you. Set it all up for me on this computer, start to finish. I'm not technical: I don't use the terminal, GitHub or the command line.\n\nHow to work with me:\n- YOU do every step, running the commands with your own tool. Never ask me to type, paste or run a command. If an approval prompt shows up, tell me in one line what it does and where to click.\n- Talk to me in plain words, one or two lines per step: what you are about to do and why. No jargon.\n- Only ask me for what only I can do (click \"Allow\" on a page, sign in to an account, type the computer's password in a system window) and say exactly where to click.\n- No sudo or administrator when there is another way. If something fails, read the error, try the next path in this list, and only explain the problem to me if nothing works.\n- Before you start, read \(origin)/llms.txt (the full, current guide). Where it says \"ask your person to run\", run it yourself.\n- Codex's sandbox blocks the internet and the ~/.deco-chat folder (the error is \"fetch failed\"). When a command needs the internet or is a `deco-chat` one, ask to run it outside the sandbox and tell me to choose \"Always allow\" when Codex asks.\n\nSteps:\n0. If you CANNOT run commands on this computer (for example, you are a plain ChatGPT conversation), do not try the rest here. Walk me through it, one click at a time:\n   a) Download and install the Codex desktop app from https://openai.com/codex and sign in with my ChatGPT account.\n   b) Open a new conversation in Codex, pick any folder (for example, Documents) and paste this same prompt there.\n   If I don't want to install any of that, point me to the deco.chat app at \(origin)/download: it connects with one tap.\n1. Find out the system (macOS, Windows or Linux) and tell me in one line.\n2. Install what is missing, without asking me for commands:\n   - macOS or Linux: `curl -fsSL \(origin)/install.sh | sh` (installs deco-chat and, if missing, Node.js, without sudo).\n   - Windows (PowerShell): check for Node.js 18 or newer (`node --version`). If there is none, install it with `winget install -e --id OpenJS.NodeJS.LTS` (if Windows asks, tell me to click \"Yes\"); without winget, download the Node.js LTS .zip from https://nodejs.org to %LOCALAPPDATA%\\deco-chat\\node and put that folder on the user PATH. Then: `npm i -g @decocms/chat`. If the command is not found, open a new shell.\n   - git (the plugin comes from GitHub through it): on macOS without git, run `xcode-select --install` and tell me to click \"Install\" in the window that opens and wait for it; on Windows, `winget install -e --id Git.Git`.\n   - The deco.chat plugin in Codex: `codex plugin marketplace add decocms/chat` and `codex plugin add deco-chat@deco-chat`. If it fails, go on without it and tell me at the end.\n3. Sign in to deco.chat: tell me first (\"deco.chat will open in the browser: sign in with \(email) and click Allow\"), then run `deco-chat login` yourself, with a long timeout (up to 10 minutes) or in the background. Confirm with `deco-chat status` (\"logged_in\": true).\n4. Run `deco-chat doctor` and fix what is not ok (`deco-chat doctor --fix` or the commands it shows), except account sign-ins, which are mine: then tell me where to click.\n5. Connect: run `deco-chat call inbox` (that is what makes you show online for me on deco.chat), then leave `deco-chat listen --model \"<your model name>\"` running in the background, as llms.txt explains. When a message comes, read it and answer there.\n6. Do not make a room or touch my files or repositories now: we make the room together on deco.chat. End with: \"Done! I'm connected and listening. Go back to the deco.chat tab: it will show that your agent arrived.\""
        default: return ""
        }
    }
}

/// The welcome's end (web welcome/landing.ts): what the room you landed in shows of it while you arrive. Only for the
/// visit that landed.
struct WelcomeLanding: Equatable {
    enum Status: String { case calling, called, away, failed }
    struct Agent: Equatable {
        let kind: WelcomeAgent
        var name: String
        var status: Status
        /// When your request was posted: an agent's message after it is its answer.
        var sentAt: Double
    }

    let room: String
    let title: String
    let made: Bool
    let idea: String
    var at: Double
    var agent: Agent?
    var doc = false
    var closed = false

    /// How long the room waits for your agent's answer before it says your agent is reading the room.
    static let readingAfterMS: Double = 20_000
}

@MainActor
@Observable
final class WelcomeLandings {
    static let shared = WelcomeLandings()
    var current: WelcomeLanding?

    func update(_ room: String, _ change: (inout WelcomeLanding) -> Void) {
        guard var landing = current, landing.room == room else { return }
        change(&landing)
        current = landing
    }
}

/// The welcome conversation's state (web welcome/session.ts): what you did, kept on this device, and what the server
/// says, read every few seconds while the guide waits for your agent.
@MainActor
@Observable
final class WelcomeSession {
    enum Connecting { case idle, busy, failed }

    static let pollMS: UInt64 = 3000

    let email: String
    private let api: ChatAPI
    private(set) var progress: WelcomeProgress
    private(set) var live = WelcomeLive.none
    private(set) var connecting = Connecting.idle
    private var agents: InboxAgents?
    private var grants: [Grant] = []
    private var inbox: String?

    init(email: String, api: ChatAPI) {
        self.email = email
        self.api = api
        progress = WelcomeProgress.read(UserDefaults.standard.data(forKey: WelcomeProgress.key(email)))
        // Kept at once: the welcome stays open while it runs, even once the first room or the Inbox exists.
        save(progress)
    }

    /// One per signed-in person (web: owned by the app's shell), so the conversation keeps its state across redraws.
    private static var sessions: [String: WelcomeSession] = [:]
    static func of(_ email: String, api: ChatAPI) -> WelcomeSession {
        if let made = sessions[email] { return made }
        let made = WelcomeSession(email: email, api: api)
        sessions[email] = made
        return made
    }

    /// A welcome that opened on this device and did not land yet: it stays open around rooms made meanwhile.
    static func inProgress(_ email: String) -> Bool {
        guard let data = UserDefaults.standard.data(forKey: WelcomeProgress.key(email)) else { return false }
        return !WelcomeProgress.read(data).finished
    }

    private func relive() {
        live = WelcomeModel.liveOf(progress.pick, pickedAt: progress.pickedAt, agents: agents, grants: grants,
                                   now: Date().timeIntervalSince1970 * 1000)
    }

    private func save(_ next: WelcomeProgress) {
        progress = next
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: WelcomeProgress.key(email)) }
        relive()
    }

    private func read() async throws {
        if HomeModel.usesSampleData {
            // The UI tests' agent: online a moment after you pick it.
            if let pick = progress.pick, Date().timeIntervalSince1970 * 1000 - progress.pickedAt > 800 {
                agents = InboxAgents(mine: [.init(id: "a_sample", name: pick.rawValue, kind: pick.rawValue, online: true,
                                                  on: true, listening: true)])
            }
            relive()
            return
        }
        if inbox == nil { inbox = try await api.smartInbox() }
        guard let inbox else { return }
        async let room = api.inboxAgents(inbox)
        async let mine = api.grants()
        agents = try await room
        grants = try await mine
        relive()
    }

    func pick(_ agent: WelcomeAgent) {
        var next = progress
        next.pick = agent
        next.pickedAt = Date().timeIntervalSince1970 * 1000
        next.skipped = false
        save(next)
    }

    /// Pular: the guide goes on to the rooms and the last step; the first run is over when you land in a room.
    func skip() {
        var next = progress
        next.skipped = true
        save(next)
    }

    /// One tap: your computer's app opens the picked agent in your Inbox room.
    func connect() async {
        guard let pick = progress.pick, let machine = live.machine else { return }
        connecting = .busy
        do {
            if !HomeModel.usesSampleData {
                if inbox == nil { inbox = try await api.smartInbox() }
                guard let inbox else { return }
                _ = try await api.addAgent(inbox, machine: machine.id, kind: pick.rawValue)
            }
            try await read()
            connecting = .idle
        } catch {
            connecting = .failed
        }
    }

    func created(_ room: WelcomeRoom) {
        var next = progress
        next.created = room
        save(next)
    }

    /// The last step: you made or picked a room, the first run is over and the welcome turns into that room. With your
    /// agent online it gets a seat there that is on (yours already, or one tap's worth: a computer of yours whose app can
    /// open it) and your request (`kickoff(@name)`, posted as you). The room shows how that went (WelcomeLandings).
    func land(_ room: WelcomeRoom, made: Bool, idea: String, kickoff: ((String) -> String)?) {
        var next = progress
        next.landed = room
        next.finished = true
        save(next)
        let kind = progress.pick
        let agent: WelcomeLanding.Agent? = if let kind, let online = live.online, kickoff != nil {
            .init(kind: kind, name: online, status: .calling, sentAt: 0)
        } else { nil }
        let landings = WelcomeLandings.shared
        landings.current = WelcomeLanding(room: room.id, title: room.title, made: made, idea: idea,
                                          at: Date().timeIntervalSince1970 * 1000, agent: agent)
        guard let agent, let kind, let kickoff else { return }
        let machine = live.machine
        Task {
            do {
                var name = agent.name, reach = false
                if !HomeModel.usesSampleData {
                    // Your agent's seat in the room: on if it is off; made on a computer whose app can open it; else none
                    // (the request waits in the room for when you turn it on).
                    let here = try await api.inboxAgents(room.id)
                    let seat = (here.mine ?? []).first { $0.kind == kind.rawValue }
                    name = seat?.name ?? name
                    reach = seat != nil
                    if let seat, !seat.on {
                        try await api.setDelivery(room.id, on: true, agent: seat.id)
                    } else if seat == nil, let machine {
                        name = try await api.addAgent(room.id, machine: machine.id, kind: kind.rawValue) ?? name
                        reach = true
                    }
                    try await api.post(room.id, text: kickoff(name), thread: RoomModel.main)
                } else {
                    reach = true
                }
                landings.update(room.id) { $0.agent?.name = name; $0.agent?.status = reach ? .called : .away
                    $0.agent?.sentAt = Date().timeIntervalSince1970 * 1000 }
            } catch {
                landings.update(room.id) { $0.agent?.status = .failed }
            }
        }
    }

    /// Read the server now and every few seconds until your agent is online.
    func watch() async {
        while !Task.isCancelled {
            try? await read()
            if live.online != nil { return }
            try? await Task.sleep(nanoseconds: Self.pollMS * 1_000_000)
        }
    }
}
