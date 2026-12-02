@testable import Deco
import XCTest

/// inbox.workspace: which thing an Inbox item opens on (web itemArtifact.ts).
final class ItemArtifactTests: XCTestCase {
    private func file(_ id: String, _ name: String, ts: Double) -> Attachment {
        Attachment(id: id, name: name, type: name.hasSuffix(".html") ? "text/html" : "application/pdf", size: 1, author: "a@x", ts: ts)
    }

    private func message(_ id: Int, _ text: String, files: [Message.File] = []) -> Message {
        Message(id: id, author: "a@x", ts: Double(id), text: text, files: files)
    }

    private let files = [
        Attachment(id: "d1", name: "deck.pdf", type: "application/pdf", size: 1, author: "a@x", ts: 1),
        Attachment(id: "p1", name: "apps/placar.html", type: "text/html", size: 1, author: "a@x", ts: 2),
        Attachment(id: "p2", name: "apps/placar.html", type: "text/html", size: 1, author: "a@x", ts: 3),
    ]

    func testTheAskedMessagesOwnFileFirstThenTheAppItNames() {
        let messages = [message(1, "olha o [[app:room/placar]]"), message(2, "e o deck", files: [.init(id: "d1", name: "deck.pdf", type: "application/pdf")])]
        XCTAssertEqual(ItemArtifact.find(focus: 2, messages: messages, files: files, doc: nil), .file(files[0]))
        // An app named in the text opens its newest version.
        XCTAssertEqual(ItemArtifact.find(focus: 1, messages: messages, files: files, doc: nil), .file(files[2]))
    }

    func testElseTheNewestAroundItElseTheDocWhenItTalksAboutIt() {
        let messages = [message(1, "apps/placar.html pronto"), message(2, "pode revisar?")]
        XCTAssertEqual(ItemArtifact.find(focus: 2, messages: messages, files: files, doc: nil), .file(files[2]))
        let plain = [message(1, "oi"), message(2, "revisa o doc?")]
        XCTAssertEqual(ItemArtifact.find(focus: 2, messages: plain, files: files, doc: "# Plano"), .doc)
        XCTAssertNil(ItemArtifact.find(focus: 2, messages: plain, files: files, doc: ""))
        XCTAssertNil(ItemArtifact.find(focus: 1, messages: plain, files: files, doc: "# Plano"))
    }
}
