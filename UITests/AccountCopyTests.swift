import XCTest

/// AccountCopy (App/Core/AccountCopy.swift, compiled into this target too): web scripts/account-cache.test.ts "the
/// saved copy's row" (decocms/chat#1538): whose copy is used, which version, how old, and the Inbox's cap.
final class AccountCopyTests: XCTestCase {
    private struct Row: Codable, Equatable { let id: Int }
    private typealias Copy = AccountCopy<Row>
    private let me = Data(#"{"email":"ana@x.test"}"#.utf8)

    func testTheSameAccountAndVersionIsUsed() {
        let copy = Copy(account: "Ana@X.test", me: me, inbox: [Row(id: 1)], now: 1000)
        XCTAssertEqual(copy.v, Copy.version)
        XCTAssertEqual(copy.account, "ana@x.test")
        XCTAssertEqual(Copy.verdict(copy, account: nil, now: 2000), .use)
        XCTAssertEqual(Copy.verdict(copy, account: "ana@x.test", now: 2000), .use)
    }

    func testAnotherAccountVersionTooOldOrBrokenIsDropped() {
        let copy = Copy(account: "ana@x.test", me: me, inbox: nil, now: 1000)
        XCTAssertEqual(Copy.verdict(copy, account: "bruno@x.test", now: 2000), .drop)
        var other = copy
        other.v = Copy.version + 1
        XCTAssertEqual(Copy.verdict(other, account: nil, now: 2000), .drop)
        XCTAssertEqual(Copy.verdict(copy, account: nil, now: 1000 + Copy.maxAge + 1), .drop)
        XCTAssertEqual(Copy.verdict(Copy(account: "ana@x.test", me: Data(), inbox: nil, now: 1000), account: nil, now: 2000), .drop)
        XCTAssertEqual(Copy.verdict(nil, account: nil, now: 2000), .none)
    }

    func testAnInboxNotReadStaysUnknownAndOnlyTheNewestThreadsAreKept() {
        XCTAssertNil(Copy(account: "a@x.test", me: me, inbox: nil, now: 1).inbox)
        let many = (0 ..< Copy.maxThreads + 5).map(Row.init)
        let kept = Copy(account: "a@x.test", me: me, inbox: many, now: 1).inbox
        XCTAssertEqual(kept?.count, Copy.maxThreads)
        XCTAssertEqual(kept?.first, Row(id: 0))
    }

    func testTheRowRoundTripsAndAWipeLeavesNone() throws {
        let copy = Copy(account: "ana@x.test", me: me, inbox: [Row(id: 1), Row(id: 2)], now: 1000)
        let back = try JSONDecoder().decode(Copy.self, from: JSONEncoder().encode(copy))
        XCTAssertEqual(back.inbox, [Row(id: 1), Row(id: 2)])
        XCTAssertEqual(back.me, me)
        // Sign-out and a refused session clear LocalCache (AuthModel.signOut): nothing is read after.
        copy.write()
        XCTAssertNotNil(LocalCache.read(Copy.file))
        LocalCache.clear()
        XCTAssertNil(Copy.read())
    }
}
