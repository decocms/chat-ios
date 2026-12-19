import SwiftUI

/// composer.agent-ask (web composer/asks.ts): "the composer becomes the request". A question of your own Claude (the
/// plugin's hooks: ⏸ permission or plan, ❓ question) that waits on you in this thread takes the composer's place, and
/// the thread body leaves it out while it waits. Answered (or closed), the thread shows its compact line
/// (SystemLines.asks, chat.system-lines).
///
/// This slice holds the single-select asks only: a multi-select ask stays in the message (ChoicesView) and in the body.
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
    /// Only single-select asks in this slice.
    static func held(_ m: Message, me: String?, members: [String], answered: Set<Int>, now: Date) -> Bool {
        guard let me, members.contains(me), !m.deleted, ownAsk(m, me: me), let choices = m.options else { return false }
        return choices.multi != true && choices.closed == nil && !answered.contains(m.id) && !expired(m, now: now)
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
/// here, the oldest first. A tap (1–9 on a hardware keyboard) sends that option at once as the reply to the ask;
/// "Outra coisa…" hands the turn to the composer (`ontype`); × or Esc closes every ask on screen without an answer
/// (ask.dismiss). Not in this slice: the ←/→ slider with Revisar / Enviar tudo (several asks go one at a time).
struct ComposerAskCard: View {
    let asks: [Message]
    let model: RoomModel
    /// "Outra coisa…": the composer takes over, as a reply to this ask.
    let ontype: (Message) -> Void
    /// The room took these answers or closes: the card drops them now, before the room's update.
    let onsent: ([Int]) -> Void
    @State private var sending = false
    @State private var failed = ""
    /// One client id per ask until the room takes its answer: a retry after an unclear failure is the same send.
    @State private var sendIDs: [Int: String] = [:]

    var body: some View {
        if let ask = asks.first, let choices = ask.options {
            let view = ComposerAsks.view(ask)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "clock").font(.footnote).foregroundStyle(Theme.mutedForeground)
                        .frame(width: 24, height: 24)
                    (Text(ComposerAsks.title(view.kind)).fontWeight(.medium)
                        + Text(view.header.isEmpty ? "" : " · \(view.header)").foregroundColor(Theme.mutedForeground))
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if asks.count > 1 {
                        Text("1 de \(asks.count)").font(.caption).foregroundStyle(Theme.mutedForeground)
                            .accessibilityIdentifier(A11y.ComposerAsk.count)
                    }
                    Button { Task { await dismiss() } } label: { Image(systemName: "xmark").font(.footnote) }
                        .buttonStyle(.plain).foregroundStyle(Theme.mutedForeground)
                        .frame(width: 28, height: 28)
                        .keyboardShortcut(.escape, modifiers: [])
                        .disabled(sending)
                        .accessibilityLabel(Text("Fechar sem responder"))
                        .accessibilityIdentifier(A11y.ComposerAsk.close)
                }
                if !view.body.isEmpty {
                    ScrollView { MarkdownText(text: view.body).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 200).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
                }
                VStack(spacing: 4) {
                    ForEach(Array(choices.options.enumerated()), id: \.offset) { index, option in
                        row(index, option == "Aprovar" ? String(localized: "Aprovar")
                                : option == "Negar" ? String(localized: "Negar") : option) {
                            Task { await answer(ask, option) }
                        }
                        .accessibilityIdentifier(A11y.ComposerAsk.option(index))
                    }
                    row(choices.options.count, String(localized: "Outra coisa…")) { if !sending { ontype(ask) } }
                        .accessibilityIdentifier(A11y.ComposerAsk.other)
                }
                if sending {
                    Text("Enviando…").font(.caption).foregroundStyle(Theme.mutedForeground)
                }
                if !failed.isEmpty {
                    Text(failed).font(.caption).foregroundStyle(Theme.destructive)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.muted.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Pedido do seu Claude"))
            .accessibilityIdentifier(A11y.ComposerAsk.card)
        }
    }

    /// A numbered option (web ComposerAsk `option` snippet); 1–9 picks it on a hardware keyboard.
    @ViewBuilder private func row(_ index: Int, _ label: String, _ action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            HStack(spacing: 12) {
                Text(index < 9 ? "\(index + 1)" : "").font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 20, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border))
                Text(label).font(.subheadline).foregroundStyle(Theme.foreground)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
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

    /// One ask alone is sent at once, with no confirmation (web ComposerAsk `answer` / `send`, #718): the existing reply
    /// to the ask message (`msg` with reply_to), as ChoicesView answers.
    private func answer(_ ask: Message, _ text: String) async {
        guard !sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if HomeModel.usesSampleData {
            await model.answerNow(text, to: ask)
            onsent([ask.id])
            return
        }
        sending = true
        failed = ""
        let id = sendIDs[ask.id] ?? UUID().uuidString
        sendIDs[ask.id] = id
        do {
            try await model.request("msg", ["thread": ask.thread, "text": text, "files": [String](), "reply_to": ask.id,
                                            "client_id": id])
            sending = false
            sendIDs[ask.id] = nil
            onsent([ask.id])
        } catch {
            sending = false
            failed = String(localized: "Não deu pra enviar. Tente de novo.")
        }
    }

    /// × or Esc (web ComposerAsk `dismiss`): every ask on screen is closed in the room without an answer (ask.dismiss,
    /// "Fechado sem resposta", on the other devices too). While answers go out it does nothing.
    private func dismiss() async {
        guard !sending else { return }
        let ids = asks.map(\.id)
        guard !ids.isEmpty else { return }
        sending = true
        failed = ""
        var done: [Int] = []
        for id in ids {
            do {
                try await model.request("ask.dismiss", ["id": id])
                done.append(id)
            } catch {}
        }
        sending = false
        if done.count < ids.count { failed = String(localized: "Não deu pra fechar. Tente de novo.") }
        if !done.isEmpty { onsent(done) }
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
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(Theme.muted))
                    .overlay(Capsule().strokeBorder(Theme.border))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
                .accessibilityIdentifier(A11y.ComposerAsk.pill)
                if view.kind != .question {
                    Text("O texto conta como Negar (o hook só repassa a decisão).")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.top, 8)
        }
    }
}
