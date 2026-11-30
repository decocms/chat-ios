import XCTest

@testable import Deco

final class ChatModelTests: XCTestCase {
    func testMeDecodesTheServersShape() throws {
        let json = #"""
        {"email":"a@x.com","name":"Ana","avatar":3,"dm":"dmabc123",
         "books":[{"id":"k3j9x2ab","title":"iOS","folder":null,"summary":null,"updated_at":1764500000000,
          "created_at":1760000000000,"icon":null,"busy_until":null,"position":0,"tint":null,"opened_at":1764499000000,
          "last_human_id":812,"last_agent_id":815,"read_id":810,"sandboxes_running":0,"members":"a@x.com,b@x.com","dm":0}],
         "friends":[],"waits":[],"v":"abc123"}
        """#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.email, "a@x.com")
        XCTAssertEqual(me.books.first?.title, "iOS")
        XCTAssertEqual(me.books.first?.isDM, false)
        XCTAssertEqual(me.books.first?.unread, .human(5))
    }

    /// The web's unread(): a person's line is a count, only agents' is a dot.
    func testUnreadFollowsTheWeb() {
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 12, lastAgentID: 10, readID: 10).unread, .human(2))
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 10, lastAgentID: 14, readID: 10).unread, .agent)
        XCTAssertEqual(Book(id: "a", title: "", updatedAt: 0, lastHumanID: 10, lastAgentID: 10, readID: 10).unread, .none)
    }
}

final class RoomEventTests: XCTestCase {
    private func frame(_ json: String) -> RoomEvent? { RoomEvent.parse(Data(json.utf8)) }

    func testStateFrameCarriesTitleAndMessages() {
        let event = frame(#"""
        {"jsonrpc":"2.0","method":"state","params":{"me":"a@x.com","book":{"title":"iOS"},"names":{"a@x.com":"Ana"},
         "messages":[{"id":815,"thread":"main","author":"a@x.com","ts":1764500000000,"text":"shipped","kind":"agent",
          "via":"Claude Opus 5.5","agent_name":"claude-2","tag":"done","reply_to":812,"files":[],"reactions":{"👍":["b@x.com"]}}],
         "epics":[],"members":["a@x.com"]}}
        """#)
        guard case let .state(title, me, messages, names) = event else { return XCTFail("not a state: \(String(describing: event))") }
        XCTAssertEqual(title, "iOS")
        XCTAssertEqual(me, "a@x.com")
        XCTAssertEqual(names["a@x.com"], "Ana")
        XCTAssertEqual(messages.first?.agentName, "claude-2")
        XCTAssertEqual(messages.first?.replyTo, 812)
        XCTAssertTrue(messages.first?.isAgent ?? false)
    }

    func testMessageEventAndEditAndReply() {
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msg","params":{"m":{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi"}}}"#),
                       .message(Message(id: 9, author: "b@x.com", ts: 1, text: "oi")))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msgEdit","params":{"id":9,"deleted":true}}"#),
                       .edited(id: 9, text: "", deleted: true))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-1","result":null}"#), .reply(id: "c-1", error: nil))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-2","error":{"code":-32000,"message":"não"}}"#), .reply(id: "c-2", error: "não"))
        XCTAssertNil(frame(#"{"jsonrpc":"2.0","method":"typing","params":{"who":"b"}}"#))
    }

    /// A message in another thread must not land in the main timeline, and a
    /// message seen twice (state, then the live event) shows once.
    @MainActor
    func testRoomModelKeepsMainThreadAndDedupes() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(title: "R", me: "a", messages: [Message(id: 1, author: "a", ts: 1, text: "x")], names: [:]))
        model.apply(.message(Message(id: 1, author: "a", ts: 1, text: "x")))
        model.apply(.message(Message(id: 2, thread: "e1", author: "a", ts: 2, text: "y")))
        model.apply(.message(Message(id: 3, author: "b", ts: 3, text: "z")))
        XCTAssertEqual(model.messages.map(\.id), [1, 3])
        model.apply(.edited(id: 3, text: "", deleted: true))
        XCTAssertEqual(model.messages.last?.text, "Mensagem apagada")
    }

    @MainActor
    func testAgentMessagesAreNamedAsTheirPersonsAgent() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(title: nil, me: nil, messages: [], names: ["gui@deco.cx": "Gui"]))
        XCTAssertEqual(model.name(of: Message(id: 1, author: "gui@deco.cx", ts: 0, text: "", kind: "agent", agentName: "claude-2")),
                       "claude-2 de Gui")
        XCTAssertEqual(model.name(of: Message(id: 2, author: "ana@x.com", ts: 0, text: "")), "ana")
    }
}
