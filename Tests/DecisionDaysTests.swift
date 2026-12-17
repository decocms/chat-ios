import XCTest

@testable import Deco

/// decisions.list as the web's decisions/model.ts (decisionDays) and DecisionsPanel.svelte's line.
final class DecisionDaysTests: XCTestCase {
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
        let list = [Decision(id: 1, text: "a", who: "x", ts: ms(2026, 12, 8, 10)),
                    Decision(id: 2, text: "b", who: "x", ts: ms(2026, 12, 17, 9)),
                    Decision(id: 3, text: "c", who: "x", ts: ms(2026, 12, 16, 23)),
                    Decision(id: 4, text: "d", who: "x", ts: ms(2026, 12, 17, 14)),
                    Decision(id: 5, text: "e", who: "x", ts: ms(2025, 3, 1, 10))]
        let days = DecisionDays.group(list, now: now, calendar: calendar)
        XCTAssertEqual(days.map(\.when), [.today, .yesterday, .date, .date])
        XCTAssertEqual(days.map { $0.items.map(\.id) }, [[4, 2], [3], [1], [5]])
        XCTAssertEqual(DecisionDays.label(days[0], now: now, calendar: calendar), String(localized: "Hoje"))
        XCTAssertTrue(DecisionDays.label(days[3], now: now, calendar: calendar).contains("2025"), "an older year has no year")
        XCTAssertFalse(DecisionDays.label(days[2], now: now, calendar: calendar).contains("2026"), "this year shows its year")
    }

    func testLineSaysKindWhoseViaAndTime() {
        let name: (String) -> String = { $0 == "gui@deco.cx" ? "Gui" : $0 }
        let agent = Decision(id: 1, text: "t", who: "Claude", ts: 0, via: "Claude Opus 5.5", kind: "approval", msg: 3, email: "gui@deco.cx")
        let line = DecisionDays.line(agent, name: name)
        XCTAssertTrue(line.hasPrefix("aprovado · Gui · via agent · ") || line.hasPrefix("approved · Gui · via agent · "), line)
        let old = Decision(id: 2, text: "t", who: "Rafa", ts: 0)
        let plain = DecisionDays.line(old, name: name)
        XCTAssertTrue(plain.hasPrefix("decidido · Rafa · ") || plain.hasPrefix("decided · Rafa · "), plain)
        XCTAssertFalse(plain.contains("via"), plain)
    }

    func testDecisionDecodesKindMessageAndEmail() throws {
        let json = #"{"id":7,"text":"x","who":"Claude","kind":"approval","ts":1,"msg":42,"email":"a@x.com","via":"agent"}"#
        let d = try JSONDecoder().decode(Decision.self, from: Data(json.utf8))
        XCTAssertEqual(d.kind, "approval")
        XCTAssertEqual(d.msg, 42)
        XCTAssertEqual(d.email, "a@x.com")
    }

    /// Editar saves the same `reminders/<nome>.md`: the samples, like the server, replace it instead of adding one.
    @MainActor
    func testEditingAReminderKeepsOne() async {
        setenv("DECO_SAMPLE_DATA", "1", 1)
        defer { unsetenv("DECO_SAMPLE_DATA") }
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        _ = await model.saveReminder(name: "daily", text: "um", api: ChatAPI(origin: URL(string: "https://x")!, token: { "" }))
        _ = await model.saveReminder(name: "daily", text: "dois", api: ChatAPI(origin: URL(string: "https://x")!, token: { "" }))
        XCTAssertEqual(model.reminders.filter { $0.name == "daily" }.map(\.text), ["dois"])
    }
}
