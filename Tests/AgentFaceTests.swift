@testable import Deco
import XCTest

/// Agents' own pictures (GET /api/books/:id/agent-avatar/:agent) and channel bots (chat.channel-bots).
@MainActor
final class AgentFaceTests: XCTestCase {
    func testRosterGivesVersionsOnlyForAgentsWithAPicture() throws {
        let json = #"{"roster":[{"email":"gui@deco.cx","name":"claude","agent_id":"a_1","avatar":7},{"email":"gui@deco.cx","name":"codex","agent_id":"a_2","avatar":null}],"roster_removed":[{"email":"x@y.com","name":"old","agent_id":"a_3","avatar":2}]}"#
        let roster = try JSONDecoder().decode(AgentRoster.self, from: Data(json.utf8))
        XCTAssertEqual(roster.avatars, ["a_1": 7, "a_3": 2])
    }

    func testAgentPicturePathOnlyWithAVersion() {
        let model = RoomModel(book: Book(id: "r1", title: "R", updatedAt: 0))
        var message = Message(id: 1, author: "gui@deco.cx", ts: 0, text: "oi", kind: "agent", agentName: "claude")
        message.agentID = "a_1"
        XCTAssertNil(model.agentPicturePath(message), "a picture asked for an agent the roster gives none")
        model.agentAvatars = ["a_1": 7]
        XCTAssertEqual(model.agentPicturePath(message), "/api/books/r1/agent-avatar/a_1?v=7")
        var person = Message(id: 2, author: "gui@deco.cx", ts: 0, text: "oi")
        person.agentID = "a_1"
        XCTAssertNil(model.agentPicturePath(person), "a person's message drawn with an agent's picture")
    }

    func testChannelBotIsABotWithItsNameAndPicture() {
        let model = RoomModel(book: Book(id: "r1", title: "R", updatedAt: 0))
        var bot = Message(id: 3, author: "bot-0123456789abcdef@channel.invalid", ts: 0, text: "deploy ok", kind: "agent", agentName: "Slack")
        bot.agentKind = "channel"
        XCTAssertTrue(bot.isBot)
        XCTAssertEqual(model.name(of: bot), "Slack", "a channel bot named as a person's agent")
        XCTAssertEqual(bot.botPicturePath(room: "r1"), "/api/books/r1/bot-avatar/0123456789abcdef")
        var hook = Message(id: 4, author: "hook@x.invalid", ts: 0, text: "build", kind: "agent", agentName: "CI")
        hook.agentKind = "webhook"
        hook.agentID = "a_h"
        XCTAssertEqual(hook.botPicturePath(room: "r1"), "/api/books/r1/hook-avatar/a_h")
    }
}
