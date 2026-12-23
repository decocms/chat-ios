import SwiftUI

/// chat's summary of the day in the smart Inbox (web `smart-inbox/SmartBrief.svelte`, decocms/chat #1355, #1379), drawn
/// from its card's state in place of the plain card: the greeting with the counts, "Precisa de você" (a tap opens the
/// thread), "Parecem concluídas" one by one (a tap opens, ✓ concludes, x keeps it open, each with 5 s of "Desfazer" in
/// the row's place; "Concluir todas (N)"), the stuck threads ("Lembrar" asks first) and "Triar agora": one row at a
/// time in this message (what needs you, what looks done, what is stuck), with Concluir / Adiar / Responder / Próxima
/// (on a "parece concluída": Concluir / Manter aberta / Abrir / Próxima), a one-line receipt for each, and one muted
/// line at the end. As on the web's phone, ✓ and x are always shown and the keys are the triage's buttons.
struct InboxBriefView: View {
    let message: Message
    let room: String
    let api: ChatAPI
    /// Opens a row's thread, at what you last read (web SmartBrief `open`).
    let open: (_ book: String, _ thread: String) -> Void

    @State private var model: InboxBriefModel?
    @State private var allNeeds = false
    private let brief: InboxBrief

    init(message: Message, brief: InboxBrief, room: String, api: ChatAPI, open: @escaping (_ book: String, _ thread: String) -> Void) {
        self.message = message
        self.brief = brief
        self.room = room
        self.api = api
        self.open = open
    }

    private static let shown = 5

