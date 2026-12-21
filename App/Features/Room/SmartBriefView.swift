import SwiftUI

/// chat's summary of the day in your Inbox (decocms/chat#1355, web SmartBrief.svelte), for touch: the greeting with the
/// counts, "Precisa de você" (one row each: what to do and since when; a tap opens the thread), "Parecem concluídas"
/// one by one (inbox.done-one-by-one: a tap opens the thread, ✓ concludes it, x keeps it open, always shown as on the
/// web's phone, the row turning into its receipt with "Desfazer"; "Concluir todas (N)"), the stuck threads ("Lembrar
/// <pessoa>" shows the line before it is sent), and "Triar agora": one row at a time in this message (Concluir, Adiar,
/// Responder, Próxima; on a "parece concluída": Concluir, Manter aberta, Abrir, Próxima), each one done folding into a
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
            // A row handled in "Parecem concluídas" shows its own "Desfazer" in its place.
            if let pending = session.pending, !pending.inline {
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
        let doneList = session.doneList
        if !doneList.isEmpty { doneBox(doneList, total: groups.total.done, open: groups.done.count) }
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

    /// inbox.done-one-by-one (web SmartBrief, decocms/chat#1379): one row per thread; a tap opens it, ✓ concludes it and
    /// x keeps it open (always shown, as on the web's phone); the row handled here turns into its receipt with
    /// "Desfazer" for 5 s. "Concluir todas (N)" stays as a secondary button.
    private func doneBox(_ items: [BriefRules.DoneItem], total: Int, open: Int) -> some View {
        // The count keeps the row just handled here while its receipt shows.
        let count = total + items.filter { $0.did != nil }.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.success)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.success.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 1 ? String(localized: "1 parece concluída") : String(localized: "\(count) parecem concluídas"))
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.foreground)
                    Text("Toque numa para abrir a thread").font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                }
                Spacer(minLength: 4)
                if open > 0 {
                    Button { session.concludeAll() } label: {
                        Text("Concluir todas (\(open))").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12).frame(height: 32)
                            .overlay(Capsule().stroke(Theme.input))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.conclude)
                }
            }
            .padding(12)
            ForEach(items, id: \.row.key) { item in
                Divider()
                if let did = item.did { doneReceipt(item.row, kept: did == .kept) } else { doneRow(item.row) }
            }
        }
        .modifier(BriefBox())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.doneList)
    }

    private func doneRow(_ d: InboxBrief.Done) -> some View {
        let row = BriefRow(d)
        return HStack(spacing: 0) {
            Button { openURL(row.url) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.title).font(.subheadline).foregroundStyle(Theme.foreground).lineLimit(1)
                    Text(verbatim: "\(proofText(row)) · \(d.room)").font(.caption).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                }
                .padding(.leading, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(A11y.Brief.done(d.key))
            Button { session.conclude(row, inline: true) } label: {
                Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.success)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Concluir"))
            .accessibilityIdentifier(A11y.Brief.doneConclude(d.key))
            Button { session.keep(row, inline: true) } label: {
                Image(systemName: "xmark").font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Não fechar"))
            .accessibilityIdentifier(A11y.Brief.doneKeep(d.key))
            .padding(.trailing, 4)
        }
    }

    private func doneReceipt(_ d: InboxBrief.Done, kept: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: kept ? "xmark" : "checkmark").font(.caption)
                .foregroundStyle(kept ? Theme.mutedForeground : Theme.success)
            Text(d.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.foreground).lineLimit(1)
            Text(kept ? String(localized: "Mantida aberta") : String(localized: "Concluída"))
                .font(.subheadline).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            Spacer(minLength: 4)
            Button { session.undo() } label: {
                Label("Desfazer", systemImage: "arrow.uturn.backward").font(.subheadline.weight(.medium))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier(A11y.Brief.undoButton)
        }
        .padding(.horizontal, 12).frame(minHeight: 44)
        .background(Theme.success.opacity(0.05))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.doneReceipt(d.key))
    }

    /// Why a row looks done, in a few words (web SmartBrief proofText): the quote, "tarefas feitas" or "entregue pelo agent".
    private func proofText(_ row: BriefRow) -> String {
        switch row.proof {
        case .said?: "“\(row.quote ?? "")”"
        case .tasks?: String(localized: "tarefas feitas")
        default: String(localized: "entregue pelo agent")
        }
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
                        + Text(verbatim: BriefRules.remindText(who)).foregroundStyle(Theme.foreground))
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
                        Image(systemName: r.did == .snoozed ? "clock" : r.did == .replied ? "arrow.turn.down.right"
                              : r.did == .kept ? "xmark" : "checkmark")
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
                        .fontWeight(.medium).foregroundStyle(Theme.foreground)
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
                Text(verbatim: "\(row.room) · \(cardKind(row))")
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
                } else if row.group == .done {
                    // Why it looks done, as a green pill (web data-brief-proof).
                    Label(proofText(row), systemImage: "checkmark")
                        .font(.caption).foregroundStyle(Theme.success).lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.success.opacity(0.12)))
                        .accessibilityIdentifier(A11y.Brief.triageProof)
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
            Divider()
            // Thumb-sized: the four verbs in one row, the strongest first; Parar under them.
            HStack(spacing: 6) {
                triageButton("Concluir", "checkmark", A11y.Brief.triageConclude, strong: true) { session.act(.conclude) }
                // A "parece concluída": Manter aberta and Abrir in place of Adiar and Responder (web SmartBrief).
                if row.group == .done {
                    triageButton("Manter aberta", "xmark", A11y.Brief.triageKeep) { session.act(.keep) }
                    triageButton("Abrir", "arrow.up.right", A11y.Brief.triageOpen) {
                        session.act(.open) { openURL($0.url) }
                    }
                } else {
                    triageButton("Adiar", "clock", A11y.Brief.triageSnooze) { session.act(.snooze) }
                    triageButton("Responder", "arrow.turn.down.right", A11y.Brief.triageReply) {
                        session.act(.reply) { openURL($0.url) }
                    }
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

    /// The triage card's kind: the verb, "parece concluída" or how long it is stuck.
    private func cardKind(_ row: BriefRow) -> String {
        switch row.group {
        case .needs: row.verb.map(BriefRules.verb) ?? ""
        case .done: String(localized: "parece concluída")
        case .stuck: String(localized: "parada há \(BriefRules.age(row.since))")
        }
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
        case .kept: String(localized: "mantida aberta")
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
