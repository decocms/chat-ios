import Foundation
import Network

/// A one-shot HTTP listener on 127.0.0.1 that catches the OAuth redirect.
///
/// deco.chat refuses custom-scheme redirects, so the app does what the desktop
/// and the CLI do: the sign-in sheet (in-process, so the app stays in the
/// foreground and keeps listening) is redirected to this port, and the first
/// request to `/callback` delivers the query.
final class LoopbackListener: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "cx.deco.ios.loopback")
    private var continuation: CheckedContinuation<[URLQueryItem], Error>?
    private var pending: Result<[URLQueryItem], Error>?
    private var ready: CheckedContinuation<UInt16, Error>?

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
    }

    /// Starts listening and returns the redirect URI to register.
    func start() async throws -> String {
        // The handler runs on `queue`, so `ready` is only touched there.
        let port: UInt16 = try await withCheckedThrowingContinuation { ready in
            self.ready = ready
            listener.stateUpdateHandler = { [weak self, listener] state in
                guard let self, let ready = self.ready else { return }
                switch state {
                case .ready:
                    self.ready = nil
                    ready.resume(returning: listener.port?.rawValue ?? 0)
                case let .failed(error):
                    self.ready = nil
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] in self?.handle($0) }
            listener.start(queue: queue)
        }
        return "http://127.0.0.1:\(port)/callback"
    }

    /// Waits for the callback's query items.
    func callback() async throws -> [URLQueryItem] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let pending = self.pending {
                    continuation.resume(with: pending)
                } else {
                    self.continuation = continuation
                }
            }
        }
    }

    /// Ends the wait with an error (the person closed the sheet) and stops listening.
    func cancel(_ error: Error) {
        queue.async { self.finish(.failure(error)) }
    }

    private func finish(_ result: Result<[URLQueryItem], Error>) {
        guard pending == nil else { return }
        pending = result
        continuation?.resume(with: result)
        continuation = nil
        listener.cancel()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let query = Self.callbackQuery(fromRequest: request)
            let body = query == nil ? "Not found" : "<html><body style=\"font:17px -apple-system;text-align:center;padding:40px\">Pronto. Pode voltar pro app.</body></html>"
            let head = "HTTP/1.1 \(query == nil ? "404 Not Found" : "200 OK")\r\ncontent-type: text/html; charset=utf-8\r\ncontent-length: \(body.utf8.count)\r\nconnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
            if let query { self.finish(.success(query)) }
        }
    }

    /// `GET /callback?code=…&state=… HTTP/1.1` → its query; anything else → nil
    /// (a favicon request must not end the sign-in).
    static func callbackQuery(fromRequest request: String) -> [URLQueryItem]? {
        let firstLine = request.split(separator: "\r\n", maxSplits: 1).first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let components = URLComponents(string: String(parts[1])),
              components.path == "/callback"
        else { return nil }
        return components.queryItems ?? []
    }
}
