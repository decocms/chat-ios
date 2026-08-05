import Foundation

/// Studio's OAuth 2.1 surface (Better Auth's MCP plugin on `studio.decocms.com`).
///
/// The contract is mirrored from the `decocms` CLI login flow. Two details are
/// load-bearing:
///
/// - **The redirect URI must be byte-identical** at registration, authorization
///   and token exchange. The server does exact string matching, not prefix or
///   scheme matching, so it lives in exactly one constant.
/// - **Authorization starts at `/login`, not `/api/auth/mcp/authorize`.** `/login`
///   establishes a browser session (Google, GitHub) and only then forwards to the
///   authorize endpoint. Pointing straight at authorize skips sign-in.
///
/// Registration is dynamic (RFC 7591), so the custom URL scheme needs no
/// server-side allowlisting — each install registers itself.
struct StudioOAuth {
    static let redirectURI = "cx.deco.ios://oauth/callback"
    static let callbackScheme = "cx.deco.ios"
    static let scope = "openid profile email offline_access"

    var baseURL = URL(string: "https://studio.decocms.com")!
    var session: URLSession = Self.makeSession()

    /// Deliberately cookie-free, and that is load-bearing rather than tidiness.
    ///
    /// The registration response carries a Cloudflare `__cf_bm` cookie.
    /// `URLSession.shared` stores it and replays it on the token request; Better
    /// Auth sees *any* Cookie, concludes the caller is a browser, and enforces its
    /// CSRF origin check — which a native client cannot satisfy. The result is a
    /// `403 MISSING_OR_NULL_ORIGIN` on the very last step of an otherwise
    /// successful sign-in.
    ///
    /// An OAuth client has no business carrying ambient cookies, so the fix is to
    /// hold none. Where a cookie *is* required later — the desktop session bridge
    /// wants `better-auth.session_token` — it goes on that request explicitly.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration)
    }

    // MARK: - Step 1: dynamic client registration

    func registerClient() async throws -> String {
        var request = URLRequest(url: baseURL.appending(path: "/api/auth/mcp/register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(
            ClientRegistration(redirectURIs: [Self.redirectURI])
        )

        let (data, response) = try await session.data(for: request)
        try Self.checkOK(response, data, step: "client registration")
        return try JSONDecoder().decode(RegisteredClient.self, from: data).clientID
    }

    // MARK: - Step 2: the URL to hand ASWebAuthenticationSession

    func authorizationURL(clientID: String, state: String, pkce: PKCE) -> URL {
        var components = URLComponents(
            url: baseURL.appending(path: "/login"), resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        return components.url!
    }

    // MARK: - Step 3: read the callback

    /// Pulls the authorization code out of the callback, rejecting a mismatched
    /// `state` — that check is the CSRF defence, so a missing state fails too.
    static func authorizationCode(from callback: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }

        if let error = value("error") {
            throw AuthError.server(error, value("error_description"))
        }
        guard let state = value("state"), state == expectedState else {
            throw AuthError.stateMismatch
        }
        guard let code = value("code") else {
            throw AuthError.missingCode
        }
        return code
    }

    // MARK: - Step 4/6: token exchange and refresh

    func exchange(code: String, clientID: String, verifier: String) async throws -> StudioTokens {
        try await token(form: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
    }

    func refresh(refreshToken: String, clientID: String) async throws -> StudioTokens {
        try await token(form: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
    }

    private func token(form: [String: String]) async throws -> StudioTokens {
        var request = URLRequest(url: baseURL.appending(path: "/api/auth/mcp/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "content-type")
        request.httpBody = Data(Self.formEncode(form).utf8)

        let (data, response) = try await session.data(for: request)
        try Self.checkOK(response, data, step: "token exchange")
        return try JSONDecoder().decode(StudioTokens.self, from: data)
    }

    /// `application/x-www-form-urlencoded` percent-encoding. Sorted so the body is
    /// reproducible, which keeps it assertable in tests.
    static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.keys.sorted().map { key in
            let name = key.addingPercentEncoding(withAllowedCharacters: allowed)!
            let value = form[key]!.addingPercentEncoding(withAllowedCharacters: allowed)!
            return "\(name)=\(value)"
        }.joined(separator: "&")
    }

    private static func checkOK(_ response: URLResponse, _ data: Data, step: String) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw AuthError.http(step: step, status: http.statusCode,
                                 body: String(decoding: data, as: UTF8.self))
        }
    }
}

// MARK: - Wire types

private struct ClientRegistration: Encodable {
    var clientName = "deco-ios"
    var redirectURIs: [String]
    var grantTypes = ["authorization_code", "refresh_token"]
    var responseTypes = ["code"]
    var tokenEndpointAuthMethod = "none"
    var applicationType = "native"

    enum CodingKeys: String, CodingKey {
        case clientName = "client_name"
        case redirectURIs = "redirect_uris"
        case grantTypes = "grant_types"
        case responseTypes = "response_types"
        case tokenEndpointAuthMethod = "token_endpoint_auth_method"
        case applicationType = "application_type"
    }
}

private struct RegisteredClient: Decodable {
    let clientID: String

    enum CodingKeys: String, CodingKey {
        case clientID = "client_id"
    }
}

struct StudioTokens: Codable, Equatable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case expiresIn = "expires_in"
    }
}

enum AuthError: Error, LocalizedError {
    case stateMismatch
    case missingCode
    case server(String, String?)
    case http(step: String, status: Int, body: String)

    var errorDescription: String? {
        switch self {
        case .stateMismatch:
            "The sign-in response didn't match this request. Please try again."
        case .missingCode:
            "Sign-in finished without an authorization code."
        case let .server(error, description):
            description ?? error
        case let .http(step, status, body):
            "\(step) failed (HTTP \(status)): \(body)"
        }
    }
}
