import XCTest

/// A thread row's 50/50 icon (navigation.sidebar-box): its halves, whose face it shows and which rows have it.
final class ThreadIconTests: XCTestCase {
    /// web ThreadRow.svelte: `max-md:size-[26px]` in `max-md:size-10`; the same share of a 48 pt row.
    func testTheHalvesAreTheWebsShareOfTheRow() {
        XCTAssertEqual(ThreadIcon.half(40), 26)
        XCTAssertEqual(ThreadIcon.half(48), 31)
        XCTAssertGreaterThan(ThreadIcon.half(48) * 2, 48, "the opener is over the room, not beside it")
    }

    func testTheOwnerOpenedItElseTheFirstMessagesAuthor() {
        XCTAssertEqual(ThreadIcon.opener(owner: "ana@example.test", first: "bia@example.test"), "ana@example.test")
        XCTAssertEqual(ThreadIcon.opener(owner: nil, first: "bia@example.test"), "bia@example.test")
        XCTAssertEqual(ThreadIcon.opener(owner: "", first: "bia@example.test"), "bia@example.test")
        XCTAssertNil(ThreadIcon.opener(owner: "", first: nil))
    }

    func testOnlyADMAndARoomsMainAreWhole() {
        XCTAssertTrue(ThreadIcon.isSplit(thread: "a5671a52", isDM: false))
        XCTAssertFalse(ThreadIcon.isSplit(thread: "main", isDM: false))
        XCTAssertFalse(ThreadIcon.isSplit(thread: "a5671a52", isDM: true))
    }
}
