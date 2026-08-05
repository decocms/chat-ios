import Testing

@testable import Deco

// M0 keeps the test target wired with a smoke check. Real assertions arrive with
// the API client (M1) and the transcript/room grouping logic (M2/M3), which is
// where the logic worth testing actually lives.
@Suite struct RoomsTests {
    @Test func samplesCoverBothRoomKinds() {
        let kinds = Set(Room.samples.map(\.kind))
        #expect(kinds == [.repo, .subject])
    }

    @Test func repoRoomsUseTheCodeSymbol() {
        let repo = Room(id: "a/b", name: "a/b", kind: .repo, lastMessage: nil)
        #expect(repo.symbol == "chevron.left.forwardslash.chevron.right")
    }
}
