import SwiftUI

/// chat's summary of the day in your Inbox (decocms/chat#1355, web SmartBrief.svelte), for touch: the greeting with the
/// counts, "Precisa de você" (one row each: what to do and since when; a tap opens the thread), "Parecem concluídas"
/// (a tap shows each proof; "Concluir N"), the stuck threads ("Lembrar <pessoa>" shows the line before it is sent), and
/// "Triar agora": one row at a time in this message (Concluir, Adiar, Responder, Próxima), each one done folding into a
/// one-line receipt, then one quiet line at the end. What removes rows waits 5 s with "Desfazer". No agent needed.
///
/// The triage has buttons, not swipes: the card lives in the chat's scroll, where a horizontal drag already means
/// "reply to this message" (MessageRow).
struct SmartBriefView: View {
    let message: Message
    let room: String
    let brief: InboxBrief
    @State private var session: BriefSession
    @Environment(\.openURL) private var openURL

    /// "Precisa de você" shows five rows; the others open with "+N".
    private static let shown = 5

    init(message: Message, room: String, brief: InboxBrief, api: ChatAPI) {
        self.message = message
        self.room = room
        self.brief = brief
        _session = State(initialValue: BriefSession.of(
            room: room, message: message.id, brief: brief,
            port: HomeModel.usesSampleData ? SampleBriefPort() as InboxBriefPort : LiveBriefPort(api: api)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headline
            if session.triage != nil {
                triage
            } else {
                summary
            }
            if let pending = session.pending {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.footnote).foregroundStyle(Theme.success)
                    Text(pending.label).font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    Button { session.undo() } label: {
                        Label("Desfazer", systemImage: "arrow.uturn.backward").font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier(A11y.Brief.undoButton)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.Brief.undo)
            }
            if let error = session.error {
                Text(error).font(.subheadline).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Brief.error)
            }
        }
        .frame(maxWidth: 576, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.root(message.id))
        // Edited in place the same day: the same session, with the new rows.
        .onChange(of: brief) { _, now in
            session = BriefSession.of(room: room, message: message.id, brief: now, port: session.port)
        }
        // Leaving the room sends what waits (as the web's onDestroy).
        .onDisappear { session.flush() }
    }

    // MARK: Greeting

    private var headline: some View {
        let parts = BriefRules.parts(session.groups.total)
        var text = Text(verbatim: BriefRules.hello(Date(timeIntervalSince1970: message.ts / 1000)))
            + Text(verbatim: brief.name.map { ", \($0)." } ?? ".")
        if parts.isEmpty {
            text = text + Text(verbatim: " ") + Text("Nada esperando você agora.")
        } else {
            text = text + Text(verbatim: " ")
            for (i, part) in parts.enumerated() {
                if i > 0 { text = text + Text(verbatim: i == parts.count - 1 ? " \(String(localized: "e")) " : ", ") }
                let strong = part.strong && session.triage == nil
                text = text + Text(verbatim: part.text).fontWeight(strong ? .semibold : .regular)
            }
            text = text + Text(verbatim: ".")
        }
        return text
            .font(.body)
            .foregroundStyle(session.triage == nil ? Theme.foreground : Theme.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(A11y.Brief.headline)
    }

    // MARK: The summary

    @ViewBuilder private var summary: some View {
        let groups = session.groups
        if !groups.needs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Label("Precisa de você", systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                let rows = session.allNeeds ? groups.needs : Array(groups.needs.prefix(Self.shown))
                ForEach(rows, id: \.key) { need in
                    Divider()
                    Button { openURL(BriefRow(need).url) } label: {
                        HStack(spacing: 10) {
                            Text(need.title).font(.subheadline).foregroundStyle(Theme.foreground).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(verbatim: "\(BriefRules.verb(need.verb)) · \(String(localized: "há \(BriefRules.age(need.since))"))")
                                .font(.caption).monospacedDigit()
                                .foregroundStyle(BriefRules.late(need) ? Theme.destructive : Theme.mutedForeground)
                                .layoutPriority(1)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.need(need.key))
                }
                if groups.needs.count > Self.shown {
                    Divider()
                    Button { session.allNeeds.toggle() } label: {
                        Label(session.allNeeds ? String(localized: "Mostrar menos")
                                  : String(localized: "+\(groups.needs.count - Self.shown) mais"),
                              systemImage: session.allNeeds ? "chevron.up" : "chevron.down")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.moreNeeds)
                }
            }
            .modifier(BriefBox())
        }
        if !groups.done.isEmpty { doneBox(groups.done) }
        ForEach(groups.stuck, id: \.key) { stuckBox($0) }
        let queue = session.queue
        if !queue.isEmpty {
            HStack(spacing: 10) {
                Button { session.startTriage() } label: {
                    Label("Triar agora", systemImage: "list.bullet").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Capsule().fill(Theme.primary))
                        .foregroundStyle(Theme.primaryForeground)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(A11y.Brief.triage)
                Text(queue.count == 1 ? String(localized: "1 item · uns \(BriefRules.triageMinutes(1)) min")
                     : String(localized: "\(queue.count) itens · uns \(BriefRules.triageMinutes(queue.count)) min"))
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            .padding(.top, 2)
        }
    }

    private func doneBox(_ done: [InboxBrief.Done]) -> some View {
        let delivered = done.filter { $0.proof == .delivered }.count
        let tasks = done.filter { $0.proof == .tasks }.count
        let said = done.filter { $0.proof == .said }.count
        let proofs = [
            delivered == 1 ? String(localized: "1 entregue pelo agent")
                : delivered > 1 ? String(localized: "\(delivered) entregues pelo agent") : "",
            tasks > 0 ? String(localized: "\(tasks) com as tarefas feitas") : "",
            said > 0 ? String(localized: "\(said) “pronto pra fechar”") : "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Button { session.proofs.toggle() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.success)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.success.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(done.count == 1 ? String(localized: "1 parece concluída")
                                 : String(localized: "\(done.count) parecem concluídas"))
                                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.foreground)
                            Text(proofs).font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: session.proofs ? "chevron.up" : "chevron.down")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(A11y.Brief.proofs)
                Button { session.concludeAll() } label: {
                    Text("Concluir \(done.count)").font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14).frame(height: 34)
                        .overlay(Capsule().stroke(Theme.input))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(A11y.Brief.conclude)
            }
            .padding(12)
            if session.proofs {
                ForEach(done, id: \.key) { d in
                    Divider()
                    Button { openURL(BriefRow(d).url) } label: {
                        HStack(spacing: 8) {
                            Text(d.title).font(.subheadline).foregroundStyle(Theme.foreground).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(d.proof == .said ? "“\(d.quote ?? "")”"
                                 : d.proof == .tasks ? String(localized: "tarefas feitas") : String(localized: "entregue pelo agent"))
                                .font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.proof(d.key))
                }
            }
        }
        .modifier(BriefBox())
    }

    private func stuckBox(_ s: InboxBrief.Stuck) -> some View {
        let row = BriefRow(s)
        let asking = session.asking == s.key
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Button { openURL(row.url) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "clock").font(.subheadline).foregroundStyle(Theme.warning)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.warning.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(s.title) · \(String(localized: "parada há \(BriefRules.age(s.since))"))")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.foreground).lineLimit(1)
                            Text(verbatim: stuckLine(s)).font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let who = s.who, !asking {
                    Button { session.error = nil; session.asking = s.key } label: {
                        Text("Lembrar \(who.name)").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).frame(height: 34)
                            .overlay(Capsule().stroke(Theme.input))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.remind(s.key))
                }
            }
            .padding(12)
            if asking, let who = s.who {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    (Text("Enviar na thread:") + Text(verbatim: " ")
                        + Text(verbatim: BriefRules.remindText(who)).foregroundColor(Theme.foreground))
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Cancelar") { session.asking = nil }
                            .buttonStyle(.bordered).controlSize(.small)
                            .disabled(session.sending)
                            .accessibilityIdentifier(A11y.Brief.remindCancel)
                        Button("Enviar") { Task { await session.remind(row) } }
                            .buttonStyle(.borderedProminent).tint(Theme.primary).controlSize(.small)
                            .foregroundStyle(Theme.primaryForeground)
                            .disabled(session.sending)
                            .accessibilityIdentifier(A11y.Brief.remindSend)
                    }
                }
                .padding(12)
                .background(Theme.muted.opacity(0.5))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.Brief.remindConfirm)
            }
        }
        .modifier(BriefBox())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.stuck(s.key))
    }

    private func stuckLine(_ s: InboxBrief.Stuck) -> String {
        var out = s.who.map { String(localized: "espera \($0.name)") } ?? ""
        if let line = s.line { out += (out.isEmpty ? "" : " · ") + String(localized: "você: \(line)") }
        return out
    }

    // MARK: The triage

    @ViewBuilder private var triage: some View {
        if !session.receipts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(session.receipts) { r in
                    HStack(spacing: 8) {
                        Image(systemName: r.did == .snoozed ? "clock" : r.did == .replied ? "arrow.turn.down.right" : "checkmark")
                            .font(.caption).foregroundStyle(r.did == .done ? Theme.success : Theme.mutedForeground)
                        Text(r.title).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(did(r)).font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(1).layoutPriority(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.Brief.receipt(r.key))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Brief.receipts)
        }
        if let current = session.current {
            card(current.row)
        } else {
            // The end: one quiet line in the chat's flow, as a receipt (Pamela: no big card).
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "checkmark").font(.caption).foregroundStyle(Theme.success)
                    (Text(session.queue.isEmpty ? String(localized: "Tudo em dia") : String(localized: "Fim da triagem"))
                        .fontWeight(.medium).foregroundColor(Theme.foreground)
                        + Text(verbatim: " · \(session.endLine)"))
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(A11y.Brief.end)
                Button("voltar ao resumo") { session.stopTriage() }
                    .font(.subheadline).underline().foregroundStyle(Theme.mutedForeground)
                    .buttonStyle(.plain)
                    .padding(.leading, 18)
                    .accessibilityIdentifier(A11y.Brief.back)
            }
        }
    }

    private func card(_ row: BriefRow) -> some View {
        let progress = session.progress
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: "\(row.room) · \(row.verb.map(BriefRules.verb) ?? String(localized: "parada há \(BriefRules.age(row.since))"))")
                    .lineLimit(1)
                Spacer(minLength: 8)
                ProgressView(value: Double(progress.at), total: Double(max(1, progress.of)))
                    .tint(Theme.foreground).frame(width: 64)
                Text("\(progress.at) de \(progress.of)").monospacedDigit()
                    .accessibilityIdentifier(A11y.Brief.progress)
            }
            .font(.caption).foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 14).padding(.top, 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).font(.headline)
                if row.group == .needs, let line = row.line {
                    Text(verbatim: (row.who.map { "\($0): " } ?? "") + line)
                        .font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(3)
                } else if row.group == .stuck {
                    let who = row.waitsOn.map { String(localized: "espera \($0.name)") } ?? ""
                    let line = row.line.map { (who.isEmpty ? "" : " · ") + String(localized: "você: \($0)") } ?? ""
                    Text(verbatim: who + line).font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(3)
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
            Divider()
            // Thumb-sized: the four verbs in one row, the strongest first; Parar under them.
            HStack(spacing: 6) {
                triageButton("Concluir", "checkmark", A11y.Brief.triageConclude, strong: true) { session.act(.conclude) }
                triageButton("Adiar", "clock", A11y.Brief.triageSnooze) { session.act(.snooze) }
                triageButton("Responder", "arrow.turn.down.right", A11y.Brief.triageReply) {
                    session.act(.reply) { openURL($0.url) }
                }
                triageButton("Próxima", "arrow.right", A11y.Brief.triageNext) { session.act(.next) }
            }
            .padding(.horizontal, 8).padding(.top, 8)
            Button("Parar") { session.stopTriage() }
                .font(.caption).foregroundStyle(Theme.mutedForeground)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 32)
                .accessibilityIdentifier(A11y.Brief.triageStop)
                .padding(.bottom, 4)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card).shadow(color: .black.opacity(0.06), radius: 2, y: 1))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.card)
        .animation(.easeOut(duration: 0.18), value: row.key)
    }

    private func triageButton(_ title: LocalizedStringKey, _ icon: String, _ id: String, strong: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.subheadline.weight(strong ? .semibold : .regular))
                Text(title).font(.caption.weight(strong ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(strong ? Theme.primaryForeground : Theme.foreground)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 10).fill(strong ? Theme.primary : Theme.muted))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func did(_ r: BriefReceipt) -> String {
        switch r.did {
        case .done: r.n != nil ? String(localized: "em lote") : String(localized: "concluída")
        case .snoozed: String(localized: "adiada até amanhã")
        case .replied: String(localized: "respondendo")
        case .reminded: String(localized: "lembrei \(r.who ?? "")")
        }
    }
}

/// The summary's boxes: a card's surface, a hairline edge.
private struct BriefBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
