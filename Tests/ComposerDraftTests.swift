@testable import Deco
import XCTest

/// composer.app-reference + composer.drafts.
@MainActor
final class ComposerDraftTests: XCTestCase {
    func testAnAppDraftFillsTheFieldAndQuotesBecomeChips() throws {
        let compose: [String: Any] = ["deco-chat/compose": true]
        let draft = try XCTUnwrap(AppHost.appDraft([
            ["type": "text", "text": "  veja isto", "_meta": compose],
            ["type": "text", "text": "slide 3: receita", "_meta": ["deco-chat/compose": "true", "deco-chat/reference": ["label": "  Deck \n Q4 "]]],
        ]))
        XCTAssertEqual(draft.text, "veja isto")
        XCTAssertEqual(draft.quotes.map(\.label), ["Deck Q4"])
        XCTAssertEqual(draft.quotes.first?.text, "slide 3: receita")
        // Not every block asks for a draft: it's a post (asks Permitir first).
        XCTAssertNil(AppHost.appDraft([["type": "text", "text": "oi", "_meta": compose], ["type": "text", "text": "x"]]))
        XCTAssertNil(AppHost.appDraft([]))
    }

    func testDraftsStoreKeepsOnlyText() {
        let room = "test-\(UUID().uuidString)"
        Drafts.save(room: room, ["main": "oi", "e1": "  "])
        XCTAssertEqual(Drafts.load(room: room), ["main": "oi"])
        Drafts.save(room: room, [:])
        XCTAssertEqual(Drafts.load(room: room), [:])
    }

    func testADraftInAThreadThatIsGoneIsAnOrphan() {
        let model = RoomModel(book: Book(id: "r", title: "r", updatedAt: 0))
        model.apply(.state(RoomSnapshot(messages: [], epics: [Epic(id: "e1", title: "viva")])))
        model.open("e1"); model.draft = "na viva"
        model.open("gone"); model.draft = "na removida"
        model.open(RoomModel.main)
        XCTAssertEqual(model.orphanDrafts.map(\.thread), ["gone"])
        model.discardDraft("gone")
        XCTAssertTrue(model.orphanDrafts.isEmpty)
        Drafts.save(room: "r", [:])
    }
}
