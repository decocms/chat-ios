import XCTest

/// The triage's focus mode (App/Core/TriageRules.swift, compiled into this target too): web
/// smart-inbox/TriageFocus.svelte and brief.ts (decocms/chat#1618, #1643, #1648; chat-ux inbox.triage-focus). The test
/// bundle has no string table, so `String(localized:)` gives the pt source.
final class TriageRulesTests: XCTestCase {
    func testSettlingMovesToTheNextOpenItemAndWrapsAround() {
        var t = TriageSession(keys: ["a", "b", "c"])
        XCTAssertEqual(t.key, "a")
        t.settle("a", as: .done)
        XCTAssertEqual(t.key, "b", "on to the next item")
        XCTAssertTrue(t.go(2))
        t.settle("c", as: .snoozed)
        XCTAssertEqual(t.key, "b", "wraps around to the one still open")
        XCTAssertFalse(t.finished)
        t.settle("b", as: .kept)
        XCTAssertTrue(t.finished, "every item has its stamp: the triage ends")
    }

    /// A swipe right goes back keeping what was done (Cecília, decocms/chat#1618); another action replaces the stamp.
    func testGoingBackKeepsTheStampAndAnotherActionReplacesIt() {
        var t = TriageSession(keys: ["a", "b"])
        t.settle("a", as: .snoozed)
        XCTAssertTrue(t.go(0))
        XCTAssertEqual(t.key, "a")
        XCTAssertEqual(t.stamp, .snoozed)
        t.settle("a", as: .done)
        XCTAssertEqual(t.stamps["a"], .done, "the newer action's stamp")
        XCTAssertEqual(t.key, "b", "and on to the one still open")
    }

    /// What a handled item still takes: another action takes the first one back (testWhatIsTakenBackFirst).
    func testWhatAnItemStillTakes() {
        for action in [TriageStamp.done, .snoozed, .replied, .dismissed] {
            XCTAssertTrue(TriageRules.allows(action, after: nil, looksDone: false), "\(action) on an open item")
        }
        XCTAssertFalse(TriageRules.allows(.kept, after: nil, looksDone: false), "Manter aberta only on a parece concluída")
        XCTAssertTrue(TriageRules.allows(.kept, after: nil, looksDone: true))
        // After Concluir: anything but Concluir again (the thread opens first; web canSettle).
        for action in [TriageStamp.replied, .snoozed, .kept, .dismissed] {
            XCTAssertTrue(TriageRules.allows(action, after: .done, looksDone: true), "\(action) after Concluir")
        }
        XCTAssertFalse(TriageRules.allows(.done, after: .done, looksDone: true))
        // After Adiar: another day, or anything else.
        XCTAssertTrue(TriageRules.allows(.snoozed, after: .snoozed, looksDone: false))
        XCTAssertTrue(TriageRules.allows(.done, after: .snoozed, looksDone: false))
        XCTAssertTrue(TriageRules.allows(.kept, after: .snoozed, looksDone: true))
        // After Manter aberta or a reply.
        XCTAssertFalse(TriageRules.allows(.kept, after: .kept, looksDone: true), "the same action twice")
        XCTAssertTrue(TriageRules.allows(.done, after: .kept, looksDone: true))
        XCTAssertTrue(TriageRules.allows(.replied, after: .replied, looksDone: false))
        XCTAssertTrue(TriageRules.allows(.done, after: .replied, looksDone: false))
        // After Dispensar: it comes back by itself; only Concluir still follows (web canSettle).
        XCTAssertTrue(TriageRules.allows(.done, after: .dismissed, looksDone: false))
        for action in [TriageStamp.snoozed, .kept, .replied, .dismissed] {
            XCTAssertFalse(TriageRules.allows(action, after: .dismissed, looksDone: true), "\(action) after Dispensar")
        }
        XCTAssertTrue(TriageRules.allows(.dismissed, after: .snoozed, looksDone: false))
    }

