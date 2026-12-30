import Foundation

/// "Ícone da sala" (Pamela, mock 4, deco.chat room b1e9be13fb69, thread 13af137f): the ideas the app draws for a room by
/// itself (an emoji or the room's initials on one of the room colors), when the banner of a new room shows, and the
/// message that asks your own agent to draw three options. Word for word decocms/chat `web/features/rooms/iconIdeas.ts`
/// (#1759), so a room gets the same three ideas on the web, the desktop, Android and here: RoomIconIdeasTests compares
/// them with what the web's function answers (`tools/room-icon-ideas/fixture.sh`). Pure: RoomIconSheet draws the tiles
/// and IdeaPng makes the PNG.
enum RoomIconIdeas {
    enum Kind: String { case emoji, initials }

    /// One idea: its emoji or initials on a room color (a `Tint` raw value).
    struct Idea: Equatable, Hashable {
        let kind: Kind
        let text: String
        let tint: String
    }

    /// shared/schemas.ts TINTS, in its order: the colors of the ideas go round it.
    static let tints = ["blue", "green", "yellow", "orange", "pink", "purple"]

    /// Words of a room's name (folded: no accents, lower case) and the emoji that each one suggests.
    static let wordEmoji: [([String], String)] = [
        (["lancamento", "launch", "release", "estreia"], "🚀"),
        (["design", "ui", "ux", "marca", "brand", "identidade"], "🎨"),
        (["financeiro", "financas", "finance", "pagamento", "billing", "orcamento"], "💰"),
        (["suporte", "support", "atendimento", "help", "ajuda", "sac"], "🛟"),
        (["marketing", "campanha", "campaign", "growth", "midia"], "📣"),
        (["produto", "produtos", "product", "roadmap"], "📦"),
        (["vendas", "sales", "comercial", "deals", "crm"], "📈"),
        (["loja", "store", "shop", "ecommerce", "site"], "🛍️"),
        (["dev", "engenharia", "engineering", "codigo", "code", "api", "app"], "💻"),
        (["dados", "data", "analytics", "metricas", "relatorio", "report"], "📊"),
        (["casa", "home", "familia", "family"], "🏠"),
        (["viagem", "trip", "travel", "ferias"], "✈️"),
        (["musica", "music", "podcast"], "🎵"),
        (["comida", "food", "receita", "recipe", "jantar"], "🍳"),
        (["pessoas", "rh", "hr", "time", "team", "people", "contratacao"], "🤝"),
        (["juridico", "legal", "contrato", "contratos"], "⚖️"),
        (["evento", "eventos", "event", "festa", "party"], "🎉"),
        (["escola", "estudo", "aula", "curso", "study", "school"], "📚"),
        (["saude", "health", "treino"], "🩺"),
        (["bug", "bugs", "incidente", "incident", "qa"], "🐞"),
        (["ideias", "ideas", "brainstorm", "pesquisa", "research"], "💡"),
        (["mobile", "ios", "android", "celular"], "📱"),
        (["video", "videos", "filme", "youtube"], "🎬"),
        (["foto", "fotos", "photo", "photos"], "📷"),
    ]

    /// Emoji for any room, after the ones its name suggests.
    static let anyEmoji = ["✨", "🌱", "🧭", "🎯", "🪐", "🌊", "🔥", "⭐", "🍀", "🧩", "🌈", "🦊"]

    /// Small words that are not the room's subject: no initial and no emoji from them.
    static let small: Set<String> = [
        "a", "o", "as", "os", "e", "de", "da", "do", "das", "dos", "em", "na", "no", "pra", "para", "com",
        "the", "of", "and", "for", "to", "in",
    ]

