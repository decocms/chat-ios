import SwiftUI

/// composer.wait-done (web waits/doneAction.ts): what "done" is for each wait of the thread on you, in the one bar over
/// the composer. Your Claude's questions (a) are ComposerAsks; this is the rest the bar handles:
///   m  a message for you:   Responder (your reply resolves it) · ✓ Feito (resolves it, with Desfazer)
///   b  your agent stuck:    Responder · ✓ Feito
///   t  your task in review: the agent's "pedido de ok" (ReviewWaitCard): Aprovar (task done) · Pedir ajuste (a reply to
///      the agent, then the task back to doing) · Depois (folds it)
enum DoneWaits {
    /// The kinds, in the order the bar shows them (web DONE_ORDER b › a › m › t › e).
    static let order: [Character] = ["b", "a", "m", "t", "e"]
    /// The kinds the composer's bar takes (web Composer.svelte `firstDone(waits, ["b", "m", "t"])`).
    static let composerKinds: [Character] = ["b", "m", "t"]

    /// This thread's waits on you that the bar handles (web room-scope `wait.thread === writesTo`).
    static func here(_ waits: [Me.Wait], room: String, thread: String) -> [Me.Wait] {
        waits.filter { $0.book_id == room && ($0.thread ?? RoomModel.main) == thread && $0.ref.first.map(composerKinds.contains) == true }
    }

    /// The wait the bar shows first: the highest kind, then the oldest (web firstDone).
    static func first(_ waits: [Me.Wait]) -> Me.Wait? {
        waits.filter { $0.ref.first.map(composerKinds.contains) == true }
            .min { a, b in
                let ka = order.firstIndex(of: a.ref.first!) ?? 9, kb = order.firstIndex(of: b.ref.first!) ?? 9
                return ka != kb ? ka < kb : a.ts < b.ts
            }
    }

    /// The bar's title (web doneTitle).
    static func title(_ wait: Me.Wait) -> String {
        switch wait.ref.first {
        case "b": String(localized: "Seu agent espera você no terminal")
        case "m": String(localized: "Uma mensagem pra você")
        case "t": String(localized: "Uma tarefa sua em revisão")
        default: ""
        }
    }

    /// The badge's icon of a kind (web waits/badge.ts BADGE_ICON).
    static func icon(_ wait: Me.Wait) -> String {
        switch wait.ref.first {
        case "b": "exclamationmark.circle"
        case "m": "at"
        case "t": "checkmark"
        default: "clock"
        }
    }

    enum Effect: Equatable { case compose, resolve, task(status: String) }
    struct Action: Equatable {
        let label: String
        let effect: Effect
        var primary = false
        var check = false
    }

    /// The actions of a wait, the main one first; "Outra coisa…" last when none hands over to the composer (web
    /// doneActions + ComposerAsk `waitActions`).
    static func actions(_ wait: Me.Wait) -> [Action] {
        switch wait.ref.first {
        case "m", "b":
            [Action(label: String(localized: "Responder"), effect: .compose, primary: true),
             Action(label: String(localized: "Feito"), effect: .resolve, check: true)]
        case "t":
            // ReviewWaitCard draws a task in review; Aprovar is its one action that is a plain command.
            [Action(label: String(localized: "Aprovar"), effect: .task(status: "done"), primary: true, check: true)]
        default: []
        }
    }

    /// The pill's words: a task in review is the agent's "pedido de ok", with its title, or how many tasks wait in this
    /// thread (`reviews`); the other kinds their title.
    static func pillText(_ wait: Me.Wait, reviews: Int) -> String {
        guard wait.ref.first == "t" else { return title(wait) }
        let ask = ReviewAsk(wait.about)
        let who = ask.name.map { String(localized: "\($0) pede seu ok") } ?? String(localized: "Um agent pede seu ok")
        if reviews > 1 { return who + " · " + String(localized: "\(reviews) tarefas") }
        let title = (wait.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? who : who + " · " + title
    }
}

/// What a task in review asks of you (decocms/chat shared/reviewAsk.ts): the wait's `about` as JSON, every field
/// optional. An older row has none, or something else: every field is then missing, and the card shows the title alone.
struct ReviewAsk: Equatable {
    /// The @name of the agent that put the task in review, without the `@`.
    var agent: String?
    /// One line of what it delivered.
    var summary: String?
    /// The delivery: a GitHub pull request, else any web link.
    var url: URL?
    /// The agent's post in the thread: Pedir ajuste and Pedir o link reply to it, so the agent gets them.
    var msg: Int?

    init(_ about: String?) {
        guard let data = about?.data(using: .utf8),
              let value = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any]
        else { return }
        func text(_ key: String) -> String? {
            guard let text = value[key] as? String else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        agent = text("agent").map { $0.hasPrefix("@") ? String($0.dropFirst()) : $0 }.flatMap { $0.isEmpty ? nil : $0 }
        summary = text("summary")
        if let raw = text("url"), raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") {
            url = URL(string: raw)
        }
        // A whole number only (a JSON true is an NSNumber too).
        if let number = value["msg"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           number.doubleValue == number.doubleValue.rounded(), number.doubleValue > 0 {
            msg = number.intValue
        }
    }

