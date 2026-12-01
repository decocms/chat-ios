import Foundation

/// deco.chat's REST side, as the person (Bearer with scope `person`).
/// Routes and shapes mirror decocms/chat `src/api.ts` and `shared/schemas.ts`.
struct ChatAPI {
    let origin: URL
    let token: () async throws -> String
    var session: URLSession = ChatOAuth.makeSession()

    // MARK: Account

    func me() async throws -> Me { try await get("/api/me") }

    /// /api/me and its raw bytes, for the home's disk cache.
    func meWithData() async throws -> (Me, Data) {
        let data: Data = try await raw("GET", "/api/me")
        return (try JSONDecoder().decode(Me.self, from: data), data)
    }

    /// "Como você entra": each sign-in method, when it was last used and how often.
    func logins() async throws -> [Login] {
        struct Result: Decodable { let logins: [Login] }
        return try await (get("/api/me/logins") as Result).logins
    }

    func setName(_ name: String) async throws {
        let _: Ignored = try await send("POST", "/api/me", json: ["name": name])
    }

    /// A JPEG of at most 1 MB (the server's limit); returns the new photo version.
    func setAvatar(jpeg: Data) async throws -> Double {
        struct Result: Decodable { let avatar: Double }
        return try await (send("POST", "/api/me/avatar", body: jpeg, contentType: "image/jpeg") as Result).avatar
    }

    func setReadReceipts(_ on: Bool) async throws -> Bool {
        struct Result: Decodable { let on: Bool }
        return try await (send("POST", "/api/me/read-receipts", json: ["on": on]) as Result).on
    }

    func setHandle(_ handle: String) async throws -> String {
        struct Result: Decodable { let handle: String }
        return try await (send("POST", "/api/me/handle", json: ["handle": handle]) as Result).handle
    }

    func setProfilePublic(_ on: Bool) async throws -> ProfileSettings {
        try await send("POST", "/api/me/profile", json: ["public": on])
    }

    /// A profile by handle, or by email for someone you share a room with.
    func profile(_ who: String) async throws -> Profile {
        try await get("/auth/profile/\(who.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? who)")
    }

    // MARK: Rooms by link

    /// Where you stand with a room from its link (`/auth/room/:id`).
    func access(_ roomID: String) async throws -> RoomAccess { try await get("/auth/room/\(roomID)") }

    func requestAccess(_ roomID: String) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(roomID)/request", json: [:])
    }

    func answerInvite(_ roomID: String, yes: Bool) async throws {
        let _: Ignored = try await send("POST", "/api/books/\(roomID)/invite", json: ["yes": yes])
    }

    // MARK: Transport

    private struct Ignored: Decodable {}
    private struct ErrorBody: Decodable { let error: String }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try await send("GET", path, body: nil, contentType: nil)
    }

    private func send<T: Decodable>(_ method: String, _ path: String, json: [String: Any]) async throws -> T {
        try await send(method, path, body: JSONSerialization.data(withJSONObject: json), contentType: "application/json")
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: Data?, contentType: String?) async throws -> T {
        let data = try await raw(method, path, body: body, contentType: contentType)
        return try JSONDecoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    func raw(_ method: String, _ path: String, body: Data? = nil, contentType: String? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: path, relativeTo: origin)!)
        request.httpMethod = method
        request.httpBody = body
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "content-type") }
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            if let body = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                throw APIError(status: http.statusCode, message: body.error)
            }
            throw APIError(status: http.statusCode, message: "HTTP \(http.statusCode)")
        }
        return data
    }
}

struct APIError: Error, LocalizedError, Equatable {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

struct Login: Decodable, Equatable, Identifiable {
    let method: String
    let last: Double
    let n: Int
    var id: String { method }

    /// The web's labels (web/features/account).
    var label: String {
        switch method {
        case "studio": String(localized: "Conta deco")
        case "email", "code": String(localized: "Código por email")
        case "invite": String(localized: "Link de convite")
        default: method
        }
    }
}

struct RoomAccess: Decodable, Equatable {
    enum State: String, Decodable { case missing, out, ask, asked, invited, member }
    let state: State
    let title: String?
    let inviter: String?
}

struct ProfileSettings: Decodable, Equatable {
    let handle: String
    let `public`: Bool
}

struct Profile: Decodable, Equatable {
    struct Stats: Decodable, Equatable {
        let tokens: Double
        let messages: Int
        let deploys: Int
        let limits: Int
    }

    let handle: String
    let name: String
    let `public`: Bool
    let `self`: Bool
    let since: Double
    let totals: Stats
}
