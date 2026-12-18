@testable import Deco
import XCTest

/// room-sidebar.kill-thread and room-shell.rename-thread (decocms/chat#1131, #1121): who may delete or rename a
/// thread, what a rename saves, what the room is sent, and the thread list the room pushes (epicsPatch).
@MainActor
final class ThreadKillRenameTests: XCTestCase {
    private func epic(_ id: String, _ title: String = "T", owner: String? = nil, canKill: [String]? = nil) -> Epic {
        var epic = Epic(id: id, title: title, owner: owner)
        epic.canKill = canKill
        return epic
    }

    /// A room as gui@deco.cx sees it, with every command recorded and answered by `answer`.
    private func room(thread: String = RoomModel.main, epics: [Epic]? = nil,
                      answer: @escaping (String) throws -> Void = { _ in }) -> (RoomModel, Box) {
        let model = RoomModel(book: Book(id: "r", title: "Sala", updatedAt: 0), thread: thread)
        model.apply(.state(RoomSnapshot(me: "gui@deco.cx", title: "Sala", messages: [],
                                        epics: epics ?? [epic("a", "Login", owner: "gui@deco.cx"),
                                                         epic("b", "Ícone", owner: "rafael@deco.cx"),
                                                         epic("c", "Testes", owner: "gui@deco.cx")],
                                        members: ["gui@deco.cx", "rafael@deco.cx"])))
        let box = Box()
        model.request = { [weak model] method, params in
            box.sent.append(Sent(method: method, params: params, shown: model?.epics.map(\.id) ?? []))
            try answer(method)
        }
        return (model, box)
    }

    final class Box { var sent: [Sent] = [] }
    struct Sent {
        let method: String
        let params: [String: Any]
        /// The threads drawn when it was sent: an optimistic change is already there.
        let shown: [String]
    }

    // MARK: Who may delete (shared/threadKill.ts canKillThread)

    func testWhoMayDeleteIsTheWebsCanKillThread() {
        let listed = epic("a", owner: "ana@x.com", canKill: ["gui@deco.cx", "ana@x.com"])
        XCTAssertTrue(Epic.canKill(listed, me: "gui@deco.cx"), "can_kill: you are in it")
        XCTAssertFalse(Epic.canKill(listed, me: "rafael@deco.cx"), "can_kill: you are not in it")
        XCTAssertTrue(Epic.canKill(listed, me: "Gui@Deco.CX"), "can_kill: your email in capitals")
        XCTAssertFalse(Epic.canKill(epic("a", owner: "gui@deco.cx", canKill: []), me: "gui@deco.cx"),
                       "an empty can_kill is nobody, not the owner")
        XCTAssertFalse(Epic.canKill(epic("a", owner: "gui@deco.cx", canKill: ["ana@x.com"]), me: "gui@deco.cx"),
                       "with can_kill, the owner alone does not count")

        XCTAssertTrue(Epic.canKill(epic("a", owner: "gui@deco.cx"), me: "gui@deco.cx"), "no can_kill: you own it")
        XCTAssertTrue(Epic.canKill(epic("a", owner: "Gui@Deco.cx"), me: "gui@DECO.cx"), "no can_kill: owner in capitals")
        XCTAssertFalse(Epic.canKill(epic("a", owner: "rafael@deco.cx"), me: "gui@deco.cx"), "no can_kill: someone else owns it")
        XCTAssertFalse(Epic.canKill(epic("a", owner: nil), me: "gui@deco.cx"), "no can_kill: no owner")
        XCTAssertFalse(Epic.canKill(epic("a", owner: "agent"), me: "agent"), "an owner that is no email is nobody")

        XCTAssertFalse(Epic.canKill(epic("a", owner: "gui@deco.cx"), me: ""), "no email of yours")
        XCTAssertFalse(Epic.canKill(epic("a", owner: "gui@deco.cx"), me: nil), "no email of yours")
        XCTAssertFalse(Epic.canKill(epic("a", owner: nil, canKill: [""]), me: ""), "no email of yours, even listed")
    }

    func testCanKillIsReadFromTheWire() throws {
        let json = #"[{"id":"a","title":"T","owner":"ana@x.com","can_kill":["gui@deco.cx"]},{"id":"b","title":"U","owner":"gui@deco.cx"}]"#
        let epics = try JSONDecoder().decode([Epic].self, from: Data(json.utf8))
        XCTAssertEqual(epics[0].canKill, ["gui@deco.cx"])
        XCTAssertNil(epics[1].canKill)
        XCTAssertTrue(Epic.canKill(epics[0], me: "gui@deco.cx"))
        XCTAssertFalse(Epic.canKill(epics[0], me: "ana@x.com"), "the owner outside can_kill")
        // The room cache keeps it.
        let again = try JSONDecoder().decode([Epic].self, from: JSONEncoder().encode(epics))
        XCTAssertEqual(again[0].canKill, ["gui@deco.cx"])
    }

