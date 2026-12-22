import SwiftUI

/// composer.agent-ask (web composer/asks.ts): "the composer becomes the request". A question of your own Claude (the
/// plugin's hooks: ⏸ permission or plan, ❓ question) that waits on you in this thread takes the composer's place, and
/// the thread body leaves it out while it waits. Answered (or closed), the thread shows its compact line
/// (SystemLines.asks, chat.system-lines).
enum ComposerAsks {
    enum Kind: Equatable { case permission, plan, question }

    /// web asks.ts askView: the kind, an optional short header (a permission's tool, a question's header) and the body.
    struct AskView: Equatable {
        let kind: Kind
        let header: String
        let body: String
    }

    /// web asks.ts ownAsk (the OPENER regex and author == me), the same test as the system lines use.
    static func ownAsk(_ m: Message, me: String?) -> Bool { SystemLines.ownAsk(m, me: me) }

    /// web askExpired: too old to answer in the room (shared/room.ts ASK_LIFE_MS, 15 min).
    static func expired(_ m: Message, now: Date) -> Bool { now.timeIntervalSince(m.date) > SystemLines.askLife }

    /// web asks.ts heldByComposer: an ask of your Claude that you can still answer, not closed (dismissed, auto,
    /// terminal) and younger than 15 min. `answered`: the ids of the asks that have their author's reply (web answerOf).
    /// A multi-select ask is held too (the card toggles its options and sends them with "Enviar").
    static func held(_ m: Message, me: String?, members: [String], answered: Set<Int>, now: Date) -> Bool {
        guard let me, members.contains(me), !m.deleted, ownAsk(m, me: me), let choices = m.options else { return false }
        return choices.closed == nil && !answered.contains(m.id) && !expired(m, now: now)
    }

    /// web asks.ts composerAsks: the questions of your Claude that wait on you in `thread`, the oldest first.
    static func waiting(_ list: [Message], thread: String, me: String?, members: [String], now: Date) -> [Message] {
        let answered = answeredIDs(list)
        return list.filter { $0.thread == thread && held($0, me: me, members: members, answered: answered, now: now) }
            .sorted { $0.id < $1.id }
    }

    /// web eligibility.ts replyIndex + answerOf: the messages that have a reply (not an agent's) of their own author.
    static func answeredIDs(_ list: [Message]) -> Set<Int> {
        let authors = Dictionary(list.map { ($0.id, $0.author) }, uniquingKeysWith: { a, _ in a })
        var out: Set<Int> = []
        for m in list where !m.isAgent {
            if let to = m.replyTo, authors[to] == m.author { out.insert(to) }
        }
        return out
    }

