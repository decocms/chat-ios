import XCTest

/// The Inbox summary's rules (App/Core/InboxBriefRules.swift, compiled into this target too), v5: web
/// `web/features/smart-inbox/brief.ts` (decocms/chat#1674) and the brief's new fields (decocms/chat#1673).
final class InboxBriefRulesTests: XCTestCase {
    private func card(_ brief: String) -> String { #"{"state":{"inbox_brief":"# + brief + "}}" }

    func testReadsBackAndSweep() throws {
        let brief = try XCTUnwrap(InboxBrief.of(card(#"""
        {"v":1,"day":"2026-12-23","at":1,"name":"Pamela",
         "needs":[{"key":"b/t1","book":"b","room":"Loja","thread":"t1","title":"Frete","since":1,"verb":"approve","refs":["m1"],"back":"agent"}],
         "done":[],"stuck":[],"total":{"needs":1,"done":0,"stuck":0},
         "sweep":[{"key":"b/main","book":"b","room":"Loja","thread":"main","title":"Copy","since":1,"verb":"reply","why":"moved","refs":["m9"]}]}
        """#)))
        XCTAssertEqual(brief.needs.first?.back, "agent")
        XCTAssertEqual(brief.sweep.count, 1)
        XCTAssertEqual(brief.sweep.first?.why, "moved")
        XCTAssertEqual(brief.sweep.first?.refs, ["m9"])
    }

    func testABriefFromBeforeHasNoSweep() throws {
        let brief = try XCTUnwrap(InboxBrief.of(card(#"{"v":1,"needs":[],"done":[],"stuck":[]}"#)))
        XCTAssertTrue(brief.sweep.isEmpty)
    }

    /// "Dispensar N paradas…" can reach needs past the card's 12: they leave the count too (briefGroups).
    func testSweptRowsPastTheCardLeaveTheCount() {
        var brief = InboxBrief(name: nil, needs: [.init(key: "a", book: "b", room: "r", title: "A", since: 1, group: .needs)],
                               done: [], stuck: [],
                               sweep: [.init(key: "a", book: "b", room: "r", thread: "t", title: "A", verb: "reply", why: "read"),
                                       .init(key: "z", book: "b", room: "r", thread: "z", title: "Z", verb: "reply", why: "read")])
        brief.total = .init(needs: 14, done: 0, stuck: 0)
        XCTAssertEqual(Brief.groups(brief, gone: []).total.needs, 14)
        XCTAssertEqual(Brief.groups(brief, gone: ["a", "z"]).total.needs, 12)
        XCTAssertEqual(Brief.sweep(brief, gone: ["a"]).map(\.key), ["z"])
    }

    func testCountsKeepDismissedAndKept() {
        let c = Brief.counts([.init(key: "1", title: "", did: .done), .init(key: "2", title: "", did: .dismissed, n: 3),
                              .init(key: "3", title: "", did: .kept), .init(key: "4", title: "", did: .reminded)])
        XCTAssertEqual(c, Brief.Counts(done: 1, snoozed: 0, replied: 1, dismissed: 3, kept: 1))
    }

    func testBoxesAreShort() {
        XCTAssertEqual(Brief.boxRows.needs, 3)
        XCTAssertEqual(Brief.boxRows.done, 2)
        XCTAssertEqual(Brief.boxRows.stuck, 2)
    }
}
