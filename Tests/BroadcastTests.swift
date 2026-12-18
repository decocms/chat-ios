@testable import Deco
import XCTest

/// Broadcasts ("Comunicados", decocms/chat#1380, #1381), the recipient's side: the thread's `broadcast`, the `c` wait's
/// line, the card's state, the done line, and the "Marcar como feito" command.
@MainActor
final class BroadcastTests: XCTestCase {
    private func thread(mode: String = "done", due: String? = "2026-12-18", owner: String? = "gui@deco.cx",
                        done: Bool = false, status: String? = nil) -> Epic {
        var epic = Epic(id: "bc1", title: "Atualizar o cadastro",
                        tasks: [Epic.Task(id: "t1", title: "Atualizar o cadastro", done: done, owner: owner)],
                        owner: nil, status: status, done: done, fromMsg: 1)
        epic.broadcast = Broadcast(mode: mode, due: due, sender: "ana@x.com")
        return epic
    }

    private func wait(_ ref: String, _ text: String, name: String? = "Ana Souza") -> Me.Wait {
        Me.Wait(book_id: "dm1", room: nil, ref: ref, thread: "bc1", topic: "Atualizar o cadastro", author: "ana@x.com",
                author_name: name, text: text, ts: 0)
    }

    // MARK: The thread's broadcast (shared/room.ts EpicSchema)

