import XCTest

/// ⇅ "Ordenar e mostrar" (App/Core/ListArrange.swift, compiled into this target too): the filters, the three orders,
/// the DMs without "Abertas primeiro", the open row that no filter hides, and a choice per list per person.
final class ListArrangeTests: XCTestCase {
    /// (id, facts), newest first, as every list hands them over.
    private struct Row { let id: String; let facts: RowFacts }

    private let rows = [
        Row(id: "mine", facts: RowFacts(youWroteLast: true)),
        Row(id: "mention", facts: RowFacts(badge: true, waitsOnYou: true)),
        Row(id: "doneMine", facts: RowFacts(youWroteLast: true, done: true)),
        Row(id: "ask", facts: RowFacts(waitsOnYou: true)),
        Row(id: "quiet", facts: RowFacts()),
        Row(id: "red", facts: RowFacts(badge: true, waitsOnYou: true)),
        Row(id: "doneOld", facts: RowFacts(done: true)),
    ]

    private func ids(_ prefs: ListPrefs, list: ListPrefs.List = .room("r1"), keep: String? = nil) -> [String] {
        ListArrange.apply(rows, prefs: prefs, list: list, id: \.id, keep: keep) { $0.facts }.map(\.id)
    }

    func testTheDefaultIsEverythingNewestFirst() {
        XCTAssertEqual(ids(.standard), ["mine", "mention", "doneMine", "ask", "quiet", "red", "doneOld"])
        XCTAssertTrue(ListPrefs.standard.isDefault)
        XCTAssertEqual(ListPrefs.standard, ListPrefs(show: .all, sort: .recent))
    }

    func testEsperandoVoceKeepsWhatWaitsOnYou() {
        XCTAssertEqual(ids(ListPrefs(show: .you)), ["mention", "ask", "red"])
    }

    func testEsperandoRespostaIsYouWroteLastAndNotDone() {
        XCTAssertEqual(ids(ListPrefs(show: .them)), ["mine"])
    }

    func testNotificacoesPrimeiroPutsBadgesFirstRecencyInside() {
        XCTAssertEqual(ids(ListPrefs(sort: .notif)), ["mention", "red", "mine", "doneMine", "ask", "quiet", "doneOld"])
    }

    func testAbertasPrimeiroPutsDoneLastRecencyInside() {
        XCTAssertEqual(ids(ListPrefs(sort: .open)), ["mine", "mention", "ask", "quiet", "red", "doneMine", "doneOld"])
    }

    func testFilterAndSortCombine() {
        XCTAssertEqual(ids(ListPrefs(show: .you, sort: .notif)), ["mention", "red", "ask"])
    }

    func testTheDMsIgnoreAbertasPrimeiro() {
        let stored = ListPrefs(show: .all, sort: .open)
        XCTAssertEqual(ids(stored, list: .dms), ids(.standard, list: .dms))
        XCTAssertEqual(stored.effective(for: .dms).sort, .recent)
        XCTAssertEqual(stored.effective(for: .inbox).sort, .open)
        XCTAssertEqual(ListPrefs.List.dms.sorts(), [.recent, .notif])
        XCTAssertEqual(ListPrefs.List.room("x").sorts(), [.recent, .notif, .open])
    }

    func testTheOpenRowIsNeverFilteredOut() {
        XCTAssertEqual(ids(ListPrefs(show: .you), keep: "quiet"), ["mention", "ask", "quiet", "red"])
        XCTAssertEqual(ids(ListPrefs(show: .them), keep: "doneOld"), ["mine", "doneOld"])
    }

    func testAChoiceIsKeptPerListPerPerson() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ListArrangeTests"))
        defaults.removePersistentDomain(forName: "ListArrangeTests")
        let theirs = ListPrefs(show: .you, sort: .notif)
        ListPrefs.save(theirs, user: "Ana@deco.cx", list: .room("r1"), defaults: defaults)
        XCTAssertEqual(ListPrefs.load(user: "ana@deco.cx", list: .room("r1"), defaults: defaults), theirs)
        XCTAssertEqual(ListPrefs.load(user: "ana@deco.cx", list: .room("r2"), defaults: defaults), .standard)
        XCTAssertEqual(ListPrefs.load(user: "ana@deco.cx", list: .inbox, defaults: defaults), .standard)
        XCTAssertEqual(ListPrefs.load(user: "bia@deco.cx", list: .room("r1"), defaults: defaults), .standard)
        XCTAssertEqual(ListPrefs.storageKey(user: "Ana@deco.cx", list: .room("r1")), "listPrefs.ana@deco.cx.room:r1")
        XCTAssertEqual(ListPrefs.storageKey(user: "a", list: .dms), "listPrefs.a.dms")
        // A stored "open" in the DMs reads as Recentes.
        ListPrefs.save(ListPrefs(sort: .open), user: "ana@deco.cx", list: .dms, defaults: defaults)
        XCTAssertEqual(ListPrefs.load(user: "ana@deco.cx", list: .dms, defaults: defaults), .standard)
        // Restaurar removes the saved choice.
        ListPrefs.save(.standard, user: "ana@deco.cx", list: .room("r1"), defaults: defaults)
        XCTAssertNil(defaults.object(forKey: ListPrefs.storageKey(user: "ana@deco.cx", list: .room("r1"))))
        // No one signed in: nothing saved, the default.
        ListPrefs.save(theirs, user: nil, list: .inbox, defaults: defaults)
        XCTAssertEqual(ListPrefs.load(user: nil, list: .inbox, defaults: defaults), .standard)
    }
}
