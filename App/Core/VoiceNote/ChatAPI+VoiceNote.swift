import Foundation

/// The real VoiceNoteServer: the person's own requests, as the web's.
extension ChatAPI: VoiceNoteServer {
    func inboxRoom() async throws -> String { try await smartInbox() }

    func transcribe(room: String, audio: Data, type: String, lang: String) async throws -> String {
        struct Result: Decodable { let text: String }
        var path = URLComponents()
        path.path = "/api/books/\(room)/stt"
        path.queryItems = [URLQueryItem(name: "lang", value: lang)]
        let data = try await raw("POST", path.string ?? path.path, body: audio, contentType: type)
        return try JSONDecoder().decode(Result.self, from: data).text
    }

    func upload(room: String, data: Data, name: String, type: String) async throws -> String {
        try await upload(room, data: data, name: name, type: type).id
    }

    func post(room: String, text: String, files: [String], clientID: String) async throws {
        try await post(room, text: text, thread: RoomModel.main, files: files, clientID: clientID)
    }
}
