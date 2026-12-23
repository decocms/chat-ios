import Foundation
import os

/// The app's errors read for the screen (Snack.swift and ErrorText.swift hold the pure rules and their tests): the raw
/// text goes to the log (`make logs`, subsystem cx.deco.ios), never to the screen.
extension Snack {
    static let log = Logger(subsystem: "cx.deco.ios", category: "warnings")

    /// The snackbar's kind for a failed action; logs what really happened. `fallback`: the action's own kind,
    /// `.failed("Não deu para <ação>.")` for an action.
    static func kind(for error: Error, fallback: Kind, context: String = "") -> Kind {
        let result = Self.kind(status: status(of: error), reason: reason(of: error), offline: offline(error),
                               fallback: fallback)
        log.error("\(context, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        return result
    }

    /// An HTTP action (an upload, an app, a card's file) that failed: "Muitas tentativas", a known refusal, or the
    /// action's own "Não deu para <ação>." (`failure`); the room's connection is the socket's to say, not this.
    static func actionKind(for error: Error, failure: String, context: String) -> Kind {
        let kind = kind(for: error, fallback: .failed(failure), context: context)
        return kind == .connection ? .failed(failure) : kind
    }

    /// Is this error "too many calls"?
    static func rateLimited(_ error: Error) -> Bool { rateLimited(status: status(of: error), reason: reason(of: error)) }

    fileprivate static func status(of error: Error) -> Int? { (error as? APIError)?.status }

    fileprivate static func reason(of error: Error) -> String? {
        if case let .refused(reason, _) = error as? SocketError { return reason }
        return (error as? APIError)?.message
    }

    /// Never left the phone: no socket, or no network.
    static func offline(_ error: Error) -> Bool {
        if case .offline = error as? SocketError { return true }
        guard let url = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotConnectToHost, .cannotFindHost]
            .contains(url.code)
    }
}

extension ErrorText {
    /// The one translator, for an error: the words to show next to the action's origin (`failure`: "Não deu para
    /// <ação>."), never the error's own text, which goes to the log with `context`.
    static func say(_ error: Error, _ failure: String, context: String) -> String {
        Snack.log.error("\(context, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        return text(status: Snack.status(of: error), reason: Snack.reason(of: error), failure: failure)
    }
}
