import XCTest

@testable import Deco

/// documents.versions as the web's DocumentVersions.svelte: vN, who, "Ver na conversa", and the events of the doc on
/// screen only.
final class DocVersionsTests: XCTestCase {
    private let list = [DocVersion(id: 30, by: ["agent"], ts: 3000, size: 1, msg_id: 9),
                        DocVersion(id: 20, by: ["yjs", "gui@deco.cx"], ts: 2000, size: 1, msg_id: 5),
                        DocVersion(id: 10, by: ["tasks"], ts: 1000, size: 1, msg_id: 1)]

    func testNumberCountsFromTheOldest() {
        XCTAssertEqual(DocVersionText.number(of: 30, in: list), 3)
        XCTAssertEqual(DocVersionText.number(of: 10, in: list), 1)
        XCTAssertNil(DocVersionText.number(of: 99, in: list))
    }

    func testWhoNamesAgentsEditorAndTasks() {
        let who = DocVersionText.who(["agent", "gui@deco.cx"], name: { $0 == "gui@deco.cx" ? "Gui" : $0 })
        XCTAssertEqual(who, "Claude, Gui")
        XCTAssertTrue(["editor ao vivo", "live editor"].contains(DocVersionText.who(["yjs"], name: { $0 })))
        XCTAssertTrue(DocVersionText.label(list[0], in: list, name: { $0 }).hasPrefix("v3 · "))
    }

    /// The newest message of the doc's thread up to the version's message; that message when none is loaded.
    func testSeeInChatPicksTheMessageOfThatMoment() {
        let old = OldDoc(id: 20, epic: "", text: "", by: [], msgID: 5, ts: 0)
        let thread = [1, 4, 6].map { Message(id: $0, author: "a", ts: Double($0), text: "") }
        XCTAssertEqual(DocVersionText.chatMessage(for: old, in: thread), 4)
        XCTAssertEqual(DocVersionText.chatMessage(for: old, in: []), 5)
        XCTAssertEqual(DocVersionText.thread(of: old), RoomModel.main)
        XCTAssertNil(DocVersionText.chatMessage(for: OldDoc(id: 1, epic: "e", text: "", by: [], msgID: nil, ts: 0), in: thread))
    }

    func testDocVersionEventCarriesItsMessageAndAuthors() throws {
        let json = #"{"jsonrpc":"2.0","method":"docVersion","params":{"id":20,"epic":"e1","text":"# v","by":["agent"],"msg_id":5,"ts":2000}}"#
        guard case let .docVersion(old) = RoomEvent.parse(Data(json.utf8)) else { return XCTFail("not parsed") }
        XCTAssertEqual(old, OldDoc(id: 20, epic: "e1", text: "# v", by: ["agent"], msgID: 5, ts: 2000))
    }

    /// A list or a version of another doc (a late answer after switching threads) is not shown on this one.
    @MainActor
    func testOnlyTheDocOnScreenTakesVersions() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.docVersions(epic: "e1", versions: list))
        XCTAssertTrue(model.docVersions.isEmpty, "another doc's list shown on the room's doc")
        model.apply(.docVersions(epic: "", versions: list))
        XCTAssertEqual(model.docVersions.map(\.id), [30, 20, 10])
        model.apply(.docVersion(OldDoc(id: 20, epic: "e1", text: "x", by: [], msgID: nil, ts: 0)))
        XCTAssertNil(model.oldDoc)
        model.apply(.docVersion(OldDoc(id: 20, epic: "", text: "x", by: [], msgID: nil, ts: 0)))
        XCTAssertEqual(model.oldDoc?.id, 20)
    }

    /// Switching to another thread's doc drops the last doc's versions, so the pill never lists another doc's.
    @MainActor
    func testSwitchingDocsDropsItsVersions() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.docVersions(epic: "", versions: list))
        model.apply(.docVersion(OldDoc(id: 20, epic: "", text: "x", by: [], msgID: nil, ts: 0)))
        XCTAssertFalse(model.docVersions.isEmpty)
        model.open("e1")
        XCTAssertTrue(model.docVersions.isEmpty, "the room's doc's versions shown on e1's doc")
        XCTAssertNil(model.oldDoc)
    }

    /// Arquivos: the pin of a file is found by kind and ref; the line under the name says who, size and when.
    @MainActor
    func testFilePinAndByline() {
        let model = RoomModel(book: Book(id: "r", title: "R", updatedAt: 0))
        model.apply(.state(RoomSnapshot(pins: [Pin(id: "p1", kind: "file", ref: "f1", title: "a.png"),
                                               Pin(id: "p2", kind: "link", ref: "f2", title: nil)])))
        XCTAssertEqual(model.pin(ofFile: "f1")?.id, "p1")
        XCTAssertNil(model.pin(ofFile: "f2"), "a link pin taken for a file's")
        let file = Attachment(id: "f1", name: "a.png", type: "image/png", size: 2048, author: "gui@deco.cx", ts: 0)
        let line = FilesPane.byline(file, name: { _ in "Gui" })
        XCTAssertTrue(line.hasPrefix("Gui · "), line)
        XCTAssertFalse(line.hasSuffix(" · "), line)
    }
}
