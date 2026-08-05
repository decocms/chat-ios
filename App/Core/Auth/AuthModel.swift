import AuthenticationServices
import Foundation
import Observation

@MainActor
@Observable
final class AuthModel {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(accessToken: String)
        case failed(String)
    }

    /// Set by the UI tests so they can reach the signed-in screens without a
    /// browser. Only ever read from the environment, never persisted.
    static let testTokenVariable = "DECO_ACCESS_TOKEN"

    private(set) var state: State = .signedOut

    private let oauth: StudioOAuth
    private let tokens: TokenStore
    private let presenter = WebAuthPresenter()

    /// `nonisolated` so `@State private var auth = AuthModel()` can build it in a
    /// property initializer, which SwiftUI runs outside the main actor.
    nonisolated init(oauth: StudioOAuth = StudioOAuth(), tokens: TokenStore = TokenStore()) {
        self.oauth = oauth
        self.tokens = tokens
    }

    /// Restores a session without any network round-trip so a relaunch does not
    /// flash the login screen.
    func restore() {
        if let injected = ProcessInfo.processInfo.environment[Self.testTokenVariable],
           !injected.isEmpty
        {
            state = .signedIn(accessToken: injected)
            return
        }
        if let stored = tokens.load() {
            state = .signedIn(accessToken: stored.accessToken)
        }
    }

    func signIn() async {
        state = .signingIn
        do {
            let clientID = try await clientID()
            let pkce = PKCE()
            let expectedState = UUID().uuidString

            let callback = try await presenter.authenticate(
                url: oauth.authorizationURL(
                    clientID: clientID, state: expectedState, pkce: pkce
                ),
                callbackScheme: StudioOAuth.callbackScheme
            )

            let code = try StudioOAuth.authorizationCode(
                from: callback, expectedState: expectedState
            )
            let issued = try await oauth.exchange(
                code: code, clientID: clientID, verifier: pkce.verifier
            )
            try tokens.save(issued)
            state = .signedIn(accessToken: issued.accessToken)
        } catch let error as ASWebAuthenticationSessionError
            where error.code == .canceledLogin
        {
            state = .signedOut
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func signOut() {
        tokens.clear()
        state = .signedOut
    }

    /// The client registration is per-install and its id is not a secret, so it
    /// sits in UserDefaults. Registering again on every launch would leave a
    /// trail of dead clients on the server.
    private func clientID() async throws -> String {
        let key = "studio.oauth.clientID"
        if let cached = UserDefaults.standard.string(forKey: key) {
            return cached
        }
        let registered = try await oauth.registerClient()
        UserDefaults.standard.set(registered, forKey: key)
        return registered
    }
}

/// `ASWebAuthenticationSession` needs an anchor to present from and keeps no
/// strong reference to its own delegate, hence this small holder.
///
/// Deliberately not `@MainActor`: `presentationAnchor(for:)` is a nonisolated
/// protocol requirement, and UIKit calls it on the main thread anyway. Every call
/// into this type originates from `AuthModel`, which is main-actor isolated.
private final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: callbackScheme
            ) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: error ?? AuthError.missingCode)
                }
            }
            session.presentationContextProvider = self
            // Studio's session cookie lives in Safari; sharing it means an
            // already-signed-in user just taps Continue.
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            session.start()
        }
    }

    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first ?? ASPresentationAnchor()
    }
}
