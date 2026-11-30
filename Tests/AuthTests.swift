import XCTest

@testable import Deco

final class PKCETests: XCTestCase {
    /// The test vector from RFC 7636 appendix B. If this drifts, the server will
    /// reject every code exchange, so it is worth pinning against the spec rather
    /// than against our own output.
    func testMatchesRFC7636Vector() {
        let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        XCTAssertEqual(pkce.challenge, "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testChallengeIsBase64URLWithoutPadding() {
        let challenge = PKCE().challenge
        XCTAssertFalse(challenge.contains("+"))
        XCTAssertFalse(challenge.contains("/"))
        XCTAssertFalse(challenge.contains("="))
    }

    func testGeneratedVerifiersAreUnique() {
        XCTAssertNotEqual(PKCE().verifier, PKCE().verifier)
    }
}

final class ChatOAuthTests: XCTestCase {
    func testAuthorizationURLAsksForThePersonScopeWithPKCE() {
        let pkce = PKCE(verifier: "verifier")
        let url = ChatOAuth().authorizationURL(clientID: "client-1", redirectURI: "http://127.0.0.1:5555/callback",
                                               state: "state-1", pkce: pkce)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(url.path, "/authorize")
        XCTAssertEqual(query["client_id"], "client-1")
        XCTAssertEqual(query["redirect_uri"], "http://127.0.0.1:5555/callback")
        XCTAssertEqual(query["code_challenge"], pkce.challenge)
        XCTAssertEqual(query["code_challenge_method"], "S256")
        // `rooms` would make every post an agent's; `person` acts as you.
        XCTAssertEqual(query["scope"], "person offline_access")
    }

    func testExtractsCodeWhenStateMatches() throws {
        let query = [URLQueryItem(name: "code", value: "xyz"), URLQueryItem(name: "state", value: "abc")]
        XCTAssertEqual(try ChatOAuth.authorizationCode(from: query, expectedState: "abc"), "xyz")
    }

    func testRejectsMismatchedOrMissingState() {
        for query in [[URLQueryItem(name: "code", value: "xyz"), URLQueryItem(name: "state", value: "evil")],
                      [URLQueryItem(name: "code", value: "xyz")]] {
            XCTAssertThrowsError(try ChatOAuth.authorizationCode(from: query, expectedState: "abc")) {
                XCTAssertEqual($0 as? AuthError, .stateMismatch)
            }
        }
    }

    func testSurfacesServerErrorBeforeStateCheck() {
        let query = [URLQueryItem(name: "error", value: "access_denied"), URLQueryItem(name: "error_description", value: "Nope")]
        XCTAssertThrowsError(try ChatOAuth.authorizationCode(from: query, expectedState: "abc")) {
            XCTAssertEqual(($0 as? AuthError)?.errorDescription, "Nope")
        }
    }

    func testTokenWithoutPersonScopeIsRefused() {
        let agent = Data(#"{"access_token":"a","refresh_token":"r","expires_in":3600,"scope":"rooms offline_access"}"#.utf8)
        XCTAssertThrowsError(try ChatSession(clientID: "c", tokenResponse: agent))
        let person = Data(#"{"access_token":"a","refresh_token":"r","expires_in":3600,"scope":"rooms person offline_access"}"#.utf8)
        let session = try? ChatSession(clientID: "c", tokenResponse: person, now: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(session?.expiresAt, 4600)
        XCTAssertEqual(session?.refreshToken, "r")
    }

    func testFreshnessLeavesAMinuteOfSlack() {
        let session = ChatSession(clientID: "c", accessToken: "a", refreshToken: "r", expiresAt: 1000)
        XCTAssertTrue(session.isFresh(now: Date(timeIntervalSince1970: 939)))
        XCTAssertFalse(session.isFresh(now: Date(timeIntervalSince1970: 941)))
    }

    func testLoopbackTakesOnlyTheCallbackRequest() {
        let query = LoopbackListener.callbackQuery(fromRequest: "GET /callback?code=c1&state=s1 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
        XCTAssertEqual(query?.first { $0.name == "code" }?.value, "c1")
        XCTAssertNil(LoopbackListener.callbackQuery(fromRequest: "GET /favicon.ico HTTP/1.1\r\n\r\n"))
        XCTAssertNil(LoopbackListener.callbackQuery(fromRequest: "POST /callback?code=c HTTP/1.1\r\n\r\n"))
    }

    /// The loopback really listens and hands over the query, end to end over TCP.
    func testLoopbackReceivesTheRedirect() async throws {
        let listener = try LoopbackListener()
        let redirect = try await listener.start()
        XCTAssertTrue(redirect.hasPrefix("http://127.0.0.1:"))
        let (_, response) = try await URLSession.shared.data(from: URL(string: redirect + "?code=c2&state=s2")!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let query = try await listener.callback()
        XCTAssertEqual(query.first { $0.name == "state" }?.value, "s2")
    }

    func testSessionCarriesNoCookies() {
        let configuration = ChatOAuth().session.configuration
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertFalse(configuration.httpShouldSetCookies)
    }

    func testFormEncodingPercentEncodesReservedCharacters() {
        XCTAssertEqual(ChatOAuth.formEncode(["redirect_uri": "http://127.0.0.1:1/callback", "a": "1"]),
                       "a=1&redirect_uri=http%3A%2F%2F127.0.0.1%3A1%2Fcallback")
    }
}
