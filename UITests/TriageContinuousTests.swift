import XCTest

/// What you did with the summary of the day (App/Core/BriefLocal.swift, compiled into this target too): what comes back
/// to the triage's queue and where, "Feito hoje", "Desfazer", "Dispensadas hoje", and what this phone keeps
/// (decocms/chat#1763, #1798; chat-ux inbox.triage-continuous, inbox.brief-undo, inbox.brief-dismissed).
final class TriageContinuousTests: XCTestCase {
    private func row(_ key: String, _ group: InboxBrief.Group = .needs, thread: String? = nil, since: Double = 100,
                     refs: [String] = [], back: String? = nil) -> InboxBrief.Row {
        var row = InboxBrief.Row(key: key, book: "b-\(key)", room: "Loja", thread: thread ?? key, title: "T \(key)", since: since, group: group)
        row.refs = refs
        row.back = back
        return row
    }

    private lazy var a = row("a", refs: ["w1"])
    private lazy var b = row("b", refs: ["w2"])
    private lazy var main = row("m", thread: "main", refs: ["w3"])
    private lazy var done = row("d", .done)
    private lazy var stuck = row("s", .stuck)
    private lazy var out = row("o", since: 50)

    private func brief(_ needs: [InboxBrief.Row], done: [InboxBrief.Row] = [], stuck: [InboxBrief.Row] = [],
                       dismissed: [InboxBrief.Row] = []) -> InboxBrief {
        InboxBrief(name: nil, needs: needs, done: done, stuck: stuck, dismissed: dismissed)
    }

    private var all: InboxBrief { brief([a, b, main], done: [done], stuck: [stuck], dismissed: [out]) }

    private func triaging(_ brief: InboxBrief) -> BriefLocal {
        var l = BriefLocal(brief: brief)
        XCTAssertTrue(l.startTriage())
        return l
    }

    private func again(_ r: InboxBrief.Row, _ ref: String = "new") -> InboxBrief.Row {
        var r = r
        r.refs.append(ref)
        return r
    }

    // MARK: what comes back

    func testWhatComesBackIsANewAskANewVoltouOrANewerLine() {
        let r = Brief.receipt(a, .done, at: 1000)
        XCTAssertFalse(Brief.cameBack(a, after: r), "the same ask")
        XCTAssertTrue(Brief.cameBack(again(a), after: r), "a new ask")
        XCTAssertTrue(Brief.cameBack(row("a", refs: ["w1"], back: "mention"), after: r), "a new voltou")
        XCTAssertFalse(Brief.cameBack(again(a), after: .init(key: "a", title: "", did: .done)), "a receipt with no time never brings one back")
        let kept = Brief.receipt(done, .kept, at: 1000)
        XCTAssertFalse(Brief.cameBack(done, after: kept))
        XCTAssertTrue(Brief.cameBack(row("d", .done, since: 2000), after: kept), "a newer line")
        XCTAssertTrue(Brief.cameBack(row("s", .stuck, since: 2000), after: Brief.receipt(stuck, .snoozed, at: 1000)))
    }

    func testAThreadWithANewAnswerComesBackNext() {
        var l = triaging(all)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        XCTAssertEqual(l.triage?.key, "b", "on to the next")
        let new = row("n", refs: ["w9"])
        let merged = l.update(brief([again(a), b, main, new], done: [done], stuck: [stuck]))
        XCTAssertEqual(merged.back, ["a"], "read again")
        XCTAssertEqual(l.triage?.key, "b", "the item on screen stays")
        XCTAssertEqual(l.triage?.keys, ["b", "a", "n", "m", "d", "s"], "what came, right after it")
        XCTAssertNil(l.triage?.stamps["a"], "open again")
        XCTAssertTrue(l.answered.contains("a"))
        XCTAssertEqual(l.doneToday, 1, "the count keeps what you did")
        XCTAssertEqual(l.queue.count, 6)
    }

    /// The new answer comes on the item on screen (you went back to it): it is open again, in place.
    func testAnAnswerOnTheItemOnScreenOpensItInPlace() {
        var l = triaging(all)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        l.show("a")
        l.update(brief([again(a), b, main], done: [done], stuck: [stuck]))
        XCTAssertEqual(l.triage?.key, "a")
        XCTAssertNil(l.triage?.stamp)
    }

    func testASettledRowThatLeftTheSummaryKeepsItsStamp() {
        var l = triaging(all)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        l.update(brief([b, main]))
        XCTAssertEqual(l.triage?.stamps["a"], .done)
        XCTAssertEqual(l.row("a")?.title, "T a", "still drawn")
    }

    /// The server's answer comes after the queue changed: the triage still goes on.
    func testAQueueThatGrewWhileTheActionWasOnItsWayMovesOn() {
        var l = triaging(brief([a, b]))
        l.update(brief([a, b, row("n", refs: ["w9"])]))
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        XCTAssertEqual(l.triage?.key, "n", "on to what came")
    }

