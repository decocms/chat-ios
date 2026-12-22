import Foundation
import os

/// The app's errors read for the snackbar (Snack.swift holds the pure rules and their tests): the raw text goes to the
/// log (`make logs`, subsystem cx.deco.ios), never to the screen.
extension Snack {
    static let log = Logger(subsystem: "cx.deco.ios", category: "warnings")

    /// The snackbar's kind for a failed action; logs what really happened.
    static func kind(for error: Error, fallback: Kind, context: String = "") -> Kind {
        let result = Self.kind(status: status(of: error), reason: reason(of: error), offline: offline(error),
                               fallback: fallback)
        log.error("\(context, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        return result
    }

    /// An HTTP action (an upload, an app, a card's file) that failed: "Muitas tentativas" or "Não deu certo."; the
    /// room's connection is the socket's to say, not this.
    static func actionKind(for error: Error, context: String) -> Kind {
        kind(for: error, fallback: .failed, context: context) == .rateLimited ? .rateLimited : .failed
    }

    /// Is this error "too many calls"?
    static func rateLimited(_ error: Error) -> Bool { rateLimited(status: status(of: error), reason: reason(of: error)) }

    private static func status(of error: Error) -> Int? { (error as? APIError)?.status }

    private static func reason(of error: Error) -> String? {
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

    /// The words to show for an error, where a line of text is all there is (an app's frame, a pane): the catalogue's,
    /// never the error's own text.
    static func line(for error: Error, context: String = "") -> String {
        text(kind(for: error, fallback: .failed, context: context))
    }
}
