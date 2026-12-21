import XCTest

/// The list's pills (App/Core/ListPills.swift, compiled into this target too): web scripts/list-pills.test.ts
/// (decocms/chat#1564, version B).
final class ListPillsTests: XCTestCase {
    private struct Row { let id: String; let facts: ListRowFacts }
    private func row(_ id: String, _ at: Double, unread: Bool = false, waiting: Bool = false, open: Bool = true) -> Row {
        Row(id: id, facts: ListRowFacts(at: at, unread: unread, waitsOnYou: waiting, open: open))
    }

    // Newest first is a, b, c, d, e. c and b are done threads, e is a DM.
    private var rows: [Row] {
        [row("c", 30, unread: true, open: false), row("a", 50), row("e", 10, unread: true, waiting: true, open: false),
         row("b", 40, open: false), row("d", 20, unread: true, waiting: true)]
    }

    private func ids(_ filter: ListFilter, keep: ((Row) -> Bool)? = nil) -> [String] {
        ListPills.arrange(rows, filter, facts: \.facts, keep: keep).map(\.id)
    }

    func testTheInboxPillsAndTheirFilters() {
        XCTAssertEqual(ListPills.inboxPills, [.all, .dms, .unread, .waiting, .open])
        XCTAssertEqual(ListPills.inboxPills.map(ListPills.inboxFilter), [.all, .all, .unread, .waiting, .open])
        // The phone's Threads tab: no DMs pill (the tab bar's DMs is that list).
        XCTAssertEqual(ListPills.threadsTabPills, [.all, .unread, .waiting, .open])
    }

    func testARoomsPillsFixadosOnAComputerOnly() {
        XCTAssertEqual(ListPills.roomPills(pins: true), [.you, .all, .unread, .pins])
        XCTAssertEqual(ListPills.roomPills(pins: false), [.you, .all, .unread])
        XCTAssertEqual(ListPills.roomPills(pins: true).map(ListPills.roomFilter), [.all, .all, .unread, .all])
    }

    func testAStoredPillKnownStaysUnknownIsPraVoce() {
        for pill in ListPills.inboxPills { XCTAssertEqual(ListPills.inboxPill(pill.rawValue), pill) }
        XCTAssertEqual(ListPills.inboxPill("you"), .all)
        XCTAssertEqual(ListPills.inboxPill(nil), .all)
    }

    func testEveryFilterIsNewestFirst() {
        XCTAssertEqual(ids(.all), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(ids(.unread), ["c", "d", "e"])
        XCTAssertEqual(ids(.waiting), ["d", "e"])
        XCTAssertEqual(ids(.open), ["a", "d"])
    }

    func testTheOpenRowIsNeverLeftOut() {
        XCTAssertEqual(ids(.waiting) { $0.id == "a" }, ["a", "d", "e"])
    }

    func testEqualTimesKeepTheirOrder() {
        let same = [row("x", 5), row("y", 5), row("z", 5)]
        XCTAssertEqual(ListPills.arrange(same, .all, facts: \.facts).map(\.id), ["x", "y", "z"])
    }

    func testShowsIsTheOnePredicate() {
        let one = ListRowFacts(at: 1, unread: true, waitsOnYou: false, open: true)
        XCTAssertTrue(ListPills.shows(.all, one))
        XCTAssertTrue(ListPills.shows(.unread, one))
        XCTAssertFalse(ListPills.shows(.waiting, one))
        XCTAssertTrue(ListPills.shows(.open, one))
    }

    func testTheNumbersOnThePills() {
        let counts = ListPills.counts(rows, facts: \.facts)
        XCTAssertEqual(counts.unread, 3)
        XCTAssertEqual(counts.waiting, 2)
    }

    func testADMIsUnreadWhenBoldOrRedWaitsWhenRedNeverOpen() {
        XCTAssertEqual(ListPills.conversationFacts(at: 7, red: 0, unread: true),
                       ListRowFacts(at: 7, unread: true, waitsOnYou: false, open: false))
        XCTAssertEqual(ListPills.conversationFacts(at: 7, red: 2, unread: false),
                       ListRowFacts(at: 7, unread: true, waitsOnYou: true, open: false))
    }
}
