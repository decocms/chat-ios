import Foundation

/// Studio's org-scoped REST surface.
///
/// Two shapes of call, because Studio has two:
///
/// - **Tools** — `POST /api/{org}/tools/{NAME}`, the tool's input as the raw body
///   and its output as the raw response. No `{input}` wrapper, no `{result}`
///   envelope, no MCP content array. A bearer is accepted and the org comes from
///   the path, so no `x-org-*` headers.
/// - **Organizations** — which a bearer alone cannot list. Better Auth's own
///   endpoints reject an MCP token, so the session bridge mints a cookie first.
struct StudioAPI {
    var baseURL = URL(string: "https://studio.decocms.com")!
    /// No ambient cookies, for the same reason as the OAuth client: Better Auth
    /// reads a stray `Cookie` as "browser" and starts enforcing CSRF. The one
    /// place a cookie is genuinely needed sets the header by hand.
    var session: URLSession = StudioOAuth.makeSession()

    let accessToken: String

    // MARK: - Tools

    func callTool<Output: Decodable>(
        _ name: String, org: String, input: [String: String] = [:], as _: Output.Type
    ) async throws -> Output {
        var request = URLRequest(url: baseURL.appending(path: "/api/\(org)/tools/\(name)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "authorization")
        request.httpBody = try JSONEncoder().encode(input)

        let (data, response) = try await session.data(for: request)
        try Self.check(response, data, step: name)
        return try Self.decoder.decode(Output.self, from: data)
    }

    // MARK: - Organizations

    /// Mints a Better Auth session cookie from the MCP bearer.
    private func bridgedSessionToken() async throws -> String {
        var request = URLRequest(
            url: baseURL.appending(path: "/api/auth/desktop/session-from-oauth")
        )
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "authorization")

        let (data, response) = try await session.data(for: request)
        try Self.check(response, data, step: "session bridge")
        return try Self.decoder.decode(BridgedSession.self, from: data).sessionToken
    }

    func organizations() async throws -> [Organization] {
        let sessionToken = try await bridgedSessionToken()

        var request = URLRequest(url: baseURL.appending(path: "/api/auth/organization/list"))
        // Already percent-encoded by the bridge; re-encoding here breaks it.
        request.setValue("better-auth.session_token=\(sessionToken)",
                         forHTTPHeaderField: "cookie")

        let (data, response) = try await session.data(for: request)
        try Self.check(response, data, step: "organization list")

        // Better Auth has shipped both a bare array and `{data: [...]}`.
        let all: [Organization]
        if let bare = try? Self.decoder.decode([Organization].self, from: data) {
            all = bare
        } else {
            all = try Self.decoder.decode(OrganizationEnvelope.self, from: data).data
        }
        // The endpoint does not filter archived orgs; the web client does it too.
        return all.filter { !$0.isArchived }
    }

    // MARK: - Plumbing

    static let decoder = JSONDecoder()

    private static func check(_ response: URLResponse, _ data: Data, step: String) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw APIError(step: step, status: http.statusCode,
                           body: String(decoding: data, as: UTF8.self))
        }
    }
}

struct APIError: Error, LocalizedError {
    let step: String
    let status: Int
    let body: String

    /// The token expired; the caller should refresh once and retry.
    var isUnauthorized: Bool { status == 401 || status == 403 }

    var errorDescription: String? {
        isUnauthorized ? "Your session expired. Sign in again."
            : "\(step) failed (HTTP \(status)): \(body)"
    }
}

private struct BridgedSession: Decodable {
    let sessionToken: String
}

private struct OrganizationEnvelope: Decodable {
    let data: [Organization]
}

struct Organization: Identifiable, Hashable, Decodable {
    let id: String
    let name: String
    let slug: String
    let logo: String?
    /// Arrives as a JSON *string* on this endpoint, and as an object elsewhere.
    let isArchived: Bool

    private enum CodingKeys: String, CodingKey {
        case id, name, slug, logo, metadata
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        slug = try c.decodeIfPresent(String.self, forKey: .slug) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? slug
        logo = try c.decodeIfPresent(String.self, forKey: .logo)
        isArchived = Self.archived(
            from: try? c.decodeIfPresent(String.self, forKey: .metadata)
        )
    }

    init(id: String, name: String, slug: String, logo: String? = nil, isArchived: Bool = false) {
        self.id = id
        self.name = name
        self.slug = slug
        self.logo = logo
        self.isArchived = isArchived
    }

    static func archived(from metadata: String?) -> Bool {
        guard let metadata, let data = metadata.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return object["archived"] as? Bool ?? false
    }
}

/// `TASK_BOARD_ITEM_LIST` returns `{items: [...]}`.
struct BoardItems: Decodable {
    let items: [Room]
}

/// `TASK_BOARD_COMMENT_LIST` returns `{comments: [...]}`; activity `{activity: [...]}`.
struct BoardComments: Decodable {
    let comments: [RoomMessage.Comment]
}

struct BoardActivity: Decodable {
    let activity: [RoomMessage.Activity]
}
