import XCTest

/// ThreadCardNews (App/Core/ThreadCardNews.swift, compiled into this target too): a thread card's "N novas"
/// (room-sidebar.thread-card-news, decocms/chat#1615): who follows a thread (web inbox.ts `followsThread`) and its
/// number (web chat-viewport/controller.ts `unreadIn`), the cases of the web's screens run (`--thread-card-news`).
final class ThreadCardNewsTests: XCTestCase {
    private let ana = "ana@deco.cx"
    private let bruno = "bruno@deco.cx"
    private typealias Line = ThreadCardNews.Line

    private func follows(done: Bool = false, dismissed: Bool = false, owner: String? = nil, listed: Bool = false,
                         _ lines: [Line]) -> Bool {
        ThreadCardNews.follows(me: ana, done: done, dismissed: dismissed, owner: owner, listed: listed, lines: lines)
    }

    func testYouWroteThereFollows() {
        XCTAssertTrue(follows([Line(id: 1, author: bruno), Line(id: 2, author: ana)]))
    }

    func testYourAgentWroteThereFollows() {
        XCTAssertTrue(follows([Line(id: 1, author: bruno), Line(id: 2, author: ana, agent: true)]))
    }

    func testAMentionOfYouFollows() {
        XCTAssertTrue(follows([Line(id: 1, author: bruno), Line(id: 2, author: bruno, mentionsYou: true)]))
    }

    func testYouMadeItOrTheRoomListsItFollows() {
        XCTAssertTrue(follows(owner: ana, [Line(id: 1, author: bruno)]))
        XCTAssertTrue(follows(listed: true, [Line(id: 1, author: bruno)]))
    }

    func testOnlySomeoneElsesLinesDoNotFollow() {
        XCTAssertFalse(follows(owner: bruno, [Line(id: 1, author: bruno), Line(id: 2, author: bruno, agent: true)]))
        // A deleted line of yours is not taking part.
        XCTAssertFalse(follows([Line(id: 1, author: ana, deleted: true), Line(id: 2, author: bruno)]))
    }

    func testADoneOrDismissedThreadIsNotFollowed() {
        XCTAssertFalse(follows(done: true, owner: ana, [Line(id: 1, author: ana)]))
        XCTAssertFalse(follows(dismissed: true, listed: true, [Line(id: 1, author: ana, mentionsYou: true)]))
    }

    func testTheNumberIsTheUnreadLinesNotYours() {
        // Read up to 2; Bruno wrote 3 and 5, Ana 4, Ana's agent 6: "3 novas", as the line "3 mensagens não lidas".
        let lines = [Line(id: 1, author: ana), Line(id: 2, author: bruno), Line(id: 3, author: bruno),
                     Line(id: 4, author: ana), Line(id: 5, author: bruno), Line(id: 6, author: ana, agent: true)]
        XCTAssertEqual(ThreadCardNews.count(lines, after: 2, me: ana, unread: true), 3)
    }

    func testNoPillOnceReadOrWithoutAReadPoint() {
        let lines = [Line(id: 1, author: ana), Line(id: 2, author: bruno)]
        // The room no longer says the thread is new for you (you read it).
        XCTAssertEqual(ThreadCardNews.count(lines, after: 1, me: ana, unread: false), 0)
        // Read up to its newest line.
        XCTAssertEqual(ThreadCardNews.count(lines, after: 2, me: ana, unread: true), 0)
        // The read point is not known: the thread opens at its newest line, with no line.
        XCTAssertEqual(ThreadCardNews.count(lines, after: nil, me: ana, unread: true), 0)
        // Only your own lines after it.
        XCTAssertEqual(ThreadCardNews.count(lines + [Line(id: 3, author: ana)], after: 2, me: ana, unread: true), 0)
    }

    func testTheLabel() {
        // The test bundle has no string catalog: the pt-BR source.
        XCTAssertEqual(ThreadCardNews.label(1), "1 nova")
        XCTAssertEqual(ThreadCardNews.label(4), "4 novas")
    }
}
