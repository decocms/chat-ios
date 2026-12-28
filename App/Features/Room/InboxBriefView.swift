import SwiftUI

/// chat's summary of the day in the smart Inbox (web `smart-inbox/SmartBrief.svelte`, v5: decocms/chat#1674, mock v5
/// approved by Pamela in m7690, deco.chat thread 2ab5c1c0), drawn from its card's state in place of the plain card: the
/// greeting with the counts, "Triar agora" on top (optional), then every box at once, each one short ("Precisa de
/// você" 3 rows, "Parecem concluídas" and "Paradas" 2, each with its own "+N mais"). Each row is its title and "what ·
/// since"; a tap opens its thread, a long press opens its actions (Abrir a thread, Concluir, Adiar até amanhã 9h,
/// Dispensar até precisar de você; on what looks done, Não fechar). "voltou: …" marks a dismissed thread that came
/// back. "Dispensar N paradas…" opens a list to review. Every action goes to the server at once, with no "Desfazer".
/// "Triar agora" goes one row at a time in this message (Concluir, Adiar, Responder, Dispensar, Manter); its end is
/// "Tudo em dia" (Dex, the counts, what comes next; one line once seen) or, stopped midway, "X de Y · faltam N" with the
/// rest and "Continuar".
struct InboxBriefView: View {
    let message: Message
    let room: String
    let api: ChatAPI
    /// Opens a row's thread, at what you last read (web SmartBrief `open`).
    let open: (_ book: String, _ thread: String) -> Void

    @State private var model: InboxBriefModel?
    @State private var more: Set<String> = []
    /// The home's lists (your rooms' icons).
    @Environment(\.roomSwitching) private var roomSwitching
    private let brief: InboxBrief

    init(message: Message, brief: InboxBrief, room: String, api: ChatAPI, open: @escaping (_ book: String, _ thread: String) -> Void) {
        self.message = message
        self.brief = brief
        self.room = room
        self.api = api
        self.open = open
    }

    var body: some View {
        let model = model ?? InboxBriefs.model(room: room, message: message.id, brief: brief, api: api)
        let rest = model.rest
        VStack(alignment: .leading, spacing: 10) {
            headline(model)
            if model.triage != nil {
                triage(model)
            } else if model.end && rest.rows.isEmpty && model.endSeen {
                endLine(model)
            } else if model.end && rest.rows.isEmpty {
                endCard(model, rest: rest)
            } else if model.end {
                partial(model, rest: rest)
            } else {
                summary(model)
            }
            if model.failed {
                // The rows are back, with their actions: the failure says which action, there (the warnings standard).
                Text(verbatim: model.failure).font(.inter(size: 14)).foregroundStyle(Theme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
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
        let quiet = model.triage != nil || model.end
        var text = Text(verbatim: hello + (model.brief.name.map { ", \($0)" } ?? "") + ". ")
        if parts.isEmpty { text = text + Text("Nada esperando você agora.") }
        for (i, part) in parts.enumerated() {
            if i > 0 { text = text + Text(verbatim: i == parts.count - 1 ? " \(String(localized: "e")) " : ", ") }
            text = text + (part.strong && !quiet ? Text(verbatim: part.text).fontWeight(.semibold) : Text(verbatim: part.text))
        }
        if !parts.isEmpty { text = text + Text(verbatim: ".") }
        return text.font(.inter(size: 15)).lineSpacing(4)
            .foregroundStyle(quiet ? Theme.mutedForeground : Theme.foreground)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(A11y.Brief.headline)
    }

    // MARK: the summary: "Triar agora" on top, then every box at once

    @ViewBuilder private func summary(_ model: InboxBriefModel) -> some View {
        let groups = model.groups
        let now = Date().timeIntervalSince1970 * 1000
        let queue = model.queue
        if !queue.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.lg) { triageButton(model); triageHint(queue.count) }
                VStack(alignment: .leading, spacing: Spacing.md) { triageButton(model); triageHint(queue.count) }
            }
            .padding(Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.border, lineWidth: 1))
        }

