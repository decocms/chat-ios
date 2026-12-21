import Foundation

/// What DecisionDays reads of a decision (Decision conforms in ChatModels.swift); the unit test brings its own.
protocol DecisionRow {
    var id: Int { get }
    var who: String { get }
    var ts: Double { get }
    var via: String? { get }
    var kind: String? { get }
    var email: String? { get }
}

/// Decisões as the web's DecisionsPanel.svelte (decisions/model.ts) and the desktop's (chat-desktop #245): newest first,
/// grouped by local day ("Hoje", "Ontem", "ter., 8 de dez."), each with its kind, whose it is, "via agent" and the time.
/// Compiled into DecoUITests too (UITests/DecisionDaysTests.swift).
enum DecisionDays {
    struct Day<Item: DecisionRow> {
        enum When: Equatable { case today, yesterday, date }
        /// Midnight of that day, local time (ms).
        let start: Double
        let when: When
        var items: [Item]
        var key: String { String(Int(start)) }
    }

    static func group<Item: DecisionRow>(_ decisions: [Item], now: Date = Date(), calendar: Calendar = .current) -> [Day<Item>] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var days: [Day<Item>] = []
        for decision in decisions.sorted(by: { $0.ts == $1.ts ? $0.id > $1.id : $0.ts > $1.ts }) {
            let start = calendar.startOfDay(for: Date(timeIntervalSince1970: decision.ts / 1000))
            if let last = days.last, last.start == start.timeIntervalSince1970 * 1000 {
                days[days.count - 1].items.append(decision)
                continue
            }
            let when: Day<Item>.When = start == today ? .today : start == yesterday ? .yesterday : .date
            days.append(Day(start: start.timeIntervalSince1970 * 1000, when: when, items: [decision]))
        }
        return days
    }

    /// "Hoje", "Ontem", or the date: weekday, day, month; with the year when it isn't this year.
    static func label<Item>(_ day: Day<Item>, now: Date = Date(), calendar: Calendar = .current) -> String {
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
    static func line(_ decision: some DecisionRow, name: (String) -> String) -> String {
        let kind = decision.kind == "approval" ? String(localized: "aprovado") : String(localized: "decidido")
        var who = decision.email.map(name) ?? decision.who
        if decision.email != nil, decision.via != nil { who += " · " + String(localized: "via agent") }
        let time = Date(timeIntervalSince1970: decision.ts / 1000).formatted(date: .omitted, time: .shortened)
        return [kind, who, time].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Peça pro seu Claude" (web room-scope addPrompt + forward withDraft): the ask goes after the typed text, never in
    /// place of it, and not twice.
    static func adding(_ ask: String, to draft: String) -> String {
        if draft.contains(ask) { return draft }
        let before = draft.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        return before.isEmpty ? ask : before + "\n\n" + ask
    }
}