    // MARK: Who may rename (web threadActions.ts canRenameThread)

    func testWhoMayRename() {
        let epics = [epic("a"), epic("call")]
        let members = ["gui@deco.cx", "rafael@deco.cx"]
        XCTAssertFalse(RoomModel.canRename(thread: "main", me: "gui@deco.cx", members: members, epics: epics), "main")
        XCTAssertFalse(RoomModel.canRename(thread: "call", me: "gui@deco.cx", members: members, epics: epics), "the call's chat")
        XCTAssertFalse(RoomModel.canRename(thread: "a", me: "ana@x.com", members: members, epics: epics), "not a member")
        XCTAssertFalse(RoomModel.canRename(thread: "a", me: nil, members: members, epics: epics), "nobody")
        XCTAssertFalse(RoomModel.canRename(thread: "zz", me: "gui@deco.cx", members: members, epics: epics), "no such thread")
        XCTAssertTrue(RoomModel.canRename(thread: "a", me: "gui@deco.cx", members: members, epics: epics), "a member, a thread")
        XCTAssertTrue(RoomModel.canRename(thread: "a", me: "rafael@deco.cx", members: members, epics: epics),
                      "any member, not only its owner")
    }

    // MARK: What a rename saves (web threadActions.ts renamedTitle)

    func testWhatARenameSaves() {
        XCTAssertNil(RoomModel.renamedTitle("", shown: "Login"), "empty")
        XCTAssertNil(RoomModel.renamedTitle("   \n ", shown: "Login"), "only spaces")
        XCTAssertNil(RoomModel.renamedTitle("Login", shown: "Login"), "the title shown")
        XCTAssertNil(RoomModel.renamedTitle("  Login ", shown: "Login"), "the title shown, spaces around")
        XCTAssertNil(RoomModel.renamedTitle("Login", shown: " Login  "), "the title shown has spaces around")
        XCTAssertEqual(RoomModel.renamedTitle("  Login novo  ", shown: "Login"), "Login novo", "a new title goes trimmed")
    }

    func testTheFieldKeeps200() {
        XCTAssertEqual(RoomModel.clamped(String(repeating: "a", count: 250)).count, 200)
        XCTAssertEqual(RoomModel.clamped(String(repeating: "a", count: 200)).count, 200)
        XCTAssertEqual(RoomModel.clamped("curto"), "curto")
        // Counted as the web's maxlength (UTF-16), never cutting a character in half.
        let emoji = RoomModel.clamped(String(repeating: "😀", count: 150))
        XCTAssertEqual(emoji.utf16.count, 200)
        XCTAssertEqual(emoji, String(repeating: "😀", count: 100))
    }

    // MARK: Deletar thread

    func testDeleteFromTheRowHidesItAtOnceAndSendsKillViaMenu() async {
        let (model, box) = room()
        await model.killThread("c", via: "menu")
        XCTAssertEqual(box.sent.map(\.method), ["epic.kill"])
        XCTAssertEqual(box.sent[0].params["id"] as? String, "c")
        XCTAssertEqual(box.sent[0].params["via"] as? String, "menu")
        XCTAssertEqual(box.sent[0].shown, ["a", "b"], "the row was still there while the room answered")
        XCTAssertEqual(model.epics.map(\.id), ["a", "b"])
        XCTAssertEqual(model.notice, String(localized: "Thread deletada"))
        XCTAssertEqual(model.noticeUndo?.thread, "c", "no Desfazer")
        XCTAssertTrue(model.noticeOfKill, "the thread sheet wouldn't show it")
        XCTAssertEqual(model.thread, RoomModel.main)
    }

    func testDeletingTheOpenThreadGoesToMainAndSendsViaHeader() async {
        let (model, box) = room(thread: "a")
        XCTAssertEqual(model.thread, "a")
        await model.killThread("a", via: "header")
        XCTAssertEqual(model.thread, RoomModel.main, "the killed thread stayed on screen")
        XCTAssertEqual(box.sent.first?.params["via"] as? String, "header")
        XCTAssertFalse(model.epics.contains { $0.id == "a" })
    }

    func testOnlyWhoMayDeleteSendsIt() async {
        let (model, box) = room()
        XCTAssertFalse(model.canKill(model.epics[1]), "Rafael's thread")
        XCTAssertTrue(model.canKill(model.epics[0]))
        await model.killThread("b", via: "menu")
        XCTAssertTrue(box.sent.isEmpty, "killed a thread you can't")
        XCTAssertEqual(model.epics.map(\.id), ["a", "b", "c"])
        XCTAssertNil(model.notice)
    }