    /// web asks.ts askView.
    static func view(_ m: Message) -> AskView {
        var text = m.text
        if let tail = text.range(of: #"\n*Só vale a resposta da sua conta logada aqui\.?\s*$"#, options: .regularExpression) {
            text.removeSubrange(tail)
        }
        let first = String(text.split(separator: "\n", omittingEmptySubsequences: false).first ?? "")
        let rest = String(text.dropFirst(first.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("⏸ Seu Claude quer seguir") {
            return AskView(kind: .plan, header: "", body: rest)
        }
        if text.hasPrefix("⏸") {
            // "⏸ Seu Claude pede permissão: **Bash** · Publica o tema\n`shopify theme push`"
            var head = first
            if let r = head.range(of: #"^⏸ Seu Claude pede permissão:?\s*"#, options: .regularExpression) { head.removeSubrange(r) }
            var tool = ""
            if let r = head.range(of: #"^\*\*[^*]+\*\*"#, options: .regularExpression) {
                tool = String(head[r].dropFirst(2).dropLast(2))
            }
            if let r = head.range(of: #"^\*\*[^*]+\*\*\s*(·\s*)?"#, options: .regularExpression) { head.removeSubrange(r) }
            let about = head.trimmingCharacters(in: .whitespaces)
            return AskView(kind: .permission, header: tool, body: [about, rest].filter { !$0.isEmpty }.joined(separator: "\n\n"))
        }
        // The runner's question from a terminal menu (cli/deco-chat.ts screenAsk) has it on the first line.
        var inline = ""
        if let r = first.range(of: #"^❓ Seu Claude pergunta no terminal:\s*"#, options: .regularExpression) {
            inline = String(first[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        var header = ""
        if let r = first.range(of: #"·\s*\*\*[^*]+\*\*"#, options: .regularExpression) {
            let bold = first[r]
            if let open = bold.range(of: "**") { header = String(bold[open.upperBound...].dropLast(2)) }
        }
        return AskView(kind: .question, header: header, body: [inline, rest].filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }

    /// The card's title (web ComposerAsk titleOf).
    static func title(_ kind: Kind) -> String {
        switch kind {
        case .plan: String(localized: "Seu Claude quer seguir com este plano")
        case .permission: String(localized: "Seu Claude pede permissão")
        case .question: String(localized: "Seu Claude pergunta")
        }
    }

    /// web asks.ts answerText: one option, the picked options of a multi-select (" · ", as ChoicesView), or the text.
    static func answerText(_ choices: Choices, picked: [Int], other: String) -> String {
        let typed = other.trimmingCharacters(in: .whitespacesAndNewlines)
        let labels = picked.sorted().compactMap { choices.options.indices.contains($0) ? choices.options[$0] : nil }
        if choices.multi == true { return (labels + (typed.isEmpty ? [] : [typed])).joined(separator: " · ") }
        return labels.first ?? typed
    }

    /// web model.ts withChoice: "Outra coisa…" on a multi-select puts the options picked at the top of the composer's
    /// text (replacing the ones a previous hand-over put there); what was typed below them stays.
    static func withChoice(_ current: String, previous: String, next: String) -> String {
        var typed = current
        if !previous.isEmpty, current.hasPrefix(previous) {
            typed = String(current.dropFirst(previous.count))
            while typed.hasPrefix("\n") { typed.removeFirst() }
        }
        if next.isEmpty { return typed }
        return typed.contains(where: { !$0.isWhitespace }) ? "\(next)\n\n\(typed)" : next
    }

    /// The card's tab for an ask in a slider (web ComposerAsk tabOf): its header, else its kind.
    static func tab(_ m: Message) -> String {
        let view = view(m)
        if !view.header.isEmpty { return view.header }
        switch view.kind {
        case .plan: return String(localized: "Plano")
        case .permission: return String(localized: "Permissão")
        case .question: return String(localized: "Pergunta")
        }
    }

    /// The card's state, kept by the room while the composer has the turn (web ComposerAsk `picked`, `answers`,
    /// `currentId`): per ask (its message id) the options picked in a multi-select and, in a slider, the answer kept for
    /// "Enviar tudo"; and the tab on screen. Pure: the card and the room only call these.
    struct Slider: Equatable {
        enum Tab: Hashable { case ask(Int), review }
        var picked: [Int: [Int]] = [:]
        var answers: [Int: String] = [:]
        var tab: Tab?

        /// What the card does with an answer (web ComposerAsk `answer`).
        enum Outcome: Equatable {
            /// One ask alone: sent at once, with no confirmation (#718).
            case send([Answer])
            /// In a slider: kept, and the card moved to the next ask without an answer, else to Revisar.
            case kept
            case none
        }
        struct Answer: Equatable {
            let ask: Message
            let text: String
            static func == (a: Answer, b: Answer) -> Bool { a.ask.id == b.ask.id && a.text == b.text }
        }

        static func isSlider(_ open: [Message]) -> Bool { open.count > 1 }

        /// Revisar is on screen (only in a slider).
        func reviewing(_ open: [Message]) -> Bool { Slider.isSlider(open) && tab == .review }

        /// The ask on screen: the tab's, else the first one; none in Revisar.
        func current(_ open: [Message]) -> Message? {
            if reviewing(open) { return nil }
            if case .ask(let id) = tab, let m = open.first(where: { $0.id == id }) { return m }
            return open.first
        }

        /// An ask answered elsewhere (the terminal, another device) leaves with its kept answer (web ComposerAsk's
        /// $effect on `asks`).
        mutating func prune(_ open: [Message]) {
            let ids = Set(open.map(\.id))
            answers = answers.filter { ids.contains($0.key) }
            picked = picked.filter { ids.contains($0.key) }
            if case .ask(let id) = tab, !ids.contains(id) { tab = nil }
            if tab == .review, open.count < 2 { tab = nil }
        }

        /// ←/→ (web ComposerAsk `step`): the asks then Revisar, round.
        mutating func step(_ open: [Message], by: Int) {
            guard Slider.isSlider(open) else { return }
            let tabs = open.map { Tab.ask($0.id) } + [.review]
            let here: Tab = reviewing(open) ? .review : .ask(current(open)?.id ?? -1)
            let at = tabs.firstIndex(of: here) ?? -1
            tab = tabs[((at + by) % tabs.count + tabs.count) % tabs.count]
        }

        /// After an answer in a slider (web ComposerAsk `advance`): the next ask without one, else Revisar.
        mutating func advance(_ open: [Message], from id: Int) {
            let after = open.firstIndex { $0.id == id } ?? -1
            let rest = Array(open[(after + 1)...]) + Array(open[..<max(after, 0)])
            tab = rest.first { answers[$0.id] == nil }.map { .ask($0.id) } ?? .review
        }

        /// A tap or 1–9 on a multi-select's option: on, or off again (web ComposerAsk `choose`).
        mutating func toggle(_ id: Int, _ option: Int) {
            var now = picked[id] ?? []
            if let i = now.firstIndex(of: option) { now.remove(at: i) } else { now.append(option) }
            picked[id] = now
        }

        /// The answer of `ask` (web ComposerAsk `answer`): one ask alone goes at once; in a slider it is kept.
        mutating func answer(_ open: [Message], _ ask: Message, _ text: String) -> Outcome {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .none }
            guard Slider.isSlider(open) else { return .send([Answer(ask: ask, text: text)]) }
            answers[ask.id] = text
            advance(open, from: ask.id)
            return .kept
        }

        /// A multi-select's picked options as its answer (web ComposerAsk `confirmMulti`, answerText with " · ").
        func multiText(_ ask: Message) -> String {
            guard let choices = ask.options else { return "" }
            return ComposerAsks.answerText(choices, picked: picked[ask.id] ?? [], other: "")
        }

        /// "Enviar tudo" (web ComposerAsk `sendAll`): only the answered asks, in thread order (`open` is oldest first).
        func all(_ open: [Message]) -> [Answer] {
            open.compactMap { m in answers[m.id].map { Answer(ask: m, text: $0) } }
        }

        /// The room took these answers or closes (web ComposerAsk `send` / `dismiss`): their state goes and the card
        /// shows the first ask left.
        mutating func sent(_ ids: [Int]) {
            for id in ids { answers[id] = nil; picked[id] = nil }
            tab = nil
        }
    }

    /// web asks.ts askReplyText: a typed reply to your Claude's permission or plan is a deny unless it is exactly one of
    /// its options (`permission_wait` reads "ok", "sim"… as an approval), so it goes with "Negar: " first.
    static func replyText(parent: Message?, text: String, me: String?) -> String {
        guard let parent, ownAsk(parent, me: me), view(parent).kind != .question else { return text }
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty || (parent.options?.options.contains(typed) ?? false) { return text }
        return typed.range(of: #"^negar\b"#, options: [.regularExpression, .caseInsensitive]) != nil ? text : "Negar: \(typed)"
    }
}

/// composer.agent-ask, the card (web composer/ComposerAsk.svelte): in the composer's place while your Claude's asks wait
/// here, the oldest first. A tap (1–9 on a hardware keyboard) picks an option; a multi-select's options toggle and
/// "Enviar" sends them joined with " · ". One ask alone is sent at once; several are a slider (tabs, ‹ › and ←/→): an
/// answer is kept and the next ask without one comes, then Revisar, where "Enviar tudo" sends only the answered ones, in
/// thread order. "Outra coisa…" hands the turn to the composer (`ontype`, with a multi-select's picked options); × or
/// Esc closes every ask on screen without an answer (ask.dismiss).
struct ComposerAskCard: View {
    let asks: [Message]
    let model: RoomModel
    /// The card's answers and tab, kept by the room while the composer has the turn.
    @Binding var state: ComposerAsks.Slider
    /// "Outra coisa…": the composer takes over, as a reply to this ask (none in Revisar), with the picked options.
    let ontype: (Message?, String) -> Void
    /// The room took these answers or closes: the card drops them now, before the room's update.
    let onsent: ([Int]) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var sending = false
    /// What did not go (the warnings standard: under the card's buttons, never red text under the composer): the
    /// answers ("Não enviada · Tentar de novo" sends them again) or the close ("Não deu para fechar.").
    private enum Failure { case notSent([ComposerAsks.Slider.Answer]), close }
    @State private var failure: Failure?
    /// One client id per ask until the room takes its answer: a retry after an unclear failure is the same send.
    @State private var sendIDs: [Int: String] = [:]
    /// The option ↑/↓ are on (web ComposerAsk `focusAt`): Enter picks it. Back to the first on each ask.
    @State private var focusAt = 0

    private var slider: Bool { ComposerAsks.Slider.isSlider(asks) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if slider {
                HStack(alignment: .center, spacing: 4) { tabs; close }
            }
            if state.reviewing(asks) {
                review
            } else if let ask = state.current(asks), let choices = ask.options {
                question(ask, choices)
            }
            if sending && !state.reviewing(asks) {
                Text("Enviando…").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            } else if !sending, let failure {
                switch failure {
                case let .notSent(list):
                    FailureLine(text: String(localized: "Não enviada"), id: A11y.ComposerAsk.notSent) {
                        Task { await send(list) }
                    }
                case .close:
                    FailureLine(text: String(localized: "Não deu para fechar."), id: A11y.ComposerAsk.notSent) {
                        Task { await dismiss() }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Pedido do seu Claude"))
        .accessibilityIdentifier(A11y.ComposerAsk.card)
        .onChange(of: asks.map(\.id), initial: true) { _, _ in state.prune(asks) }
        .onChange(of: state.current(asks)?.id) { _, _ in focusAt = 0 }
    }

    /// × (or Esc): closes the request without an answer.
    private var close: some View {
        Button { Task { await dismiss() } } label: { DecoIcon("x", size: 16).font(.inter(.footnote)) }
            .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground)
            .frame(width: 28, height: 28)
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(sending)
            .accessibilityLabel(Text("Fechar sem responder"))
            .accessibilityIdentifier(A11y.ComposerAsk.close)
    }

    /// The slider's tabs (web ComposerAsk `data-ask-tabs`): each ask (✓ once answered, else its number) and Revisar;
    /// ‹ › and ←/→ move between them.
    private var tabs: some View {
        HStack(spacing: 4) {
            Button { go(by: -1) } label: { DecoIcon("chevron-left", size: 12).font(.inter(.caption)) }
                .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground).frame(width: 24, height: 28)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .accessibilityLabel(Text("Pedido anterior"))
                .accessibilityIdentifier(A11y.ComposerAsk.previous)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(asks.enumerated()), id: \.element.id) { index, ask in
                            let on = state.current(asks)?.id == ask.id
                            tabButton(on: on, action: { go(.ask(ask.id)) }) {
                                if state.answers[ask.id] != nil {
                                    DecoIcon("check", size: IconSize.xs)
                                } else {
                                    Text("\(index + 1)")
                                }
                                Text(ComposerAsks.tab(ask)).lineLimit(1).truncationMode(.tail)
                            }
                            .id(ComposerAsks.Slider.Tab.ask(ask.id))
                            .accessibilityIdentifier(A11y.ComposerAsk.tab(ask.id))
                        }
                        tabButton(on: state.reviewing(asks), action: { go(.review) }) {
                            DecoIcon("list", size: IconSize.xs)
                            Text("Revisar")
                        }
                        .id(ComposerAsks.Slider.Tab.review)
                        .accessibilityIdentifier(A11y.ComposerAsk.reviewTab)
                    }
                }
                .onChange(of: state.tab) { _, tab in
                    withAnimation { proxy.scrollTo(tab ?? .ask(asks.first?.id ?? -1)) }
                }
            }
            Button { go(by: 1) } label: { DecoIcon("chevron-right", size: 12).font(.inter(.caption)) }
                .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground).frame(width: 24, height: 28)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .accessibilityLabel(Text("Próximo pedido"))
                .accessibilityIdentifier(A11y.ComposerAsk.next)
        }
    }

    private func tabButton<Label: View>(on: Bool, action: @escaping () -> Void,
                                        @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { label() }
                .font(.inter(.caption).weight(.medium))
                .foregroundStyle(on ? Theme.background : Theme.mutedForeground)
                .padding(.horizontal, 10).frame(height: 28).frame(maxWidth: 160)
                .background(Capsule().fill(on ? Theme.foreground : Theme.background))
                .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// One ask (web ComposerAsk `data-ask`): its title, its body, the numbered options and "Outra coisa…".
    @ViewBuilder private func question(_ ask: Message, _ choices: Choices) -> some View {
        let view = ComposerAsks.view(ask)
        let multi = choices.multi == true
        let picked = state.picked[ask.id] ?? []
        HStack(alignment: .top, spacing: 8) {
            DecoIcon("clock", size: 14).foregroundStyle(Theme.mutedForeground)
                .frame(width: 24, height: 24)
            (Text(ComposerAsks.title(view.kind)).fontWeight(.medium)
                + Text(view.header.isEmpty ? "" : " · \(view.header)").foregroundColor(Theme.mutedForeground))
                .font(.inter(.subheadline))
                .frame(maxWidth: .infinity, alignment: .leading)
            if !slider { close }
        }
        // web ComposerAsk `parts`: a permission's body is what it does and its input, read as a command or fields
        // (PermissionInput); an empty one draws no box.
        let parts = view.kind == .permission ? PermissionInput.parts(view.body, tool: view.header)
            : PermissionInput.Parts(about: view.body, input: .none)
        if !parts.about.isEmpty || parts.input != .none {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !parts.about.isEmpty { MarkdownText(text: parts.about) }
                    AskInput(input: parts.input)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
                .frame(maxHeight: 200).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
        }
        VStack(spacing: 4) {
            ForEach(Array(choices.options.enumerated()), id: \.offset) { index, option in
                let on = multi ? picked.contains(index) : state.answers[ask.id] == option
                row(index, option == "Aprovar" ? String(localized: "Aprovar")
                        : option == "Negar" ? String(localized: "Negar") : option, on: on) {
                    choose(ask, choices, index)
                }
                .accessibilityIdentifier(A11y.ComposerAsk.option(index))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            row(choices.options.count, String(localized: "Outra coisa…"), on: false) { other(ask, multi) }
            .accessibilityIdentifier(A11y.ComposerAsk.other)
        }
        // web ComposerAsk `keydown`: ↑/↓ move between the options ("Outra coisa…" too, round the end), Enter picks the
        // one they are on. A hardware keyboard's; the buttons are not drawn.
        .background {
            let count = choices.options.count + 1
            ZStack {
                Button("") { focusAt = (focusAt + 1) % count }.keyboardShortcut(.downArrow, modifiers: [])
                Button("") { focusAt = (focusAt + count - 1) % count }.keyboardShortcut(.upArrow, modifiers: [])
                Button("") {
                    let at = min(focusAt, count - 1)
                    if at == choices.options.count { other(ask, multi) } else { choose(ask, choices, at) }
                }
                .keyboardShortcut(.return, modifiers: [])
            }
            .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
        if sizeClass == .regular || multi {
            HStack(spacing: 8) {
                if sizeClass == .regular {
                    Text(slider ? String(localized: "1–9 escolhe · ←/→ muda de pedido · Esc fecha")
                         : String(localized: "1–9 escolhe · Enter confirma · Esc fecha"))
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                Spacer(minLength: 0)
                if multi {
                    Button(slider ? String(localized: "Próxima") : String(localized: "Enviar")) {
                        confirmMulti(ask)
                    }
                    .buttonStyle(.deco).controlSize(.small)
                    .disabled(sending || picked.isEmpty)
                    .accessibilityIdentifier(A11y.ComposerAsk.confirm)
                }
            }
        }
    }

    /// Revisar (web ComposerAsk `data-ask-review`): every ask with its kept answer or "sem resposta" (a tap goes back to
    /// it), and "Enviar tudo", which sends only the answered ones.
    @ViewBuilder private var review: some View {
        let some = asks.contains { state.answers[$0.id] != nil }
        let every = asks.allSatisfy { state.answers[$0.id] != nil }
        Text("Revise suas respostas").font(.inter(.subheadline).weight(.medium))
        VStack(spacing: 4) {
            ForEach(asks, id: \.id) { ask in
                Button { go(.ask(ask.id)) } label: {
                    HStack(spacing: 8) {
                        Text(ComposerAsks.tab(ask)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        Group {
                            if let answer = state.answers[ask.id] {
                                Text(answer == "Aprovar" ? String(localized: "Aprovar")
                                     : answer == "Negar" ? String(localized: "Negar") : answer).fontWeight(.medium)
                            } else {
                                Text("sem resposta").italic().foregroundStyle(Theme.mutedForeground)
                            }
                        }
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .trailing)
                        DecoIcon("pencil-01", size: 12).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    }
                    .font(.inter(.subheadline)).foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 12).frame(minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(A11y.ComposerAsk.reviewItem(ask.id))
            }
        }
        HStack(spacing: 8) {
            if !every {
                Text("Só as respondidas vão agora.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
            Button {
                Task { await send(state.all(asks)) }
            } label: {
                HStack(spacing: 6) {
                    if sending { Spinner().controlSize(.mini) }
                    Text("Enviar tudo")
                }
            }
            .buttonStyle(.deco).controlSize(.small)
            .keyboardShortcut(.return, modifiers: [])
            .disabled(!some || sending)
            .accessibilityIdentifier(A11y.ComposerAsk.sendAll)
        }
    }

    /// A numbered option (web ComposerAsk `option` snippet); 1–9 picks it on a hardware keyboard, and so does Enter
    /// when ↑/↓ are on it (outlined, web `focusAt === index && "border-border"`). `on`: picked (a multi-select's) or the
    /// answer kept in a slider.
    @ViewBuilder private func row(_ index: Int, _ label: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        let button = Button {
            focusAt = index
            action()
        } label: {
            HStack(spacing: 12) {
                Group {
                    if on {
                        DecoIcon("check", size: IconSize.xs)
                            .foregroundStyle(Theme.primaryForeground)
                    } else {
                        Text(index < 9 ? "\(index + 1)" : "").font(.inter(.caption).monospacedDigit())
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.primary : .clear))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Theme.primary : Theme.border))
                Text(label).font(.inter(.subheadline)).foregroundStyle(Theme.foreground)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? Theme.primary.opacity(0.1) : Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(on ? Theme.primary : focusAt == index ? Theme.border : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(sending)
        if index < 9 {
            button.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
        } else {
            button
        }
    }

    private func go(_ tab: ComposerAsks.Slider.Tab) {
        state.tab = tab
        failure = nil
    }

    private func go(by: Int) {
        state.step(asks, by: by)
        failure = nil
    }

    /// "Outra coisa…" (web ComposerAsk `choose` of the last row): the composer takes over, with a multi-select's picks.
    private func other(_ ask: Message, _ multi: Bool) {
        guard !sending else { return }
        ontype(ask, multi ? state.multiText(ask) : "")
    }

    /// web ComposerAsk `choose`: a multi-select's option toggles; another is the answer.
    private func choose(_ ask: Message, _ choices: Choices, _ index: Int) {
        guard !sending, choices.options.indices.contains(index) else { return }
        if choices.multi == true {
            state.toggle(ask.id, index)
            return
        }
        answer(ask, choices.options[index])
    }

    /// web ComposerAsk `confirmMulti`: "Enviar" (alone) or "Próxima" (in a slider) with the picked options.
    private func confirmMulti(_ ask: Message) {
        answer(ask, state.multiText(ask))
    }

    /// web ComposerAsk `answer`: one ask alone is sent at once, with no confirmation (#718); in a slider it is kept.
    private func answer(_ ask: Message, _ text: String) {
        guard !sending else { return }
        failure = nil
        if case .send(let list) = state.answer(asks, ask, text) { Task { await send(list) } }
    }

    /// web ComposerAsk `send`: each answer is the existing reply to its ask (`msg` with reply_to), as ChoicesView
    /// answers, one after the other; a failure stops there and keeps the rest.
    private func send(_ list: [ComposerAsks.Slider.Answer]) async {
        guard !sending, !list.isEmpty else { return }
        if HomeModel.usesSampleData {
            for item in list { await model.answerNow(item.text, to: item.ask) }
            let ids = list.map(\.ask.id)
            state.sent(ids)
            onsent(ids)
            return
        }
        sending = true
        failure = nil
        var done: [Int] = []
        var left: [ComposerAsks.Slider.Answer] = []
        for item in list {
            let id = sendIDs[item.ask.id] ?? UUID().uuidString
            sendIDs[item.ask.id] = id
            do {
                try await model.request("msg", ["thread": item.ask.thread, "text": item.text, "files": [String](),
                                                "reply_to": item.ask.id, "client_id": id])
                sendIDs[item.ask.id] = nil
                done.append(item.ask.id)
            } catch {
                Snack.log.error("ask answer failed: \(String(describing: error), privacy: .public)")
                left = Array(list.drop { done.contains($0.ask.id) })
                break
            }
        }
        sending = false
        if !left.isEmpty { failure = .notSent(left) }
        guard !done.isEmpty else { return }
        state.sent(done)
        onsent(done)
    }

    /// × or Esc (web ComposerAsk `dismiss`): every ask on screen is closed in the room without an answer (ask.dismiss,
    /// "Fechado sem resposta", on the other devices too). While answers go out it does nothing.
    private func dismiss() async {
        guard !sending else { return }
        let ids = asks.map(\.id)
        guard !ids.isEmpty else { return }
        sending = true
        failure = nil
        var done: [Int] = []
        for id in ids {
            do {
                try await model.request("ask.dismiss", ["id": id])
                done.append(id)
            } catch {}
        }
        sending = false
        if done.count < ids.count { failure = .close }
        if !done.isEmpty {
            state.sent(done)
            onsent(done)
        }
    }
}

/// web AskInput.svelte: what your Claude's permission will do, read from its input (PermissionInput): a command or one
/// value as code, an object as "key: value" rows. A long value shows cut; a tap shows all of it. Long words wrap, so
/// nothing scrolls sideways. An empty input draws nothing.
struct AskInput: View {
    let input: PermissionInput.Input
    @State private var open: Set<Int> = []

    var body: some View {
        switch input {
        case .none:
            EmptyView()
        case .code(let text):
            Text(text).font(.inter(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .accessibilityIdentifier(A11y.ComposerAsk.inputCode)
        case .fields(let fields):
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                    let long = field.value.count > PermissionInput.fieldLimit
                    let shown = open.contains(index)
                    GridRow {
                        Text(field.key).font(.inter(.caption, design: .monospaced)).foregroundStyle(Theme.mutedForeground)
                        Text(!long || shown ? field.value : PermissionInput.cut(field.value))
                            .font(.inter(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard long else { return }
                                if shown { open.remove(index) } else { open.insert(index) }
                            }
                            .accessibilityAddTraits(long ? .isButton : [])
                            .accessibilityIdentifier(A11y.ComposerAsk.inputField(index))
                    }
                }
            }
            .accessibilityIdentifier(A11y.ComposerAsk.inputFields)
            .onChange(of: input) { open = [] }
        }
    }
}

/// Over the composer while it has the turn from the card (web Composer.svelte `data-ask-pill`): what waits, and
/// "voltar pro pedido" (a tap or Esc) back to the card, the typed text kept. On a permission or a plan, the text counts
/// as a deny.
struct ComposerAskPill: View {
    let asks: [Message]
    let onback: () -> Void

    var body: some View {
        if let first = asks.first {
            let view = ComposerAsks.view(first)
            VStack(alignment: .leading, spacing: 4) {
                Button(action: onback) {
                    HStack(spacing: 6) {
                        Image(systemName: "clock").imageScale(.small)
                        Text(ComposerAsks.title(view.kind) + (view.header.isEmpty ? "" : " · \(view.header)"))
                            .lineLimit(1).truncationMode(.tail)
                        if asks.count > 1 {
                            Text("\(asks.count)").padding(.horizontal, 6)
                                .background(Capsule().fill(Theme.foreground)).foregroundStyle(Theme.background)
                        }
                        Text("voltar pro pedido").foregroundStyle(Theme.mutedForeground)
                    }
                    .font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(Theme.muted))
                    .overlay(Capsule().strokeBorder(Theme.border))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .accessibilityIdentifier(A11y.ComposerAsk.pill)
                if view.kind != .question {
                    Text("O texto conta como Negar (o hook só repassa a decisão).")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.top, 8)
        }
    }
}
