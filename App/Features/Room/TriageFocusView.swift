import SwiftUI

/// "Triar agora" as a focus mode (web smart-inbox/TriageFocus.svelte, decocms/chat#1618, #1643, #1648; chat-ux
/// inbox.triage-focus), as the web's phone sheet: a full-screen cover over the Inbox, one item at a time.
///
/// - Top: "Sair", then "Feito hoje: N · N esperando": a continuous queue has no size (decocms/chat#1763). A thread that
///   came back after you acted on it is the next item, with "voltou: nova resposta". The summary is built again each
///   minute while this is on screen (and by the model after each action).
/// - The item: the room · what to do (and its stamp once handled), the title (a tap opens the thread), "Resumo da
///   thread" (the thread doc's **Agora:** paragraph from the server; without one, the brief's own line) and its files
///   and pull requests.
/// - "Thread" with "Abrir a thread": the thread's newest messages drawn by the room's own MessageRow, read only, opened
///   at the newest and scrolling; at the top of what loaded, a quiet "Mensagens anteriores estão na thread" when the
///   thread has older ones (no divider, no button).
/// - Bottom, as the web's phone bar: Concluir, Adiar (Amanhã 9h, Segunda 9h, Escolher…), Responder, Dispensar (até
///   precisar de você) and Manter aberta (only on a "parece concluída": elsewhere it shows, off). Responder opens the
///   room's own composer bound to the item's thread (InboxBriefModel.Reply), with 2–3 short answers over it; the reply
///   shows dimmed with "enviando…" until the room's copy lands, then "respondida" and on to the next item.
/// - Swiping the item sideways moves to the next or the previous one; it follows the finger.
/// - Every action goes to the server at once; while it is on its way the item's buttons wait, and its stamp shows once the
///   server took it, with 5 s of "Desfazer" over the buttons (BriefUndoBar). Going back to a handled item shows its stamp and offers what
///   the routes can still do (TriageRules.allows); a refused action leaves the item as it was, with "Não deu para
///   salvar." on it.
///
/// It draws and listens; InboxBriefModel keeps the state and talks to the server.
struct TriageFocusView: View {
    let model: InboxBriefModel
    let api: ChatAPI
    /// "Abrir a thread" (the header's button or the title): the triage closes and the row's thread opens.
    let open: (InboxBrief.Row) -> Void

