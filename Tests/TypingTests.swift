@testable import Deco
import XCTest

/// chat.typing-indicator (decocms/chat#1061): who types in the thread on screen, and what the composer sends.
@MainActor
final class TypingTests: XCTestCase {
    private func room() -> RoomModel {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(me: "gui@deco.cx", title: "R", messages: [],
                                        names: ["ana@x.com": "Ana", "bia@x.com": "Bia", "caio@x.com": "Caio"])))
        return model
    }

    func testSocketFramesParse() {
        let start = Data(#"{"jsonrpc":"2.0","method":"typingStart","params":{"by":"ana@x.com","thread":"main"}}"#.utf8)
        XCTAssertEqual(RoomEvent.parse(start), .typer(by: "ana@x.com", thread: "main", start: true))
        let end = Data(#"{"jsonrpc":"2.0","method":"typingEnd","params":{"by":"ana@x.com","thread":"e1"}}"#.utf8)
        XCTAssertEqual(RoomEvent.parse(end), .typer(by: "ana@x.com", thread: "e1", start: false))
    }

    func testLineNamesTypersOfThisThreadButNeverYou() {
        let model = room()
        XCTAssertNil(model.typingLine)
        model.apply(.typer(by: "gui@deco.cx", thread: "main", start: true))
        XCTAssertNil(model.typingLine, "you are shown typing")
        model.apply(.typer(by: "ana@x.com", thread: "other", start: true))
        XCTAssertNil(model.typingLine, "a typer of another thread is shown")
        model.apply(.typer(by: "ana@x.com", thread: "main", start: true))
        XCTAssertEqual(model.typingLine, String(localized: "\("Ana") está digitando…"))
        model.apply(.typer(by: "bia@x.com", thread: "main", start: true))
        XCTAssertEqual(model.typingLine, String(localized: "\("Ana") e \("Bia") estão digitando…"))
        model.apply(.typer(by: "caio@x.com", thread: "main", start: true))
        XCTAssertEqual(model.typingLine, String(localized: "Várias pessoas estão digitando…"))
        model.apply(.typer(by: "caio@x.com", thread: "main", start: false))
        model.apply(.message(Message(id: 9, author: "bia@x.com", ts: 0, text: "oi")))
        XCTAssertEqual(model.typingLine, String(localized: "\("Ana") está digitando…"), "a typingEnd or a new message doesn't end the typing")
    }

    func testComposerSendsStartAtMostEvery3sAndEndOnSend() async {
        let model = room()
        var sent: [String] = []
        model.sendTyping = { method, thread in sent.append("\(method) \(thread)") }
        model.draft = "o"
        model.draft = "oi"
        model.draft = "oi!"
        XCTAssertEqual(sent, ["typing.start main"], "typing.start sent on every keystroke")
        model.draft = ""
        XCTAssertEqual(sent, ["typing.start main", "typing.end main"], "emptying the field doesn't stop the typing")
        model.draft = "de novo"
        await model.send()
        XCTAssertEqual(sent.last, "typing.end main", "sending doesn't stop the typing")
    }
}
