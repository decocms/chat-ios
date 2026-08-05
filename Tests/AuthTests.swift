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

final class StudioOAuthTests: XCTestCase {
    // MARK: Authorization URL

    func testAuthorizationURLTargetsLoginSoSignInActuallyHappens() {
        let url = StudioOAuth().authorizationURL(
            clientID: "abc", state: "s", pkce: PKCE(verifier: "v")
        )
        // Not /api/auth/mcp/authorize: that endpoint assumes a browser session
        // already exists and would skip the Google button entirely.
        XCTAssertEqual(url.path, "/login")
    }

    func testAuthorizationURLCarriesPKCEAndExactRedirect() {
        let pkce = PKCE(verifier: "verifier")
        let url = StudioOAuth().authorizationURL(
            clientID: "client-1", state: "state-1", pkce: pkce
        )
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })

        XCTAssertEqual(query["client_id"], "client-1")
        XCTAssertEqual(query["state"], "state-1")
        XCTAssertEqual(query["response_type"], "code")
        XCTAssertEqual(query["code_challenge"], pkce.challenge)
        XCTAssertEqual(query["code_challenge_method"], "S256")
        XCTAssertEqual(query["redirect_uri"], StudioOAuth.redirectURI)
        XCTAssertEqual(query["scope"], "openid profile email offline_access")
    }

    func testRedirectURIMatchesTheRegisteredCallbackScheme() {
        // Better Auth matches redirect_uri by exact string, so the scheme in the
        // URI and the scheme handed to ASWebAuthenticationSession must agree.
        XCTAssertTrue(StudioOAuth.redirectURI.hasPrefix(StudioOAuth.callbackScheme + "://"))
    }

    // MARK: Callback parsing

    func testExtractsCodeWhenStateMatches() throws {
        let callback = URL(string: "cx.deco.ios://oauth/callback?code=xyz&state=abc")!
        let code = try StudioOAuth.authorizationCode(from: callback, expectedState: "abc")
        XCTAssertEqual(code, "xyz")
    }

    func testRejectsMismatchedState() {
        let callback = URL(string: "cx.deco.ios://oauth/callback?code=xyz&state=evil")!
        XCTAssertThrowsError(
            try StudioOAuth.authorizationCode(from: callback, expectedState: "abc")
        ) { error in
            XCTAssertEqual(error as? AuthError, .stateMismatch)
        }
    }

    func testRejectsMissingStateRatherThanTrustingTheCode() {
        let callback = URL(string: "cx.deco.ios://oauth/callback?code=xyz")!
        XCTAssertThrowsError(
            try StudioOAuth.authorizationCode(from: callback, expectedState: "abc")
        ) { error in
            XCTAssertEqual(error as? AuthError, .stateMismatch)
        }
    }

    func testSurfacesServerErrorBeforeStateCheck() {
        let callback = URL(
            string: "cx.deco.ios://oauth/callback?error=access_denied&error_description=Nope"
        )!
        XCTAssertThrowsError(
            try StudioOAuth.authorizationCode(from: callback, expectedState: "abc")
        ) { error in
            XCTAssertEqual((error as? AuthError)?.errorDescription, "Nope")
        }
    }

    func testMissingCodeIsItsOwnFailure() {
        let callback = URL(string: "cx.deco.ios://oauth/callback?state=abc")!
        XCTAssertThrowsError(
            try StudioOAuth.authorizationCode(from: callback, expectedState: "abc")
        ) { error in
            XCTAssertEqual(error as? AuthError, .missingCode)
        }
    }

    // MARK: Transport

    /// Regression guard for a 403 MISSING_OR_NULL_ORIGIN that killed the last step
    /// of sign-in. Registration returns a Cloudflare `__cf_bm` cookie; a
    /// cookie-storing session replays it on the token request, Better Auth reads
    /// any Cookie as "this is a browser" and enforces a CSRF origin check that a
    /// native client cannot satisfy. Holding no cookies is what prevents it.
    func testSessionCarriesNoCookies() {
        let configuration = StudioOAuth().session.configuration
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
    }

    // MARK: Form encoding

    func testFormEncodingPercentEncodesReservedCharacters() {
        // A redirect_uri contains ':' and '/', which must not travel raw in a
        // form body or the server sees a truncated value.
        let encoded = StudioOAuth.formEncode(["redirect_uri": "cx.deco.ios://oauth/callback"])
        XCTAssertEqual(encoded, "redirect_uri=cx.deco.ios%3A%2F%2Foauth%2Fcallback")
    }

    func testFormEncodingIsSortedAndAmpersandJoined() {
        XCTAssertEqual(
            StudioOAuth.formEncode(["b": "2", "a": "1"]),
            "a=1&b=2"
        )
    }
}

extension AuthError: Equatable {
    public static func == (lhs: AuthError, rhs: AuthError) -> Bool {
        switch (lhs, rhs) {
        case (.stateMismatch, .stateMismatch), (.missingCode, .missingCode):
            true
        case let (.server(a, b), .server(c, d)):
            a == c && b == d
        case let (.http(s1, c1, b1), .http(s2, c2, b2)):
            s1 == s2 && c1 == c2 && b1 == b2
        default:
            false
        }
    }
}
