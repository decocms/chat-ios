import AVFoundation
import Foundation

/// What a voice note needs from deco.chat. `ChatAPI` is the real one (ChatAPI+VoiceNote.swift); the UI tests and the
/// sample data use a stand-in. The Watch app can give its own transport.
protocol VoiceNoteServer {
    /// Your Inbox room (decocms/chat src/smartInbox.ts: `POST /api/smart-inbox`, made on the first open).
    func inboxRoom() async throws -> String
    /// `POST /api/books/:id/stt`: at most 4 MB of audio a call.
    func transcribe(room: String, audio: Data, type: String, lang: String) async throws -> String
    /// `POST /api/books/:id/files`; returns the file's id.
    func upload(room: String, data: Data, name: String, type: String) async throws -> String
    /// `POST /api/books/:id/post` in the main thread. The same `clientID` again is the same message (a retry).
    func post(room: String, text: String, files: [String], clientID: String) async throws
}

/// One recorded note, kept on the device until it is in your Inbox.
struct VoiceNote: Codable, Equatable, Identifiable {
    let id: String
    let createdAt: Date
    var duration: TimeInterval
}

/// voice-note.send: puts a voice note in your Inbox, always. The message is the transcript, with the audio attached,
/// so your agent there reads it and acts. The note's files stay on the device until the post succeeds, so a failed
/// send can be retried (by the screen, or on the next open of the app) and nothing is lost.
///
/// Requests per note, worst case: 1 Inbox + 6 transcriptions × 3 tries + 1 or 2 uploads + 1 post = 22, and a
/// transcript is cached after its first run, so a retry only re-sends the upload and the post.
actor VoiceNoteSender {
    /// Under the server's STT_AUDIO_MAX (4,000,000 bytes, decocms/chat shared/schemas.ts).
    static let chunkBytes = 3_900_000
    /// A longer note is transcribed in pieces of 10 minutes: about 2.4 MB at 32 kbps.
    static let chunkSeconds: TimeInterval = 10 * 60
    /// decocms/chat shared/composition.ts MESSAGE_TEXT_LIMIT. A longer transcript goes in a file beside the audio.
    static let textLimit = 4000
    static let audioType = "audio/mp4"

    enum SendError: LocalizedError {
        case missing, busy
        var errorDescription: String? {
            switch self {
            case .missing: String(localized: "A gravação não está mais no aparelho.")
            case .busy: String(localized: "Essa nota já está sendo enviada.")
            }
        }
    }

    let server: VoiceNoteServer
    let directory: URL
    let lang: String
    /// Waits before a transcription retried after a 429. Tests set 0.
    var retryDelay: Duration = .seconds(3)
    private var sending: Set<String> = []

    init(server: VoiceNoteServer, directory: URL = VoiceNoteSender.defaultDirectory,
         lang: String = Locale.current.language.languageCode?.identifier ?? "pt", retryDelay: Duration = .seconds(3)) {
        self.server = server
        self.directory = directory
        self.lang = lang
        self.retryDelay = retryDelay
    }

    /// Application Support, not Caches: iOS never purges it, and the note waits there until it is sent.
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "VoiceNotes", directoryHint: .isDirectory)
    }

    nonisolated static func audioURL(_ id: String, in directory: URL) -> URL { directory.appending(path: "\(id).m4a") }

    // MARK: The queue

    /// A new note's id and the file to record into.
    nonisolated static func newNote(in directory: URL = defaultDirectory) -> (id: String, url: URL) {
        let id = UUID().uuidString.lowercased()
        return (id, audioURL(id, in: directory))
    }

    /// Registers a finished recording, so it is sent or retried later.
    func keep(id: String, duration: TimeInterval, createdAt: Date = Date()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let note = VoiceNote(id: id, createdAt: createdAt, duration: duration)
        try JSONEncoder().encode(note).write(to: metaURL(id), options: .atomic)
    }

    /// Notes recorded and not sent yet, oldest first.
    func pending() -> [VoiceNote] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(VoiceNote.self, from: Data(contentsOf: $0)) }
            .filter { FileManager.default.fileExists(atPath: Self.audioURL($0.id, in: directory).path) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Sends every waiting note once (the app's open). Returns how many went.
    @discardableResult
    func flush() async -> Int {
        var sent = 0
        for note in pending() where !sending.contains(note.id) {
            if (try? await send(note.id)) != nil { sent += 1 }
        }
        return sent
    }

    /// Drops a note that will not be sent.
    func discard(_ id: String) {
        for url in [Self.audioURL(id, in: directory), metaURL(id), transcriptURL(id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Send

    /// Transcribes, uploads and posts one note to your Inbox, then deletes it from the device. Throws when the upload
    /// or the post fails; the note stays and can be sent again. A failed transcription does not stop the send: the
    /// audio still goes, with a line that says there is no transcript.
    func send(_ id: String) async throws {
        guard !sending.contains(id) else { throw SendError.busy }
        sending.insert(id)
        defer { sending.remove(id) }
        let audioURL = Self.audioURL(id, in: directory)
        guard let audio = try? Data(contentsOf: audioURL), !audio.isEmpty else { throw SendError.missing }
        let note = (try? JSONDecoder().decode(VoiceNote.self, from: Data(contentsOf: metaURL(id))))
            ?? VoiceNote(id: id, createdAt: Date(), duration: 0)
        let duration = note.duration > 0 ? note.duration
            : ((try? await AVURLAsset(url: audioURL).load(.duration).seconds) ?? 0)
        let room = try await server.inboxRoom()
        let transcript = try await transcriptOf(id, audio: audio, url: audioURL, duration: duration, room: room)
        let header = Self.header(duration: duration)
        let message = Self.messageText(header: header, transcript: transcript)
        let stamp = Self.fileStamp(note.createdAt)
        var files = [try await server.upload(room: room, data: audio, name: "nota-de-voz-\(stamp).m4a", type: Self.audioType)]
        if message.overflow, let transcript {
            files.append(try await server.upload(room: room, data: Data(transcript.utf8),
                                                 name: "nota-de-voz-\(stamp).md", type: "text/markdown"))
        }
        try await server.post(room: room, text: message.text, files: files, clientID: "voice-\(id)")
        discard(id)
    }

    /// The transcript, cached beside the note after its first run (also an empty one: a retry must not hit the
    /// transcription again). nil = no part could be transcribed.
    private func transcriptOf(_ id: String, audio: Data, url: URL, duration: TimeInterval, room: String) async throws -> String? {
        let cache = transcriptURL(id)
        if let cached = try? String(contentsOf: cache, encoding: .utf8) { return cached.isEmpty ? nil : cached }
        var parts: [String?] = []
        for range in Self.chunks(duration: duration, bytes: audio.count) {
            let piece: Data? = if let range { try? await Self.export(url, range: range) } else { audio }
            parts.append(piece == nil ? nil : await transcribe(piece!, room: room))
        }
        let text = Self.join(parts)
        try? (text ?? "").write(to: cache, atomically: true, encoding: .utf8)
        return text
    }

    /// One piece; a 429 (the server's limit is per person and minute) waits and tries again, at most 3 tries.
    private func transcribe(_ audio: Data, room: String) async -> String? {
        for attempt in 0 ..< 3 {
            do {
                return try await server.transcribe(room: room, audio: audio, type: Self.audioType, lang: lang)
            } catch let error as APIError where error.status == 429 && attempt < 2 {
                try? await Task.sleep(for: retryDelay)
            } catch {
                return nil
            }
        }
        return nil
    }

    private func metaURL(_ id: String) -> URL { directory.appending(path: "\(id).json") }
    private func transcriptURL(_ id: String) -> URL { directory.appending(path: "\(id).txt") }

    // MARK: Pure parts (tested)

    /// The pieces to transcribe: nil = the whole file (it fits in one call), else time ranges in seconds.
    static func chunks(duration: TimeInterval, bytes: Int, maxBytes: Int = chunkBytes,
                       seconds: TimeInterval = chunkSeconds) -> [Range<TimeInterval>?] {
        guard bytes > maxBytes, duration > 0 else { return [nil] }
        return stride(from: 0, to: duration, by: seconds).map { $0 ..< min($0 + seconds, duration) }
    }

    /// The pieces' text in order. A piece that failed is marked, so the reader knows a part is missing.
    static func join(_ parts: [String?]) -> String? {
        guard parts.contains(where: { $0 != nil }) else { return nil }
        if parts.count == 1 { return parts[0]?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return parts.map { $0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? String(localized: "[trecho sem transcrição]") }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// The message: a header, then the transcript. Over the server's limit the text is cut and the whole transcript
    /// goes in a file (`overflow`).
    static func messageText(header: String, transcript: String?, limit: Int = textLimit) -> (text: String, overflow: Bool) {
        guard let transcript, !transcript.isEmpty else {
            return ("\(header)\n\n" + String(localized: "(sem transcrição: ouça o áudio)"), false)
        }
        let full = "\(header)\n\n\(transcript)"
        if full.count <= limit { return (full, false) }
        let tail = "…\n\n" + String(localized: "(transcrição completa no arquivo anexo)")
        let room = max(0, limit - header.count - 2 - tail.count)
        return ("\(header)\n\n\(transcript.prefix(room))\(tail)", true)
    }

    /// "Nota de voz · 1:23".
    static func header(duration: TimeInterval) -> String {
        String(localized: "Nota de voz · \(clock(duration))")
    }

    /// 83 → "1:23"; 3600 → "1:00:00".
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func fileStamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd-HHmm"
        return format.string(from: date)
    }

    /// A piece of the note as its own .m4a, with no re-encoding (passthrough keeps the 32 kbps).
    static func export(_ url: URL, range: Range<TimeInterval>) async throws -> Data {
        #if os(watchOS)
            throw SendError.missing
        #else
            let asset = AVURLAsset(url: url)
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
                throw SendError.missing
            }
            let out = FileManager.default.temporaryDirectory.appending(path: "voice-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: out) }
            session.outputURL = out
            session.outputFileType = .m4a
            session.timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                                            end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
            await withCheckedContinuation { done in session.exportAsynchronously { done.resume() } }
            guard session.status == .completed else { throw session.error ?? SendError.missing }
            return try Data(contentsOf: out)
        #endif
    }
}