    /// iconIdeas.ts `fold`: NFD, the combining marks U+0300–U+036F out, lower case.
    static func fold(_ value: String) -> String {
        let marks = value.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300 ... 0x36F).contains($0.value) }
        return String(String.UnicodeScalarView(marks)).lowercased()
    }

    /// `\p{L}` or `\p{N}`: what a word of the name is made of.
    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    /// iconIdeas.ts `words`: the runs of letters and digits of a name, as written, without the small ones.
    static func words(_ title: String) -> [String] {
        var out: [String] = [], run = String.UnicodeScalarView()
        func flush() {
            if !run.isEmpty { out.append(String(run)); run = String.UnicodeScalarView() }
        }
        for scalar in title.unicodeScalars {
            if isWordScalar(scalar) { run.append(scalar) } else { flush() }
        }
        flush()
        return out.filter { !small.contains(fold($0)) }
    }

    /// iconIdeas.ts `hash`: FNV-1a over the code points, unsigned 32 bits (`Math.imul` keeps the low 32 bits).
    static func hash(_ text: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for scalar in text.unicodeScalars {
            h ^= scalar.value
            h = h &* 16_777_619
        }
        return h
    }

    /// The room's initials: the first letters of its first two words ("Aurora Casa · lançamento" → "AC"), or the first
    /// two letters of a name with one word ("Financeiro" → "Fi"); "#" with no word. The web takes each word's first
    /// UTF-16 unit in the two-word case; here its first code point (they differ only past the BMP).
    static func initials(_ title: String) -> String {
        let list = words(title)
        guard let first = list.first else { return "#" }
        let letters = Array(first.unicodeScalars).map { String(String.UnicodeScalarView([$0])) }
        if list.count > 1, let second = list[1].unicodeScalars.first {
            return (letters[0] + String(String.UnicodeScalarView([second]))).uppercased()
        }
        return letters[0].uppercased() + (letters.count > 1 ? letters[1].lowercased() : "")
    }

    /// The emoji for a room: the ones that its name suggests first, then the others in an order that its name decides.
    static func emojis(_ title: String) -> [String] {
        let folded = Set(words(title).map(fold))
        let named = wordEmoji.filter { keys, _ in keys.contains(where: folded.contains) }.map(\.1)
        let start = Int(hash(fold(title)) % UInt32(anyEmoji.count))
        var out: [String] = []
        for emoji in named + anyEmoji[start...] + anyEmoji[..<start] where !out.contains(emoji) { out.append(emoji) }
        return out
    }

    /// The three ideas of round `round` ("Gerar outras" adds one): an emoji, the initials, another emoji. The initials
    /// of round 0 are on the room's own color, when it has one. Each idea has another color.
    static func ideas(title: String, tint: String?, round: Int = 0) -> [Idea] {
        let list = emojis(title)
        let base = tints.firstIndex(of: tint ?? "") ?? Int(hash(fold(title)) % UInt32(tints.count))
        func color(_ step: Int) -> String { tints[(base + round * 3 + step) % tints.count] }
        func emoji(_ at: Int) -> String { list[at % list.count] }
        return [
            Idea(kind: .emoji, text: emoji(round * 2), tint: color(1)),
            Idea(kind: .initials, text: initials(title), tint: color(0)),
            Idea(kind: .emoji, text: emoji(round * 2 + 1), tint: color(2)),
        ]
    }

    /// The text on a room color (web tints.ts `tintInk`, decocms/chat#1769): white only on purple, the one room color
    /// dark enough for it; dark ink on the others, where white does not reach AA.
    static func lightInk(_ tint: String) -> Bool { tint == "purple" }

    // MARK: The banner (room-shell.icon-hint)

    /// The banner "Dê uma cara pra esta sala" shows for this long after the room was made (ms).
    static let hintMs: Double = 7 * 24 * 60 * 60 * 1000

    /// The banner over a room's conversation: only for who made the room, a room (not a DM or a group) with no icon, in
    /// its first days, until its ✕ (`hidden`).
    static func showsHint(owner: String?, isDM: Bool, isGroup: Bool, icon: Double?, createdAt: Double,
                          me: String?, now: Double, hidden: Bool) -> Bool {
        guard let me, !me.isEmpty, !hidden, owner == me, !isDM, !isGroup, (icon ?? 0) == 0, createdAt > 0 else { return false }
        let age = now - createdAt
        return age >= 0 && age < hintMs
    }

    /// The banner's ✕, for this person in this room on this device (web `vb.roomIconHint`: the newest 200).
    struct HintStore {
        static let key = "room.iconHint"
        static let keep = 200
        var defaults: UserDefaults = .standard

        private func id(_ email: String, _ room: String) -> String { "\(email) \(room)" }
        private var list: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

        func hidden(email: String, room: String) -> Bool { list.contains(id(email, room)) }

        func hide(email: String, room: String) {
            let item = id(email, room)
            defaults.set(Array((list.filter { $0 != item } + [item]).suffix(Self.keep)), forKey: Self.key)
        }
    }

    // MARK: "Criar com o seu agent"

    /// A row of GET /api/books/:id/agents `callable`, as far as the request needs it.
    struct Caller: Equatable {
        let id: String
        let name: String
        let email: String
        let on: Bool
        let listening: Bool
    }

    /// A row of the room's `roster` (live agents): its `a_` id and the tag the server gives it.
    struct Seat: Equatable {
        let agentID: String?
        let handle: String?
    }

    /// shared/mention.ts `foldHandle`: NFKC, lower case, NFD, the marks out, only [a-z0-9._-].
    static func foldHandle(_ value: String) -> String {
        let lowered = value.precomposedStringWithCompatibilityMapping.lowercased().decomposedStringWithCanonicalMapping
        return String(String.UnicodeScalarView(lowered.unicodeScalars.filter {
            ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "." || $0 == "_" || $0 == "-"
        }))
    }

    /// The tag (`ana-claude`, no `@`) of your agent that gets the request (web `requestAgentTag`): one that is switched
    /// on here, a listening one first; the roster's handle, else its full form `<your handle>-<name>` (web agentTagOf
    /// with no handles: the email's local part). Nil when no agent of yours is on in the room.
    static func requestAgentTag(callable: [Caller], roster: [Seat], me: String) -> String? {
        let mine = callable.filter { $0.email == me && $0.on }
        guard let row = mine.first(where: \.listening) ?? mine.first else { return nil }
        if let handle = roster.first(where: { $0.agentID == row.id })?.handle, !handle.isEmpty { return handle }
        let owner = foldHandle(String(me.split(separator: "@", omittingEmptySubsequences: false).first ?? ""))
        return foldHandle("\(owner)-\(row.name)")
    }

    /// The message you send your own agent: three square options, drawn on your machine, posted as a choice, then
    /// `set_room_icon` with the one picked (web `iconRequestText`, word for word).
    static func requestText(english: Bool, tag: String, title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? (english ? "this room" : "esta sala") : trimmed
        return english
            ? "@\(tag) make 3 icon options for this room (\"\(name)\"): square, 256 px PNG, at most 256 KB each, drawn on my machine. Upload the 3 here and ask me to pick one; when I pick, set it with set_room_icon (file_id)."
            : "@\(tag) cria 3 opções de ícone pra esta sala (\"\(name)\"): quadradas, PNG de 256 px, até 256 KB cada, desenhadas aí na minha máquina. Envia as 3 aqui e me pede pra escolher; quando eu escolher, aplica com set_room_icon (file_id)."
    }

    /// Nova sala's name for the dialog: the first line of what the person wrote, at most 120 characters.
    static func draftTitle(_ text: String) -> String {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false).first ?? ""
        return String(first.prefix(120))
    }
}
