@testable import Deco
import XCTest

/// dms.group (decocms/chat#1094): a group conversation is an ordinary room with
/// `group: 1` on its /api/me row, listed and drawn with the DMs.
final class GroupTests: XCTestCase {
    func testMeRowWithGroupOneIsAGroupNotADM() throws {
        let json = #"""
        {"email":"gui@deco.cx","books":[
          {"id":"g1","title":"Ana, Bia","updated_at":1,"dm":0,"group":1,"members":"gui@deco.cx,ana@x.com,bia@x.com"},
          {"id":"r1","title":"Sala","updated_at":1,"dm":0},
          {"id":"d1","title":"Ana","updated_at":1,"dm":1,"members":"gui@deco.cx,ana@x.com"}
        ]}
        """#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        let byID = Dictionary(uniqueKeysWithValues: me.books.map { ($0.id, $0) })
        XCTAssertTrue(byID["g1"]!.isGroup)
        XCTAssertFalse(byID["g1"]!.isDM)
        XCTAssertTrue(byID["g1"]!.isConversation)
        XCTAssertFalse(byID["r1"]!.isGroup)
        XCTAssertFalse(byID["r1"]!.isConversation)
        XCTAssertFalse(byID["d1"]!.isGroup)
        XCTAssertTrue(byID["d1"]!.isConversation)
        XCTAssertEqual(byID["g1"]!.others(me: "gui@deco.cx"), ["ana@x.com", "bia@x.com"])
    }

    /// /api/archived sends `group` as a boolean.
    func testGroupAsABoolean() throws {
        let book = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"g","title":"x","dm":false,"group":true}"#.utf8))
        XCTAssertTrue(book.isGroup)
        let plain = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"r","title":"x","dm":false,"group":false}"#.utf8))
        XCTAssertFalse(plain.isGroup)
    }

    /// Apps ignore keys they don't know: a newer server must not break the list.
    func testUnknownKeysAreIgnored() throws {
        let json = #"""
        {"email":"a@x.com","future_field":{"x":[1,2]},"books":[
          {"id":"g","title":"x","group":1,"some_new_key":"v","another":[1]}
        ],"people":[{"email":"b@x.com","name":"B","avatar":null,"handle":"b"}]}
        """#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.books.first?.isGroup, true)
        XCTAssertEqual(me.people?.first?.email, "b@x.com")
        let result = try JSONDecoder().decode(GroupResult.self, from: Data(#"{"id":"g9","invited":["c@x.com"],"extra":1}"#.utf8))
        XCTAssertEqual(result, GroupResult(id: "g9", invited: ["c@x.com"]))
    }

    /// Groups never sit on the rail (your rooms, in your order): they go with the DMs.
    func testRailLeavesGroupsOut() {
        var group = Book(id: "g", title: "Ana, Bia", updatedAt: 0)
        group.isGroup = true
        let me = Me(email: "a@x.com", name: nil, books: [Book(id: "r", title: "Sala", updatedAt: 0), group])
        let ids = Rail.entries(me).map(\.id)
        XCTAssertEqual(ids, ["r"])
    }

    /// The list's second line keeps the author in a group ("Bia: …"), as in a room, not as in a DM.
    func testGroupPreviewNamesItsAuthor() {
        var group = Book(id: "g", title: "Ana, Bia", updatedAt: 0)
        group.isGroup = true
        group.lastBy = "bia@x.com"; group.lastByName = "Bia Souza"; group.lastText = "oi"
        XCTAssertEqual(group.preview(me: "a@x.com"), "Bia: oi")
    }

    /// /api/archived: DMs and groups go under "Conversas", the rest are rooms (web ArchivedPanel).
    func testArchiveSplitsConversationsFromRooms() throws {
        let json = #"""
        {"books":[
          {"id":"r","title":"Sala","archived_at":3,"dm":false,"group":false,"folder":null,"members":"a@x.com"},
          {"id":"g","title":"Ana, Bia","archived_at":2,"dm":false,"group":true},
          {"id":"d","title":"Caio","archived_at":1,"dm":1}
        ]}
        """#
        struct Result: Decodable { let books: [ArchivedRoom] }
        let all = try JSONDecoder().decode(Result.self, from: Data(json.utf8)).books
        let split = ArchivedRoom.split(all)
        XCTAssertEqual(split.rooms.map(\.id), ["r"])
        XCTAssertEqual(split.conversations.map(\.id), ["g", "d"])
    }
}