        let tally = countLine(model.counts)
        if !model.receipts.isEmpty && !tally.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                DecoIcon("check", size: 14).foregroundStyle(Theme.success)
                Text(String(localized: "Feito aqui: \(tally)")).fixedSize(horizontal: false, vertical: true)
            }
            .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
            .accessibilityIdentifier(A11y.Brief.handled)
        }

        if !groups.needs.isEmpty {
            box {
                head("alert-circle", String(localized: "Precisa de você · \(groups.total.needs)"))
                ForEach(shown(groups.needs, "needs", Brief.boxRows.needs)) { n in
                    Separator()
                    needRow(model, n, now: now)
                }
                moreRow("needs", groups.needs.count, Brief.boxRows.needs)
                let sweep = model.sweep
                if !sweep.isEmpty && !model.sweeping {
                    Separator()
                    Button { model.openSweep() } label: {
                        HStack(spacing: Spacing.md) {
                            DecoIcon("bell-off-01", size: 14)
                            Text(sweep.count == 1 ? String(localized: "Dispensar 1 parada…") : String(localized: "Dispensar \(sweep.count) paradas…"))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.sweepOpen)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Precisa de você"))
        }

        if model.sweeping && !model.sweep.isEmpty { sweepList(model) }

        if !groups.done.isEmpty {
            box {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.md) { doneHead(groups.total.done); concludeAll(model) }
                    VStack(alignment: .leading, spacing: Spacing.sm) { doneHead(groups.total.done); concludeAll(model) }
                }
                .padding(.leading, Spacing.lg).padding(.trailing, Spacing.md).padding(.vertical, Spacing.sm)
                .frame(minHeight: 36)
                ForEach(shown(groups.done, "done", Brief.boxRows.done)) { d in
                    Separator()
                    doneRow(model, d)
                }
                moreRow("done", groups.done.count, Brief.boxRows.done)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Parecem concluídas"))
            .accessibilityIdentifier(A11y.Brief.doneList)
        }

        if !groups.stuck.isEmpty {
            box {
                head("clock", String(localized: "Paradas · \(groups.total.stuck)"))
                ForEach(shown(groups.stuck, "stuck", Brief.boxRows.stuck)) { s in
                    Separator()
                    stuck(model, s, now: now)
                }
                moreRow("stuck", groups.stuck.count, Brief.boxRows.stuck)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Paradas"))
        }
    }

    private func triageButton(_ model: InboxBriefModel) -> some View {
        Button { model.startTriage() } label: {
            HStack(spacing: Spacing.sm) { DecoIcon("list", size: 14); Text("Triar agora") }
        }
        .buttonStyle(.deco).controlSize(.large)
        .accessibilityIdentifier(A11y.Brief.triage)
    }

    private func triageHint(_ n: Int) -> some View {
        Text(n == 1 ? String(localized: "1 item · uns \(Brief.triageMinutes(1)) min · opcional")
                    : String(localized: "\(n) itens · uns \(Brief.triageMinutes(n)) min · opcional"))
            .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A box's head (web `HEAD`): its icon, its name and its count.
    private func head(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Spacing.sm) {
            DecoIcon(icon, size: 14)
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
        .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }

    private func shown(_ rows: [InboxBrief.Row], _ box: String, _ cap: Int) -> [InboxBrief.Row] {
        more.contains(box) ? rows : Array(rows.prefix(cap))
    }

    /// "+N mais" / "Mostrar menos" under a box that has more than it shows.
    @ViewBuilder private func moreRow(_ box: String, _ count: Int, _ cap: Int) -> some View {
        if count > cap {
            let open = more.contains(box)
            Separator()
            Button { if open { more.remove(box) } else { more.insert(box) } } label: {
                HStack(spacing: Spacing.md) {
                    if open { DecoIcon("chevron-up", size: 14) }
                    Text(open ? String(localized: "Mostrar menos") : String(localized: "+\(count - cap) mais"))
                }
                .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, Spacing.lg).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(A11y.Brief.more(box))
        }
    }

    // MARK: rows

    /// A row of "Precisa de você": its title, "verbo · há X" and, if it came back, "voltou: …". A long press opens its
    /// actions.
    private func needRow(_ model: InboxBriefModel, _ n: InboxBrief.Row, now: Double) -> some View {
        let late = Brief.late(n, now: now)
        return Button { open(n.book, n.thread) } label: {
            HStack(spacing: 10) {
                roomIcon(n)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: n.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if let back = n.back {
                        // The reason when it fits; on a narrow screen, "voltou" alone (web: the reason only on a computer).
                        ViewThatFits(in: .horizontal) {
                            needLine(n, late: late, back: "\(String(localized: "voltou")): \(backText(back))")
                            needLine(n, late: late, back: String(localized: "voltou"))
                        }
                    } else {
                        needLine(n, late: late, back: nil)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm).frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, Rectangle())
        .contextMenu { rowMenu(model, n) } preview: { menuHead(n) }
        .accessibilityIdentifier(A11y.Brief.need(n.key))
    }

    private func needLine(_ n: InboxBrief.Row, late: Bool, back: String?) -> some View {
        HStack(spacing: Spacing.xs) {
            Text(verbatim: "\(verb(n.verb)) · \(String(localized: "há \(RoomRow.ago(n.since))"))")
                .foregroundStyle(late ? Theme.destructive : Theme.mutedForeground)
                .lineLimit(1)
            if let back {
                Text(verbatim: "·").foregroundStyle(Theme.mutedForeground)
                HStack(spacing: 3) {
                    DecoIcon("reverse-left", size: 11)
                    Text(verbatim: back).lineLimit(1)
                }
                .font(.inter(size: 11)).foregroundStyle(Theme.link)
                .padding(.horizontal, Spacing.sm).frame(height: 16)
                .background(Capsule().fill(Theme.link.opacity(0.15)))
                .accessibilityIdentifier(A11y.Brief.backChip(n.key))
            }
        }
        .font(.inter(.caption))
        .fixedSize(horizontal: true, vertical: false)
    }

    private func doneRow(_ model: InboxBriefModel, _ d: InboxBrief.Row) -> some View {
        Button { open(d.book, d.thread) } label: {
            HStack(spacing: 10) {
                roomIcon(d)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: d.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: proofText(d)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm).frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, Rectangle())
        .contextMenu { rowMenu(model, d) } preview: { menuHead(d) }
        .accessibilityIdentifier(A11y.Brief.done(d.key))
    }

    /// The long press's actions (web SmartBrief's phone sheet): open, conclude, then snooze and dismiss on what needs
    /// you, or "Não fechar" on what looks done. The system's menu closes on a tap outside (its "Cancelar").
    @ViewBuilder private func rowMenu(_ model: InboxBriefModel, _ row: InboxBrief.Row) -> some View {
        Button { open(row.book, row.thread) } label: { Label("Abrir a thread", image: "Icon-link-external-01") }
            .accessibilityIdentifier(A11y.Brief.menuOpen)
        Button { model.conclude(row) } label: { Label("Concluir", image: "Icon-check") }
            .accessibilityIdentifier(A11y.Brief.menuConclude)
        if row.group == .done {
            Button { model.keep(row) } label: { Label("Não fechar", image: "Icon-x") }
                .accessibilityIdentifier(A11y.Brief.menuKeep)
        } else {
            Button { model.snooze(row) } label: { Label("Adiar até amanhã 9h", image: "Icon-clock") }
                .accessibilityIdentifier(A11y.Brief.menuSnooze)
            Button { model.dismiss(row) } label: { Label("Dispensar até precisar de você", image: "Icon-bell-off-01") }
                .accessibilityIdentifier(A11y.Brief.menuDismiss)
        }
    }

    /// The menu's head (the mock's sheet title): the room, the title and "sala · o que fazer".
    private func menuHead(_ row: InboxBrief.Row) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoomIcon(book: Book(id: row.book, title: row.room, updatedAt: 0), size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title).font(.inter(size: 16, weight: .semibold)).foregroundStyle(Theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(row.room) · \(row.group == .needs ? verb(row.verb) : String(localized: "parece concluída"))")
                    .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
        }
        .padding(Spacing.xl)
        .frame(width: 300, alignment: .leading)
        .background(Theme.popover)
    }

    private func doneHead(_ count: Int) -> some View {
        HStack(spacing: Spacing.sm) {
            DecoIcon("check", size: 14).foregroundStyle(Theme.mutedForeground)
            Text(String(localized: "Parecem concluídas · \(count)")).fixedSize(horizontal: false, vertical: true)
        }
        .font(.inter(size: 13)).foregroundStyle(Theme.foreground)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func concludeAll(_ model: InboxBriefModel) -> some View {
        Button(String(localized: "Concluir todas")) { model.concludeAll() }
            .buttonStyle(.deco(.outline)).controlSize(.small)
            .accessibilityIdentifier(A11y.Brief.conclude)
    }

    private func stuck(_ model: InboxBriefModel, _ s: InboxBrief.Row, now: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button { open(s.book, s.thread) } label: {
                    HStack(spacing: 10) {
                        roomIcon(s)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: s.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: (s.waitsOn.map { String(localized: "espera \($0.name)") + " · " } ?? "")
                                 + String(localized: "há \(RoomRow.ago(s.since))"))
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if s.waitsOn != nil, model.asking != s.key {
                    Button(String(localized: "Lembrar")) { model.ask(s.key) }
                        .buttonStyle(.deco(.outline)).controlSize(.small)
                        .accessibilityIdentifier(A11y.Brief.remind(s.key))
                }
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm).frame(minHeight: 48)
            if let who = s.waitsOn, model.asking == s.key {
                let text = String(localized: "\(Brief.remindTag(who)) consegue dar uma olhada aqui?")
                Separator()
                VStack(alignment: .leading, spacing: Spacing.md) {
                    (Text("Enviar na thread:").foregroundStyle(Theme.mutedForeground) + Text(verbatim: " " + text))
                        .font(.inter(size: 14)).fixedSize(horizontal: false, vertical: true)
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
        .accessibilityIdentifier(A11y.Brief.stuck(s.key))
    }

    // MARK: "Dispensar N paradas…": the list to review, every row checked

    private func sweepList(_ model: InboxBriefModel) -> some View {
        let sweep = model.sweep
        return box {
            VStack(alignment: .leading, spacing: 2) {
                Text(sweep.count == 1 ? String(localized: "Dispensar 1 parada") : String(localized: "Dispensar \(sweep.count) paradas"))
                    .font(.inter(size: 14, weight: .semibold)).foregroundStyle(Theme.foreground)
                Text("Saem do Inbox só para você e voltam quando alguém precisar de você. Desmarque o que quer manter.")
                    .font(.inter(size: 12.5)).foregroundStyle(Theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
            ForEach(sweep) { s in
                Separator()
                let on = model.picked.contains(s.key)
                Button { if on { model.picked.remove(s.key) } else { model.picked.insert(s.key) } } label: {
                    HStack(spacing: 10) {
                        CheckboxMark(checked: on)
                        RoomIcon(book: Book(id: s.book, title: s.room, updatedAt: 0), size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: s.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: "\(verb(s.verb)) · \(whyText(s.why))")
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.sm).frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected] : [])
                .accessibilityIdentifier(A11y.Brief.sweepRow(s.key))
            }
            Separator()
            HStack(spacing: Spacing.md) {
                Spacer(minLength: 0)
                Button("Cancelar") { model.cancelSweep() }
                    .buttonStyle(.deco(.outline)).controlSize(.small)
                    .accessibilityIdentifier(A11y.Brief.sweepCancel)
                Button(String(localized: "Dispensar \(model.picked.count)")) { model.confirmSweep() }
                    .buttonStyle(.deco).controlSize(.small).disabled(model.picked.isEmpty)
                    .accessibilityIdentifier(A11y.Brief.sweepConfirm)
            }
            .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.sweep)
    }

    // MARK: the triage: one row at a time, in this message

    @ViewBuilder private func triage(_ model: InboxBriefModel) -> some View {
        if let (row, index) = model.current {
            let of = model.triage?.keys.count ?? 0
            let saving = model.saving == row.key
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    HStack(spacing: Spacing.md) {
                        dots(model.triageDone, at: index)
                        Text(String(localized: "\(index + 1) de \(of)")).monospacedDigit().fixedSize()
                            .accessibilityIdentifier(A11y.Brief.progress)
                    }
                    HStack(spacing: Spacing.md) {
                        roomIcon(row)
                        Text(verbatim: "\(row.room) · " + (row.group == .needs ? verb(row.verb)
                            : row.group == .done ? String(localized: "parece concluída")
                            : String(localized: "parada há \(RoomRow.ago(row.since))")))
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, Spacing.xl).padding(.top, Spacing.lg)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(verbatim: row.title).font(.inter(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let back = row.back, row.group == .needs {
                        HStack(spacing: 3) {
                            DecoIcon("reverse-left", size: 11)
                            Text(verbatim: "\(String(localized: "voltou")): \(backText(back))").lineLimit(1)
                        }
                        .font(.inter(size: 11)).foregroundStyle(Theme.link)
                        .padding(.horizontal, Spacing.sm).frame(height: 16)
                        .background(Capsule().fill(Theme.link.opacity(0.15)))
                    }
                    switch row.group {
                    case .needs:
                        if let line = row.line {
                            Text(verbatim: (row.asker.map { "\($0): " } ?? "") + line)
                                .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    case .stuck:
                        let line = [row.waitsOn.map { String(localized: "espera \($0.name)") },
                                    row.line.map { "\(String(localized: "você")): \($0)" }].compactMap { $0 }.joined(separator: " · ")
                        if !line.isEmpty {
                            Text(verbatim: line).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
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
                    if let error = model.triageError {
                        Text(verbatim: error).font(.inter(size: 13)).foregroundStyle(Theme.destructive)
                            .accessibilityIdentifier(A11y.Brief.error)
                    }
                }
                .padding(.horizontal, Spacing.xl).padding(.top, Spacing.md).padding(.bottom, Spacing.lg)
                if let reply = model.reply, reply.key == row.key {
                    Separator()
                    replyArea(model, reply.room)
                }
                Separator()
                // The web phone's bar: Concluir, Adiar, Responder, Dispensar, Manter, side by side. Manter is for what
                // looks done only: elsewhere it shows, off.
                HStack(spacing: 2) {
                    barButton(model, row, "Concluir", "check", .conclude, id: A11y.Brief.actConclude)
                    barButton(model, row, "Adiar", "clock", .snooze, id: A11y.Brief.actSnooze)
                    barButton(model, row, "Responder", "corner-down-right", .reply, id: A11y.Brief.actReply)
                    barButton(model, row, "Dispensar", "bell-off-01", .dismiss, id: A11y.Brief.actDismiss)
                    barButton(model, row, "Manter", "x", .keep, id: A11y.Brief.actKeep)
                }
                .disabled(saving)
                .padding(.horizontal, Spacing.xs).padding(.vertical, Spacing.xs)
                Separator()
                HStack(spacing: Spacing.md) {
                    Button { _ = model.act(.next) } label: {
                        HStack(spacing: Spacing.xs) { Text("Próxima"); DecoIcon("chevron-right", size: 14) }
                    }
                    .buttonStyle(.deco(.ghost)).controlSize(.mini).foregroundStyle(Theme.mutedForeground)
                    .disabled(saving)
                    .accessibilityIdentifier(A11y.Brief.actNext)
                    Spacer(minLength: 0)
                    Button("Parar") { model.stopTriage() }
                        .buttonStyle(.deco(.ghost)).controlSize(.mini).foregroundStyle(Theme.mutedForeground)
                        .accessibilityIdentifier(A11y.Brief.actStop)
                }
                .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.xs)
                .background(Theme.muted.opacity(0.4))
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.border, lineWidth: 1))
            .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.surface))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: row.title))
            .accessibilityIdentifier(A11y.Brief.card(row.key))
        }
    }

    /// "Responder" (decocms/chat#1677): the room's composer pipeline bound to the item's room and thread, under the
    /// item (the iOS triage is inline, so there is no thread view: the reply shows here). The room's @ list
    /// (MentionSuggestions) over the field; the reply at once, dimmed with "enviando…"; the room's copy in its place
    /// with "respondida"; a refusal as "Não enviada" with Tentar de novo and Apagar.
    @ViewBuilder private func replyArea(_ model: InboxBriefModel, _ room: RoomModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let landed = model.replyLanded {
                replyLine(landed.text, dim: false)
                Label { Text("respondida") } icon: { DecoIcon("corner-down-right", size: 12) }
                    .font(.inter(size: 12, weight: .medium)).foregroundStyle(Theme.success)
                    .accessibilityIdentifier(A11y.Brief.replyStamp)
            } else if let out = model.replyOutgoing {
                replyLine(out.text, dim: true)
                if out.failed {
                    HStack(spacing: Spacing.md) {
                        Text("Não enviada").foregroundStyle(Theme.destructive)
                        Button("Tentar de novo") { Task { await model.retryReply() } }
                            .buttonStyle(.deco(.ghost)).controlSize(.mini)
                            .accessibilityIdentifier(A11y.Brief.replyRetry)
                        Button("Apagar") { model.discardReply() }
                            .buttonStyle(.deco(.ghost)).controlSize(.mini)
                            .accessibilityIdentifier(A11y.Brief.replyDiscard)
                    }
                    .font(.inter(size: 12))
                } else {
                    Text("enviando…").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                        .accessibilityIdentifier(A11y.Brief.replySending)
                }
            } else if model.reply?.landed == true {
                Label { Text("respondida") } icon: { DecoIcon("corner-down-right", size: 12) }
                    .font(.inter(size: 12, weight: .medium)).foregroundStyle(Theme.success)
                    .accessibilityIdentifier(A11y.Brief.replyStamp)
            } else {
                MentionSuggestions(model: room)
                HStack(alignment: .bottom, spacing: Spacing.sm) {
                    TextField(String(localized: "Responder…"), text: Binding(get: { room.draft }, set: { room.draft = $0 }), axis: .vertical)
                        .font(.inter(size: 15))
                        .lineLimit(1 ... 5)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(minHeight: 34)
                        .background(RoundedRectangle(cornerRadius: 17).fill(Theme.muted))
                        .accessibilityIdentifier(A11y.Brief.replyField)
                    let empty = room.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button { Task { await model.sendReply() } } label: {
                        Image(systemName: "arrow.up").font(.inter(size: 15, weight: .bold))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(empty ? Theme.muted : Theme.unread))
                            .foregroundStyle(empty ? Theme.mutedForeground : Theme.background)
                    }
                    .disabled(empty)
                    .accessibilityLabel(Text("Enviar"))
                    .accessibilityIdentifier(A11y.Brief.replySend)
                }
            }
        }
        .padding(.horizontal, Spacing.xl).padding(.vertical, Spacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.reply)
    }

    /// Your reply as the thread will show it: dimmed while it is sending or was refused.
    private func replyLine(_ text: String, dim: Bool) -> some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            DecoIcon("corner-down-right", size: 14).foregroundStyle(Theme.mutedForeground).padding(.top, 2)
            Text(verbatim: text).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(dim ? 0.55 : 1)
    }

    /// The progress, one colour (mock v5): done and current filled, the current one wider. The dots shrink to fit.
    private func dots(_ done: [Bool], at: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(done.enumerated()), id: \.offset) { i, settled in
                Capsule()
                    .fill(i == at || settled ? Theme.foreground : Theme.accent)
                    .frame(minWidth: 2, maxWidth: i == at ? 20 : 10)
                    .frame(height: 4)
                    .layoutPriority(i == at ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func barButton(_ model: InboxBriefModel, _ row: InboxBrief.Row, _ label: LocalizedStringKey, _ icon: String,
                           _ act: InboxBriefModel.Act, id: String) -> some View {
        Button {
            if let row = model.act(act) { open(row.book, row.thread) }
        } label: {
            VStack(spacing: 2) {
                DecoIcon(icon, size: 20)
                Text(label).font(.inter(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(act == .conclude ? Theme.foreground : Theme.mutedForeground)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!InboxBriefModel.allows(row, act))
        .opacity(InboxBriefModel.allows(row, act) ? 1 : 0.4)
        .accessibilityHint(act == .keep && row.group != .done ? Text("Manter só vale para o que parece concluída") : Text(verbatim: ""))
        .accessibilityIdentifier(id)
    }

    // MARK: the end

    /// "Tudo em dia" (mock v5, note 6): Dex with no background, the counts and what comes next. No confetti.
    private func endCard(_ model: InboxBriefModel, rest: (total: Int, done: Int, rows: [InboxBrief.Row])) -> some View {
        let tally = countLine(model.counts)
        return box {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { dex(132); endHead(model, rest: rest, tally: tally) }
                VStack(alignment: .leading, spacing: Spacing.sm) { dex(116); endHead(model, rest: rest, tally: tally) }
            }
            .padding(.horizontal, Spacing.xl).padding(.vertical, 14)
            Separator()
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    DecoIcon("sun", size: 16).padding(.top, 1)
                    (Text("O que vem agora.").fontWeight(.medium).foregroundStyle(Theme.foreground)
                     + Text(verbatim: " " + nextLine(model.counts)))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
                .accessibilityIdentifier(A11y.Brief.next)
                Button("Voltar ao resumo") { model.backToSummary() }
                    .buttonStyle(.deco(.outline)).controlSize(.small)
                    .accessibilityIdentifier(A11y.Brief.back)
            }
            .padding(.horizontal, Spacing.xl).padding(.top, Spacing.lg).padding(.bottom, 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.end)
        .onAppear { model.endCardShown() }
        .onDisappear { model.endCardGone() }
    }

    private func dex(_ width: CGFloat) -> some View {
        Image("DexRelax").resizable().scaledToFit().frame(width: width).accessibilityHidden(true)
    }

    private func endHead(_ model: InboxBriefModel, rest: (total: Int, done: Int, rows: [InboxBrief.Row]), tally: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tudo em dia").font(.inter(size: 16, weight: .semibold)).foregroundStyle(Theme.foreground)
            if rest.total > 0 {
                Text(String(localized: "\(rest.done) de \(rest.total) triados em \(model.last?.took ?? 1) min"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !tally.isEmpty {
                Text(verbatim: tally).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(A11y.Brief.counts)
            }
        }
        .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Tudo em dia", once seen: one line.
    private func endLine(_ model: InboxBriefModel) -> some View {
        let tally = countLine(model.counts)
        return HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            DecoIcon("check", size: 14).foregroundStyle(Theme.success)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                (Text("Tudo em dia").fontWeight(.medium).foregroundStyle(Theme.foreground)
                 + Text(verbatim: tally.isEmpty ? "" : " · \(tally)"))
                    .fixedSize(horizontal: false, vertical: true)
                Button { model.backToSummary() } label: { Text("voltar ao resumo").underline() }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Brief.back)
            }
        }
        .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
        .accessibilityIdentifier(A11y.Brief.endLine)
    }

    /// Stopped midway (mock v5, note 8): the count, what is left (one line each), what was done, and "Continuar".
    private func partial(_ model: InboxBriefModel, rest: (total: Int, done: Int, rows: [InboxBrief.Row])) -> some View {
        let tally = countLine(model.counts)
        return box {
            (Text(String(localized: "\(rest.done) de \(rest.total)")).fontWeight(.semibold).foregroundStyle(Theme.foreground)
             + Text(verbatim: " · " + String(localized: "faltam \(rest.rows.count)")))
                .font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, 14).padding(.top, Spacing.lg).padding(.bottom, 10)
                .accessibilityIdentifier(A11y.Brief.progress)
            ForEach(rest.rows) { r in
                Separator()
                HStack(spacing: Spacing.md) {
                    roomIcon(r)
                    Text(verbatim: r.title).foregroundStyle(Theme.foreground).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: r.group == .needs ? verb(r.verb)
                         : r.group == .done ? String(localized: "parece concluída")
                         : r.waitsOn.map { String(localized: "espera \($0.name)") } ?? String(localized: "parada há \(RoomRow.ago(r.since))"))
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        .layoutPriority(1)
                }
                .font(.inter(size: 13))
                .padding(.horizontal, 14).padding(.vertical, Spacing.sm).frame(minHeight: 36)
                .accessibilityIdentifier(A11y.Brief.rest(r.key))
            }
            Separator()
            if !tally.isEmpty {
                Text(String(localized: "Feito: \(tally)"))
                    .font(.inter(size: 12.5)).foregroundStyle(Theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.top, 10)
                    .accessibilityIdentifier(A11y.Brief.counts)
            }
            HStack(spacing: 14) {
                Button(String(localized: "Continuar (\(rest.rows.count))")) { model.startTriage(resume: true) }
                    .buttonStyle(.deco)
                    .accessibilityIdentifier(A11y.Brief.resume)
                Button { model.backToSummary() } label: { Text("voltar ao resumo").underline() }
                    .buttonStyle(.plain).font(.inter(size: 14)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Brief.back)
            }
            .padding(.horizontal, 14).padding(.vertical, Spacing.lg)
        }
        .accessibilityElement(children: .contain)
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

    /// The row's room (web RoomAvatar size 2xs: 20), with its icon from your rooms (/api/me), as InboxList draws it.
    private func roomIcon(_ row: InboxBrief.Row) -> some View {
        let mine = roomSwitching?.model.me?.books.first { $0.id == row.book }
        return RoomIcon(book: mine ?? Book(id: row.book, title: row.room, updatedAt: 0), size: 20)
    }

    /// "4 concluídas · 3 adiadas · 1 respondida · 3 dispensadas · 1 mantida aberta".
    private func countLine(_ c: Brief.Counts) -> String {
        [
            c.done == 1 ? String(localized: "1 concluída") : c.done > 0 ? String(localized: "\(c.done) concluídas") : "",
            c.snoozed == 1 ? String(localized: "1 adiada") : c.snoozed > 0 ? String(localized: "\(c.snoozed) adiadas") : "",
            c.replied == 1 ? String(localized: "1 respondida") : c.replied > 0 ? String(localized: "\(c.replied) respondidas") : "",
            c.dismissed == 1 ? String(localized: "1 dispensada") : c.dismissed > 0 ? String(localized: "\(c.dismissed) dispensadas") : "",
            c.kept == 1 ? String(localized: "1 mantida aberta") : c.kept > 0 ? String(localized: "\(c.kept) mantidas abertas") : "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "O que vem agora": when what you snoozed and what you dismissed come back.
    private func nextLine(_ c: Brief.Counts) -> String {
        let line = [
            c.snoozed == 1 ? String(localized: "A adiada volta amanhã às 9h, no próximo resumo.")
                : c.snoozed > 0 ? String(localized: "As adiadas voltam amanhã às 9h, no próximo resumo.") : "",
            c.dismissed == 1 ? String(localized: "A dispensada volta quando alguém precisar de você.")
                : c.dismissed > 0 ? String(localized: "As dispensadas voltam quando alguém precisar de você.") : "",
        ].filter { !$0.isEmpty }.joined(separator: " ")
        return line.isEmpty ? String(localized: "O próximo resumo chega amanhã às 9h.") : line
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

    /// Why a dismissed thread came back ("voltou: seu agent pede ok"), decocms/chat#1673 `BriefNeed.back`.
    private func backText(_ back: String) -> String {
        switch back {
        case "agent": String(localized: "seu agent pede ok")
        case "mention": String(localized: "mencionaram você")
        case "review": String(localized: "tarefa sua em revisão")
        case "task": String(localized: "tarefa atribuída a você")
        case "reminder": String(localized: "lembrete para você")
        default: String(localized: "comunicado para você")
        }
    }

    /// Why "Dispensar N paradas…" offers a row.
    private func whyText(_ why: String) -> String {
        switch why {
        case "resolved": String(localized: "quem pediu já resolveu")
        case "moved": String(localized: "a conversa seguiu sem você")
        default: String(localized: "você leu e seguiu em frente")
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
