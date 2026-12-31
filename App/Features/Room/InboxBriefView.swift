import SwiftUI

/// chat's summary of the day in the smart Inbox (web `smart-inbox/SmartBrief.svelte`, v5: decocms/chat#1674, mock v5
/// approved by Pamela in m7690, deco.chat thread 2ab5c1c0), drawn from its card's state in place of the plain card: the
/// greeting with the counts, "Triar agora" on top (optional), then every box at once, each one short ("Precisa de
/// você" 3 rows, "Parecem concluídas" and "Paradas" 2, each with its own "+N mais"). Each row is its title and "what ·
/// since"; a tap opens its thread, a long press opens its actions (Abrir a thread, Concluir, Adiar até amanhã 9h,
/// Dispensar até precisar de você; on what looks done, Não fechar). "voltou: …" marks a dismissed thread that came
/// back. "Dispensar N paradas…" opens a list to review. Every action goes to the server at once; one row's has 5 s of
/// "Desfazer" (BriefUndoBar, drawn by the room at its foot). "N dispensadas · ver" at the foot of "Precisa de você" opens
/// "Dispensadas hoje" with "Trazer de volta" (decocms/chat#1763).
/// "Triar agora" opens the triage as a focus mode over the screen, one item at a time with its summary and its thread
/// (TriageFocusView: Concluir, Adiar, Responder, Dispensar, Manter; decocms/chat#1618, #1643, #1648, chat-ux
/// inbox.triage-focus, as on the web, the desktop and Android), a continuous queue (inbox.triage-continuous). Back from
/// it, the button says "Continuar triagem" with "Feito hoje: N · N esperando"; "Tudo em dia" (Dex, the counts, what comes
/// next; one line once seen) only when nothing waits.
struct InboxBriefView: View {
    let message: Message
    let room: String
    let api: ChatAPI
    /// Opens a row's thread, at what you last read (web SmartBrief `open`).
    let open: (_ book: String, _ thread: String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var model: InboxBriefModel?
    @State private var more: Set<String> = []
    /// The home's lists (your rooms' icons).
    @Environment(\.roomSwitching) private var roomSwitching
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

    var body: some View {
        let model = model ?? InboxBriefs.model(room: room, message: message.id, brief: brief, api: api)
        VStack(alignment: .leading, spacing: 10) {
            headline(model)
            if model.end && model.endSeen {
                endLine(model)
            } else if model.end {
                endCard(model)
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
        // Without it the identifier takes the place of "Triar agora"'s and the headline's.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.root(message.id))
        .onAppear { if self.model == nil { self.model = model } }
        .onChange(of: brief) { _, brief in model.update(brief) }
        // The triage over the screen while it lasts; "Sair", the last item or "Abrir a thread" end it.
        .fullScreenCover(isPresented: Binding(get: { model.triage != nil }, set: { if !$0 { model.stopTriage() } }),
                         onDismiss: {
                             guard let row = opening else { return }
                             opening = nil
                             open(row.book, row.thread)
                         }) {
            TriageFocusView(model: model, api: api) { row in
                opening = row
                model.stopTriage()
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
                HStack(spacing: Spacing.lg) { triageButton(model); triageHint(model, queue.count) }
                VStack(alignment: .leading, spacing: Spacing.md) { triageButton(model); triageHint(model, queue.count) }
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

        let dismissed = model.dismissed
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
                if !dismissed.isEmpty && !model.showDismissed {
                    Separator()
                    dismissedOpen(model, dismissed.count)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Precisa de você"))
        } else if !dismissed.isEmpty && !model.showDismissed {
            // Nothing needs you: the line stands alone, with no box.
            dismissedOpen(model, dismissed.count)
        }

        if model.sweeping && !model.sweep.isEmpty { sweepList(model) }
        if model.showDismissed && !dismissed.isEmpty { dismissedList(model, dismissed) }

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
            HStack(spacing: Spacing.sm) { DecoIcon("list", size: 14); Text(model.doneToday > 0 ? "Continuar triagem" : "Triar agora") }
        }
        .buttonStyle(.deco).controlSize(.large)
        .accessibilityIdentifier(A11y.Brief.triage)
    }

    /// "Feito hoje: N · N esperando" once something was done today; before it, how long the triage takes.
    private func triageHint(_ model: InboxBriefModel, _ n: Int) -> some View {
        Text(model.doneToday > 0 ? TriageRules.progress(done: model.doneToday, waiting: n)
            : n == 1 ? String(localized: "1 item · uns \(Brief.triageMinutes(1)) min · opcional")
                    : String(localized: "\(n) itens · uns \(Brief.triageMinutes(n)) min · opcional"))
            .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(A11y.Brief.doneToday)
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
                            needLine(n, late: late, back: "\(String(localized: "voltou")): \(Self.backText(back))")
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
            Text(verbatim: "\(Self.verb(n.verb)) · \(String(localized: "há \(RoomRow.ago(n.since))"))")
                .foregroundStyle(late ? Theme.destructive : Theme.mutedForeground)
                .lineLimit(1)
            if let back {
                Text(verbatim: "·").foregroundStyle(Theme.mutedForeground)
                BackPill(text: back)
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
                    Text(verbatim: Self.proofText(d)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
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
            RoomIcon(book: listed(row.book, row.room), size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title).font(.inter(size: 16, weight: .semibold)).foregroundStyle(Theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(row.room) · \(row.group == .needs ? Self.verb(row.verb) : String(localized: "parece concluída"))")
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
                        RoomIcon(book: listed(s.book, s.room), size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: s.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: "\(Self.verb(s.verb)) · \(Self.whyText(s.why))")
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

    // MARK: "N dispensadas · ver" and "Dispensadas hoje" (inbox.brief-dismissed)

    private func dismissedOpen(_ model: InboxBriefModel, _ n: Int) -> some View {
        Button { model.openDismissed(true) } label: {
            HStack(spacing: Spacing.md) {
                DecoIcon("eye-off", size: 14)
                Text(n == 1 ? String(localized: "1 dispensada · ver") : String(localized: "\(n) dispensadas · ver"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, Spacing.lg).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(A11y.Brief.dismissedOpen)
    }

    /// What you dismissed privately today and is still out, each with "Trazer de volta" (`thread.undismiss` via list: its
    /// row then says "voltou: você trouxe de volta").
    private func dismissedList(_ model: InboxBriefModel, _ rows: [InboxBrief.Row]) -> some View {
        box {
            HStack(alignment: .top, spacing: Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dispensadas hoje").font(.inter(size: 14, weight: .semibold)).foregroundStyle(Theme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    Text("Saíram do Inbox só para você. Voltam sozinhas quando alguém precisar de você, ou agora, se trouxer de volta.")
                        .font(.inter(size: 12.5)).foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.openDismissed(false) } label: { DecoIcon("x", size: 16) }
                    .buttonStyle(.decoIcon).foregroundStyle(Theme.mutedForeground)
                    .accessibilityLabel(Text("Fechar"))
                    .accessibilityIdentifier(A11y.Brief.dismissedClose)
            }
            .padding(.leading, Spacing.lg).padding(.trailing, Spacing.sm).padding(.vertical, 10)
            ForEach(rows) { d in
                Separator()
                // Side by side, as the web; with large text the button goes under the title.
                let stack = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: Spacing.sm))
                    : AnyLayout(HStackLayout(spacing: 10))
                stack { dismissedRow(d); bringBack(model, d) }
                .padding(.leading, Spacing.lg).padding(.trailing, Spacing.md).padding(.vertical, Spacing.sm)
                .frame(minHeight: 48)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(A11y.Brief.dismissedRow(d.key))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Brief.dismissed)
    }

    private func dismissedRow(_ d: InboxBrief.Row) -> some View {
        let recent = Date().timeIntervalSince1970 * 1000 - d.since < 60_000
        return HStack(spacing: 10) {
            roomIcon(d)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: d.title).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(recent ? String(localized: "dispensada agora") : String(localized: "dispensada há \(RoomRow.ago(d.since))"))
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(d.title), \(d.room)"))
    }

    private func bringBack(_ model: InboxBriefModel, _ d: InboxBrief.Row) -> some View {
        Button(String(localized: "Trazer de volta")) { model.bringBack(d) }
            .buttonStyle(.deco(.outline)).controlSize(.small)
            .fixedSize()
            .disabled(model.bringing.contains(d.key))
            .accessibilityIdentifier(A11y.Brief.bringBack(d.key))
    }

    // MARK: the end

    /// "Tudo em dia" (mock v5, note 6): Dex with no background, the counts and what comes next. No confetti.
    private func endCard(_ model: InboxBriefModel) -> some View {
        let tally = countLine(model.counts)
        return box {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { dex(132); endHead(model, tally: tally) }
                VStack(alignment: .leading, spacing: Spacing.sm) { dex(116); endHead(model, tally: tally) }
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
                if !model.dismissed.isEmpty {
                    // Back to the summary, with "Dispensadas hoje" open.
                    Button {
                        model.backToSummary()
                        model.openDismissed(true)
                    } label: { Text("Ver as dispensadas").underline() }
                        .buttonStyle(.plain).font(.inter(size: 13)).foregroundStyle(Theme.mutedForeground)
                        .padding(.leading, 26)
                        .accessibilityIdentifier(A11y.Brief.dismissedLink)
                }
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

    private func endHead(_ model: InboxBriefModel, tally: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tudo em dia").font(.inter(size: 16, weight: .semibold)).foregroundStyle(Theme.foreground)
            Text(verbatim: TriageRules.doneToday(model.doneToday))
                .accessibilityIdentifier(A11y.Brief.doneToday)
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

    // MARK: parts

    /// A group's box (web `rounded-surface border bg-card text-sm`).
    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.border, lineWidth: 1))
    }

    /// A summary row's room with its icon from your rooms (/api/me), as InboxList draws it.
    private func listed(_ id: String, _ title: String) -> Book {
        roomSwitching?.model.me?.books.first { $0.id == id } ?? Book(id: id, title: title, updatedAt: 0)
    }

    /// The row's room (web RoomAvatar size 2xs: 20).
    private func roomIcon(_ row: InboxBrief.Row) -> some View {
        RoomIcon(book: listed(row.book, row.room), size: 20)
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

    /// Why a dismissed thread came back ("voltou: seu agent pede ok"), decocms/chat#1673 `BriefNeed.back`.
    static func backText(_ back: String) -> String {
        switch back {
        case "agent": String(localized: "seu agent pede ok")
        case "mention": String(localized: "mencionaram você")
        case "review": String(localized: "tarefa sua em revisão")
        case "task": String(localized: "tarefa atribuída a você")
        case "reminder": String(localized: "lembrete para você")
        case "restored": String(localized: "você trouxe de volta")
        default: String(localized: "comunicado para você")
        }
    }

    /// Why "Dispensar N paradas…" offers a row.
    static func whyText(_ why: String) -> String {
        switch why {
        case "resolved": String(localized: "quem pediu já resolveu")
        case "moved": String(localized: "a conversa seguiu sem você")
        default: String(localized: "você leu e seguiu em frente")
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
}

/// "↩ voltou: mencionaram você", on a row that came back (also in the triage, with "nova resposta").
struct BackPill: View {
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            DecoIcon("reverse-left", size: 11)
            Text(verbatim: text).lineLimit(1)
        }
        .font(.inter(size: 11)).foregroundStyle(Theme.link)
        .padding(.horizontal, Spacing.sm).frame(height: 16)
        .background(Capsule().fill(Theme.link.opacity(0.15)))
        .accessibilityElement(children: .combine)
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
