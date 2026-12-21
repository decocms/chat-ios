import XCTest

/// ReadPoints (App/Core/ReadPoint.swift, compiled into this target too): web shared/state/select.ts `readPoint` and
/// state/index.ts `openedReadPoint`'s cases (decocms/chat#1537, scripts/state-facts.test.ts "read points").
final class ReadPointTests: XCTestCase {
    private let room = "aaaaaaaaaaaa"

    func testTheServersReadPointWhenNothingWasReadHere() {
        XCTAssertEqual(ReadPoints().point(room: room, server: 10), 10)
    }

    func testAReadAMomentAgoCountsBeforeApiMeHasIt() {
        // You read the room up to 14 and left; /api/me still says 10: back in the room, the line goes after 14.
        var points = ReadPoints()
        points.read(room: room, upTo: 14)
        XCTAssertEqual(points.point(room: room, server: 10), 14)
        // /api/me caught up and went further: its read point.
        XCTAssertEqual(points.point(room: room, server: 20), 20)
    }

    func testThisOpensOwnReadDoesNotHideTheLine() {
        var points = ReadPoints()
        points.read(room: room, upTo: 14)
        let opened = points.point(room: room, server: 10)  // taken as the room opens
        points.read(room: room, upTo: 20)                    // this open reads the room
        XCTAssertEqual(opened, 14)
        XCTAssertEqual(points.point(room: room, server: 10), 20)
    }

    func testOnlyTheRoomThatWasRead() {
        var points = ReadPoints()
        points.read(room: room, upTo: 14)
        XCTAssertEqual(points.point(room: "bbbbbbbbbbbb", server: 4), 4)
    }

    func testNobodyKnowsIt() {
        // A room opened before /api/me came, and not read here: the room opens at its newest line.
        XCTAssertNil(ReadPoints().point(room: room, server: nil))
        XCTAssertNil(ReadPoints().point(room: room, server: 0))
        var points = ReadPoints()
        points.read(room: room, upTo: 0)
        XCTAssertNil(points.point(room: room, server: nil))
    }
}
