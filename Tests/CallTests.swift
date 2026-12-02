@testable import Deco
import XCTest

/// call.*: what to pull and drop, the stage's people, and the socket's call events.
final class CallTests: XCTestCase {
    private let peers = [
        CallPeer(email: "me@x", session: "s0", tracks: ["mic", "cam"]),
        CallPeer(email: "ana@x", session: "s1", tracks: ["mic", "cam", "screen"]),
        CallPeer(email: "bia@x", session: "s2", tracks: ["mic", "screen"]),
        CallPeer(email: "gravador-r@call-recorder.invalid", session: "s9", tracks: ["mic"]),
    ]

    func testPullsOthersMicsCamerasAndOneScreenNeverMineOrTheRecorder() {
        let keys = Set(CallPlan.wanted(peers: peers, mySession: "s0", foreground: true).map(\.key))
        XCTAssertEqual(keys, ["s1/mic", "s1/cam", "s1/screen", "s2/mic"])
        // Watching Bia's screen instead.
        XCTAssertTrue(CallPlan.wanted(peers: peers, mySession: "s0", foreground: true, watching: "bia@x").map(\.key).contains("s2/screen"))
        // In the background: audio only.
        XCTAssertEqual(Set(CallPlan.wanted(peers: peers, mySession: "s0", foreground: false).map(\.key)), ["s1/mic", "s2/mic"])
    }

    func testDiffPullsWhatsNewAndClosesWhatsGone() {
        let wanted = CallPlan.wanted(peers: peers, mySession: "s0", foreground: false)
        let (pull, close) = CallPlan.diff(wanted: wanted, pulled: ["s1/mic": "3", "s7/mic": "5"])
        XCTAssertEqual(pull.map(\.key), ["s2/mic"])
        XCTAssertEqual(close, ["5"])
    }

    func testStageIsMeFirstWithoutTheRecorderWhichMeansRecording() {
        XCTAssertEqual(CallPlan.people(peers: peers, me: "ana@x").map(\.email), ["ana@x", "me@x", "bia@x"])
        XCTAssertTrue(CallPlan.recording(peers))
        XCTAssertTrue(CallPlan.isOngoing("📞 iniciou uma call."))
        XCTAssertFalse(CallPlan.isOngoing("📞 Call de 12 min."))
    }

    func testSocketCallAndRingEvents() {
        let call = RoomEvent.parse(Data(#"{"jsonrpc":"2.0","method":"call","params":{"call":[{"email":"a@x","session":"s1","tracks":["mic"],"muted":true}],"thread":"e1","ring":{"from":"a@x","to":"b@x","until":5}}}"#.utf8))
        XCTAssertEqual(call, .call(peers: [CallPeer(email: "a@x", session: "s1", tracks: ["mic"], muted: true)], thread: "e1",
                                   ring: CallRing(from: "a@x", to: "b@x", until: 5)))
        let stop = RoomEvent.parse(Data(#"{"jsonrpc":"2.0","method":"ring","params":{"book":"r1"}}"#.utf8))
        XCTAssertEqual(stop, .ring(book: "r1", from: nil, until: 0, name: nil))
    }
}
