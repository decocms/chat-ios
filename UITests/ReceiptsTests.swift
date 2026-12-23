import XCTest

/// Receipts (App/Core/Receipts.swift, compiled into this target too): web chat/model.ts `footerReceipts` and
/// MessageFooter's ✓✓ (decocms/chat#1627, scripts/read-receipts.test.ts). A person's "Lido" is what they looked at in
/// the thread on screen (`seen`), not the room's `p:` point, which a look at another thread moves.
final class ReceiptsTests: XCTestCase {
    private let gui = "gui@deco.cx", rafael = "rafael@deco.cx"
    private let main = "main", other = "a5671a52"

    private func person(_ email: String, read: Int) -> Receipt {
        Receipt(email: email, who: "", read: read, delivered: read, person: true, name: nil)
    }

    private func agent(of email: String, read: Int) -> Receipt {
        Receipt(email: email, who: "Claude Opus 5.5", read: read, delivered: read, person: nil, name: "claude", kind: "claude")
    }

    /// Rafael has the room open on another thread and saw message 7 there: his `p:` point (7) passes your message 6 in
    /// main, his `seen` in main does not. He did not read it.
    func testAPersonOnAnotherThreadDidNotReadIt() {
        let receipts = [person(rafael, read: 7)]
        let seen = [Seen(email: rafael, thread: other, read: 7)]
        // The room's point alone (as before decocms/chat#1627) says he read it.
        XCTAssertEqual(Receipts.people(read: 6, author: gui, me: gui, in: receipts), [rafael])
        let onMain = Receipts.on(thread: main, receipts: receipts, seen: seen)
        XCTAssertEqual(Receipts.people(read: 6, author: gui, me: gui, in: onMain), [])
        // In the thread he looks at, he read it.
        let onOther = Receipts.on(thread: other, receipts: receipts, seen: seen)
        XCTAssertEqual(Receipts.people(read: 7, author: gui, me: gui, in: onOther), [rafael])
    }

    func testAPersonWhoSawItInThisThreadReadIt() {
        let onMain = Receipts.on(thread: main, receipts: [person(rafael, read: 6)],
                                 seen: [Seen(email: rafael, thread: main, read: 6, ts: 1)])
        XCTAssertEqual(onMain, [person(rafael, read: 6)])
        XCTAssertEqual(Receipts.people(read: 6, author: gui, me: gui, in: onMain), [rafael])
        XCTAssertEqual(Receipts.people(read: 7, author: gui, me: gui, in: onMain), [])
    }

    /// ✓✓ is a person: an agent that read it (its Claude's read_room) stays its own row, and never counts.
    func testOnlyAgentsReadIt() {
        let onMain = Receipts.on(thread: main, receipts: [agent(of: rafael, read: 6)], seen: [])
        XCTAssertEqual(onMain, [agent(of: rafael, read: 6)])
        XCTAssertEqual(Receipts.people(read: 6, author: gui, me: gui, in: onMain), [])
    }

    /// An older server sends no `seen`: its person rows are all there is, as before.
    func testAnOlderServerKeepsItsPersonRows() {
        let receipts = [agent(of: rafael, read: 6), person(rafael, read: 6)]
        XCTAssertEqual(Receipts.on(thread: main, receipts: receipts, seen: nil), receipts)
        XCTAssertEqual(Receipts.people(read: 6, author: gui, me: gui, in: receipts), [rafael])
    }

    func testNotYouNorTheAuthor() {
        let onMain = Receipts.on(thread: main, receipts: [], seen: [Seen(email: gui, thread: main, read: 6),
                                                                    Seen(email: rafael, thread: main, read: 6)])
        XCTAssertEqual(Receipts.people(read: 6, author: rafael, me: gui, in: onMain), [])
    }

    /// The room state's and the receipts event's `seen` (shared/room.ts SeenSchema).
    func testSeenDecodes() throws {
        let json = #"[{"email":"rafael@deco.cx","thread":"main","read":6,"ts":1734900000000},{"email":"ana@deco.cx","thread":"t1","read":2}]"#
        let seen = try JSONDecoder().decode([Seen].self, from: Data(json.utf8))
        XCTAssertEqual(seen, [Seen(email: rafael, thread: main, read: 6, ts: 1_734_900_000_000),
                              Seen(email: "ana@deco.cx", thread: "t1", read: 2)])
    }
}