    var body: some View {
        let model = model ?? InboxBriefs.model(room: room, message: message.id, brief: brief, api: api)
        VStack(alignment: .leading, spacing: 10) {
            headline(model)
            if model.triage != nil { triage(model) } else { groups(model) }
            if let p = model.pending, !p.inline {
                HStack(spacing: Spacing.sm) {
                    DecoIcon("check", size: 14).foregroundStyle(Theme.success)
                    Text(undoLabel(p)).foregroundStyle(Theme.mutedForeground)
                    undoButton(model)
                }
                .font(.inter(size: 14))
                .accessibilityIdentifier(A11y.Brief.undo)
            }
            if model.failed {
                // The rows are back, with their buttons: the failure says which action, there (the warnings standard).
                Text(verbatim: model.failure).font(.inter(size: 14)).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Brief.error)
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
        .accessibilityIdentifier(A11y.Brief.root(message.id))
        .onAppear { if self.model == nil { self.model = model } }
        .onChange(of: brief) { _, brief in model.update(brief) }
    }

    // MARK: the greeting

    private func headline(_ model: InboxBriefModel) -> some View {
        let hour = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: message.ts / 1000))
        let hello = hour < 12 ? String(localized: "Bom dia") : hour < 18 ? String(localized: "Boa tarde") : String(localized: "Boa noite")
        let total = model.groups.total
        var parts: [(strong: Bool, text: String)] = []
        if total.needs > 0 {
            parts.append((true, total.needs == 1 ? String(localized: "1 precisa de você") : String(localized: "\(total.needs) precisam de você")))
        }
        if total.done > 0 {
            parts.append((false, total.done == 1 ? String(localized: "1 parece concluída") : String(localized: "\(total.done) parecem concluídas")))
        }
        if total.stuck > 0 {
            parts.append((false, total.stuck == 1 ? String(localized: "1 está parada") : String(localized: "\(total.stuck) estão paradas")))
        }
        let triaging = model.triage != nil
        var text = Text(verbatim: hello + (model.brief.name.map { ", \($0)" } ?? "") + ". ")
        if parts.isEmpty { text = text + Text("Nada esperando você agora.") }
        for (i, part) in parts.enumerated() {
            if i > 0 { text = text + Text(verbatim: i == parts.count - 1 ? " \(String(localized: "e")) " : ", ") }
            text = text + (part.strong && !triaging ? Text(verbatim: part.text).fontWeight(.semibold) : Text(verbatim: part.text))
        }
        if !parts.isEmpty { text = text + Text(verbatim: ".") }
        return text.font(.inter(size: 15)).lineSpacing(4)
            .foregroundStyle(triaging ? Theme.mutedForeground : Theme.foreground)
            .accessibilityIdentifier(A11y.Brief.headline)
    }

    // MARK: the groups

    @ViewBuilder private func groups(_ model: InboxBriefModel) -> some View {
        let groups = model.groups
        let now = Date().timeIntervalSince1970 * 1000
        if !groups.needs.isEmpty {
            box {
                HStack(spacing: Spacing.sm) {
                    DecoIcon("alert-circle", size: 14)
                    Text("Precisa de você")
                }
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.md)
                .accessibilityAddTraits(.isHeader)
                ForEach(allNeeds ? groups.needs : Array(groups.needs.prefix(Self.shown))) { n in
                    Separator()
                    Button { open(n.book, n.thread) } label: {
                        HStack(spacing: 10) {
                            roomIcon(n)
                            Text(verbatim: n.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: "\(verb(n.verb)) · \(String(localized: "há \(RoomRow.ago(n.since))"))")
                                .font(.inter(.caption))
                                .foregroundStyle(Brief.late(n, now: now) ? Theme.destructive : Theme.mutedForeground)
                        }
                        .font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                        .padding(.horizontal, Spacing.lg).frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.need(n.key))
                }
                if groups.needs.count > Self.shown {
                    Separator()
                    Button { allNeeds.toggle() } label: {
                        HStack(spacing: 10) {
                            DecoIcon(allNeeds ? "chevron-up" : "chevron-down", size: 14)
                            Text(allNeeds ? String(localized: "Mostrar menos") : String(localized: "+\(groups.needs.count - Self.shown) mais"))
                        }
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, Spacing.lg).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.needsMore)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Precisa de você"))
        }

        // inbox.done-one-by-one (decocms/chat#1379): one row per thread; a tap opens it, ✓ concludes it and x keeps it
        // open (always shown, as on the web's phone); the row handled here turns into its receipt with "Desfazer" for
        // 5 s. "Concluir todas (N)" stays as a secondary button.
        let doneList = model.doneList
        if !doneList.isEmpty {
            let doneCount = groups.total.done + doneList.filter { $0.did != nil }.count
            box {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.lg) { doneHead(doneCount); concludeAll(model, count: groups.done.count) }
                    VStack(alignment: .leading, spacing: Spacing.md) { doneHead(doneCount); concludeAll(model, count: groups.done.count) }
                }
                .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
                ForEach(doneList, id: \.row.key) { item in
                    Separator()
                    if let did = item.did { doneReceipt(model, item.row, did: did) } else { doneRow(model, item.row) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Parecem concluídas"))
            .accessibilityIdentifier(A11y.Brief.doneList)
        }

        ForEach(groups.stuck) { s in stuck(model, s, now: now) }

        let queue = model.queue
        if !queue.isEmpty {
            HStack(spacing: Spacing.lg) {
                Button { model.startTriage() } label: {
                    HStack(spacing: Spacing.sm) { DecoIcon("list", size: 14); Text("Triar agora") }
                }
                .buttonStyle(.deco).controlSize(.small)
                .accessibilityIdentifier(A11y.Brief.triage)
                Text(queue.count == 1 ? String(localized: "1 item · uns \(Brief.triageMinutes(1)) min")
                                      : String(localized: "\(queue.count) itens · uns \(Brief.triageMinutes(queue.count)) min"))
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            .padding(.top, 2)
        }
    }

    private func doneHead(_ count: Int) -> some View {
        HStack(spacing: Spacing.lg) {
            badge("check", tint: Theme.success)
            VStack(alignment: .leading, spacing: 0) {
                Text(count == 1 ? String(localized: "1 parece concluída")
                     : count > 0 ? String(localized: "\(count) parecem concluídas") : String(localized: "Parecem concluídas"))
                    .font(.inter(size: 14, weight: .medium))
                Text("Toque numa para abrir a thread").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func concludeAll(_ model: InboxBriefModel, count: Int) -> some View {
        if count > 0 {
            Button(String(localized: "Concluir todas (\(count))")) { model.concludeAll() }
                .buttonStyle(.deco(.outline)).controlSize(.small)
                .accessibilityIdentifier(A11y.Brief.conclude)
        }
    }

    private func doneRow(_ model: InboxBriefModel, _ d: InboxBrief.Row) -> some View {
        HStack(spacing: 0) {
            Button { open(d.book, d.thread) } label: {
                HStack(spacing: 10) {
                    roomIcon(d)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: d.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground).lineLimit(1)
                        Text(verbatim: "\(proofText(d)) · \(d.room)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, Spacing.lg).padding(.vertical, Spacing.md).frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(A11y.Brief.done(d.key))
            HStack(spacing: 2) {
                Button { model.conclude(d, inline: true) } label: { DecoIcon("check", size: IconSize.sm).foregroundStyle(Theme.success) }
                    .buttonStyle(.decoIcon)
                    .accessibilityLabel(Text("Concluir"))
                    .accessibilityIdentifier(A11y.Brief.doneConclude(d.key))
                Button { model.keep(d, inline: true) } label: { DecoIcon("x", size: IconSize.sm).foregroundStyle(Theme.mutedForeground) }
                    .buttonStyle(.decoIcon)
                    .accessibilityLabel(Text("Não fechar"))
                    .accessibilityIdentifier(A11y.Brief.doneKeep(d.key))
            }
            .padding(.leading, Spacing.xs).padding(.trailing, Spacing.md)
        }
    }

    private func doneReceipt(_ model: InboxBriefModel, _ d: InboxBrief.Row, did: Brief.Did) -> some View {
        let kept = did == .kept
        return HStack(spacing: Spacing.md) {
            DecoIcon(kept ? "x" : "check", size: 14).foregroundStyle(kept ? Theme.mutedForeground : Theme.success)
            Text(verbatim: d.title).fontWeight(.medium).lineLimit(1)
            Text(kept ? String(localized: "Mantida aberta") : String(localized: "Concluída"))
                .foregroundStyle(Theme.mutedForeground).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            undoButton(model)
        }
        .font(.inter(size: 14))
        .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm).frame(minHeight: 40)
        .background(Theme.success.opacity(0.05))
        .accessibilityIdentifier(A11y.Brief.doneReceipt(d.key))
    }

    private func stuck(_ model: InboxBriefModel, _ s: InboxBrief.Row, now: Double) -> some View {
        box {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.lg) { stuckHead(s); remindButton(model, s) }
                VStack(alignment: .leading, spacing: Spacing.md) { stuckHead(s); remindButton(model, s) }
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
            if let who = s.waitsOn, model.asking == s.key {
                let text = String(localized: "\(Brief.remindTag(who)) consegue dar uma olhada aqui?")
                Separator()
                VStack(alignment: .leading, spacing: Spacing.md) {
                    (Text("Enviar na thread:").foregroundStyle(Theme.mutedForeground) + Text(verbatim: " " + text))
                        .font(.inter(size: 14))
                    HStack(spacing: Spacing.md) {
                        Spacer(minLength: 0)
                        Button("Cancelar") { model.ask(nil) }
                            .buttonStyle(.deco(.ghost)).controlSize(.small).disabled(model.sending)
                            .accessibilityIdentifier(A11y.Brief.remindCancel)
                        Button("Enviar") { Task { await model.remind(s, text: text) } }
                            .buttonStyle(.deco).controlSize(.small).disabled(model.sending)
                            .accessibilityIdentifier(A11y.Brief.remindSend)
                    }
                }
                .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.md)
                .background(Theme.muted.opacity(0.4))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: s.title))
        .accessibilityIdentifier(A11y.Brief.stuck(s.key))
    }

    private func stuckHead(_ s: InboxBrief.Row) -> some View {
        HStack(spacing: Spacing.lg) {
            badge("clock", tint: Theme.warning)
            Button { open(s.book, s.thread) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "\(s.title) · \(String(localized: "parada há \(RoomRow.ago(s.since))"))")
                        .font(.inter(size: 14, weight: .medium)).foregroundStyle(Theme.foreground).lineLimit(1)
                    stuckLine(s)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func remindButton(_ model: InboxBriefModel, _ s: InboxBrief.Row) -> some View {
        if let who = s.waitsOn, model.asking != s.key {
            Button(String(localized: "Lembrar \(who.name)")) { model.ask(s.key) }
                .buttonStyle(.deco(.outline)).controlSize(.small)
                .accessibilityIdentifier(A11y.Brief.remind(s.key))
        }
    }

    @ViewBuilder private func stuckLine(_ s: InboxBrief.Row) -> some View {
        let line = [s.waitsOn.map { String(localized: "espera \($0.name)") },
                    s.line.map { "\(String(localized: "você")): \($0)" }].compactMap { $0 }.joined(separator: " · ")
        if !line.isEmpty {
            Text(verbatim: line).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
        }
    }

    // MARK: the triage

    @ViewBuilder private func triage(_ model: InboxBriefModel) -> some View {
        if !model.receipts.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ForEach(model.receipts) { r in
                    HStack(spacing: Spacing.md) {
                        DecoIcon(r.did == .snoozed ? "clock" : r.did == .replied ? "corner-down-right" : r.did == .kept ? "x" : "check", size: 14)
                            .foregroundStyle(r.did == .done ? Theme.success : Theme.mutedForeground)
                        Text(verbatim: r.n.map { $0 == 1 ? String(localized: "1 concluída") : String(localized: "\($0) concluídas") } ?? r.title)
                            .fontWeight(.medium).lineLimit(1)
                        Text(verbatim: did(r)).foregroundStyle(Theme.mutedForeground).lineLimit(1).fixedSize()
                    }
                    .font(.inter(size: 14))
                }
            }
            .accessibilityIdentifier(A11y.Brief.receipts)
        }
        if let (row, index) = model.current {
            let of = model.triage?.keys.count ?? 0
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Spacing.md) {
                    roomIcon(row)
                    Text(verbatim: "\(row.room) · " + (row.group == .needs ? verb(row.verb)
                        : row.group == .done ? String(localized: "parece concluída")
                        : String(localized: "parada há \(RoomRow.ago(row.since))")))
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView(value: Double(index + 1), total: Double(max(1, of))).tint(Theme.foreground).frame(width: 96)
                        .accessibilityHidden(true)
                    Text(String(localized: "\(index + 1) de \(of)")).monospacedDigit()
                        .accessibilityIdentifier(A11y.Brief.progress)
                }
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, Spacing.xl).padding(.top, Spacing.lg)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(verbatim: row.title).font(.inter(size: 15, weight: .semibold))
                    switch row.group {
                    case .needs:
                        if let line = row.line {
                            Text(verbatim: (row.asker.map { "\($0): " } ?? "") + line)
                                .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                        }
                    case .stuck: stuckLine(row)
                    case .done:
                        // Why it looks done (web data-brief-proof: a success badge with a check).
                        HStack(spacing: Spacing.xs) {
                            DecoIcon("check", size: 12).foregroundStyle(Theme.success)
                            Text(verbatim: proofText(row)).lineLimit(1)
                        }
                        .font(.inter(size: 11, weight: .medium))
                        .padding(.horizontal, Spacing.sm).frame(height: 18)
                        .background(Capsule().fill(Theme.card))
                        .decoShadow(.edge, in: Capsule())
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, Spacing.xl).padding(.top, Spacing.md).padding(.bottom, Spacing.lg)
                Separator()
                // The web's E / S / R / J (and M / Enter on a "parece concluída") as buttons, the strong one first.
                FlowButtons {
                    act(model, "Concluir", .conclude, strong: true, id: A11y.Brief.actConclude)
                    if row.group == .done {
                        act(model, "Manter aberta", .keep, id: A11y.Brief.actKeep)
                        act(model, "Abrir", .open, id: A11y.Brief.actOpen)
                    } else {
                        act(model, "Adiar", .snooze, id: A11y.Brief.actSnooze)
                        act(model, "Responder", .reply, id: A11y.Brief.actReply)
                    }
                    act(model, "Próxima", .next, id: A11y.Brief.actNext)
                    Spacer(minLength: 0)
                    Button("Parar") { model.stopTriage() }
                        .buttonStyle(.deco(.ghost)).controlSize(.mini).foregroundStyle(Theme.mutedForeground)
                        .accessibilityIdentifier(A11y.Brief.actStop)
                }
                .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.sm)
                .background(Theme.muted.opacity(0.4))
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.border, lineWidth: 1))
            .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.surface))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: row.title))
            .accessibilityIdentifier(A11y.Brief.card(row.key))
        } else {
            endLine(model)
        }
    }

    private func act(_ model: InboxBriefModel, _ label: LocalizedStringKey, _ act: InboxBriefModel.Act, strong: Bool = false, id: String) -> some View {
        Button {
            if let row = model.act(act) { open(row.book, row.thread) }
        } label: {
            Text(label).fontWeight(strong ? .semibold : .regular)
                .foregroundStyle(strong ? Theme.foreground : Theme.mutedForeground)
        }
        .buttonStyle(.deco(.ghost)).controlSize(.mini)
        .accessibilityIdentifier(id)
    }

    /// The end: one quiet line in the chat's flow, as a receipt (Pamela: no big card).
    private func endLine(_ model: InboxBriefModel) -> some View {
        let c = Brief.counts(model.receipts)
        let left = model.queue.count
        let parts = [
            c.done == 1 ? String(localized: "1 concluída") : c.done > 0 ? String(localized: "\(c.done) concluídas") : "",
            c.snoozed == 1 ? String(localized: "1 adiada") : c.snoozed > 0 ? String(localized: "\(c.snoozed) adiadas") : "",
            c.replied == 1 ? String(localized: "1 respondida") : c.replied > 0 ? String(localized: "\(c.replied) respondidas") : "",
            left == 1 ? String(localized: "1 para depois") : left > 0 ? String(localized: "\(left) para depois") : "",
        ].filter { !$0.isEmpty }.joined(separator: ", ")
        let line = [parts, String(localized: "próximo resumo amanhã")].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            DecoIcon("check", size: 14).foregroundStyle(Theme.success)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                (Text(left > 0 ? String(localized: "Fim da triagem") : String(localized: "Tudo em dia")).fontWeight(.medium).foregroundStyle(Theme.foreground)
                 + Text(verbatim: " · \(line)"))
                Button { model.stopTriage() } label: { Text("voltar ao resumo").underline() }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.back)
            }
        }
        .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
        .accessibilityIdentifier(A11y.Brief.end)
    }

    // MARK: parts

    /// A group's box (web `rounded-surface border bg-card text-sm`).
    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.border, lineWidth: 1))
    }

    /// A group's mark: its icon on a 32 tile of its colour at 10 % (rounded-control).
    private func badge(_ icon: String, tint: Color) -> some View {
        DecoIcon(icon, size: IconSize.sm).foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(tint.opacity(0.1)))
    }

    /// The row's room (web RoomAvatar size 2xs: 20).
    private func roomIcon(_ row: InboxBrief.Row) -> some View {
        RoomIcon(book: Book(id: row.book, title: row.room, updatedAt: 0), size: 20)
    }

    private func undoButton(_ model: InboxBriefModel) -> some View {
        Button { model.undo() } label: {
            HStack(spacing: Spacing.xs) { DecoIcon("reverse-left", size: 12); Text("Desfazer") }
        }
        .buttonStyle(.deco(.ghost)).controlSize(.mini)
        .accessibilityIdentifier(A11y.Brief.undoButton)
    }

    private func undoLabel(_ p: InboxBriefModel.Pending) -> String {
        switch p.label {
        case .doneMany: p.n == 1 ? String(localized: "1 concluída") : String(localized: "\(p.n) concluídas")
        case .doneOne: String(localized: "Concluída")
        case .snoozed: String(localized: "Adiada até amanhã")
        case .kept: String(localized: "Mantida aberta")
        }
    }

    private func verb(_ verb: String) -> String {
        switch verb {
        case "decide": String(localized: "decidir")
        case "approve": String(localized: "aprovar")
        case "review": String(localized: "revisar")
        // A broadcast: "do" to mark it done (Feito), "confirm" to mark it read (Ciente), decocms/chat#1381.
        case "do": String(localized: "fazer")
        case "confirm": String(localized: "confirmar")
        default: String(localized: "responder")
        }
    }

    /// Why a row looks done, in a few words (web SmartBrief proofText).
    private func proofText(_ d: InboxBrief.Row) -> String {
        switch d.proof {
        case "said": "“\(d.quote ?? "")”"
        case "tasks": String(localized: "tarefas feitas")
        default: String(localized: "entregue pelo agent")
        }
    }

    private func did(_ r: Brief.Receipt) -> String {
        switch r.did {
        case .done: r.n != nil ? String(localized: "em lote") : String(localized: "concluída")
        case .snoozed: String(localized: "adiada até amanhã")
        case .replied: String(localized: "respondendo")
        case .reminded: String(localized: "lembrei \(r.who ?? "")")
        case .kept: String(localized: "mantida aberta")
        }
    }
}

/// The triage's footer (web `flex flex-wrap items-center gap-1`): the buttons on one line when they fit, else wrapped.
private struct FlowButtons<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xs) { content }
            WrapLayout(spacing: Spacing.xs) { content }
        }
    }
}

/// Lays its children out left to right, wrapping to a new line when the width runs out.
struct WrapLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}
