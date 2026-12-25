import XCTest

/// chat.doc-canvas: CanvasPage (App/Core/CanvasPage.swift, compiled into this target too), the canvas tab's page and
/// the open_canvas event, as decocms/chat#1707 sends and mounts them.
final class CanvasPageTests: XCTestCase {
    /// decoCanvas.mount's options: the doc's own y-room on /yjs over ws(s), who draws.
    func testMountGoesToTheDocsLiveSocket() throws {
        let json = CanvasPage.mount(origin: URL(string: "https://chat.decocms.com/")!, room: "abc~t1", by: "gui@deco.cx",
                                    name: "Gui", color: "#a696ff")
        let options = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: String])
        XCTAssertEqual(options["url"], "wss://chat.decocms.com/yjs")
        XCTAssertEqual(options["room"], "abc~t1")
        XCTAssertEqual(options["by"], "gui@deco.cx")
        XCTAssertEqual(options["name"], "Gui")
        XCTAssertEqual(options["color"], "#a696ff")
        let local = CanvasPage.mount(origin: URL(string: "http://localhost:8787")!, room: "abc", by: "", name: "", color: "")
        XCTAssertTrue(local.contains("\"ws:\\/\\/localhost:8787\\/yjs\""), local)
    }

    /// shared/events.ts openDoc: `epic` "" is the room's doc (main here); `pane: "canvas"` is open_canvas.
    func testOpenDocSaysWhichThreadAndTab() {
        XCTAssertEqual(CanvasPage.openDoc(["epic": "t1", "pane": "canvas"]).map { "\($0.thread) \($0.canvas)" }, "t1 true")
        XCTAssertEqual(CanvasPage.openDoc(["epic": ""]).map { "\($0.thread) \($0.canvas)" }, "main false")
        XCTAssertNil(CanvasPage.openDoc(["pane": "canvas"]))
    }

    /// The page's calls on the board take only a method and a plain word or number: nothing from outside runs as JS.
    func testCallsCarryNoScript() {
        XCTAssertEqual(CanvasPage.call("setTool", "rect"), "window.board&&board.setTool(\"rect\")")
        XCTAssertEqual(CanvasPage.call("zoomBy", number: 1.2), "window.board&&board.zoomBy(1.2)")
        XCTAssertEqual(CanvasPage.call("setTool", "x\");alert(1)//"), "window.board&&board.setTool(\"xalert\")")
        XCTAssertEqual(CanvasPage.call("undo"), "window.board&&board.undo()")
    }

    /// Light and dark: the web's tokens the board's SVG reads (--vb-*), and the state it reports.
    func testThemeTokensAndState() {
        XCTAssertTrue(CanvasPage.css(dark: false).contains("--vb-card:#fffffd"))
        XCTAssertTrue(CanvasPage.css(dark: true).contains("--vb-card:oklch(21% 0 0)"))
        XCTAssertTrue(CanvasPage.css(dark: true).contains("color-scheme:dark"))
        let state = CanvasPage.State(["tool": "rect", "zoom": 1.2, "selected": 1, "count": 3, "canUndo": true])
        XCTAssertEqual(state.tool, "rect")
        XCTAssertEqual(state.zoom, 1.2)
        XCTAssertEqual(state.count, 3)
        XCTAssertTrue(state.canUndo)
        XCTAssertFalse(state.canRedo)
    }
}