    /// The finger's sideways offset while it swipes the item (0: in place).
    @State private var dx: CGFloat = 0
    /// "Adiar · Escolher…": the day picker (9h of the day picked).
    @State private var picking = false
    @State private var day = Date()
    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.roomSwitching) private var roomSwitching
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let items = model.items
        let at = model.triage?.at ?? 0
        VStack(spacing: 0) {
            header
            if let item = model.current {
                page(item)
                    .id(item.id)
                    .offset(x: dx)
                    .rotationEffect(.degrees(TriageRules.swipeTilt(Double(dx))))
                    .opacity(TriageRules.swipeOpacity(Double(dx)))
                    .triageSwipe(dx: $dx) { end in swiped(end, at: at, count: items.count) }
                    .transition(.opacity)
                    // Over the item's foot, above the buttons; the item does not move.
                    .overlay(alignment: .bottom) {
                        if let undo = model.undo {
                            BriefUndoBar(model: model, undo: undo).padding(.bottom, Spacing.lg)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(reduceMotion ? nil : .snappy, value: model.undo?.id)
            } else {
                Spacer(minLength: 0)
            }
            if let item = model.current {
                Separator()
                if let reply = model.reply, reply.key == item.id { replyBar(item.row, reply.room) } else { keys(item) }
            }
        }
        .background(Theme.card.ignoresSafeArea())
        // A new item starts clean.
        .onChange(of: model.current?.id) { _, _ in fieldFocused = false }
        .sheet(isPresented: $picking) { dayPicker }
        // Only while the app is on screen.
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(TriageRules.refreshEvery))
                if !Task.isCancelled { model.refresh() }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Triage.root)
    }

    // MARK: top: Sair, "Feito hoje: N · N esperando"

    private var header: some View {
        // Side by side with "Sair", never over it: with a long count the text shrinks before it is cut.
        HStack(spacing: Spacing.sm) {
            exit
            progress.frame(maxWidth: .infinity)
            // "Sair"'s own width on the other side, so the count sits in the middle.
            exit.hidden().accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.md).padding(.top, Spacing.sm).padding(.bottom, Spacing.xs)
    }

    private var exit: some View {
        Button("Sair") { model.stopTriage() }
            .buttonStyle(.deco(.ghost)).controlSize(.small).foregroundStyle(Theme.mutedForeground)
            .fixedSize()
            .accessibilityIdentifier(A11y.Triage.exit)
    }

    /// What you did today and what still waits, the item on screen included. VoiceOver takes the swipe for itself, so this
    /// (as the title) has its moves, and "Desfazer", as actions.
    private var progress: some View {
        (Text(verbatim: TriageRules.doneToday(model.doneToday)).foregroundStyle(Theme.foreground)
            + Text(verbatim: " · " + TriageRules.waiting(model.queue.count)).foregroundStyle(Theme.mutedForeground))
            .font(.inter(size: 13)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(minHeight: 32)
            .accessibilityValue(Text(verbatim: model.current?.row.title ?? ""))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityActions { moves }
            .accessibilityIdentifier(A11y.Triage.position)
    }

    @ViewBuilder private var moves: some View {
        if model.canGoOn { Button("Próximo item") { model.step(1) } }
        if model.canGoBack { Button("Item anterior") { model.step(-1) } }
        if model.undo?.phase == .ready { Button("Desfazer") { model.runUndo() } }
    }

    // MARK: the item: its card over its thread

    private func page(_ item: InboxBriefModel.Item) -> some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            card(item)
            thread(item.row)
        }
        .padding(.horizontal, Spacing.xl).padding(.top, Spacing.sm).padding(.bottom, Spacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Triage.item(item.id))
    }

    private func card(_ item: InboxBriefModel.Item) -> some View {
        let row = item.row
        // Its icon from your rooms (/api/me), as the summary's rows draw it.
        let book = roomSwitching?.model.me?.books.first { $0.id == row.book } ?? Book(id: row.book, title: row.room, updatedAt: 0)
        return VStack(alignment: .leading, spacing: Spacing.md) {
            HStack(spacing: Spacing.sm) {
                RoomIcon(book: book, size: 20)
                Text(verbatim: "\(row.room) · \(place(row))").lineLimit(1)
                if let stamp = item.stamp { stampBadge(stamp) }
                Spacer(minLength: 0)
            }
            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            // It came back with a new answer after you acted on it, or a dismissed thread came back and says why (web
            // data-triage-back).
            if item.stamp == nil {
                if item.answered {
                    BackPill(text: "\(String(localized: "voltou")): \(String(localized: "nova resposta"))")
                        .accessibilityIdentifier(A11y.Triage.answered)
                } else if let back = row.back {
                    BackPill(text: "\(String(localized: "voltou")): \(InboxBriefView.backText(back))")
                        .accessibilityIdentifier(A11y.Triage.back)
                }
            }
            Button { open(row) } label: {
                Text(verbatim: row.title).font(.inter(size: 20, weight: .semibold)).foregroundStyle(Theme.foreground)
                    .multilineTextAlignment(.leading).lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Abrir a thread"))
            .accessibilityActions { moves }
            .accessibilityIdentifier(A11y.Triage.title)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                label("Resumo da thread")
                Text(verbatim: summary(row)).font(.inter(size: 15)).foregroundStyle(Theme.foreground)
                    .lineSpacing(3).lineLimit(6)
                    .accessibilityIdentifier(A11y.Triage.summary)
            }
            files(row)
            if model.unsaved.contains(row.key) {
                HStack(spacing: Spacing.xs) {
                    DecoIcon("alert-circle", size: 14)
                    Text("Não deu para salvar.")
                }
                .font(.inter(.caption)).foregroundStyle(Theme.destructive)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(A11y.Triage.unsaved)
            }
        }
    }

    private func stampBadge(_ stamp: TriageStamp) -> some View {
        let icon = switch stamp {
        case .done: "check"
        case .snoozed: "clock"
        case .kept: "x"
        case .replied: "corner-down-right"
        case .dismissed: "bell-off-01"
        }
        let text = switch stamp {
        case .done: String(localized: "concluída")
        case .snoozed: String(localized: "adiada")
        case .kept: String(localized: "mantida aberta")
        case .replied: String(localized: "respondida")
        case .dismissed: String(localized: "dispensada até precisar de você")
        }
        return HStack(spacing: Spacing.xs) {
            DecoIcon(icon, size: 12)
            Text(verbatim: text)
        }
        .font(.inter(size: 11, weight: .medium)).foregroundStyle(Theme.foreground)
        .padding(.horizontal, Spacing.sm).frame(height: 18)
        .background(Capsule().fill(Theme.muted))
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Triage.stamp)
    }

    /// The pull requests and files the server found for the row (web `data-triage-files`): images first, then the
    /// pull requests, then the other files, in one sideways row. A file opens the thread; a pull request opens GitHub.
    @ViewBuilder private func files(_ row: InboxBrief.Row) -> some View {
        if let peek = model.peeks[row.key], !peek.prs.isEmpty || !peek.files.isEmpty {
            let images = peek.files.filter { $0.type.hasPrefix("image/") }
            let others = peek.files.filter { !$0.type.hasPrefix("image/") }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                label("Arquivos")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(images, id: \.id) { f in
                            FileChip(file: Message.File(id: f.id, name: f.name, type: f.type), room: row.book) { open(row) }
                        }
                        ForEach(peek.prs, id: \.url) { pr in
                            Button { if let url = URL(string: pr.url) { openURL(url) } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: Spacing.xs) {
                                        DecoIcon("git-branch-01", size: 12)
                                        Text(verbatim: "\(pr.repo)#\(pr.n)")
                                    }
                                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                    Text("Pull request").font(.inter(size: 14, weight: .medium)).foregroundStyle(Theme.foreground)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.card))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(others, id: \.id) { f in
                            FileChip(file: Message.File(id: f.id, name: f.name, type: f.type), room: row.book) { open(row) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Triage.files)
        }
    }

    // MARK: the thread, as the room draws it

    private func thread(_ row: InboxBrief.Row) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                label("Thread")
                Spacer(minLength: 0)
                Button { open(row) } label: {
                    HStack(spacing: Spacing.xs) {
                        Text("Abrir a thread")
                        DecoIcon("link-external-01", size: 12)
                    }
                }
                .buttonStyle(.deco(.ghost)).controlSize(.mini).foregroundStyle(Theme.mutedForeground)
                .accessibilityIdentifier(A11y.Triage.open)
            }
            Group {
                if let preview = model.previews[row.key] {
                    // Opens at the newest message, like the room; scroll up for the rest of what loaded.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if preview.more {
                                HStack(spacing: 6) {
                                    DecoIcon("info-circle", size: 12)
                                    Text("Mensagens anteriores estão na thread")
                                }
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, Spacing.lg).padding(.top, Spacing.md).padding(.bottom, Spacing.xs)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier(A11y.Triage.older)
                            }
                            rows(preview.room)
                        }
                    }
                    .defaultScrollAnchor(.bottom)
                } else if model.missing.contains(row.key) {
                    lastLine(row)
                } else {
                    Spinner().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.wallpaper)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Triage.thread)
        }
    }

    /// The thread's messages with the room's own rows (MessageRow, SystemLineRow, the day pill), grouped and folded as
    /// RoomView does. Read only: nothing in them takes a touch (no reply swipe, no menu); "Abrir a thread" acts.
    private func rows(_ room: RoomModel) -> some View {
        let messages = room.messages
        let system = SystemLines.fold(messages, standalone: SystemLines.standalone(
            in: messages, started: Set(room.epics.compactMap(\.fromMsg))))
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                let previous = index > 0 ? messages[index - 1] : nil
                if !system.folded(message.id) {
                    if previous.map({ !Calendar.current.isDate($0.date, inSameDayAs: message.date) }) ?? true {
                        DaySeparator(date: message.date)
                    }
                    if let run = system.runs[message.id] {
                        SystemLineRow(lines: run, model: room)
                    } else {
                        MessageRow(model: room, api: api, message: message, grouped: MessageRow.joins(message, after: previous),
                                   onReply: {}, onQuote: { _ in }, onPerson: { _ in })
                    }
                }
            }
        }
        .padding(.bottom, Spacing.sm)
        .allowsHitTesting(false)
    }

    /// The thread did not come: the last line the brief knows (who, when, what), else a pointer to the thread.
    private func lastLine(_ row: InboxBrief.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let line = Self.known(row) {
                HStack(spacing: Spacing.sm) {
                    Text(verbatim: line.who).fontWeight(.medium).foregroundStyle(Theme.foreground)
                    Text(verbatim: RoomRow.ago(row.since)).foregroundStyle(Theme.mutedForeground)
                }
                .font(.inter(.caption))
                Text(verbatim: line.text).font(.inter(size: 14)).foregroundStyle(Theme.foreground)
            } else {
                Text("Abra a thread para ver as mensagens.").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.lg)
    }

    /// The thread's last line the brief knows (web TriageFocus `last`): who wrote it and what.
    private static func known(_ row: InboxBrief.Row) -> (who: String, text: String)? {
        switch row.group {
        case .needs:
            guard let line = row.line else { return nil }
            return (row.asker ?? row.room, line)
        case .done:
            guard let quote = row.quote else { return nil }
            return (row.room, quote)
        case .stuck:
            guard let line = row.line else { return nil }
            return (String(localized: "Você"), line)
        }
    }

    // MARK: bottom: the keys as buttons (the web's phone bar)

    private func keys(_ item: InboxBriefModel.Item) -> some View {
        let snooze = model.allows(.snooze)
        let looksDone = item.row.group == .done
        return HStack(spacing: 0) {
            key("Concluir", icon: "check", disabled: !model.allows(.conclude), id: A11y.Triage.conclude) { model.act(.conclude) }
            Menu {
                Button("Amanhã 9h") { model.act(.snooze, until: TriageRules.tomorrowAt9()) }
                    .accessibilityIdentifier(A11y.Triage.snoozeOption(1))
                Button("Segunda 9h") { model.act(.snooze, until: TriageRules.nextMondayAt9()) }
                    .accessibilityIdentifier(A11y.Triage.snoozeOption(2))
                Button("Escolher…") {
                    day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                    picking = true
                }
                .accessibilityIdentifier(A11y.Triage.snoozeOption(3))
            } label: {
                keyLabel("Adiar", icon: "clock", disabled: !snooze)
            }
            .disabled(!snooze)
            .accessibilityIdentifier(A11y.Triage.snooze)
            key("Responder", icon: "corner-down-right", disabled: !model.allows(.reply), id: A11y.Triage.reply) {
                model.act(.reply)
                fieldFocused = true
            }
            key("Dispensar", icon: "bell-off-01", disabled: !model.allows(.dismiss), id: A11y.Triage.dismiss) { model.act(.dismiss) }
            // Manter is for what looks done: elsewhere it shows, off, with why (web keepHint).
            key("Manter", icon: "x", disabled: !model.allows(.keep), id: A11y.Triage.keep) { model.act(.keep) }
                .accessibilityHint(looksDone ? Text(verbatim: "") : Text("Manter só vale para o que parece concluída"))
        }
        .padding(.horizontal, Spacing.xs).padding(.vertical, Spacing.xs)
    }

    private func key(_ title: LocalizedStringKey, icon: String, disabled: Bool, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) { keyLabel(title, icon: icon, disabled: disabled) }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityIdentifier(id)
    }

    private func keyLabel(_ title: LocalizedStringKey, icon: String, disabled: Bool) -> some View {
        VStack(spacing: 2) {
            DecoIcon(icon, size: 20)
            Text(title).font(.inter(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(Theme.foreground)
        .opacity(disabled ? 0.4 : 1)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: Responder: the room's composer bound to the item's thread (decocms/chat#1677)

    /// The short answers and the room's field (its @ list over it); your reply at once, dimmed with "enviando…"; the
    /// room's copy in its place with "respondida"; a refusal as "Não enviada" with Tentar de novo and Apagar.
    @ViewBuilder private func replyBar(_ row: InboxBrief.Row, _ room: RoomModel) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let landed = model.replyLanded {
                replyLine(landed.text, dim: false)
                replied
            } else if let out = model.replyOutgoing {
                replyLine(out.text, dim: true)
                if out.failed {
                    HStack(spacing: Spacing.md) {
                        Text("Não enviada").foregroundStyle(Theme.destructive)
                        Button("Tentar de novo") { Task { await model.retryReply() } }
                            .buttonStyle(.deco(.ghost)).controlSize(.mini)
                            .accessibilityIdentifier(A11y.Triage.replyRetry)
                        Button("Apagar") { model.discardReply() }
                            .buttonStyle(.deco(.ghost)).controlSize(.mini)
                            .accessibilityIdentifier(A11y.Triage.replyDiscard)
                    }
                    .font(.inter(size: 12))
                } else {
                    Text("enviando…").font(.inter(size: 12)).foregroundStyle(Theme.mutedForeground)
                        .accessibilityIdentifier(A11y.Triage.replySending)
                }
            } else if model.reply?.landed == true {
                replied
            } else {
                let remind = row.waitsOn.map { String(localized: "\(Brief.remindTag($0)) consegue dar uma olhada aqui?") }
                let suggestions = TriageRules.suggestions(done: row.group == .done, stuck: row.group == .stuck, remind: remind)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(suggestions.enumerated()), id: \.offset) { i, s in
                            Button(s) {
                                room.draft = s
                                fieldFocused = true
                            }
                            .buttonStyle(.deco(.outline)).controlSize(.mini)
                            .accessibilityIdentifier(A11y.Triage.suggestion(i))
                        }
                    }
                }
                MentionSuggestions(model: room)
                let empty = room.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(alignment: .bottom, spacing: Spacing.sm) {
                    Button {
                        fieldFocused = false
                        model.closeReply()
                    } label: { DecoIcon("x", size: 18) }
                        .buttonStyle(.decoIcon).foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel(Text("Cancelar"))
                        .accessibilityIdentifier(A11y.Triage.replyCancel)
                    TextField(String(localized: "Responder na thread…"), text: Binding(get: { room.draft }, set: { room.draft = $0 }),
                              axis: .vertical)
                        .lineLimit(1 ... 5)
                        .font(.inter(size: 16))
                        .focused($fieldFocused)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.muted))
                        .accessibilityIdentifier(A11y.Triage.replyField)
                    Button { Task { await model.sendReply() } } label: {
                        DecoIcon("arrow-up", size: 16).foregroundStyle(Theme.primaryForeground)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.primary))
                            .opacity(empty ? 0.4 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(empty)
                    .accessibilityLabel(Text("Enviar"))
                    .accessibilityIdentifier(A11y.Triage.replySend)
                }
            }
        }
        .padding(.horizontal, Spacing.md).padding(.vertical, Spacing.sm)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Triage.replyArea)
    }

    private var replied: some View {
        Label { Text("respondida") } icon: { DecoIcon("corner-down-right", size: 12) }
            .font(.inter(size: 12, weight: .medium)).foregroundStyle(Theme.success)
            .accessibilityIdentifier(A11y.Triage.replyStamp)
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

    // MARK: Adiar · Escolher…: a day, at 9h

    private var dayPicker: some View {
        let tomorrow = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        return NavigationStack {
            VStack(spacing: 0) {
                DatePicker("Dia", selection: $day, in: tomorrow..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal, Spacing.lg)
                    .accessibilityIdentifier(A11y.Triage.snoozeDay)
                Spacer(minLength: 0)
            }
            .navigationTitle(Text("Adiar até"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { picking = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Adiar") {
                        picking = false
                        model.act(.snooze, until: TriageRules.at9(day))
                    }
                    .accessibilityIdentifier(A11y.Triage.snoozeConfirm)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: parts

    /// On from a swipe: far enough sideways moves (left: the next item, right: the previous one); the item comes back
    /// to its place either way.
    private func swiped(_ end: CGFloat, at: Int, count: Int) {
        if let to = TriageRules.swipeTarget(dx: Double(end), at: at, count: count) { model.go(to) }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { dx = 0 }
    }

    /// A section's label (web `text-[11px] font-medium tracking-[0.02em] uppercase`).
    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.inter(size: 11, weight: .medium)).tracking(0.2).textCase(.uppercase)
            .foregroundStyle(Theme.mutedForeground)
    }

    /// What the item asks of you (web TriageFocus `place`).
    private func place(_ row: InboxBrief.Row) -> String {
        switch row.group {
        case .needs: InboxBriefView.verb(row.verb)
        case .done: String(localized: "parece concluída")
        case .stuck: String(localized: "parada há \(RoomRow.ago(row.since))")
        }
    }

    /// "Resumo da thread" (web TriageFocus `summary`): the **Agora:** paragraph from the server; without one, the
    /// brief's own line.
    private func summary(_ row: InboxBrief.Row) -> String {
        if let agora = model.peeks[row.key]?.summary, !agora.isEmpty {
            return String.strippingMarkdownForPreview(agora)
        }
        switch row.group {
        case .needs:
            guard let line = row.line else { return row.title }
            return (row.asker.map { "\($0): " } ?? "") + line
        case .done:
            return InboxBriefView.proofText(row)
        case .stuck:
            let line = [row.waitsOn.map { String(localized: "espera \($0.name)") },
                        row.line.map { "\(String(localized: "você")): \($0)" }].compactMap { $0 }.joined(separator: " · ")
            return line.isEmpty ? row.title : line
        }
    }
}

extension View {
    /// The triage's item follows the finger sideways (web swipeStyle.ts); `ended` gets how far it went (0: it was not a
    /// sideways move). Only a mostly sideways drag starts it, so a vertical drag stays the thread's scroll: on iOS 18+ a
    /// pan that begins only then (as MessageRow's swipe to reply), before it a drag that ignores the others.
    @ViewBuilder func triageSwipe(dx: Binding<CGFloat>, ended: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18, *) {
            gesture(TriageSwipe(dx: dx, ended: ended))
        } else {
            simultaneousGesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .global)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        dx.wrappedValue = value.translation.width
                    }
                    .onEnded { value in
                        let sideways = abs(value.translation.width) > abs(value.translation.height) * 1.5
                        ended(sideways ? value.translation.width : 0)
                    }
            )
        }
    }
}

/// A pan that only begins mostly sideways, either way, so a vertical drag stays the scroll view's (MessageRow's
/// SideSwipe, both directions).
@available(iOS 18, *)
private struct TriageSwipe: UIGestureRecognizerRepresentable {
    @Binding var dx: CGFloat
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter _: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context _: Context) {
        let x = pan.translation(in: pan.view?.window).x
        switch pan.state {
        case .changed: dx = x
        case .ended: ended(x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let offset = pan.translation(in: pan.view?.window)
            return abs(offset.x) > abs(offset.y) * 1.5
        }
    }
}
