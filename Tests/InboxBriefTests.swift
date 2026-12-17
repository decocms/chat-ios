@testable import Deco
import XCTest

/// chat's summary of the day in the Inbox (decocms/chat#1355): the same rules as the web's
/// web/features/smart-inbox/brief.ts and shared/inboxBrief.ts briefOf.
@MainActor final class InboxBriefTests: XCTestCase {
    private func brief() throws -> InboxBrief {
        try XCTUnwrap(InboxBrief.of(card: InboxBrief.sampleMessage().card))
    }

    // MARK: Decoding

    func testDecodesTheBriefFromTheCardState() throws {
        let b = try brief()
        XCTAssertEqual(b.v, 1)
        XCTAssertEqual(b.name, "Gui")
        XCTAssertEqual(b.needs.map(\.verb), [.decide, .approve, .review, .reply])
        XCTAssertEqual(b.needs[0].refs, ["a5"])
        XCTAssertEqual(b.needs[0].msg, 5)
        XCTAssertEqual(b.done.map(\.proof), [.delivered, .said])
        XCTAssertEqual(b.stuck.first?.who?.handle, "bia")
        XCTAssertEqual(b.total.needs, 4)
    }

    func testOtherCardsAndOtherVersionsAreNotABrief() {
        XCTAssertNil(InboxBrief.of(card: nil))
        XCTAssertNil(InboxBrief.of(card: #"{"root":"c","elements":{"c":{"type":"Card","props":{},"children":[]}}}"#))
        XCTAssertNil(InboxBrief.of(card: #"{"root":"c","elements":{},"state":{"inbox_brief":{"v":2,"needs":[],"done":[],"stuck":[]}}}"#))
        XCTAssertNil(InboxBrief.of(card: #"{"state":{"inbox_brief":"#), "broken JSON")
    }

    func testOnlyChatsMessageInYourInboxDrawsAsTheBrief() {
        let message = InboxBrief.sampleMessage()
        XCTAssertNotNil(InboxBrief.of(message, room: SmartInbox.sampleID))
        XCTAssertNil(InboxBrief.of(message, room: "5eb8262ac56f"), "an ordinary room")
        var someone = Message(id: 2, author: "gui@deco.cx", ts: message.ts, text: "")
        someone.card = message.card
        XCTAssertNil(InboxBrief.of(someone, room: SmartInbox.sampleID), "not chat's")
    }

    // MARK: Rules

    func testGroupsMinusWhatLeftKeepTheTotals() throws {
        let b = try brief()
        let g = BriefRules.groups(b, gone: ["5eb8262ac56f/a5671a52", "5eb8262ac56f/8fc27f3c"])
        XCTAssertEqual(g.needs.count, 3)
        XCTAssertEqual(g.done.count, 1)
        XCTAssertEqual(g.total.needs, 3)
        XCTAssertEqual(g.total.done, 1)
        XCTAssertEqual(g.total.stuck, 1)
    }

    func testTriageQueueIsNeedsThenStuckWithoutDone() throws {
        let rows = BriefRules.triageRows(try brief(), gone: [])
        XCTAssertEqual(rows.map(\.group), [.needs, .needs, .needs, .needs, .stuck])
        XCTAssertEqual(rows.last?.title, "Webhook do PR feed")
        XCTAssertEqual(BriefRules.triageMinutes(5), 3)
        XCTAssertEqual(BriefRules.triageMinutes(1), 1)
    }

    func testRowLinkOpensTheThreadAtItsMessage() throws {
        let rows = BriefRules.triageRows(try brief(), gone: [])
        XCTAssertEqual(rows[0].url.absoluteString, "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52#m5")
        let link = try XCTUnwrap(RoomLink(rows[0].url))
        XCTAssertEqual(link.thread, "a5671a52")
        XCTAssertEqual(link.message, 5)
    }

    func testReceiptCountsAndEndLine() {
        let receipts = [BriefReceipt(key: "b", title: "2 concluídas", did: .done, n: 2),
                        BriefReceipt(key: "s", title: "x", did: .snoozed),
                        BriefReceipt(key: "r", title: "y", did: .reminded, who: "Bia")]
        let counts = BriefRules.counts(receipts)
        XCTAssertEqual(counts, .init(done: 2, snoozed: 1, replied: 1))
        XCTAssertEqual(BriefRules.endLine(counts, left: 0), "2 concluídas, 1 adiada, 1 respondida · próximo resumo amanhã")
        XCTAssertEqual(BriefRules.endLine(.init(done: 1, snoozed: 0, replied: 0), left: 2),
                       "1 concluída, 2 para depois · próximo resumo amanhã")
        XCTAssertEqual(BriefRules.endLine(.init(done: 0, snoozed: 0, replied: 0), left: 0), "próximo resumo amanhã")
    }

    func testRemindTagPrefersTheHandle() {
        XCTAssertEqual(BriefRules.remindTag(.init(email: "bia@deco.cx", name: "Bia", handle: "bia.s")), "@bia.s")
        XCTAssertEqual(BriefRules.remindTag(.init(email: "rafael@deco.cx", name: "Rafael")), "@rafael")
        XCTAssertEqual(BriefRules.remindText(.init(email: "bia@deco.cx", name: "Bia", handle: "bia")),
                       "@bia consegue dar uma olhada aqui?")
    }

    func testSnoozeGoesToTomorrowAtNine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 22, minute: 40))!
        let until = BriefRules.tomorrowAt9(now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: until),
                       DateComponents(year: 2026, month: 12, day: 18, hour: 9, minute: 0))
    }

    func testHeadlineCountsAndLateDecide() throws {
        let parts = BriefRules.parts(.init(needs: 1, done: 2, stuck: 0))
        XCTAssertEqual(parts.map { $0.text }, ["1 precisa de você", "2 parecem concluídas"])
        XCTAssertEqual(parts.map { $0.strong }, [true, false])
        XCTAssertTrue(BriefRules.parts(.init(needs: 0, done: 0, stuck: 0)).isEmpty)
        var need = try brief().needs[0]
        XCTAssertFalse(BriefRules.late(need), "6 minutes is not late")
        need = InboxBrief.Need(key: need.key, book: need.book, room: need.room, thread: need.thread, title: need.title,
                               since: Date().timeIntervalSince1970 * 1000 - 2 * 86_400_000, verb: .decide)
        XCTAssertTrue(BriefRules.late(need))
    }

    // MARK: The session: undo, triage

    private final class Port: InboxBriefPort {
        var concluded: [[String]] = []
        var snoozed: [String] = []
        var reminded: [String] = []
        var ok = true
        func done(_ rows: [BriefRow]) async -> Bool { concluded.append(rows.map(\.key)); return ok }
        func snooze(_ row: BriefRow, until: Date) async -> Bool { snoozed.append(row.key); return ok }
        func remind(_ row: BriefRow, text: String) async -> Bool { reminded.append(text); return ok }
    }

    func testConcludeAllWaitsForUndo() async throws {
        let port = Port()
        let session = BriefSession(brief: try brief(), port: port, undoSeconds: 0.3)
        session.concludeAll()
        XCTAssertEqual(session.groups.done.count, 0, "the rows leave at once")
        XCTAssertNotNil(session.pending)
        session.undo()
        XCTAssertEqual(session.groups.done.count, 2, "Desfazer brings them back")
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(port.concluded.isEmpty, "an undone action never reaches the server")
    }

    func testConcludeAllSendsAfterTheUndoWindow() async throws {
        let port = Port()
        let session = BriefSession(brief: try brief(), port: port, undoSeconds: 0.1)
        session.concludeAll()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(port.concluded, [["5eb8262ac56f/8fc27f3c", "e557920a4fe6/b7b7b7b7"]])
        XCTAssertNil(session.pending)
    }

    func testAFailedSendPutsTheRowsBack() async throws {
        let port = Port()
        port.ok = false
        let session = BriefSession(brief: try brief(), port: port, undoSeconds: 0.05)
        session.concludeAll()
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(session.groups.done.count, 2)
        XCTAssertEqual(session.error, "Não deu certo. Tente de novo.")
    }

    func testTriageOneAtATimeToTheEnd() async throws {
        let port = Port()
        let session = BriefSession(brief: try brief(), port: port, undoSeconds: 0.05)
        session.startTriage()
        XCTAssertEqual(session.progress.at, 1)
        XCTAssertEqual(session.progress.of, 5)
        XCTAssertEqual(session.current?.row.title, "Plano do Q1")
        session.act(.conclude)
        XCTAssertEqual(session.current?.row.title, "Frete grátis")
        XCTAssertEqual(session.progress.at, 2)
        session.act(.snooze)  // sends the conclude at once (a newer action)
        var opened: [String] = []
        session.act(.reply) { opened.append($0.key) }
        XCTAssertEqual(opened, ["5eb8262ac56f/c2c2c2c2"])
        session.act(.next)
        XCTAssertEqual(session.current?.row.group, .stuck)
        XCTAssertEqual(session.progress.at, 5)
        session.act(.next)
        XCTAssertTrue(session.ended)
        XCTAssertEqual(session.receipts.map(\.did), [.done, .snoozed, .replied])
        // Préço do plano (skipped) and the stuck one are left.
        XCTAssertEqual(session.endLine, "1 concluída, 1 adiada, 1 respondida, 2 para depois · próximo resumo amanhã")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(port.concluded, [["5eb8262ac56f/a5671a52"]])
        XCTAssertEqual(port.snoozed, ["e557920a4fe6/e5e5e5e5"])
    }

    func testUndoInTheTriageBringsTheRowBackAsCurrent() throws {
        let session = BriefSession(brief: try brief(), port: Port(), undoSeconds: 5)
        session.startTriage()
        session.act(.conclude)
        XCTAssertEqual(session.current?.row.title, "Frete grátis")
        session.undo()
        XCTAssertEqual(session.current?.row.title, "Plano do Q1")
        XCTAssertTrue(session.receipts.isEmpty)
    }

    func testRemindSendsTheConfirmedLineAndLeaves() async throws {
        let port = Port()
        let session = BriefSession(brief: try brief(), port: port)
        let stuck = BriefRow(try brief().stuck[0])
        await session.remind(stuck)
        XCTAssertEqual(port.reminded, ["@bia consegue dar uma olhada aqui?"])
        XCTAssertTrue(session.groups.stuck.isEmpty)
        XCTAssertEqual(session.receipts.last?.who, "Bia")
    }

    // MARK: Around the summary

    func testShortcutCountsOnlyYourAgentsQuestions() {
        func wait(_ ref: String) -> Me.Wait {
            Me.Wait(book_id: "5eb8262ac56f", room: nil, ref: ref, thread: "main", topic: nil, author: nil, author_name: nil,
                    text: nil, ts: 0)
        }
        // a<msg>: your agent asks you. Not b (the terminal's), m (a person's ask), t, e, r.
        XCTAssertEqual(HomeModel.inboxAsks([wait("a5"), wait("a12"), wait("b95"), wait("m90"), wait("t9"), wait("e1")]), 2)
        XCTAssertEqual(HomeModel.inboxAsks([]), 0)
    }
}
