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
    /// web room-scope addPrompt + forward withDraft: the ask goes after the typed text, never in place of it, and not
    /// twice.
    static func adding(_ ask: String, to draft: String) -> String {
        if draft.contains(ask) { return draft }
        let before = draft.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        return before.isEmpty ? ask : before + "\n\n" + ask
    }

    let icon: String
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let ask: String
    let model: RoomModel
    let openThread: (String, Int?) -> Void

    var body: some View {
        VStack(spacing: 10) {
            DecoIcon(icon, size: 24).foregroundStyle(Theme.mutedForeground)
            Text(title).font(.headline)
            Text(description).font(.subheadline).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.center)
            Button {
                model.draft = Self.adding(ask, to: model.draft)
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
                PaneEmptyAsk(icon: "flag-01", title: "Nenhuma decisão ainda",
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

    /// A decision with its message is a button to it (web data-decision-jump); without one, the same row, no button.
    @ViewBuilder private func row(_ decision: Decision) -> some View {
        Group {
            if let msg = decision.msg {
                // The message's thread, else the open one (web navigateMessage: message?.thread ?? thread).
                Button { openThread(model.message(msg)?.thread ?? model.thread, msg) } label: { entry(decision) }
                    .buttonStyle(.plain)
            } else {
                entry(decision)
            }
        }
        .swipeActions { Button("Apagar registro", role: .destructive) { deleting = decision } }
        .contextMenu {
            Button("Apagar registro", role: .destructive) { deleting = decision }
                .accessibilityIdentifier(A11y.Pane.deleteDecision)
        }
        .accessibilityIdentifier(A11y.Pane.decision(decision.id))
    }

    /// The kind's mark (web kindLook: flag-01 decidido, check aprovado), the text and its line.
    private func entry(_ decision: Decision) -> some View {
        let approval = decision.kind == "approval"
        return HStack(alignment: .top, spacing: 10) {
            DecoIcon(approval ? "check" : "flag-01", size: 13)
                .foregroundStyle(approval ? Theme.success : Theme.special)
                .frame(width: 24, height: 24)
                .background(Circle().stroke(Theme.border))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(decision.text).foregroundStyle(Theme.foreground)
                Text(DecisionDays.line(decision, name: model.displayName))
                    .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
    }
}
