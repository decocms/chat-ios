@testable import Deco
import XCTest

/// voice-note: the Action Button's note goes to your Inbox, always, with its transcript; a failed send keeps the note
/// on the device and a retry is the same message (the same client_id).
final class VoiceNoteTests: XCTestCase {
    /// Records what the sender asks, in order. `failUploads` fails that many uploads; `sttStatus` fails transcriptions.
    final class FakeServer: VoiceNoteServer {
        var calls: [String] = []
        var posts: [(text: String, files: [String], clientID: String)] = []
        var failUploads = 0
        var sttStatus: [Int] = []
        var transcripts: [String] = []

        func inboxRoom() async throws -> String {
            calls.append("inbox")
            return "si0123456789abcdef0123"
        }

        func transcribe(room: String, audio _: Data, type: String, lang _: String) async throws -> String {
            calls.append("stt:\(room):\(type)")
            if !sttStatus.isEmpty { throw APIError(status: sttStatus.removeFirst(), message: "no") }
            return transcripts.isEmpty ? "ligar para a Ana amanhã" : transcripts.removeFirst()
        }

        func upload(room: String, data _: Data, name: String, type: String) async throws -> String {
            calls.append("upload:\(room):\(type)")
            if failUploads > 0 {
                failUploads -= 1
                throw APIError(status: 503, message: "down")
            }
            return "f\(calls.count)-\(name)"
        }

