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

    /// The table of decocms/chat scripts/composer.test.ts "mentionRank: the cases each client's port copies".
    func testThePortCases() {
        let jdoe = ("janedoe", "Jane", "jane@example.com")
        let carlos = ("carlos", "Carlos", "c@example.com")
        let joao = ("jsilva", "João Silva", "js@example.com")
        let soren = ("soren", "Søren Ørsted", "so@example.com")
        let cases: [(String, (String, String, String), Int?)] = [
            ("a-", carlos, nil), // `.`, `_` and `-` do not count toward the two characters
            ("j.", jdoe, 1),
            ("o.", jdoe, nil),
            ("oe", jdoe, 4),
            ("", jdoe, 0), // nothing typed: every row
            ("李", jdoe, nil), // typed text that folds to nothing: no row
            ("ø", soren, nil),
            ("joa\u{0303}o", joao, 2), // NFD typed, NFC name
            ("orsted", soren, nil), // `ø` is dropped, not folded to `o`
            ("rsted", soren, 2), // and it starts a word
            ("ørsted", soren, 2),
            ("ren", soren, 2),
        ]
        for (typed, row, want) in cases {
            XCTAssertEqual(MentionRank.rank(typed, handle: row.0, names: [row.1], email: row.2), want, typed)
        }
    }

    func testPeopleFindsAPieceOfAHandleAndPutsItsStartFirst() {
        // kim first: `vik` must sort vik (a handle start) above kim (a piece inside the handle).
        let members = [
            "me@example.com", "kim@example.com", "vik@example.com", "jane@example.com", "ann@example.com",
            "mary@example.com",
        ]
        let handles = [
            "me@example.com": "me", "vik@example.com": "vikroe", "jane@example.com": "janedoe",
            "kim@example.com": "kimvik", "ann@example.com": "ann-smith", "mary@example.com": "mary",
        ]
        let names = [
            "me@example.com": "Me", "vik@example.com": "Vik", "jane@example.com": "Jane",
            "kim@example.com": "Kim", "ann@example.com": "Ann", "mary@example.com": "Mary Smith",
        ]
        let people = { (q: String) in
            MentionRank.people(
                q, members: members, me: "me@example.com", handle: { handles[$0] ?? "" }, name: { names[$0] ?? "" }
            )
        }
        XCTAssertEqual(people("ed"), ["jane@example.com"])
        XCTAssertEqual(people("doe"), ["jane@example.com"])
        XCTAssertEqual(people("vik"), ["vik@example.com", "kim@example.com"])
        XCTAssertEqual(people("VÍK"), ["vik@example.com", "kim@example.com"])
        XCTAssertEqual(people("ik"), ["kim@example.com", "vik@example.com"], "a tie keeps the members' order")
        XCTAssertEqual(people("k"), ["kim@example.com"])
        XCTAssertEqual(people("k-"), ["kim@example.com"], "`-` does not count as a character")
        XCTAssertEqual(people("李"), [], "text that folds to nothing lists no one")
        // A word of the name (2, "Mary Smith") before a word of the handle (3, "ann-smith"), whatever the order.
        XCTAssertEqual(people("smi"), ["mary@example.com", "ann@example.com"])
        XCTAssertEqual(people(""), Array(members.dropFirst()), "you are not in your own list")
    }
}
