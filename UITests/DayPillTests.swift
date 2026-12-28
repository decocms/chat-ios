import XCTest

/// chat.day-pill (App/Core/DayPill.swift, compiled into this target too): its text (web `pillLabel`, desktop
/// `pill_label`) and which row it speaks for (web DayPill `measure`).
final class DayPillTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return c
    }
    private let pt = Locale(identifier: "pt_BR")
    private let en = Locale(identifier: "en_US")

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    /// Wednesday, 23 Dec 2026, 15:00.
    private var now: Date { date(2026, 12, 23, 15) }
    private func label(_ d: Date, _ locale: Locale? = nil) -> String {
        DayPill.label(d, now: now, calendar: calendar, locale: locale ?? pt)
    }

    func testTodayAndYesterdayAreTheDividersWords() {
        XCTAssertEqual(label(date(2026, 12, 23, 0)), DayPill.day(date(2026, 12, 23, 0), now: now, calendar: calendar))
        XCTAssertEqual(label(date(2026, 12, 22, 23)), DayPill.day(date(2026, 12, 22, 23), now: now, calendar: calendar))
        XCTAssertTrue(["Hoje", "Today"].contains(label(date(2026, 12, 23, 0))))
        XCTAssertTrue(["Ontem", "Yesterday"].contains(label(date(2026, 12, 22, 23))))
    }

    func testTwoToSixDaysAgoIsTheWeekdayWithoutFeira() {
        XCTAssertEqual(label(date(2026, 12, 21)), "Segunda")
        XCTAssertEqual(label(date(2026, 12, 19)), "Sábado")
        XCTAssertEqual(label(date(2026, 12, 17)), "Quinta")
        XCTAssertEqual(label(date(2026, 12, 21), en), "Monday")
    }

    func testAWeekOrMoreIsTheShortDateWithTheYearOnlyWhenOther() {
        // 7 days ago is today's weekday: a date, not "Quarta".
        XCTAssertEqual(label(date(2026, 12, 16)), "16 dez")
        XCTAssertEqual(label(date(2026, 12, 16), en), "Dec 16")
        XCTAssertEqual(label(date(2021, 12, 29)), "29 dez 2021")
        XCTAssertEqual(label(date(2021, 12, 29), en), "Dec 29, 2021")
        XCTAssertEqual(label(date(2026, 3, 3)), "3 mar")
    }

    /// The chat's top at y 100; the pill's line at 120, its band 100-140.
    func testItSpeaksForTheRowUnderItsLine() {
        let rows = [DayPill.Row(ts: 1, minY: 0, maxY: 110), DayPill.Row(ts: 2, minY: 110, maxY: 400),
                    DayPill.Row(ts: 3, minY: 400, maxY: 900)]
        XCTAssertEqual(DayPill.at(rows, top: 100), 2)
        // A row that starts right on the line counts.
        XCTAssertEqual(DayPill.at([DayPill.Row(ts: 1, minY: 50, maxY: 120), DayPill.Row(ts: 2, minY: 120, maxY: 300)], top: 100), 2)
        // Nothing reaches the line: the topmost.
        XCTAssertEqual(DayPill.at([DayPill.Row(ts: 4, minY: 500, maxY: 600), DayPill.Row(ts: 5, minY: 600, maxY: 700)], top: 100), 4)
    }

    func testItHidesOverADayDividerAndWithNoMessage() {
        XCTAssertNil(DayPill.at([DayPill.Row(ts: 1, minY: 0, maxY: 105), DayPill.Row(ts: nil, minY: 105, maxY: 135),
                                 DayPill.Row(ts: 2, minY: 135, maxY: 500)], top: 100))
        // A divider just under the band: the pill shows.
        XCTAssertEqual(DayPill.at([DayPill.Row(ts: 1, minY: 0, maxY: 145), DayPill.Row(ts: nil, minY: 145, maxY: 175),
                                   DayPill.Row(ts: 2, minY: 175, maxY: 500)], top: 100), 1)
        XCTAssertNil(DayPill.at([], top: 100))
    }
}
