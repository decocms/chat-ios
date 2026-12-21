import XCTest

/// MeReads (App/Core/MeReads.swift, compiled into this target too): the cases of chat-desktop's
/// `me_pokes_wait_for_the_gap` and `spread_stays_under_its_max` (decocms/chat-desktop#379) and web
/// scripts/me-refetch-gap.test.ts (decocms/chat#1562).
final class MeReadsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testTheFirstPokeWaitsAMoment() {
        XCTAssertEqual(MeReads.pokeDue(now: t0, due: nil, last: nil), t0 + MeReads.pokeWait)
    }

    func testABurstIsOneRead() {
        let due = t0 + MeReads.pokeWait
        XCTAssertEqual(MeReads.pokeDue(now: t0 + MeReads.pokeWait / 2, due: due, last: nil), due)
    }

    func testRightAfterAReadItWaitsForTheGap() {
        XCTAssertEqual(MeReads.pokeDue(now: t0 + MeReads.pokeWait, due: nil, last: t0), t0 + MeReads.gap)
        let late = t0 + MeReads.gap * 4
        XCTAssertEqual(MeReads.pokeDue(now: late, due: nil, last: t0), late + MeReads.pokeWait)
    }

    func testAnAlertReadsAtOnceUnlessAReadJustStarted() {
        let late = t0 + MeReads.gap * 4
        XCTAssertEqual(MeReads.alertDue(now: late, due: nil, last: t0), late)
        XCTAssertEqual(MeReads.alertDue(now: t0, due: nil, last: t0), t0 + MeReads.gap)
        XCTAssertEqual(MeReads.alertDue(now: t0, due: t0 + MeReads.pokeWait, last: t0), t0 + MeReads.pokeWait)
        XCTAssertEqual(MeReads.alertDue(now: t0, due: nil, last: nil), t0)
    }

    func testAStreamOfPokesReadsAtMostOncePerGap() {
        // A poke every 100 ms for 6 s, each read taking 100 ms.
        var due: Date?, last: Date?, reads = 0
        for ms in stride(from: 0, to: 6000, by: 100) {
            let now = t0 + Double(ms) / 1000
            if let d = due, now >= d { due = nil; last = now; reads += 1 }
            due = MeReads.pokeDue(now: now, due: due, last: last)
        }
        XCTAssertLessThanOrEqual(reads, 4)
        XCTAssertGreaterThanOrEqual(reads, 3)
    }

    func testTheFirstConnectReadsAtOnceAReconnectSpreadsItsRead() {
        XCTAssertEqual(MeReads.connectDue(now: t0, due: nil, last: nil, reconnect: false, random: 0.9), t0)
        // The first connect right after the home's own read: not before the gap.
        XCTAssertEqual(MeReads.connectDue(now: t0, due: nil, last: t0, reconnect: false), t0 + MeReads.gap)
        XCTAssertEqual(MeReads.connectDue(now: t0, due: nil, last: t0 - 60, reconnect: true, random: 0.5), t0 + 5)
        // A read already due stays.
        XCTAssertEqual(MeReads.connectDue(now: t0, due: t0 + 1, last: t0 - 60, reconnect: true, random: 0.9), t0 + 1)
        for _ in 0 ..< 100 {
            let at = MeReads.connectDue(now: t0, due: nil, last: t0 - 60, reconnect: true)
            XCTAssertGreaterThanOrEqual(at, t0)
            XCTAssertLessThan(at, t0 + MeReads.reconnectSpread)
        }
    }

    func testTheSpreadAndTheJitterStayInTheirBounds() {
        for _ in 0 ..< 100 {
            XCTAssertLessThan(MeReads.spread(10), 10)
            let j = MeReads.jittered(4)
            XCTAssertGreaterThanOrEqual(j, 2)
            XCTAssertLessThan(j, 6)
        }
        XCTAssertLessThan(MeReads.spread(10, random: 1), 10)
        XCTAssertEqual(MeReads.jittered(2, random: 0), 1)
    }
}
