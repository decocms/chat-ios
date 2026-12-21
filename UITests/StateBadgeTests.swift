import XCTest

/// StateBadge and notifiedFirst (App/Core/StateBadge.swift, compiled into this target too): web
/// scripts/state-facts.test.ts "a red number is on its row and first in its list" (decocms/chat#1545).
final class StateBadgeTests: XCTestCase {
    func testAUWaitIsTheRowsNumberAtEveryLevelAndAnMWaitTheAt() {
        for level in ["mentions", "activity", "verbose"] {
            XCTAssertEqual(StateBadge.slot(count: 1, mention: false, level: level), "1")
            XCTAssertEqual(StateBadge.slot(count: 1, mention: true, level: level), "@")
            XCTAssertNil(StateBadge.slot(count: 0, mention: false, level: level))
        }
        // a room's tile, a folder, the tray: the number
        XCTAssertEqual(StateBadge.slot(count: 2, mention: true, level: nil), "2")
    }

    func testTheRowsWithARedNumberFirstEachPartNewestFirst() {
        // (key, at, red); bold is not an input
        let lines = [("new", 90, 0), ("reply", 10, 1), ("agent", 80, 0), ("mention", 30, 1)]
        let sorted = lines.sorted { $0.1 > $1.1 }
        XCTAssertEqual(notifiedFirst(sorted) { $0.2 }.map(\.0), ["mention", "reply", "new", "agent"])
    }
}