    /// The agent as the card shows it: "claude" → "Claude" (web reviewAgentName).
    var name: String? { agent.map { $0.prefix(1).uppercased() + $0.dropFirst() } }

    /// The delivery link's GitHub tag, the chat's own ("⌥ owner/repo #N", rich-text.github-chips); nil for any other link.
    var githubTag: String? {
        guard let url, url.host?.lowercased() == "github.com" else { return nil }
        return MarkdownBlock.chipLabel(url, RichContext())
    }
}

/// The thread's wait, folded to a pill over the composer until a tap opens it (web Composer.svelte `folded`, data-ask-pill).
struct WaitPill: View {
    let wait: Me.Wait
    /// How many tasks of yours wait in review in this thread (the pill of a t wait counts them).
    var reviews = 1
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: wait.ref.first == "t" ? "checkmark.circle" : DoneWaits.icon(wait)).imageScale(.small)
                Text(DoneWaits.pillText(wait, reviews: reviews)).lineLimit(1).truncationMode(.tail)
                (wait.ref.first == "t" ? Text("Revisar") : Text("Responder")).foregroundStyle(Theme.mutedForeground)
            }
            .font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.foreground)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Theme.muted))
            .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityIdentifier(A11y.Room.waitPill)
    }
}

/// The thread's wait opened in the composer's place (web ComposerAsk.svelte `waitNow`): its title, its text and its
/// actions; × folds it back to the pill.
struct WaitCard: View {
    let wait: Me.Wait
    let busy: Bool
    let run: (DoneWaits.Action) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: DoneWaits.icon(wait)).font(.inter(.footnote))
                    .foregroundStyle(wait.ref.hasPrefix("b") ? Theme.destructive : Theme.brandPurpleText)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.background))
                VStack(alignment: .leading, spacing: 2) {
                    Text(DoneWaits.title(wait)).font(.inter(.subheadline).weight(.medium))
                    if let text = wait.text, !text.isEmpty {
                        Text(String.strippingMarkdownForPreview(text)).font(.inter(.subheadline))
                            .foregroundStyle(Theme.mutedForeground).lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: close) { DecoIcon("x", size: 16).font(.inter(.footnote)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground)
                    .frame(width: 28, height: 28)
                    .keyboardShortcut(.escape, modifiers: [])
                    .disabled(busy)
                    .accessibilityLabel(Text("Fechar"))
                    .accessibilityIdentifier(A11y.Room.waitClose)
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 4) {
                ForEach(Array(DoneWaits.actions(wait).enumerated()), id: \.offset) { index, action in
                    Button { run(action) } label: {
                        HStack(spacing: 8) {
                            Group {
                                if action.check { Image(systemName: "checkmark") } else { Text("\(index + 1)") }
                            }
                            .font(.inter(.caption).weight(.medium)).frame(width: 20, height: 20)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.muted))
                            Text(action.label)
                                .foregroundStyle(action.primary || action.effect == .compose ? Theme.foreground : Theme.mutedForeground)
                            Spacer(minLength: 0)
                        }
                        .font(.inter(.subheadline))
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.background))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                    .disabled(busy)
                    .accessibilityIdentifier(A11y.Room.waitAction(index))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(DoneWaits.title(wait)))
        .accessibilityIdentifier(A11y.Room.waitCard(wait.ref))
    }
}

/// composer.wait-done, a task of yours in review: the agent's "pedido de ok" in the composer's place (decocms/chat
/// shared/reviewAsk.ts, deco.chat thread 3bf05c29). Who asks and when, the task, one line of what it delivered and the
/// link to check it (the chat's GitHub tag, else Prévia; none: Pedir o link); then Aprovar (the task done), Pedir ajuste
/// (a line to the agent, then the task back to doing) and Depois (folds it to the pill). A row with no `about` shows
/// the title alone. Phone: full width, 40 pt buttons, no key hints (a hardware keyboard still has 1, 2 and Esc).
struct ReviewWaitCard: View {
    let wait: Me.Wait
    let busy: Bool
    let approve: () -> Void
    /// Pedir ajuste's Enviar, with the reason (trimmed, never empty).
    let adjust: (String) -> Void
    /// Pedir o link: true when the line went.
    let askLink: () async -> Bool
    let later: () -> Void

    @State private var adjusting = false
    @State private var reason = ""
    @State private var askingLink = false
    @State private var askedLink = false
    @FocusState private var reasonFocused: Bool
    @Environment(\.openURL) private var openURL

    private var title: String { (wait.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedReason: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let ask = ReviewAsk(wait.about)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    AgentTile(via: ask.agent, size: 16)
                    headline(ask).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: RoomRow.ago(wait.ts)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
                if !title.isEmpty {
                    Text(verbatim: title).font(.inter(size: 14, weight: .medium)).lineSpacing(7)
                        .foregroundStyle(Theme.foreground).fixedSize(horizontal: false, vertical: true)
                }
                // What it delivered and the link to check it, on the page's colour inside the card (the mock's panel).
                VStack(alignment: .leading, spacing: 8) {
                    if let summary = ask.summary {
                        Text(verbatim: summary).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                            .lineLimit(2)
                    }
                    link(ask)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
                .padding(.top, 2)
            }
            .accessibilityElement(children: .contain)
            if adjusting { adjustRow(ask) } else { buttons }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(DoneWaits.pillText(wait, reviews: 1)))
        .accessibilityIdentifier(A11y.Room.waitCard(wait.ref))
    }

