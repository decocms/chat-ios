import XCTest

@testable import Deco

// M0 keeps the test target wired with a smoke check. Real assertions arrive with
// the API client (M1) and the room grouping / transcript logic (M2/M3), which is
// where the logic worth testing actually lives.
//
// XCTest rather than swift-testing: the Testing module ships with Xcode 16, and
// Xcode 15.4 is the ceiling on this machine's macOS.
final class RoomsTests: XCTestCase {
    func testSamplesCoverBothRoomKinds() {
        XCTAssertEqual(Set(Room.samples.map(\.kind)), [.repo, .subject])
    }

    func testRepoRoomsUseTheCodeSymbol() {
        let repo = Room(id: "a/b", name: "a/b", kind: .repo, lastMessage: nil)
        XCTAssertEqual(repo.symbol, "chevron.left.forwardslash.chevron.right")
    }
}