    /// Web settleSteps: a concluded thread opens again and a snooze ends before the next action.
    func testWhatIsTakenBackFirst() {
        XCTAssertEqual(TriageRules.before(.snoozed, after: .done, thread: "e1"), .reopen)
        XCTAssertNil(TriageRules.before(.snoozed, after: .done, thread: "main"), "a room's main is never done")
        XCTAssertNil(TriageRules.before(.replied, after: .done, thread: "e1"), "a reply does not open it")
        XCTAssertEqual(TriageRules.before(.done, after: .snoozed, thread: "e1"), .unsnooze)
        XCTAssertNil(TriageRules.before(.snoozed, after: .snoozed, thread: "e1"), "another day replaces the first")
        for stamp in [TriageStamp.kept, .replied, .dismissed] {
            XCTAssertNil(TriageRules.before(.done, after: stamp, thread: "e1"), "\(stamp)")
        }
        XCTAssertNil(TriageRules.before(.done, after: nil, thread: "e1"))
    }

    /// Web growQueue: what is new goes right after the item on screen, which stays.
    func testTheQueueGrowsRightAfterTheItemOnScreen() {
        func grown(_ keys: [String], at: Int, _ fresh: [String]) -> TriageSession {
            var t = TriageSession(keys: keys)
            t.go(at)
            t.grow(fresh)
            return t
        }
        XCTAssertEqual(grown(["a", "b", "c"], at: 1, ["x"]).keys, ["a", "b", "x", "c"])
        XCTAssertEqual(grown(["a", "b", "c", "d"], at: 1, ["d"]).keys, ["a", "b", "d", "c"], "one already there moves next")
        XCTAssertEqual(grown(["a", "b", "c"], at: 1, ["b"]).keys, ["a", "b", "c"], "the item on screen stays")
        let moved = grown(["a", "b", "c"], at: 1, ["a"])
        XCTAssertEqual(moved.keys, ["b", "a", "c"])
        XCTAssertEqual(moved.key, "b", "moving one from before keeps the item on screen")
    }

    func testGoStaysInsideTheQueue() {
        var t = TriageSession(keys: ["a", "b"])
        XCTAssertFalse(t.go(-1))
        XCTAssertFalse(t.go(2))
        XCTAssertFalse(t.go(0), "already there")
        XCTAssertEqual(t.at, 0)
    }

    /// A reply that lands after you moved on stamps its own item and leaves the one on screen.
    func testSettlingAnotherItemDoesNotMove() {
        var t = TriageSession(keys: ["a", "b", "c"])
        XCTAssertTrue(t.go(2))
        t.settle("a", as: .replied)
        XCTAssertEqual(t.key, "c")
        XCTAssertEqual(t.stamps["a"], .replied)
    }

    func testNextOpen() {
        XCTAssertEqual(TriageSession.nextOpen(["a", "b", "c"], at: 1, open: { $0 != "c" }), 0)
        XCTAssertNil(TriageSession.nextOpen(["a", "b"], at: 0, open: { _ in false }))
        XCTAssertNil(TriageSession.nextOpen([], at: 0, open: { _ in true }))
    }

