import XCTest

/// SocketURL (App/Core/SocketURL.swift, compiled into this target too): the room socket opens on the thread on screen
/// at each connect. The server's open reads its `t` for you, your "seen" there since decocms/chat#1627, so a reconnect
/// or the way back into the app on a thread must not open (and read) main.
final class SocketURLTests: XCTestCase {
    private let base = URL(string: "wss://chat.decocms.com/ws/e557920a4fe6")!

    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    /// You are on a thread when the socket reconnects: it opens there, not on main.
    func testAReconnectOpensTheThreadOnScreen() {
        var shown = "main"
        let connect = { SocketURL.connect(self.base, thread: shown, lastClose: 1006, resume: [("since", "42")]) }
        XCTAssertEqual(query(connect())["t"], "main")
        shown = "a5671a52"
        let again = connect()
        XCTAssertEqual(query(again)["t"], "a5671a52")
        XCTAssertEqual(query(again)["rc"], "1006")
        XCTAssertEqual(query(again)["since"], "42")
    }

    /// The socket's own URL (as it was built once with `?t=main`) never wins over the thread on screen.
    func testTheThreadOnScreenReplacesAFixedOne() {
        let fixed = URL(string: "wss://chat.decocms.com/ws/e557920a4fe6?t=main")!
        let url = SocketURL.connect(fixed, thread: "a5671a52", lastClose: 0, resume: [])
        XCTAssertEqual(url.absoluteString, "wss://chat.decocms.com/ws/e557920a4fe6?t=a5671a52")
    }

    /// /ws-me and the call socket: no thread, and their own query stays.
    func testNoThread() {
        let call = URL(string: "wss://chat.decocms.com/ws/e557920a4fe6?call=1")!
        XCTAssertEqual(SocketURL.connect(call, thread: nil, lastClose: 0, resume: []).absoluteString,
                       "wss://chat.decocms.com/ws/e557920a4fe6?call=1")
        XCTAssertEqual(SocketURL.connect(base, thread: nil, lastClose: 0, resume: []).absoluteString,
                       "wss://chat.decocms.com/ws/e557920a4fe6")
    }
    /// The Inbox triage's "Responder" (SocketURL.triageReply): a peek, so the server's open neither reads the item's
    /// thread nor counts you as looking at it (chat src/book.ts, `peek=1` without `reads=1`). It still opens on that
    /// thread, for its window of messages.
    func testTheTriageReplyIsAPeekThatReadsNothing() {
        let origin = URL(string: "https://chat.decocms.com")!
        let base = SocketURL.base(origin: origin, path: "/ws/e557920a4fe6", open: SocketURL.triageReply)
        let url = SocketURL.connect(base, thread: "a5671a52", lastClose: 1006, resume: [("since", "42")])
        let q = query(url)
        XCTAssertEqual(url.scheme, "wss")
        XCTAssertEqual(q["peek"], "1")
        XCTAssertNil(q["reads"])
        XCTAssertEqual(q["t"], "a5671a52")
        XCTAssertEqual(q["rc"], "1006")
        XCTAssertEqual(q["since"], "42")
    }

    /// A room's own socket is not a peek: the open reads the thread on screen (your "seen" there).
    func testARoomSocketIsNotAPeek() {
        let origin = URL(string: "https://chat.decocms.com")!
        XCTAssertEqual(SocketURL.base(origin: origin, path: "/ws/e557920a4fe6").absoluteString,
                       "wss://chat.decocms.com/ws/e557920a4fe6")
        XCTAssertEqual(SocketURL.base(origin: origin, path: "/ws/e557920a4fe6", call: true).absoluteString,
                       "wss://chat.decocms.com/ws/e557920a4fe6?call=1")
        XCTAssertEqual(SocketURL.base(origin: URL(string: "http://localhost:8787")!, path: "/ws/x").scheme, "ws")
    }
}