    func testBroadcastIsReadFromTheWireAndAWrongShapeIsNone() throws {
        let json = #"""
        [{"id":"bc1","title":"T","owner":null,"tasks":[{"id":"t1","title":"T","done":false,"owner":"gui@deco.cx"}],
          "broadcast":{"mode":"ack","due":null,"sender":"ana@x.com"}},
         {"id":"bc2","title":"U","broadcast":{"mode":3}},
         {"id":"e3","title":"V"}]
        """#
        let epics = try JSONDecoder().decode([Epic].self, from: Data(json.utf8))
        XCTAssertEqual(epics[0].broadcast, Broadcast(mode: "ack", due: nil, sender: "ana@x.com"))
        XCTAssertEqual(epics[0].broadcast?.kind, .ack)
        XCTAssertNil(epics[1].broadcast, "a wrong shape is no broadcast, and the thread still loads")
        XCTAssertNil(epics[2].broadcast)
        // The room cache keeps it.
        let again = try JSONDecoder().decode([Epic].self, from: JSONEncoder().encode(epics))
        XCTAssertEqual(again[0].broadcast, epics[0].broadcast)
    }

    func testAnyModeButAckIsDone() {
        XCTAssertEqual(Broadcast.mode("ack"), .ack)
        XCTAssertEqual(Broadcast.mode("done"), .done)
        XCTAssertEqual(Broadcast.mode("later"), .done)
        XCTAssertEqual(Broadcast.mode(nil), .done)
    }

    // MARK: The c wait (shared/broadcast.ts broadcastWait)

    func testTheCWaitIsReadBack() {
        XCTAssertEqual(Broadcast.wait(wait("ct1", "done|2026-12-19"))?.mode, .done)
        XCTAssertEqual(Broadcast.wait(wait("ct1", "done|2026-12-19"))?.due, "2026-12-19")
        XCTAssertEqual(Broadcast.wait(wait("ct1", "ack|"))?.mode, .ack)
        XCTAssertNil(Broadcast.wait(wait("ct1", "ack|"))?.due ?? nil, "no due day")
        XCTAssertNil(Broadcast.wait(wait("ct1", "done|2026-02-30"))?.due ?? nil, "not a day")
        XCTAssertNil(Broadcast.wait(wait("ct1", "done|amanhã"))?.due ?? nil, "not a day")
        XCTAssertNil(Broadcast.wait(wait("m12", "done|2026-12-19")), "an ask is no broadcast")
        XCTAssertNil(Broadcast.wait(wait("e1", "review|3/3")), "an open thread is no broadcast")
    }

    func testDueDayAsTheWebShowsIt() {
        XCTAssertEqual(Broadcast.dueLabel("2026-12-18", english: false), "sex., 18/12")
        XCTAssertEqual(Broadcast.dueLabel("2026-12-18", english: true), "Fri, 12/18")
        XCTAssertEqual(Broadcast.dueLabel("2027-01-03", english: false), "dom., 03/01")
        XCTAssertEqual(Broadcast.dueLabel("depois", english: false), "depois", "not a day: as it is")
    }

    func testTheWaitsLineNamesTheSenderAndTheDueDay() {
        let due = Broadcast.dueLabel("2026-12-19", english: false)
        XCTAssertEqual(Broadcast.waitLabel(wait("ct1", "done|2026-12-19"), english: false),
                       String(localized: "Comunicado de \("Ana Souza")") + " · " + String(localized: "prazo \(due)"))
        XCTAssertEqual(Broadcast.waitLabel(wait("ct1", "ack|"), english: false), String(localized: "Comunicado de \("Ana Souza")"))
        XCTAssertEqual(Broadcast.waitLabel(wait("ct1", "ack|", name: nil), english: false), String(localized: "Comunicado de \("ana")"),
                       "no name: the email's first part")
        XCTAssertNil(Broadcast.waitLabel(wait("m12", "Pode revisar?")), "never the label of another wait")
    }

    // MARK: The card (web broadcastCardState) and the done line (web broadcastDoneLine)

    func testTheCardKnowsWhoseButtonItIs() {
        let mine = Broadcast.card(thread(), me: "Gui@Deco.cx")
        XCTAssertEqual(mine?.mine, true)
        XCTAssertEqual(mine?.done, false)
        XCTAssertEqual(mine?.recipient, "gui@deco.cx")
        XCTAssertEqual(mine?.sender, "ana@x.com")
        XCTAssertEqual(mine?.due, "2026-12-18")
        XCTAssertEqual(Broadcast.card(thread(), me: "ana@x.com")?.mine, false, "the sender sees it, without the button")
        XCTAssertEqual(Broadcast.card(thread(), me: nil)?.mine, false)
        XCTAssertEqual(Broadcast.card(thread(owner: nil), me: "gui@deco.cx")?.mine, false, "no recipient: nobody's")
        XCTAssertNil(Broadcast.card(Epic(id: "e1", title: "Login"), me: "gui@deco.cx"), "not a broadcast")
        XCTAssertNil(Broadcast.card(thread(due: "2026-02-30"), me: nil)?.due ?? nil, "a bad due day is none")
    }

    func testDoneIsTheThreadOrItsTask() {
        XCTAssertEqual(Broadcast.card(thread(status: "done"), me: nil)?.done, true)
        XCTAssertEqual(Broadcast.card(thread(done: true), me: nil)?.done, true)
        XCTAssertEqual(Broadcast.card(thread(status: "doing"), me: nil)?.done, false)
    }

    func testTheDoneLineNamesTheRecipient() {
        let name: (String) -> String = { $0 == "gui@deco.cx" ? "Gui" : $0 }
        XCTAssertEqual(Broadcast.doneLine(thread(status: "done"), name: name), String(localized: "\("Gui") fez isso"))
        XCTAssertEqual(Broadcast.doneLine(thread(mode: "ack", status: "done"), name: name), String(localized: "\("Gui") está ciente"))
        XCTAssertNil(Broadcast.doneLine(thread(), name: name), "not done: no line")
        XCTAssertNil(Broadcast.doneLine(Epic(id: "e1", title: "Login", status: "done"), name: name), "not a broadcast")
    }

    // MARK: Marcar como feito

    private func room(answer: @escaping (String) throws -> Void = { _ in }) -> (RoomModel, Box) {
        let model = RoomModel(book: Book(id: "dm1", title: "", updatedAt: 0), thread: "bc1")
        model.apply(.state(RoomSnapshot(me: "gui@deco.cx", title: "", messages: [], epics: [thread()],
                                        members: ["gui@deco.cx", "ana@x.com"])))
        let box = Box()
        model.request = { method, params in
            box.sent.append((method, params))
            try answer(method)
        }
        return (model, box)
    }

    final class Box { var sent: [(String, [String: Any])] = [] }

    func testMarkingDoneSendsEpicStatusViaBroadcastAndShowsItDone() async {
        let (model, box) = room()
        await model.markBroadcastDone("bc1")
        XCTAssertEqual(box.sent.map { $0.0 }, ["epic.status"])
        XCTAssertEqual(box.sent[0].1["id"] as? String, "bc1")
        XCTAssertEqual(box.sent[0].1["status"] as? String, "done")
        XCTAssertEqual(box.sent[0].1["via"] as? String, "broadcast")
        XCTAssertEqual(model.epic.flatMap { Broadcast.card($0, me: model.me) }?.done, true)
        XCTAssertNotNil(model.epic?.broadcast, "the thread still says what it was")
    }

    func testARefusalBringsTheButtonBack() async {
        let (model, _) = room { _ in throw SocketError.refused("refused") }
        await model.markBroadcastDone("bc1")
        XCTAssertEqual(model.epic.flatMap { Broadcast.card($0, me: model.me) }?.done, false)
        XCTAssertEqual(model.notice, String(localized: "Não deu certo. Tente de novo."))
    }
}