    // MARK: Adiar

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 15) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func ms(_ date: Date) -> Double { date.timeIntervalSince1970 * 1000 }

    func testAmanha9h() {
        XCTAssertEqual(TriageRules.tomorrowAt9(date(2026, 12, 23), calendar: calendar), ms(date(2026, 12, 24, 9)))
        XCTAssertEqual(TriageRules.tomorrowAt9(date(2026, 12, 31), calendar: calendar), ms(date(2027, 1, 1, 9)))
    }

    /// "Segunda 9h": the next Monday, never today (web brief.ts nextMondayAt9).
    func testSegunda9hIsTheNextMondayNeverToday() {
        // 2026-12-23 is a Wednesday; 2026-12-28 a Monday; 2026-12-27 a Sunday.
        XCTAssertEqual(TriageRules.nextMondayAt9(date(2026, 12, 23), calendar: calendar), ms(date(2026, 12, 28, 9)))
        XCTAssertEqual(TriageRules.nextMondayAt9(date(2026, 12, 27), calendar: calendar), ms(date(2026, 12, 28, 9)))
        XCTAssertEqual(TriageRules.nextMondayAt9(date(2026, 12, 28), calendar: calendar), ms(date(2027, 1, 4, 9)))
        XCTAssertEqual(TriageRules.nextMondayAt9(date(2026, 12, 26), calendar: calendar), ms(date(2026, 12, 28, 9)))
    }

    // MARK: the phone's swipe

    func testASwipeFarEnoughMovesOneItem() {
        XCTAssertEqual(TriageRules.swipeTarget(dx: -71, at: 1, count: 3), 2, "left: the next item")
        XCTAssertEqual(TriageRules.swipeTarget(dx: 71, at: 1, count: 3), 0, "right: the previous one")
        XCTAssertNil(TriageRules.swipeTarget(dx: -70, at: 1, count: 3), "not far enough: it stays")
        XCTAssertNil(TriageRules.swipeTarget(dx: -200, at: 2, count: 3), "no item after the last")
        XCTAssertNil(TriageRules.swipeTarget(dx: 200, at: 0, count: 3), "none before the first")
    }

    func testTheItemTiltsAndFadesAsItFollowsTheFinger() {
        XCTAssertEqual(TriageRules.swipeTilt(0), 0)
        XCTAssertEqual(TriageRules.swipeTilt(-120), -2)
        XCTAssertEqual(TriageRules.swipeOpacity(0), 1)
        XCTAssertEqual(TriageRules.swipeOpacity(100), 0.8, accuracy: 0.0001)
        XCTAssertEqual(TriageRules.swipeOpacity(-1000), 0.5, "never under half")
    }

    // MARK: words

    func testTheCountHasNoQueueSize() {
        XCTAssertEqual(TriageRules.doneToday(3), "Feito hoje: 3")
        XCTAssertEqual(TriageRules.waiting(5), "5 esperando")
        XCTAssertEqual(TriageRules.progress(done: 3, waiting: 5), "Feito hoje: 3 · 5 esperando")
    }

    func testSuggestionsByWhatTheItemAsks() {
        XCTAssertEqual(TriageRules.suggestions(done: false, stuck: false, remind: nil),
                       ["Pode seguir.", "Vou olhar e volto aqui.", "Me explica melhor?"])
        XCTAssertEqual(TriageRules.suggestions(done: true, stuck: false, remind: nil), ["Pode fechar.", "Falta algo?"])
        XCTAssertEqual(TriageRules.suggestions(done: false, stuck: true, remind: "@ana consegue dar uma olhada aqui?"),
                       ["@ana consegue dar uma olhada aqui?", "Ainda precisa disso?"])
        XCTAssertEqual(TriageRules.suggestions(done: false, stuck: true, remind: nil), ["Ainda precisa disso?"])
    }

    // MARK: POST /api/smart-inbox/triage

    func testThePeekDecodesTheServersAnswer() throws {
        let json = #"""
        {"items":[{"book_id":"b1","thread":"e1","summary":"**Agora:** falta o deploy","summary_ts":10,"last_ts":20,
        "stale":true,"prs":[{"url":"https://github.com/decocms/chat/pull/1648","repo":"chat","n":1648}],
        "files":[{"id":"f1","name":"tela.png","type":"image/png"}]},
        {"book_id":"b2","thread":"main","summary":null,"summary_ts":null,"last_ts":5,"stale":false,"prs":[],"files":[]}]}
        """#
        let items = try JSONDecoder().decode(TriagePeek.Result.self, from: Data(json.utf8)).items
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].bookID, "b1")
        XCTAssertEqual(items[0].summary, "**Agora:** falta o deploy")
        XCTAssertTrue(items[0].stale)
        XCTAssertEqual(items[0].prs, [.init(url: "https://github.com/decocms/chat/pull/1648", repo: "chat", n: 1648)])
        XCTAssertEqual(items[0].files.map(\.type), ["image/png"])
        XCTAssertNil(items[1].summary)
        XCTAssertTrue(items[1].prs.isEmpty)
    }
}
