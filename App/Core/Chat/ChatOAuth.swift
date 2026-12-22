import Foundation

/// deco.chat's OAuth 2.1 surface, as a native app of the person.
///
/// Scope `person` (decocms/chat#656) is what makes the token act as *you* on
/// `/api/*` and `/ws/*`, the way the web's session cookie does. The CLI's scope
/// (`rooms`) would make every post an agent's. Same flow as the desktop app
/// (decocms/chat-desktop `src/person.rs`).
///
/// The redirect is loopback (`http://127.0.0.1:<port>/callback`): the server
/// refuses custom schemes, and accepts loopback for native clients. The app
/// listens on that port while the sign-in sheet is open (`LoopbackListener`).
struct ChatOAuth {
    static let scope = "person offline_access"

    var origin = URL(string: "https://chat.decocms.com")!
    var session: URLSession = Self.makeSession()

    /// No ambient cookies: an OAuth client has no business carrying them, and the
    /// server reads a stray cookie as "this is the web app".
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration)
    }

    /// Dynamic registration (RFC 7591). The redirect carries this run's port, so
    /// each sign-in registers afresh, as the desktop does.
    func register(redirectURI: String) async throws -> String {
        var request = URLRequest(url: origin.appending(path: "/oauth/register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_name": "deco.chat iOS",
            "redirect_uris": [redirectURI],
            "token_endpoint_auth_method": "none",
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
        ])
        let (data, response) = try await session.data(for: request)
        try Self.checkOK(response, data, step: "client registration")
        struct Registered: Decodable { let client_id: String }
        return try JSONDecoder().decode(Registered.self, from: data).client_id
    }

    func authorizationURL(clientID: String, redirectURI: String, state: String, pkce: PKCE) -> URL {
        var components = URLComponents(
            url: origin.appending(path: "/authorize"), resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    /// Pulls the code out of the callback's query, rejecting a mismatched
    /// `state` (the CSRF defence, so a missing state fails too).
    static func authorizationCode(from query: [URLQueryItem], expectedState: String) throws -> String {
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        if let error = value("error") {
            throw AuthError.server(error, value("error_description"))
        }
        guard let state = value("state"), state == expectedState else { throw AuthError.stateMismatch }
        guard let code = value("code") else { throw AuthError.missingCode }
        return code
    }

    func exchange(code: String, clientID: String, redirectURI: String, verifier: String) async throws -> ChatSession {
        try await token(clientID: clientID, form: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
    }

    /// Refresh tokens rotate: keep whichever one comes back, else the old one.
    func refresh(_ old: ChatSession) async throws -> ChatSession {
        var next = try await token(clientID: old.clientID, form: [
            "grant_type": "refresh_token",
            "refresh_token": old.refreshToken,
            "client_id": old.clientID,
        ])
        if next.refreshToken.isEmpty { next.refreshToken = old.refreshToken }
        return next
    }

    private func token(clientID: String, form: [String: String]) async throws -> ChatSession {
        var request = URLRequest(url: origin.appending(path: "/oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        request.httpBody = Data(Self.formEncode(form).utf8)
        let (data, response) = try await session.data(for: request)
        try Self.checkOK(response, data, step: "token exchange")
        return try ChatSession(clientID: clientID, tokenResponse: data)
    }

    /// `application/x-www-form-urlencoded`, sorted so the body is reproducible.
    static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.keys.sorted().map { key in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed)!)=\(form[key]!.addingPercentEncoding(withAllowedCharacters: allowed)!)"
        }.joined(separator: "&")
    }

    static func checkOK(_ response: URLResponse, _ data: Data, step: String) throws {
        guard let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) else { return }
        throw AuthError.http(step: step, status: http.statusCode, body: String(decoding: data.prefix(300), as: UTF8.self))
    }
}

/// The person's session: what the Keychain keeps.
struct ChatSession: Codable, Equatable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    /// Seconds since 1970.
    var expiresAt: TimeInterval

    init(clientID: String, accessToken: String, refreshToken: String, expiresAt: TimeInterval) {
        self.clientID = clientID
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// Refuses a token without scope `person`: it would act as an agent, and every
    /// post would show up as the person's Claude.
    init(clientID: String, tokenResponse data: Data, now: Date = Date()) throws {
        struct Wire: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Double?
            let scope: String?
        }
        let wire = try JSONDecoder().decode(Wire.self, from: data)
        guard (wire.scope ?? "").split(separator: " ").contains("person") else {
            throw AuthError.server("scope", "the server didn't grant the person scope")
        }
        self.init(clientID: clientID, accessToken: wire.access_token,
                  refreshToken: wire.refresh_token ?? "",
                  expiresAt: now.timeIntervalSince1970 + (wire.expires_in ?? 3600))
    }

    /// A minute of slack so a request never leaves with a token that dies in flight.
    func isFresh(now: Date = Date()) -> Bool { expiresAt > now.timeIntervalSince1970 + 60 }
}

enum AuthError: Error, LocalizedError, Equatable {
    case stateMismatch
    case missingCode
    case server(String, String?)
    case http(step: String, status: Int, body: String)
    case signedOut

    /// The warnings standard (C03, C04): the person reads "Não deu para entrar." (or that the session ended), never
    /// the step, the HTTP status or the server's OAuth text; those are `detail`, for the log.
    var errorDescription: String? {
        switch self {
        case .signedOut: String(localized: "Sua sessão terminou. Entre de novo.")
        default: String(localized: "Não deu para entrar.")
        }
    }

    /// What really happened, for the log only.
    var detail: String {
        switch self {
        case .stateMismatch: "state mismatch"
        case .missingCode: "no authorization code"
        case let .server(error, description): "\(error): \(description ?? "")"
        case let .http(step, status, body): "\(step) failed (HTTP \(status)): \(body)"
        case .signedOut: "signed out"
        }
    }
}
