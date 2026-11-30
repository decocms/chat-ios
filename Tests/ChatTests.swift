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

    func testStateFrameCarriesTitleMessagesAndThreads() {
        let event = frame(#"""
        {"jsonrpc":"2.0","method":"state","params":{"me":"a@x.com","book":{"title":"iOS"},"names":{"a@x.com":"Ana"},
         "messages":[{"id":815,"thread":"main","author":"a@x.com","ts":1764500000000,"text":"shipped","kind":"agent",
          "via":"Claude Opus 5.5","agent_name":"claude-2","tag":"done","reply_to":812,"files":[],"reactions":{"👍":["b@x.com"]}}],
         "epics":[{"id":"e1","title":"Login","tasks":[{"id":"t1","title":"x","done":true,"status":"done","owner":null}],
          "owner":"a@x.com","status":null,"created":5}],
         "members":["a@x.com","b@x.com"],"online":["a@x.com"],"unread":["e1"],"full":["main"],"avatars":{"a@x.com":3}}}
        """#)
        guard case let .state(snapshot) = event else { return XCTFail("not a state: \(String(describing: event))") }
        XCTAssertEqual(snapshot.book?.title, "iOS")
        XCTAssertEqual(snapshot.messages.first?.agentName, "claude-2")
        XCTAssertEqual(snapshot.messages.first?.reactions["👍"], ["b@x.com"])
        XCTAssertEqual(snapshot.epics?.first?.tasksDone, 1)
        XCTAssertEqual(snapshot.unread, ["e1"])
        XCTAssertEqual(snapshot.avatars?["a@x.com"], 3)
    }

    func testLiveEvents() {
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msg","params":{"m":{"id":9,"thread":"main","author":"b@x.com","ts":1,"text":"oi"}}}"#),
                       .message(Message(id: 9, author: "b@x.com", ts: 1, text: "oi")))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msgEdit","params":{"id":9,"text":"","deleted":1764500000000}}"#),
                       .edited(id: 9, text: "", deleted: true))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"msgEdit","params":{"id":9,"text":"novo","edited":1}}"#),
                       .edited(id: 9, text: "novo", deleted: false))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"reactions","params":{"id":9,"reactions":{"🎉":["a"]}}}"#),
                       .reactions(id: 9, reactions: ["🎉": ["a"]]))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"older","params":{"thread":"e1","messages":[],"more":false}}"#),
                       .older(thread: "e1", messages: [], more: false))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","method":"me","params":{"book":"x"}}"#), .meChanged)
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-1","result":null}"#), .reply(id: "c-1", error: nil))
        XCTAssertEqual(frame(#"{"jsonrpc":"2.0","id":"c-2","error":{"code":-32000,"message":"não"}}"#), .reply(id: "c-2", error: "não"))
        XCTAssertNil(frame(#"{"jsonrpc":"2.0","method":"typing","params":{"who":"b"}}"#))
    }

    /// Each thread shows only its own lines; a message seen twice (state, then
    /// live) shows once; news in another thread marks that thread unread.
    @MainActor
    func testThreadsKeepTheirOwnMessagesAndUnread() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(me: "a", messages: [Message(id: 1, author: "a", ts: 1, text: "x")])))
        model.apply(.message(Message(id: 1, author: "a", ts: 1, text: "x")))
        model.apply(.message(Message(id: 2, thread: "e1", author: "b", ts: 2, text: "y")))
        model.apply(.message(Message(id: 3, author: "b", ts: 3, text: "z")))
        XCTAssertEqual(model.messages.map(\.id), [1, 3])
        XCTAssertEqual(model.unreadThreads, ["e1"])
        model.open("e1")
        XCTAssertEqual(model.messages.map(\.id), [2])
        XCTAssertTrue(model.unreadThreads.isEmpty)
        model.apply(.edited(id: 2, text: "", deleted: true))
        XCTAssertTrue(model.messages.first?.deleted ?? false)
    }

    /// A reconnect's snapshot must not drop the older pages already scrolled in.
    @MainActor
    func testReconnectKeepsOlderPages() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.older(thread: "main", messages: [Message(id: 1, author: "a", ts: 1, text: "old")], more: false))
        model.apply(.state(RoomSnapshot(messages: [Message(id: 50, author: "a", ts: 50, text: "new")])))
        XCTAssertEqual(model.messages.map(\.id), [1, 50])
    }

    @MainActor
    func testAgentMessagesAreNamedAsTheirPersonsAgent() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(names: ["gui@deco.cx": "Gui"])))
        XCTAssertEqual(model.name(of: Message(id: 1, author: "gui@deco.cx", ts: 0, text: "", kind: "agent", agentName: "claude-2")),
                       "claude-2 de Gui")
        XCTAssertEqual(model.name(of: Message(id: 2, author: "ana@x.com", ts: 0, text: "")), "ana")
    }
}

final class MarkdownTests: XCTestCase {
    func testBlocks() {
        let blocks = MarkdownBlock.parse("# Plano\nprimeiro **passo**\n- um\n2. dois\n> citação\n```\nmake loop\n```\n| a | b |\n| 1 | 2 |")
        XCTAssertEqual(blocks, [
            .heading("Plano"), .paragraph("primeiro **passo**"), .bullet("um", marker: "•"), .bullet("dois", marker: "2."),
            .quote("citação"), .code("make loop"), .code("| a | b |\n| 1 | 2 |"),
        ])
    }

    func testUnclosedFenceKeepsItsCode() {
        XCTAssertEqual(MarkdownBlock.parse("```\nx"), [.code("x")])
    }
}

final class RoomIconTests: XCTestCase {
    func testIconPathFollowsTheWeb() throws {
        let book = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"k3j9x2ab","title":"iOS","icon":1796074475981}"#.utf8))
        XCTAssertEqual(book.iconPath, "/api/books/k3j9x2ab/icon?v=1796074475981")
        let plain = try JSONDecoder().decode(Book.self, from: Data(#"{"id":"k","title":"x","icon":null}"#.utf8))
        XCTAssertNil(plain.iconPath)
    }
}
