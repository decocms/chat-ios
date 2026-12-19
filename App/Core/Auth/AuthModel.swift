import AuthenticationServices
import Foundation
import Observation

@MainActor
@Observable
final class AuthModel {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn
        case failed(String)
    }

    /// Set by the UI tests (and `make run TOKEN=…`) to reach the signed-in screens
    /// without a browser. Only ever read from the environment, never persisted.
    static let testTokenVariable = "DECO_ACCESS_TOKEN"

    private(set) var state: State = .signedOut
    /// The sign-in page itself never opened (the server was unreachable), as
    /// opposed to a sign-in that started and failed: the button says so.
    private(set) var pageFailed = false
    private var session: ChatSession?
    /// One refresh at a time: refresh tokens rotate, so two concurrent refreshes
    /// would burn each other's token and sign the person out.
    private var refreshing: Task<ChatSession, Error>?

    private let oauth: ChatOAuth
    private let store: TokenStore
    private let presenter = WebAuthPresenter()

    var origin: URL { oauth.origin }

    nonisolated init(oauth: ChatOAuth = ChatOAuth(), store: TokenStore = TokenStore()) {
        self.oauth = oauth
        self.store = store
    }

    /// Restores a session without a network round trip so a relaunch does not
    /// flash the login screen.
    func restore() {
        if let injected = ProcessInfo.processInfo.environment[Self.testTokenVariable], !injected.isEmpty {
            session = ChatSession(clientID: "injected", accessToken: injected, refreshToken: "",
                                  expiresAt: .greatestFiniteMagnitude)
            state = .signedIn
        } else if let stored = store.load() {
            session = stored
            state = .signedIn
        }
    }

    /// A token good for at least another minute, refreshed when needed. A refused
    /// refresh signs out: the person has to log in again.
    func accessToken() async throws -> String {
        guard let current = session else { throw AuthError.signedOut }
        if current.isFresh() { return current.accessToken }
        if let refreshing { return try await refreshing.value.accessToken }
        let task = Task { try await oauth.refresh(current) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let next = try await task.value
            try store.save(next)
            session = next
            return next.accessToken
        } catch {
            if case let AuthError.http(_, status, _) = error, (400 ..< 500).contains(status) { signOut() }
            throw error
        }
    }

    func signIn() async {
        state = .signingIn
        pageFailed = false
        var opened = false
        do {
            // The UI tests reach the unreachable-page case with an origin that refuses.
            if ProcessInfo.processInfo.environment["DECO_LOGIN_UNREACHABLE"] != nil { throw URLError(.cannotConnectToHost) }
            let listener = try LoopbackListener()
            let redirectURI = try await listener.start()
            let clientID = try await oauth.register(redirectURI: redirectURI)
            let pkce = PKCE()
            let expectedState = UUID().uuidString

            presenter.open(oauth.authorizationURL(clientID: clientID, redirectURI: redirectURI,
                                                  state: expectedState, pkce: pkce)) { error in
                listener.cancel(error)
            }
            opened = true
            let query: [URLQueryItem]
            do {
                query = try await listener.callback()
            } catch {
                presenter.close()
                throw error
            }
            presenter.close()

            let code = try ChatOAuth.authorizationCode(from: query, expectedState: expectedState)
            let issued = try await oauth.exchange(code: code, clientID: clientID,
                                                  redirectURI: redirectURI, verifier: pkce.verifier)
            try store.save(issued)
            session = issued
            state = .signedIn
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            state = .signedOut
        } catch {
            pageFailed = !opened
            state = .failed(error.localizedDescription)
        }
    }

    func signOut() {
        store.clear()
        LocalCache.clear()
        Drafts.clearAll()
        LastThread.clearAll()
        RecentPlaces.clearAll()
        OutboxStore.clearAll()
        AppBadge.set(0)
        session = nil
        state = .signedOut
    }
}

/// Holds the sign-in sheet. It is closed by hand once the loopback listener has
/// the code: the redirect goes to 127.0.0.1, not to a scheme the sheet watches.
private final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, onDismiss: @escaping (Error) -> Void) {
        // The scheme is never redirected to; the sheet only ends when we close it
        // or the person does, which reports `.canceledLogin`.
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "cx.deco.ios") { _, error in
            onDismiss(error ?? ASWebAuthenticationSessionError(.canceledLogin))
        }
        session.presentationContextProvider = self
        // Shares Safari's cookies, so a person already signed in to deco.chat
        // or Studio only confirms.
        session.prefersEphemeralWebBrowserSession = false
        self.session = session
        session.start()
    }

    func close() {
        session?.cancel()
        session = nil
    }

    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first ?? ASPresentationAnchor()
    }
}
