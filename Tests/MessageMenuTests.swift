import XCTest

@testable import Deco

/// chat.message-actions as the web's Message.svelte: who may delete, who sees the history, and which message has a thread.
@MainActor
final class MessageMenuTests: XCTestCase {
    private func room(owner: String?) -> RoomModel {
        var book = Book(id: "r", title: "R", updatedAt: 0)
        book.owner = owner
        let model = RoomModel(book: book)
        model.apply(.state(RoomSnapshot(me: "a@x.com", messages: [], epics: [Epic(id: "e1", title: "T", fromMsg: 2)])))
        return model
    }

    private func message(_ id: Int, by author: String, edited: Bool = false, kind: String? = nil) -> Message {
        var m = Message(id: id, author: author, ts: 0, text: "x", kind: kind)
        m.edited = edited
        return m
    }

    func testOwnerDeletesAnyMessageButAThreadsFirst() {
        let owner = room(owner: "a@x.com")
        XCTAssertTrue(owner.canDelete(message(5, by: "b@x.com")), "the owner can't delete someone else's message")
        XCTAssertTrue(owner.canDelete(message(6, by: "a@x.com")))
        XCTAssertFalse(owner.canDelete(message(2, by: "a@x.com")), "a message that started a thread can be deleted")

        let member = room(owner: "c@x.com")
        XCTAssertFalse(member.canDelete(message(5, by: "b@x.com")), "a member can delete someone else's message")
        XCTAssertTrue(member.canDelete(message(6, by: "a@x.com")))
        XCTAssertFalse(member.canDelete(message(7, by: "a@x.com", kind: "agent")), "a member deletes their agent's message")
        var gone = message(8, by: "a@x.com")
        gone.deleted = true
        XCTAssertFalse(member.canDelete(gone))
    }

    func testHistoryIsTheOwnersOnly() {
        XCTAssertTrue(room(owner: "a@x.com").canSeeHistory(message(5, by: "b@x.com", edited: true)))
        XCTAssertFalse(room(owner: "a@x.com").canSeeHistory(message(5, by: "b@x.com")), "history on a message never edited")
        XCTAssertFalse(room(owner: "c@x.com").canSeeHistory(message(6, by: "a@x.com", edited: true)), "history for a member")
    }

    func testAMessageKnowsTheThreadItStarted() {
        let model = room(owner: nil)
        XCTAssertEqual(model.threadStarted(by: message(2, by: "a@x.com"))?.id, "e1")
        XCTAssertNil(model.threadStarted(by: message(3, by: "a@x.com")))
    }
}
