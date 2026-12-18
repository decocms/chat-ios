@testable import Deco
import XCTest

/// A thread's badge slot (decocms/chat#1401, #1409): an @ for an unread mention, else the number; at "Só menções"
/// only the @. Without a level (a room, a folder, the tray) the number stays.
final class MentionBadgeTests: XCTestCase {
    func testSlotByLevel() {
        XCTAssertEqual(CountBadge.slot(count: 2, mention: true, level: "activity"), "@")
        XCTAssertEqual(CountBadge.slot(count: 2, mention: false, level: "activity"), "2")
        XCTAssertEqual(CountBadge.slot(count: 1, mention: true, level: "mentions"), "@")
        XCTAssertNil(CountBadge.slot(count: 3, mention: false, level: "mentions"))
        XCTAssertEqual(CountBadge.slot(count: 3, mention: true, level: nil), "3")
        XCTAssertEqual(CountBadge.slot(count: 120, mention: false, level: "detailed"), "99+")
        XCTAssertNil(CountBadge.slot(count: 0, mention: false, level: "activity"))
    }

    func testMentionIsAnMWaitInThatThread() {
        var me = Me(email: "gui@deco.cx", name: nil, books: [])
        me.waits = [Me.Wait(book_id: "r1", room: nil, ref: "m90", thread: "t1", topic: nil, author: nil,
                            author_name: nil, text: nil, ts: 0),
                    Me.Wait(book_id: "r1", room: nil, ref: "ut2", thread: "t2", topic: nil, author: nil,
                            author_name: nil, text: nil, ts: 0)]
        XCTAssertTrue(me.mentioned(in: "r1", thread: "t1"))
        XCTAssertFalse(me.mentioned(in: "r1", thread: "t2"))
        XCTAssertFalse(me.mentioned(in: "r2", thread: "t1"))
        XCTAssertEqual(me.notificationLevel, "mentions")
    }
}