        func post(room: String, text: String, files: [String], clientID: String) async throws {
            calls.append("post:\(room)")
            posts.append((text, files, clientID))
        }
    }

    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appending(path: "voice-tests-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func note(seconds: Int = 2, duration: TimeInterval = 2, server: FakeServer) async throws -> (VoiceNoteSender, String) {
        let sender = VoiceNoteSender(server: server, directory: dir, lang: "pt", retryDelay: .zero)
        let new = VoiceNoteSender.newNote(in: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try VoiceRecorder.silentM4A(seconds: seconds, to: new.url)
        try await sender.keep(id: new.id, duration: duration)
        return (sender, new.id)
    }

    func testSendsToInboxWithTranscriptAndAudioThenForgetsTheNote() async throws {
        let server = FakeServer()
        let (sender, id) = try await note(duration: 83, server: server)
        try await sender.send(id)
        XCTAssertEqual(server.calls, ["inbox", "stt:si0123456789abcdef0123:audio/mp4", "upload:si0123456789abcdef0123:audio/mp4",
                                      "post:si0123456789abcdef0123"])
        let post = try XCTUnwrap(server.posts.first)
        XCTAssertTrue(post.text.contains("1:23"), "no duration in \(post.text)")
        XCTAssertTrue(post.text.hasSuffix("ligar para a Ana amanhã"))
        XCTAssertEqual(post.files.count, 1, "the audio is not attached")
        XCTAssertTrue(post.files[0].hasSuffix(".m4a"))
        XCTAssertEqual(post.clientID, "voice-\(id)")
        let left = await sender.pending()
        XCTAssertTrue(left.isEmpty, "a sent note stays on the device")
        XCTAssertFalse(FileManager.default.fileExists(atPath: VoiceNoteSender.audioURL(id, in: dir).path))
    }

    func testFailedUploadKeepsTheNoteAndARetryIsTheSameMessage() async throws {
        let server = FakeServer()
        server.failUploads = 1
        let (sender, id) = try await note(server: server)
        do {
            try await sender.send(id)
            XCTFail("the send did not fail")
        } catch {}
        XCTAssertTrue(server.posts.isEmpty)
        let waiting = await sender.pending()
        XCTAssertEqual(waiting.map(\.id), [id], "the note was not kept for a retry")
        // The retry does not transcribe again (cached) and posts with the same client_id.
        let sent = await sender.flush()
        XCTAssertEqual(sent, 1)
        XCTAssertEqual(server.calls.filter { $0.hasPrefix("stt") }.count, 1, "the retry transcribed again")
        XCTAssertEqual(server.posts.map(\.clientID), ["voice-\(id)"])
        let left = await sender.pending()
        XCTAssertTrue(left.isEmpty)
    }

    func testTranscriptionDownStillSendsTheAudio() async throws {
        let server = FakeServer()
        server.sttStatus = [502]
        let (sender, id) = try await note(server: server)
        try await sender.send(id)
        let post = try XCTUnwrap(server.posts.first)
        XCTAssertEqual(post.files.count, 1)
        XCTAssertTrue(post.text.contains("0:02"), post.text)
        XCTAssertFalse(post.text.contains("ligar para a Ana"), "a transcript from a failed transcription")
    }

    func testRateLimitedTranscriptionWaitsAndTriesAgain() async throws {
        let server = FakeServer()
        server.sttStatus = [429, 429]
        let (sender, id) = try await note(server: server)
        try await sender.send(id)
        XCTAssertEqual(server.calls.filter { $0.hasPrefix("stt") }.count, 3, "not 3 tries")
        XCTAssertTrue(try XCTUnwrap(server.posts.first).text.hasSuffix("ligar para a Ana amanhã"))
    }

    /// A note over 4 MB is cut by time into pieces the server can transcribe, with no re-encoding.
    func testExportCutsPieces() async throws {
        // 3 s of audio in pieces of 2 s.
        let new = VoiceNoteSender.newNote(in: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try VoiceRecorder.silentM4A(seconds: 3, to: new.url)
        let ranges = VoiceNoteSender.chunks(duration: 3, bytes: 10, maxBytes: 5, seconds: 2)
        XCTAssertEqual(ranges, [0 ..< 2, 2 ..< 3])
        for case let range? in ranges {
            let piece = try await VoiceNoteSender.export(new.url, range: range)
            XCTAssertFalse(piece.isEmpty, "an empty piece for \(range)")
        }
    }

    func testChunks() {
        XCTAssertEqual(VoiceNoteSender.chunks(duration: 600, bytes: 2_400_000), [nil], "a file under 4 MB goes whole")
        let hour = VoiceNoteSender.chunks(duration: 3600, bytes: 14_400_000)
        XCTAssertEqual(hour.count, 6)
        XCTAssertEqual(hour.last, 3000 ..< 3600)
    }

    func testJoinMarksAMissingPiece() {
        XCTAssertNil(VoiceNoteSender.join([nil, nil]))
        XCTAssertEqual(VoiceNoteSender.join(["  oi "]), "oi")
        let joined = try? XCTUnwrap(VoiceNoteSender.join(["a", nil, "c"]))
        XCTAssertEqual(joined?.components(separatedBy: "\n\n").count, 3)
        XCTAssertTrue(joined?.hasPrefix("a\n\n") == true)
        XCTAssertTrue(joined?.hasSuffix("\n\nc") == true)
    }

    func testLongTranscriptIsCutAndGoesInAFile() async throws {
        let short = VoiceNoteSender.messageText(header: "H", transcript: "oi")
        XCTAssertEqual(short.text, "H\n\noi")
        XCTAssertFalse(short.overflow)
        let long = VoiceNoteSender.messageText(header: "H", transcript: String(repeating: "palavra ", count: 1000))
        XCTAssertTrue(long.overflow)
        XCTAssertLessThanOrEqual(long.text.count, VoiceNoteSender.textLimit)

        let server = FakeServer()
        server.transcripts = [String(repeating: "palavra ", count: 1000)]
        let (sender, id) = try await note(server: server)
        try await sender.send(id)
        let post = try XCTUnwrap(server.posts.first)
        XCTAssertEqual(post.files.count, 2, "the whole transcript is not attached")
        XCTAssertTrue(post.files[1].hasSuffix(".md"))
        XCTAssertLessThanOrEqual(post.text.count, VoiceNoteSender.textLimit)
    }

    func testClock() {
        XCTAssertEqual(VoiceNoteSender.clock(0), "0:00")
        XCTAssertEqual(VoiceNoteSender.clock(83.9), "1:23")
        XCTAssertEqual(VoiceNoteSender.clock(3600), "1:00:00")
    }

    func testRecordLink() throws {
        XCTAssertTrue(VoiceNoteLauncher.isRecordLink(try XCTUnwrap(URL(string: "cx.deco.ios://record"))))
        XCTAssertFalse(VoiceNoteLauncher.isRecordLink(try XCTUnwrap(URL(string: "cx.deco.ios://b/5eb8262ac56f"))))
        XCTAssertNil(RoomLink(try XCTUnwrap(URL(string: "cx.deco.ios://record"))), "the record link opens a room")
    }

    func testIntentOpensTheRecorder() async throws {
        await MainActor.run { VoiceNoteLauncher.shared.presented = false }
        _ = try await RecordToInboxIntent().perform()
        let shown = await MainActor.run { VoiceNoteLauncher.shared.presented }
        XCTAssertTrue(shown)
        XCTAssertTrue(RecordToInboxIntent.openAppWhenRun, "the intent must open the app")
        await MainActor.run { VoiceNoteLauncher.shared.presented = false }
    }
}
