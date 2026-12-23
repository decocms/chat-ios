import SwiftUI

/// chat's summary of the day in the smart Inbox (web `smart-inbox/SmartBrief.svelte`, decocms/chat #1355, #1379), drawn
/// from its card's state in place of the plain card: the greeting with the counts, "Precisa de você" (a tap opens the
/// thread), "Parecem concluídas" one by one (a tap opens, ✓ concludes, x keeps it open, each with 5 s of "Desfazer" in
/// the row's place; "Concluir todas (N)"), the stuck threads ("Lembrar" asks first) and "Triar agora", which opens the
/// triage as a focus mode over the screen (TriageFocusView, decocms/chat#1618, #1643, #1648). Back from it, the summary
/// shows the triage's receipts and its end line in place, and one line says what was done, with "Desfazer" for 8 s.
/// As on the web's phone, ✓ and x are always shown.
struct InboxBriefView: View {
    let message: Message
    let room: String
    let api: ChatAPI
    /// Opens a row's thread, at what you last read (web SmartBrief `open`).
    let open: (_ book: String, _ thread: String) -> Void

    @State private var model: InboxBriefModel?
    @State private var allNeeds = false
    /// "Abrir a thread" in the triage: the row whose thread opens once the triage has closed.
    @State private var opening: InboxBrief.Row?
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
            if model.end { triageEnd(model) } else { groups(model) }
            if let note = model.exitNote {
                HStack(spacing: Spacing.sm) {
                    DecoIcon("check", size: 14).foregroundStyle(Theme.success)
                    Text(verbatim: note).foregroundStyle(Theme.mutedForeground)
                    if !model.held.isEmpty {
                        Button { model.undoTriage() } label: {
                            HStack(spacing: Spacing.xs) { DecoIcon("reverse-left", size: 12); Text("Desfazer") }
                        }
                        .buttonStyle(.deco(.ghost)).controlSize(.mini)
                        .accessibilityIdentifier(A11y.Brief.triageUndo)
                    }
                }
                .font(.inter(size: 14))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.Brief.triageNote)
            }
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
        // The triage over the screen while it lasts; "Sair", the last item or "Abrir a thread" end it.
        .fullScreenCover(isPresented: Binding(get: { model.triage != nil }, set: { if !$0 { model.exitTriage() } }),
                         onDismiss: {
                             guard let row = opening else { return }
                             opening = nil
                             open(row.book, row.thread)
                         }) {
            TriageFocusView(model: model, api: api) { row in
                opening = row
                model.exitTriage()
            }
        }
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
                            Text(verbatim: "\(Self.verb(n.verb)) · \(String(localized: "há \(RoomRow.ago(n.since))"))")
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
                        Text(verbatim: "\(Self.proofText(d)) · \(d.room)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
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

    // MARK: back from the triage

    /// The triage's receipts, in place of the groups, until "voltar ao resumo" (web SmartBrief `local.end`).
    @ViewBuilder private func triageEnd(_ model: InboxBriefModel) -> some View {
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
        endLine(model)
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
                Button { model.backToSummary() } label: { Text("voltar ao resumo").underline() }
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

    static func verb(_ verb: String) -> String {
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
    static func proofText(_ d: InboxBrief.Row) -> String {
        switch d.proof {
        case "said": "“\(d.quote ?? "")”"
        case "tasks": String(localized: "tarefas feitas")
        default: String(localized: "entregue pelo agent")
        }
    }

    /// "adiada até amanhã", or until the day picked ("adiada até seg., 29").
    private func snoozedText(_ until: Double?) -> String {
        guard let until else { return String(localized: "adiada até amanhã") }
        let day = Date(timeIntervalSince1970: until / 1000)
        if Calendar.current.isDate(day, inSameDayAs: Date(timeIntervalSince1970: Brief.tomorrowAt9() / 1000)) {
            return String(localized: "adiada até amanhã")
        }
        return String(localized: "adiada até \(day.formatted(.dateTime.weekday(.abbreviated).day()))")
    }

    private func did(_ r: Brief.Receipt) -> String {
        switch r.did {
        case .done: r.n != nil ? String(localized: "em lote") : String(localized: "concluída")
        case .snoozed: snoozedText(r.until)
        case .replied: String(localized: "respondida")
        case .reminded: String(localized: "lembrei \(r.who ?? "")")
        case .kept: String(localized: "mantida aberta")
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
