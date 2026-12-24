import XCTest

/// MessageApps (App/Core/MessageApps.swift, compiled into this target with DocAppMarker): which lines of a message are
/// apps, and which embeds open live.
final class MessageAppsTests: XCTestCase {
    func testAMarkerLineIsAnAppAndTheRestStaysText() {
        let parts = MessageApps.parts("olha o painel\n[[app:conn1/dash?org=acme|g]]\nvaleu")
        XCTAssertEqual(parts, [
            .text("olha o painel"),
            .app(DocAppMarker(connection: "conn1", tool: "dash", args: ["org": "acme"], size: "g")),
            .text("valeu"),
        ])
    }

    func testARoomAppWithoutSizeIsMedium() {
        XCTAssertEqual(MessageApps.parts("[[app:room/vendas]]"), [.app(DocAppMarker(connection: "room", tool: "vendas"))])
    }

    func testAMarkerInsideTextOrACodeFenceIsText() {
        XCTAssertEqual(MessageApps.parts("veja [[app:room/vendas]] aqui"), [.text("veja [[app:room/vendas]] aqui")])
        let fenced = "```\n[[app:room/vendas]]\n```"
        XCTAssertEqual(MessageApps.parts(fenced), [.text(fenced)])
    }

    func testOnlyTheThreeMostRecentEmbedsAreLive() {
        let feed = [
            (id: 1, text: "[[app:room/a]]"),
            (id: 2, text: "[[app:room/b]]\n[[app:room/c|p]]"),
            (id: 3, text: "sem app"),
            (id: 4, text: "[[app:conn/tool]]"),
        ]
        XCTAssertEqual(MessageApps.liveKeys(feed), ["4#0", "2#1", "2#0"])
        XCTAssertFalse(MessageApps.liveKeys(feed).contains(MessageApps.key(1, 0)))
    }
}
