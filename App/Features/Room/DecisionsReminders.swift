import SwiftUI

/// Decisões as the web's DecisionsPanel.svelte (decisions/model.ts) and the desktop's (chat-desktop #245): newest first,
/// grouped by local day ("Hoje", "Ontem", "ter., 8 de dez."), each with its kind, whose it is, "via agent" and the time.
enum DecisionDays {
    struct Day: Equatable {
        enum When: Equatable { case today, yesterday, date }
        /// Midnight of that day, local time (ms).
        let start: Double
        let when: When
        var items: [Decision]
        var key: String { String(Int(start)) }
    }

    static func group(_ decisions: [Decision], now: Date = Date(), calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var days: [Day] = []
        for decision in decisions.sorted(by: { $0.ts == $1.ts ? $0.id > $1.id : $0.ts > $1.ts }) {
            let start = calendar.startOfDay(for: Date(timeIntervalSince1970: decision.ts / 1000))
            if let last = days.last, last.start == start.timeIntervalSince1970 * 1000 {
                days[days.count - 1].items.append(decision)
                continue
            }
            let when: Day.When = start == today ? .today : start == yesterday ? .yesterday : .date
            days.append(Day(start: start.timeIntervalSince1970 * 1000, when: when, items: [decision]))
        }
        return days
    }

