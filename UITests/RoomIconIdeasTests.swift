import XCTest

/// RoomIconIdeas (App/Core/RoomIconIdeas.swift, compiled into this target too): "Ícone da sala"'s ideas are the web's
/// (decocms/chat web/features/rooms/iconIdeas.ts, #1759). `room_icon_ideas.json` is what the web's own function answers
/// for 45 names × 4 colors × 3 rounds (tools/room-icon-ideas/fixture.sh, decocms/chat ac9e4e00; the same 540 cases as
/// chat-android's RoomIconIdeasTest).
final class RoomIconIdeasTests: XCTestCase {
    func testTheIdeasAreTheWebsForEveryCase() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "room_icon_ideas", withExtension: "json"),
                                "room_icon_ideas.json is not in the test bundle")
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[Any]])
        XCTAssertEqual(rows.count, 540)
        var failures = 0
        for row in rows {
            let title = try XCTUnwrap(row[0] as? String)
            let tint = row[1] as? String
            let round = try XCTUnwrap(row[2] as? Int)
            let want = try XCTUnwrap(row[3] as? String)
            let got = RoomIconIdeas.ideas(title: title, tint: tint, round: round)
                .map { "\($0.kind.rawValue):\($0.text):\($0.tint)" }.joined(separator: "|")
            if got != want {
                failures += 1
                XCTFail("\"\(title)\" \(tint ?? "nil") round \(round): \(got) ≠ web \(want)")
            }
        }
        XCTAssertEqual(failures, 0)
    }

    func testInitialsAndTheEmojiTheNameSuggestsFirst() {
        XCTAssertEqual(RoomIconIdeas.initials("Aurora Casa · lançamento"), "AC")
        XCTAssertEqual(RoomIconIdeas.initials("Financeiro"), "Fi")
        XCTAssertEqual(RoomIconIdeas.initials("Plano de marketing"), "PM", "small words give no initial")
        XCTAssertEqual(RoomIconIdeas.initials("  ·  "), "#")
        XCTAssertEqual(Array(RoomIconIdeas.emojis("Lançamento da loja").prefix(2)), ["🚀", "🛍️"])
        XCTAssertEqual(RoomIconIdeas.emojis("x").count, RoomIconIdeas.anyEmoji.count, "every other emoji once")
    }

    func testGerarOutrasGivesOtherIdeasAndRoundZeroUsesTheRoomsColor() {
        let first = RoomIconIdeas.ideas(title: "Design review", tint: "pink", round: 0)
        XCTAssertEqual(first.map(\.kind), [.emoji, .initials, .emoji])
        XCTAssertEqual(first[1].tint, "pink", "the initials are on the room's own color")
        XCTAssertEqual(Set(first.map(\.tint)).count, 3, "each idea has another color")
        let next = RoomIconIdeas.ideas(title: "Design review", tint: "pink", round: 1)
        XCTAssertNotEqual(first, next)
    }

    func testDarkInkOnEveryRoomColorButPurple() {
        for tint in RoomIconIdeas.tints {
            XCTAssertEqual(RoomIconIdeas.lightInk(tint), tint == "purple", tint)
        }
    }

    func testTheBannerOnlyForTheOwnerOfANewRoomWithNoIcon() {
        let now = 1_000_000_000_000.0, day = 86_400_000.0
        func shows(owner: String? = "ana@x.test", dm: Bool = false, group: Bool = false, icon: Double? = nil,
                   age: Double = day, me: String? = "ana@x.test", hidden: Bool = false) -> Bool {
            RoomIconIdeas.showsHint(owner: owner, isDM: dm, isGroup: group, icon: icon, createdAt: now - age,
                                    me: me, now: now, hidden: hidden)
        }
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(owner: "bia@x.test"), "not who made the room")
        XCTAssertFalse(shows(dm: true))
        XCTAssertFalse(shows(group: true))
        XCTAssertFalse(shows(icon: 3), "the room has an icon")
        XCTAssertTrue(shows(icon: 0), "0 is no icon")
        XCTAssertFalse(shows(age: 7 * day), "7 days after it was made")
        XCTAssertTrue(shows(age: 7 * day - 1))
        XCTAssertFalse(shows(age: -1), "made in the future")
        XCTAssertFalse(shows(me: nil))
        XCTAssertFalse(shows(hidden: true), "its ✕")
        XCTAssertFalse(RoomIconIdeas.showsHint(owner: "ana@x.test", isDM: false, isGroup: false, icon: nil, createdAt: 0,
                                               me: "ana@x.test", now: now, hidden: false), "no creation time")
    }

    func testTheXHidesItPerPersonAndRoomKeepingTheNewest200() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "RoomIconIdeasTests"))
        defaults.removePersistentDomain(forName: "RoomIconIdeasTests")
        let store = RoomIconIdeas.HintStore(defaults: defaults)
        XCTAssertFalse(store.hidden(email: "ana@x.test", room: "r1"))
        store.hide(email: "ana@x.test", room: "r1")
        XCTAssertTrue(store.hidden(email: "ana@x.test", room: "r1"))
        XCTAssertFalse(store.hidden(email: "bia@x.test", room: "r1"), "another person")
        XCTAssertFalse(store.hidden(email: "ana@x.test", room: "r2"), "another room")
        for i in 0 ..< 200 { store.hide(email: "ana@x.test", room: "x\(i)") }
        XCTAssertFalse(store.hidden(email: "ana@x.test", room: "r1"), "the oldest goes after 200")
        XCTAssertTrue(store.hidden(email: "ana@x.test", room: "x199"))
        defaults.removePersistentDomain(forName: "RoomIconIdeasTests")
    }

    func testTheRequestGoesToYourAgentThatIsOnAListeningOneFirst() {
        typealias C = RoomIconIdeas.Caller
        let me = "Ana.Souza@x.test"
        let callable = [
            C(id: "a0", name: "claude", email: "bia@x.test", on: true, listening: true),
            C(id: "a1", name: "claude-docs", email: me, on: false, listening: false),
            C(id: "a2", name: "codex", email: me, on: true, listening: false),
            C(id: "a3", name: "claude-2", email: me, on: true, listening: true),
        ]
        XCTAssertEqual(RoomIconIdeas.requestAgentTag(callable: callable, roster: [], me: me), "ana.souza-claude-2",
                       "listening first; no roster handle: the full form from the email")
        XCTAssertEqual(RoomIconIdeas.requestAgentTag(callable: callable, roster: [.init(agentID: "a3", handle: "ana-claude-2")], me: me),
                       "ana-claude-2", "the server's handle wins")
        XCTAssertEqual(RoomIconIdeas.requestAgentTag(callable: Array(callable.prefix(3)), roster: [], me: me), "ana.souza-codex",
                       "on but not listening")
        XCTAssertNil(RoomIconIdeas.requestAgentTag(callable: Array(callable.prefix(2)), roster: [], me: me), "none of yours is on")
    }

    func testTheRequestTextIsTheWebsWordForWord() {
        XCTAssertEqual(RoomIconIdeas.requestText(english: false, tag: "ana-claude", title: " Aurora Casa "),
                       "@ana-claude cria 3 opções de ícone pra esta sala (\"Aurora Casa\"): quadradas, PNG de 256 px, até 256 KB cada, desenhadas aí na minha máquina. Envia as 3 aqui e me pede pra escolher; quando eu escolher, aplica com set_room_icon (file_id).")
        XCTAssertEqual(RoomIconIdeas.requestText(english: true, tag: "ana-claude", title: ""),
                       "@ana-claude make 3 icon options for this room (\"this room\"): square, 256 px PNG, at most 256 KB each, drawn on my machine. Upload the 3 here and ask me to pick one; when I pick, set it with set_room_icon (file_id).")
        XCTAssertTrue(RoomIconIdeas.requestText(english: false, tag: "a", title: "  ").contains("(\"esta sala\")"))
    }

    func testNovaSalasTitleIsTheFirstLine() {
        XCTAssertEqual(RoomIconIdeas.draftTitle("  lançar o app\ncom a ana@x.test "), "lançar o app")
        XCTAssertEqual(RoomIconIdeas.draftTitle(String(repeating: "a", count: 200)).count, 120)
    }
}
