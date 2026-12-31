import XCTest

/// Room icons (deco.chat thread 13af137f). ImageFailures (App/Core/ImageFailures.swift) and RoomIconVersion
/// (App/Core/RoomIconVersion.swift), both compiled into this target too.
final class RoomIconTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let icon = "/api/books/r1/icon?v=3"

    // Bug 7: a moment's failure is asked again when the app comes back, not a minute later.

    func testAMomentsFailureIsAskedAgainOnReconnectAtOnce() {
        var failures = ImageFailures()
        failures.failed(icon, status: nil, now: t0)
        XCTAssertTrue(failures.blocks(icon, now: t0 + 1))
        XCTAssertTrue(failures.retry())
        XCTAssertFalse(failures.blocks(icon, now: t0 + 1))
    }

    func testAMomentsFailureIsAskedAgainOnItsOwnAfterTheWait() {
        var failures = ImageFailures()
        failures.failed(icon, status: 500, now: t0)
        XCTAssertTrue(failures.blocks(icon, now: t0 + ImageFailures.wait - 1))
        XCTAssertFalse(failures.blocks(icon, now: t0 + ImageFailures.wait))
    }

    func testA403OrA404IsNeverAskedAgainForTheSameURL() {
        for status in [403, 404] {
            var failures = ImageFailures()
            failures.failed(icon, status: status, now: t0)
            XCTAssertFalse(failures.retry(), "nothing to retry")
            XCTAssertTrue(failures.blocks(icon, now: t0 + ImageFailures.wait * 100))
            // A new version is a new URL.
            XCTAssertFalse(failures.blocks("/api/books/r1/icon?v=4", now: t0))
        }
    }

    func testALoadForgetsTheFailure() {
        var failures = ImageFailures()
        failures.failed(icon, status: 503, now: t0)
        failures.loaded(icon)
        XCTAssertFalse(failures.blocks(icon, now: t0))
        XCTAssertFalse(failures.retry())
    }

    // Bugs 1, 2, 6: the icon is the lists' as they are now, not the row the room opened with.

    func testTheListsIconWinsOverTheOneTheRoomOpenedWith() {
        XCTAssertEqual(RoomIconVersion.pick(opened: 1, mine: .some(2)), 2)
        XCTAssertEqual(RoomIconVersion.pick(opened: nil, mine: .some(2)), 2, "a room opened by a link before /api/me came")
        XCTAssertNil(RoomIconVersion.pick(opened: 1, mine: .some(nil)), "a removed icon goes")
    }

    func testARoomOutsideYourListTakesTheCompanysIconThenTheOpenedOne() {
        XCTAssertEqual(RoomIconVersion.pick(opened: nil, mine: nil, company: .some(5)), 5)
        XCTAssertEqual(RoomIconVersion.pick(opened: 7, mine: nil, company: nil), 7)
        XCTAssertEqual(RoomIconVersion.pick(opened: 7, mine: .some(8), company: .some(5)), 8)
    }
}