    /// "Hoje", "Ontem", or the date: weekday, day, month; with the year when it isn't this year.
    static func label(_ day: Day, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch day.when {
        case .today: return String(localized: "Hoje")
        case .yesterday: return String(localized: "Ontem")
        case .date:
            let date = Date(timeIntervalSince1970: day.start / 1000)
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return sameYear ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                : date.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    /// The line under the text: "decidido · Gui · via agent · 14:05".
    static func line(_ decision: Decision, name: (String) -> String) -> String {
        let kind = decision.kind == "approval" ? String(localized: "aprovado") : String(localized: "decidido")
        var who = decision.email.map(name) ?? decision.who
        if decision.email != nil, decision.via != nil { who += " · " + String(localized: "via agent") }
        let time = Date(timeIntervalSince1970: decision.ts / 1000).formatted(date: .omitted, time: .shortened)
        return [kind, who, time].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The empty state of Decisões and Lembretes (web PaneEmpty): what the pane is for, and "Peça pro seu Claude", which
/// puts the ask in the composer and sends nothing.
struct PaneEmptyAsk: View {
    let icon: String
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let ask: String
    let model: RoomModel
    let openThread: (String, Int?) -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.mutedForeground)
            Text(title).font(.headline)
            Text(description).font(.subheadline).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
            Button {
                model.draft = ask
                openThread(model.thread, nil)
            } label: {
                Label("Peça pro seu Claude", systemImage: "sparkles")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(A11y.Pane.askClaude)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// Decisões (decisions.*): by day, a tap goes to the message it was decided in; Apagar registro asks first.
struct DecisionsPane: View {
    let model: RoomModel
    var openThread: (String, Int?) -> Void = { _, _ in }
    @State private var deleting: Decision?

    var body: some View {
        List {
            if model.decisions.isEmpty {
                PaneEmptyAsk(icon: "flag", title: "Nenhuma decisão ainda",
                             description: "O que a sala decide e cada aprovação, com quem decidiu e quando, pra ninguém precisar caçar no chat.",
                             ask: String(localized: "Lê a conversa desta sala e registra as decisões que a gente já tomou."),
                             model: model, openThread: openThread)
                    .listRowSeparator(.hidden)
            }
            ForEach(DecisionDays.group(model.decisions), id: \.key) { day in
                Section {
                    ForEach(day.items) { decision in row(decision) }
                } header: {
                    Text(DecisionDays.label(day)).accessibilityIdentifier(A11y.Pane.decisionDay(day.key))
                }
            }
        }
        .confirmationDialog("Apagar esse registro?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { decision in
            Button("Apagar registro", role: .destructive) { Task { await model.deleteDecision(decision) } }
                .accessibilityIdentifier(A11y.Pane.confirmDeleteDecision)
            Button("Cancelar", role: .cancel) {}
        } message: { decision in
            Text(decision.text)
        }
    }

    private func row(_ decision: Decision) -> some View {
        let approval = decision.kind == "approval"
        return Button {
            guard let msg = decision.msg else { return }
            openThread(model.message(msg)?.thread ?? RoomModel.main, msg)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: approval ? "checkmark" : "flag")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(approval ? Theme.success : Theme.special)
                    .frame(width: 24, height: 24)
                    .background(Circle().stroke(Theme.border))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(decision.text).foregroundStyle(Theme.foreground)
                    Text(DecisionDays.line(decision, name: model.displayName))
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .buttonStyle(.plain)
        .swipeActions { Button("Apagar registro", role: .destructive) { deleting = decision } }
        .contextMenu {
            Button("Apagar registro", role: .destructive) { deleting = decision }
                .accessibilityIdentifier(A11y.Pane.deleteDecision)
        }
        .accessibilityIdentifier(A11y.Pane.decision(decision.id))
    }
}

/// Lembretes (reminders.*) as the web's RemindersPanel.svelte: name, whose, next run and error; Ligado (locked while
/// the reminder has an error); Editar (same `reminders/<nome>.md`, the name fixed); Apagar lembrete asks first;
/// Novo lembrete.
struct RemindersPane: View {
    let model: RoomModel
    let api: ChatAPI
    var openThread: (String, Int?) -> Void = { _, _ in }
    @State private var form: Form?
    @State private var error: String?
    @State private var deleting: Reminder?

    /// The open form: a new reminder, or one being edited (its name can't change: it is the file).
    struct Form: Identifiable {
        var name: String
        var text: String
        let fixed: Bool
        var id: String { fixed ? "edit-\(name)" : "new" }
    }

    var body: some View {
        List {
            if model.reminders.isEmpty {
                PaneEmptyAsk(icon: "alarm", title: "Nenhum lembrete ainda",
                             description: "Algo que roda num horário. Na hora, o chat posta o texto na sala e seu Claude faz.",
                             ask: String(localized: "Todo dia útil às 8h, posta um resumo do que mudou nesta sala."),
                             model: model, openThread: openThread)
                    .listRowSeparator(.hidden)
            }
            ForEach(model.reminders) { reminder in row(reminder) }
        }
        .toolbar {
            Button { form = Form(name: "", text: "", fixed: false) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Novo lembrete")
                .accessibilityIdentifier(A11y.Pane.newReminder)
        }
        .confirmationDialog("Apagar este lembrete?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { reminder in
            Button("Apagar lembrete", role: .destructive) { Task { await model.deleteReminder(reminder) } }
                .accessibilityIdentifier(A11y.Pane.confirmDeleteReminder)
            Button("Cancelar", role: .cancel) {}
        } message: { reminder in
            Text(reminder.name.map { "\($0).md" } ?? reminder.text)
        }
        .sheet(item: $form) { _ in editor }
    }

    private func row(_ reminder: Reminder) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { reminder.enabled }, set: { on in Task { await model.setReminder(reminder, on: on) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminder.name ?? reminder.text).lineLimit(2)
                    Text("de \(model.displayName(reminder.owner))\(reminder.every.map { " · \($0)" } ?? "")")
                        .font(.caption).foregroundStyle(Theme.mutedForeground)
                    if let next = reminder.next_at, reminder.enabled, reminder.error == nil {
                        Text("próximo \(Date(timeIntervalSince1970: next / 1000), format: .relative(presentation: .named))")
                            .font(.caption).foregroundStyle(Theme.mutedForeground)
                    }
                }
            }
            // A reminder the server couldn't read can't be switched on (web: disabled={!!reminder.error}).
            .disabled(reminder.error != nil)
            .accessibilityIdentifier(A11y.Pane.reminderOn(reminder.id))
            if let error = reminder.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Theme.destructive)
                    .accessibilityIdentifier(A11y.Pane.reminderError(reminder.id))
            }
        }
        .swipeActions {
            Button("Apagar lembrete", role: .destructive) { deleting = reminder }
            if let name = reminder.name {
                Button("Editar") { form = Form(name: name, text: reminder.text, fixed: true) }.tint(Theme.link)
            }
        }
        .contextMenu {
            if let name = reminder.name {
                Button { form = Form(name: name, text: reminder.text, fixed: true) } label: { Label("Editar", systemImage: "pencil") }
                    .accessibilityIdentifier(A11y.Pane.reminderEdit(reminder.id))
            }
            Button(role: .destructive) { deleting = reminder } label: { Label("Apagar lembrete", systemImage: "trash") }
                .accessibilityIdentifier(A11y.Pane.reminderDelete(reminder.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.reminder(reminder.id))
    }

    private var editor: some View {
        NavigationStack {
            SwiftUI.Form {
                TextField("Nome", text: Binding(get: { form?.name ?? "" }, set: { form?.name = $0 }))
                    .disabled(form?.fixed ?? false)
                    .foregroundStyle((form?.fixed ?? false) ? Theme.mutedForeground : Theme.foreground)
                    .accessibilityIdentifier(A11y.Pane.reminderName)
                Section {
                    TextField("Ex.: todo dia útil às 9h, pergunte o status do app",
                              text: Binding(get: { form?.text ?? "" }, set: { form?.text = $0 }), axis: .vertical)
                        .lineLimit(3 ... 8).accessibilityIdentifier(A11y.Pane.reminderText)
                } footer: { Text("Diga quando e o quê; o deco.chat entende o horário.") }
                if let error { Text(error).foregroundStyle(Theme.destructive) }
            }
            .navigationTitle((form?.fixed ?? false) ? "Editar lembrete" : "Novo lembrete").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { form = nil; error = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        guard let current = form else { return }
                        Task {
                            error = await model.saveReminder(name: current.name, text: current.text, api: api)
                            if error == nil { form = nil }
                        }
                    }
                    .accessibilityIdentifier(A11y.Pane.saveReminder)
                }
            }
        }
    }
}
