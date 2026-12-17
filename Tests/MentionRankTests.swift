@testable import Deco
import XCTest

/// composer.mentions: the @ list ranks as the web's mentionRank (decocms/chat web/features/composer/model.ts).
final class MentionRankTests: XCTestCase {
    func testTheTiers() {
        // A person whose name is only the first name: the surname is only in the handle.
        let r = { (q: String) in MentionRank.rank(q, handle: "janedoe", names: ["Jane"], email: "jane@example.com") }
        XCTAssertEqual(r("janedoe"), 0)
        XCTAssertEqual(r("jan"), 1)
        XCTAssertEqual(r("do"), 4)
        XCTAssertEqual(r("doe"), 4)
        XCTAssertEqual(r("DOE"), 4)
        XCTAssertNil(r("example"), "the email's domain never counts")
        XCTAssertNil(r("d"), "one character matches only at a start")
        XCTAssertEqual(r("j"), 1)
        XCTAssertEqual(MentionRank.rank("smi", handle: "mary", names: ["Mary"], email: "m.smith@example.com"), 3)
    }

    func testAccentsAndCaseNeverCount() {
        let r = { (q: String) in MentionRank.rank(q, handle: "jsilva", names: ["João Silva"], email: "js@example.com") }
        XCTAssertEqual(r("joao"), 2)
        XCTAssertEqual(r("JOÃO"), 2)
        XCTAssertEqual(r("silva"), 2)
        XCTAssertEqual(r("jsi"), 1)
        XCTAssertEqual(r("ilva"), 4)
    }

    func testAnAgentByItsFullFormOrName() {
        let r = { (q: String) in
            MentionRank.rank(q, handle: "janedoe-claude", names: ["Jane · claude", "claude"], email: "jane@example.com")
        }
        XCTAssertEqual(r("claude"), 2)
        XCTAssertEqual(r("janedoeclaude"), 0)
        XCTAssertEqual(r("doecl"), 4)
    }

    func testTheRoomTag() {
        let r = { (q: String) in MentionRank.rank(q, handle: "room", names: ["todos na sala"], email: "") }
        XCTAssertEqual(r("room"), 0)
        XCTAssertEqual(r("sala"), 2)
        XCTAssertEqual(r("todos"), 2)
    }

    func testPeopleFindsAPieceOfAHandleAndPutsItsStartFirst() {
        let members = ["vik@example.com", "jane@example.com", "kim@example.com"]
        let handles = ["vik@example.com": "vikroe", "jane@example.com": "janedoe", "kim@example.com": "kimvik"]
        let names = ["vik@example.com": "Vik", "jane@example.com": "Jane", "kim@example.com": "Kim"]
        let people = { (q: String) in
            MentionRank.people(q, members: members, handle: { handles[$0] ?? "" }, name: { names[$0] ?? "" })
        }
        XCTAssertEqual(people("ed"), ["jane@example.com"])
        XCTAssertEqual(people("doe"), ["jane@example.com"])
        XCTAssertEqual(people("vik"), ["vik@example.com", "kim@example.com"])
        XCTAssertEqual(people("k"), ["kim@example.com"])
        XCTAssertEqual(people("VÍK"), ["vik@example.com", "kim@example.com"])
        XCTAssertEqual(people(""), members)
    }
}