    /// "**Claude** terminou uma tarefa sua e pede seu ok", the agent in bold; "Um agent …" when none is known.
    private func headline(_ ask: ReviewAsk) -> Text {
        guard let name = ask.name else { return Text("Um agent terminou uma tarefa sua e pede seu ok") }
        var line = AttributedString(String(localized: "\(name) terminou uma tarefa sua e pede seu ok"))
        if let range = line.range(of: name) {
            line[range].inlinePresentationIntent = .stronglyEmphasized
            line[range].foregroundColor = Theme.foreground
        }
        return Text(line)
    }

    /// The delivery: a GitHub link as the chat's tag ("⌥ owner/repo #N"), another link as Prévia ↗, none as
    /// "Sem link da entrega · Pedir o link".
    @ViewBuilder private func link(_ ask: ReviewAsk) -> some View {
        if let url = ask.url {
            Button { openURL(url) } label: {
                if let tag = ask.githubTag {
                    Text(verbatim: tag).font(.inter(.footnote).weight(.medium)).foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 8).frame(minHeight: 24)
                        .background(Capsule().fill(Theme.muted))
                        .overlay(Capsule().strokeBorder(Theme.border))
                } else {
                    HStack(spacing: 4) {
                        Text("Prévia")
                        DecoIcon("link-external-01", size: 14)
                    }
                    .font(.inter(.footnote).weight(.medium)).foregroundStyle(Theme.foreground)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(A11y.Room.reviewLink)
        } else {
            HStack(spacing: 6) {
                DecoIcon("link-01", size: 14)
                Text("Sem link da entrega") + Text(verbatim: " ·")
                Button {
                    askingLink = true
                    Task {
                        askedLink = await askLink()
                        askingLink = false
                    }
                } label: {
                    Text("Pedir o link").fontWeight(.medium).underline()
                }
                .buttonStyle(.plain).foregroundStyle(Theme.foreground)
                .disabled(busy || askingLink || askedLink)
                .accessibilityIdentifier(A11y.Room.reviewAskLink)
            }
            .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
        }
    }

    /// Aprovar (primary, 1) · Pedir ajuste (outline, 2) · Depois (ghost, Esc), 40 pt tall.
    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Aprovar", action: approve)
                .buttonStyle(.deco)
                .keyboardShortcut("1", modifiers: [])
                .accessibilityIdentifier(A11y.Room.reviewApprove)
            Button("Pedir ajuste") { adjusting = true }
                .buttonStyle(.deco(.outline))
                .keyboardShortcut("2", modifiers: [])
                .accessibilityIdentifier(A11y.Room.reviewAdjust)
            Spacer(minLength: 0)
            Button("Depois", action: later)
                .buttonStyle(.deco(.ghost))
                .keyboardShortcut(.escape, modifiers: [])
                .accessibilityIdentifier(A11y.Room.reviewLater)
        }
        .controlSize(.large)
        .disabled(busy)
    }

    /// Pedir ajuste: what should change, Enviar, and where it goes; Cancelar (Esc) brings the buttons back.
    private func adjustRow(_ ask: ReviewAsk) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("O que ajustar?", text: $reason)
                    .decoInput()
                    .focused($reasonFocused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .onAppear { reasonFocused = true }
                    .accessibilityIdentifier(A11y.Room.reviewReason)
                Button("Enviar", action: send)
                    .buttonStyle(.deco)
                    .controlSize(.large)
                    .disabled(busy || trimmedReason.isEmpty)
                    .accessibilityIdentifier(A11y.Room.reviewSend)
            }
            HStack(spacing: 8) {
                Text(ask.name.map { String(localized: "Vai pro \($0) nesta thread") }
                    ?? String(localized: "Vai pro agent nesta thread"))
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                Spacer(minLength: 0)
                Button("Cancelar") {
                    adjusting = false
                    reason = ""
                }
                .buttonStyle(.deco(.ghost))
                .controlSize(.small)
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(busy)
                .accessibilityIdentifier(A11y.Room.reviewCancel)
            }
        }
    }

    private func send() {
        let text = trimmedReason
        guard !text.isEmpty, !busy else { return }
        adjust(text)
    }
}

/// "✓ Feito · Desfazer" over the composer for 5 s after ✓ Feito (web Composer.svelte `undo`, data-done-undo).
struct WaitUndoRow: View {
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").imageScale(.small)
            Text("Feito")
            Button("Desfazer", action: undo)
                .buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.foreground)
                .accessibilityIdentifier(A11y.Room.waitUndo)
            Spacer(minLength: 0)
        }
        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
        .padding(.horizontal, 12).padding(.top, 8)
        .accessibilityElement(children: .contain)
    }
}
