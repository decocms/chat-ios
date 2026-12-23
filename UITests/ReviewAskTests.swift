import XCTest

/// "Pedido de ok" (App/Core/ReviewAsk.swift, compiled into this target too): web waits/doneAction.ts reviewJumps and
/// reviewChip (decocms/chat#1660). A task in review is a chip that goes to the agent's ask, the oldest first.
final class ReviewAskTests: XCTestCase {
    private struct Wait { let ref: String; let about: String?; let text: String }

    func testTheAboutGivesTheAgentAndTheAsk() {
        let ask = ReviewAsk(#"{"agent":"@claude","summary":"x","url":"https://github.com/o/r/pull/1","msg":4321}"#)
        XCTAssertEqual(ask.agent, "claude")
        XCTAssertEqual(ask.msg, 4321)
        // An older row, or not this JSON: nothing.
        XCTAssertNil(ReviewAsk(nil).msg)
        XCTAssertNil(ReviewAsk("Tela de login").msg)
        XCTAssertNil(ReviewAsk(#"{"msg":true}"#).msg)
        XCTAssertNil(ReviewAsk(#"{"msg":1.5}"#).msg)
    }

    func testOnlyTasksWithAnAskTheOldestFirst() {
        let waits = [Wait(ref: "t2", about: #"{"msg":50}"#, text: "B"), Wait(ref: "t1", about: #"{"msg":40}"#, text: "A"),
                     Wait(ref: "t3", about: nil, text: "C"), Wait(ref: "m40", about: nil, text: "")]
        let jumps = ReviewJumps.order(waits, ref: \.ref, about: \.about)
        XCTAssertEqual(jumps.map(\.msg), [40, 50])
        XCTAssertEqual(jumps.map(\.item.text), ["A", "B"])
    }

    func testTheChipSaysWhoAsksOrHowManyWait() {
        let one = ReviewJumps.label(count: 1, about: #"{"agent":"claude","msg":1}"#, title: "Tela de link expirado")
        XCTAssertTrue(["Claude pede seu ok · Tela de link expirado", "Claude asks for your ok · Tela de link expirado"]
            .contains(one), one)
        let nobody = ReviewJumps.label(count: 1, about: #"{"msg":1}"#, title: "X")
        XCTAssertTrue(["Um agent pede seu ok · X", "An agent asks for your ok · X"].contains(nobody), nobody)
        let two = ReviewJumps.label(count: 2, about: nil, title: "X")
        XCTAssertTrue(["2 esperando você", "2 waiting for you"].contains(two), two)
        XCTAssertEqual(ReviewJumps.label(count: 0, about: nil, title: "X"), "")
    }

    func testTheHintIsNextOnlyPastTheFirstOfSeveral() {
        XCTAssertTrue(["Ver", "View"].contains(ReviewJumps.hint(count: 2, at: 0)))
        XCTAssertTrue(["Próximo", "Next"].contains(ReviewJumps.hint(count: 2, at: 1)))
        XCTAssertTrue(["Ver", "View"].contains(ReviewJumps.hint(count: 1, at: 0)))
    }
}
