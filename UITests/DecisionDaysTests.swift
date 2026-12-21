import XCTest

/// Decisões' day groups and line (App/Core/DecisionDays.swift, compiled into this target too): web decisions/model.ts
/// (decisionDays) and DecisionsPanel.svelte's line; the empty panes' ask, web room-scope addPrompt.
final class DecisionDaysTests: XCTestCase {
    private struct Row: DecisionRow {
        let id: Int
        var who = "x"
        let ts: Double
        var via: String? = nil
        var kind: String? = nil
        var email: String? = nil
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return c
    }

    private func ms(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Double {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!.timeIntervalSince1970 * 1000
    }

    func testGroupsNewestFirstByLocalDay() {
        let now = Date(timeIntervalSince1970: ms(2026, 12, 17, 15) / 1000)
        let list = [Row(id: 1, ts: ms(2026, 12, 8, 10)), Row(id: 2, ts: ms(2026, 12, 17, 9)), Row(id: 3, ts: ms(2026, 12, 16, 23)),
                    Row(id: 4, ts: ms(2026, 12, 17, 14)), Row(id: 5, ts: ms(2025, 3, 1, 10))]
        let days = DecisionDays.group(list, now: now, calendar: calendar)
        XCTAssertEqual(days.map(\.when), [.today, .yesterday, .date, .date])
        XCTAssertEqual(days.map { $0.items.map(\.id) }, [[4, 2], [3], [1], [5]])
        XCTAssertTrue(DecisionDays.label(days[3], now: now, calendar: calendar).contains("2025"), "an older year has no year")
        XCTAssertFalse(DecisionDays.label(days[2], now: now, calendar: calendar).contains("2026"), "this year shows its year")
    }

    func testLineSaysKindWhoseViaAndTime() {
        let name: (String) -> String = { $0 == "gui@deco.cx" ? "Gui" : $0 }
        let agent = Row(id: 1, who: "Claude", ts: 0, via: "Claude Opus 5.5", kind: "approval", email: "gui@deco.cx")
        let line = DecisionDays.line(agent, name: name)
        XCTAssertTrue(line.hasPrefix("aprovado · Gui · via agent · ") || line.hasPrefix("approved · Gui · via agent · "), line)
        let plain = DecisionDays.line(Row(id: 2, who: "Rafa", ts: 0), name: name)
        XCTAssertTrue(plain.hasPrefix("decidido · Rafa · ") || plain.hasPrefix("decided · Rafa · "), plain)
        XCTAssertFalse(plain.contains("via"), plain)
    }

    /// "Peça pro seu Claude" keeps the draft (web withDraft) and doesn't add the ask twice.
    func testAskGoesAfterTheDraft() {
        XCTAssertEqual(DecisionDays.adding("pede", to: ""), "pede")
        XCTAssertEqual(DecisionDays.adding("pede", to: "oi  \n"), "oi\n\npede")
        XCTAssertEqual(DecisionDays.adding("pede", to: "oi\n\npede"), "oi\n\npede")
    }
}