    func testABatchsRowsComeBackOneByOne() {
        var l = BriefLocal(brief: all)
        l.leave(["a", "b"], Brief.batch([a, b], .dismissed, at: 1000))
        XCTAssertEqual(l.doneToday, 2)
        l.update(brief([a, b, main], done: [done]))
        XCTAssertEqual(l.queue.map(\.key), ["m", "d"], "the same asks: still out")
        l.update(brief([again(a), b, main], done: [done]))
        XCTAssertEqual(l.queue.map(\.key), ["a", "m", "d"], "only the one with a new ask")
        XCTAssertEqual(l.doneToday, 2)
        // Settled again: each thread counts once. Refused: what you did before stays.
        let before = l.leave(["a"], Brief.receipt(again(a), .snoozed, at: 2000))
        XCTAssertEqual(l.doneToday, 2)
        l.putBack(["a"], before: before)
        XCTAssertEqual(l.doneToday, 2)
        XCTAssertTrue(l.queue.contains { $0.key == "a" }, "never vanishes")
    }

    func testASweepAndAConcludeAllComeBackToo() {
        let sweep = InboxBrief.of(#"{"state":{"inbox_brief":{"v":1,"needs":[],"done":[],"stuck":[],"sweep":[{"key":"a","book":"b","thread":"a","title":"T","refs":["w1"]}]}}}"#)!.sweep
        var l = BriefLocal(brief: all)
        l.leave(["a"], Brief.batch(sweep, at: 1000))
        l.leave(["d"], Brief.batch([done], .done, at: 1000))
        l.update(brief([again(a)], done: [row("d", .done, since: 2000)]))
        XCTAssertEqual(l.queue.map(\.key), ["a", "d"])
    }

    // MARK: a refused action

    func testARefusedActionPutsTheRowBack() {
        var l = BriefLocal(brief: all)
        let before = l.leave(["a"], Brief.receipt(a, .done, at: 1000))
        XCTAssertEqual(l.queue.count, 4)
        l.putBack(["a"], before: before)
        XCTAssertEqual(l.queue.count, 5)
        XCTAssertEqual(l.doneToday, 0)
    }

    /// "Dispensar N" where one row did not go: only that one comes back.
    func testAPartlyRefusedBatchCountsTheRest() {
        var l = BriefLocal(brief: all)
        let before = l.leave(["a", "b"], Brief.batch([a, b], .dismissed, at: 1000))
        l.putBack(["b"], before: before)
        XCTAssertEqual(l.doneToday, 1)
        XCTAssertEqual(l.queue.first?.key, "b")
    }

    // MARK: the end

    func testLeavingMidwayIsTheSummaryAndNothingWaitingIsTudoEmDia() {
        var l = triaging(brief([a, b]))
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        l.stopTriage(saving: nil)
        XCTAssertFalse(l.end)
        XCTAssertTrue(l.startTriage())
        XCTAssertEqual(l.triage?.keys, ["b"], "Continuar triagem: what still waits")
        l.settle(Brief.receipt(b, .kept, at: 1000), as: .kept)
        XCTAssertTrue(l.finishOrAdvance(), "the last item: over")
        l.stopTriage(saving: nil)
        XCTAssertTrue(l.end)
        XCTAssertEqual(l.doneToday, 2)
        XCTAssertFalse(l.startTriage(), "an empty queue has no triage")
    }

    func testAnEarlierItemThatComesBackBeforeTheEndIsNext() {
        var l = triaging(brief([a, b]))
        l.settle(Brief.receipt(a, .snoozed, at: 1000), as: .snoozed)
        l.settle(Brief.receipt(b, .snoozed, at: 1000), as: .snoozed)
        l.update(brief([again(a), b]))
        XCTAssertFalse(l.finishOrAdvance(), "not over")
        XCTAssertEqual(l.triage?.key, "a")
        XCTAssertNil(l.triage?.stamp)
    }

    /// You left while the last action was on its way.
    func testTheLastAnswerAfterLeavingIsTudoEmDia() {
        var l = triaging(brief([a]))
        l.stopTriage(saving: "a")
        XCTAssertFalse(l.end)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        XCTAssertTrue(l.end)
    }

    // MARK: Desfazer

    func testTheWayBackOfEachAction() {
        XCTAssertEqual(Brief.undoStep(.done, thread: "e1"), .reopen)
        XCTAssertEqual(Brief.undoStep(.dismissed, thread: "e1"), .undismiss)
        XCTAssertEqual(Brief.undoStep(.snoozed, thread: "main"), .unsnooze)
        XCTAssertEqual(Brief.undoStep(.kept, thread: "e1"), .unkeep)
        XCTAssertNil(Brief.undoStep(.done, thread: "main"), "a main is never done")
        XCTAssertNil(Brief.undoStep(.dismissed, thread: "main"), "nor dismissed")
        XCTAssertNil(Brief.undoStep(.replied, thread: "e1"), "a reply stays in the thread")
        XCTAssertNil(Brief.undoStep(.reminded, thread: "e1"))
        XCTAssertEqual(Brief.undoLife, 5)
        XCTAssertEqual(Brief.undoFailedLife, 10)
    }

    /// The next item is on screen already: "Desfazer" goes back to the one it undoes.
    func testUndoAfterTheNextItemShows() {
        var l = triaging(all)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        XCTAssertEqual(l.triage?.key, "b")
        l.reopen("a", keep: true)
        l.show("a")
        XCTAssertEqual(l.triage?.key, "a")
        XCTAssertNil(l.triage?.stamp)
        XCTAssertEqual(l.doneToday, 0)
        XCTAssertEqual(l.queue.count, 5)
    }

    /// Concluir cleared the thread's waits and nothing brings them back: a summary built in the 5 s does not have the
    /// row, and "Desfazer" still shows it, until you act on it.
    func testAReopenedThreadTheNewSummaryDroppedStays() {
        var l = triaging(all)
        l.settle(Brief.receipt(a, .done, at: 1000), as: .done)
        l.update(brief([b, main]))
        l.reopen("a", keep: true)
        XCTAssertEqual(l.queue.map(\.key), ["a", "b", "m"])
        l.update(brief([b]))
        XCTAssertEqual(l.queue.map(\.key), ["a", "b"], "and stays in the next one")
        l.leave(["a"], Brief.receipt(a, .snoozed, at: 2000))
        XCTAssertEqual(l.queue.map(\.key), ["b"])
    }

    // MARK: Dispensadas hoje

    func testTheDismissedListIsTodaysPlusHereMinusWhatCameBack() {
        var l = BriefLocal(brief: all)
        l.leave(["b"], Brief.receipt(b, .dismissed, at: 5000))
        l.leave(["m"], Brief.receipt(main, .dismissed, at: 6000))
        l.leave(["a"], Brief.batch([a], .dismissed, at: 7000))
        XCTAssertEqual(l.dismissed.map(\.key), ["b", "o"], "here first, then the summary's; no batch, no main")
        XCTAssertEqual(l.dismissed.first?.since, 5000)
        l.bringBack("o")
        XCTAssertEqual(l.dismissed.map(\.key), ["b"])
        l.bringBack("b")
        XCTAssertTrue(l.dismissed.isEmpty)
        XCTAssertTrue(l.queue.contains { $0.key == "b" }, "back in the summary at once")
        XCTAssertEqual(l.doneToday, 2, "the main and the batch")
        l.leave(["b"], Brief.receipt(b, .dismissed, at: 8000))
        XCTAssertEqual(l.dismissed.map(\.key), ["b"], "dismissed again: in the list again")
    }

    func testTheNewFieldsDecode() throws {
        let raw = #"{"state":{"inbox_brief":{"v":1,"needs":[{"key":"b/t","book":"b","title":"T","verb":"reply","refs":[],"back":"restored"}],"done":[],"stuck":[],"dismissed":[{"key":"c/u","book":"c","room":"R","thread":"u","title":"U","since":5}]}}}"#
        let b = try XCTUnwrap(InboxBrief.of(raw))
        XCTAssertEqual(b.needs.first?.back, "restored")
        XCTAssertEqual(b.dismissed.map(\.key), ["c/u"])
        XCTAssertEqual(b.dismissed.first?.since, 5)
        XCTAssertEqual(InboxBrief.of(#"{"state":{"inbox_brief":{"v":1,"needs":[],"done":[],"stuck":[]}}}"#)?.dismissed, [], "a brief from before it")
    }

    // MARK: what this phone keeps

    func testFeitoHojeSurvivesARestartAndWhatChangedMeanwhileComesBack() throws {
        var l = BriefLocal(brief: all)
        l.leave(["a", "b"], Brief.batch([a, b], .dismissed, at: 1000))
        l.endSeen = true
        let data = try JSONEncoder().encode(l.saved(id: "si:20"))
        let saved = try XCTUnwrap(BriefSaved.read(data, id: "si:20"))
        XCTAssertNil(BriefSaved.read(data, id: "si:21"), "another day starts at 0")
        XCTAssertNil(BriefSaved.read(nil, id: "si:20"))
        let same = BriefLocal(brief: all, saved: saved)
        XCTAssertEqual(same.doneToday, 2)
        XCTAssertTrue(same.endSeen)
        XCTAssertFalse(same.queue.contains { $0.key == "a" })
        let changed = BriefLocal(brief: brief([again(a), b]), saved: saved)
        XCTAssertEqual(changed.queue.map(\.key), ["a"])
        XCTAssertTrue(changed.answered.contains("a"))
    }

    func testAnOlderSummaryNeverTakesTheNewestOnesPlace() throws {
        let data = try JSONEncoder().encode(BriefSaved(id: "si:20"))
        XCTAssertFalse(BriefSaved(id: "si:9").replaces(data))
        XCTAssertTrue(BriefSaved(id: "si:20").replaces(data))
        XCTAssertTrue(BriefSaved(id: "si:21").replaces(data))
        XCTAssertTrue(BriefSaved(id: "si:1").replaces(nil))
    }
}