    func testARefusedDeleteComesBackWithItsError() async {
        for refusal in [SocketError.refused("unknown epic"), .refused("desconectado"), .offline] {
            let (model, _) = room(answer: { if $0 == "epic.kill" { throw refusal } })
            await model.killThread("c", via: "menu")
            XCTAssertEqual(model.epics.map(\.id), ["a", "b", "c"], "the row didn't come back (\(refusal))")
            XCTAssertEqual(model.notice, String(localized: "Não deu pra deletar a thread. Tente de novo."))
            XCTAssertNil(model.noticeUndo, "Desfazer on a thread that wasn't deleted")
        }
    }

    func testADeleteWithNoAnswerInTimeStands() async {
        let (model, _) = room(answer: { if $0 == "epic.kill" { throw SocketError.unconfirmed } })
        await model.killThread("c", via: "menu")
        XCTAssertEqual(model.epics.map(\.id), ["a", "b"], "it may have landed: the row stays gone")
        XCTAssertEqual(model.notice, String(localized: "Thread deletada"))
    }

    func testUndoSendsRestoreAndTheThreadComesBackWithTheRoomsList() async {
        let (model, box) = room()
        await model.killThread("c", via: "menu")
        // The room drops it.
        model.apply(.epicsPatch(changed: [], order: ["a", "b"]))
        await model.undoKill()
        XCTAssertEqual(box.sent.map(\.method), ["epic.kill", "epic.restore"])
        XCTAssertEqual(box.sent[1].params["id"] as? String, "c")
        XCTAssertEqual(model.notice, String(localized: "Thread de volta"))
        XCTAssertNil(model.noticeUndo)
        XCTAssertEqual(model.thread, RoomModel.main, "Desfazer reopened the thread")
        XCTAssertEqual(model.epics.map(\.id), ["a", "b"], "back before the room said so")
        model.apply(.epicsPatch(changed: [epic("c", "Testes", owner: "gui@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.epics.map(\.id), ["a", "b", "c"], "the room's list didn't bring it back")
    }

    func testUndoBeforeTheRoomAnsweredShowsItAgain() async {
        let (model, _) = room()
        await model.killThread("c", via: "menu")
        await model.undoKill()
        XCTAssertEqual(model.epics.map(\.id), ["a", "b", "c"])
    }

    func testARefusedUndoSaysSo() async {
        let (model, _) = room(answer: { if $0 == "epic.restore" { throw SocketError.refused("unknown epic") } })
        await model.killThread("c", via: "menu")
        model.apply(.epicsPatch(changed: [], order: ["a", "b"]))
        await model.undoKill()
        XCTAssertEqual(model.notice, String(localized: "Não deu pra desfazer. Tente de novo."))
        XCTAssertEqual(model.epics.map(\.id), ["a", "b"])
    }

    func testDesfazerLastsTheUndoWindow() async throws {
        let (model, box) = room()
        XCTAssertEqual(model.undoWindow, 5, "the web's THREAD_KILL_UNDO_MS")
        model.undoWindow = 0.3
        await model.killThread("c", via: "menu")
        XCTAssertNotNil(model.noticeUndo)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertNil(model.noticeUndo, "Desfazer outlived its window")
        XCTAssertNil(model.notice, "the notice outlived its window")
        await model.undoKill()
        XCTAssertEqual(box.sent.map(\.method), ["epic.kill"], "restored after the window")
    }

    func testTheKillIsDrawnUntilTheRoomDropsIt() async {
        let (model, _) = room()
        await model.killThread("c", via: "menu")
        // A list from before the kill landed (another change) still has it: it stays hidden.
        model.apply(.epics([epic("a", owner: "gui@deco.cx"), epic("b"), epic("c", owner: "gui@deco.cx")]))
        XCTAssertEqual(model.epics.map(\.id), ["a", "b"])
        model.apply(.epicsPatch(changed: [], order: ["a", "b"]))
        // Someone brings it back later (their Desfazer): it shows.
        model.apply(.epicsPatch(changed: [epic("c", owner: "gui@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.epics.map(\.id), ["a", "b", "c"], "a thread killed here stays hidden after the room confirmed it")
    }

    // MARK: Renomear thread

    func testRenameSendsTheTrimmedTitleAndDrawsItAtOnce() async {
        let (model, box) = room(thread: "a")
        await model.renameThread("a", to: "  Login com Google  ")
        XCTAssertEqual(box.sent.map(\.method), ["epic.rename"])
        XCTAssertEqual(box.sent[0].params["id"] as? String, "a")
        XCTAssertEqual(box.sent[0].params["title"] as? String, "Login com Google")
        XCTAssertEqual(model.threadTitle, "Login com Google", "the bar")
        XCTAssertEqual(model.epics.first?.title, "Login com Google", "the list")
        // A list from before the rename doesn't undo it; the room's copy confirms it.
        model.apply(.epicsPatch(changed: [epic("b", "Ícone 2", owner: "rafael@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.threadTitle, "Login com Google")
        model.apply(.epicsPatch(changed: [epic("a", "Login com Google", owner: "gui@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.threadTitle, "Login com Google")
        // Then someone else renames it.
        model.apply(.epicsPatch(changed: [epic("a", "Login (Rafael)", owner: "gui@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.threadTitle, "Login (Rafael)", "this phone's rename hid a later one")
    }

    func testNothingToSaveSendsNothing() async {
        let (model, box) = room(thread: "a")
        for draft in ["", "   ", "Login", " Login  "] { await model.renameThread("a", to: draft) }
        XCTAssertTrue(box.sent.isEmpty, "sent \(box.sent.map { $0.params["title"] ?? "" })")
        XCTAssertEqual(model.threadTitle, "Login")
    }

    func testARenameSendsAt200() async {
        let (model, box) = room(thread: "a")
        await model.renameThread("a", to: String(repeating: "x", count: 250))
        XCTAssertEqual((box.sent.first?.params["title"] as? String)?.count, 200)
    }

    func testARefusedRenameRollsBackWithItsError() async {
        let (model, _) = room(thread: "a", answer: { if $0 == "epic.rename" { throw SocketError.refused("unknown epic") } })
        await model.renameThread("a", to: "Outro nome")
        XCTAssertEqual(model.threadTitle, "Login", "the new title stayed")
        XCTAssertEqual(model.epics.first?.title, "Login")
        XCTAssertEqual(model.notice, String(localized: "Não deu pra renomear a thread. Tente de novo."))
    }

    // MARK: epicsPatch: other people's deletes and renames, live

    func testEpicsPatchFrameParses() {
        let frame = #"""
        {"jsonrpc":"2.0","method":"epicsPatch","params":{"changed":[{"id":"a","title":"Novo","owner":"gui@deco.cx","can_kill":["gui@deco.cx"]}],"order":["c","a"],"eh":"x1"}}
        """#
        guard case let .epicsPatch(changed, order)? = RoomEvent.parse(Data(frame.utf8)) else {
            return XCTFail("epicsPatch ignored")
        }
        XCTAssertEqual(changed.map(\.title), ["Novo"])
        XCTAssertEqual(changed.first?.canKill, ["gui@deco.cx"])
        XCTAssertEqual(order, ["c", "a"])
        let empty = #"{"jsonrpc":"2.0","method":"epicsPatch","params":{"changed":[],"order":[]}}"#
        XCTAssertEqual(RoomEvent.parse(Data(empty.utf8)), .epicsPatch(changed: [], order: []))
    }

    func testAThreadOutOfTheOrderLeavesTheList() {
        let (model, _) = room()
        model.apply(.epicsPatch(changed: [], order: ["a", "c"]))
        XCTAssertEqual(model.epics.map(\.id), ["a", "c"], "a thread someone deleted is still listed")
    }

    func testANewTitleInChangedReplacesIt() {
        let (model, _) = room()
        model.apply(.epicsPatch(changed: [epic("b", "Ícone novo", owner: "rafael@deco.cx")], order: ["a", "b", "c"]))
        XCTAssertEqual(model.epics.map(\.title), ["Login", "Ícone novo", "Testes"])
    }

    func testAPatchKeepsItsOrderAndAddsNewThreads() {
        let (model, _) = room()
        model.apply(.epicsPatch(changed: [epic("d", "Nova")], order: ["d", "c", "a", "b"]))
        XCTAssertEqual(model.epics.map(\.id), ["d", "c", "a", "b"])
        XCTAssertEqual(model.epics.first { $0.id == "a" }?.title, "Login", "an unchanged thread lost its data")
    }

    func testTheOpenThreadDeletedBySomeoneElseDoesNotMoveYou() {
        let (model, _) = room(thread: "a")
        model.apply(.epicsPatch(changed: [], order: ["b", "c"]))
        XCTAssertEqual(model.thread, "a", "moved to another thread (the web stays)")
        XCTAssertNil(model.epic)
        XCTAssertEqual(model.threadTitle, "Sala", "the bar names the room, as the web's")
        XCTAssertFalse(model.canRenameThread, "a gone thread can be renamed")
    }
}
