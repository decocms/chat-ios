import Foundation

/// What the room socket pushes, the part this app applies so far
/// (shared/events.ts; protocol notes in decocms/chat-desktop `docs/socket.md`).
enum RoomEvent: Equatable {
    case state(title: String?, me: String?, messages: [Message], names: [String: String])
    case message(Message)
    case edited(id: Int, text: String, deleted: Bool)
    /// The answer to a command sent with an id: nil = ok, else the refusal.
    case reply(id: String, error: String?)

    static func == (lhs: RoomEvent, rhs: RoomEvent) -> Bool {
        switch (lhs, rhs) {
        case let (.state(a, b, c, d), .state(e, f, g, h)): a == e && b == f && c == g && d == h
        case let (.message(a), .message(b)): a == b
        case let (.edited(a, b, c), .edited(d, e, f)): a == d && b == e && c == f
        case let (.reply(a, b), .reply(c, d)): a == c && b == d
        default: false
        }
    }

    /// One JSON-RPC 2.0 text frame → an event, or nil for what the app ignores.
    static func parse(_ data: Data) -> RoomEvent? {
        guard let frame = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let id = frame["id"] as? String, frame["method"] == nil {
            let error = (frame["error"] as? [String: Any])?["message"] as? String
            return .reply(id: id, error: frame["error"] == nil ? nil : (error ?? "recusado"))
        }
        guard let method = frame["method"] as? String,
              let params = frame["params"] as? [String: Any] else { return nil }
        func decode<T: Decodable>(_ type: T.Type, _ value: Any?) -> T? {
            guard let value, let json = try? JSONSerialization.data(withJSONObject: value) else { return nil }
            return try? JSONDecoder().decode(type, from: json)
        }
        switch method {
        case "state":
            guard let snapshot = decode(RoomSnapshot.self, params) else { return nil }
            return .state(title: snapshot.book?.title, me: snapshot.me,
                          messages: snapshot.messages, names: snapshot.names ?? [:])
        case "msg":
            return decode(Message.self, params["m"]).map(RoomEvent.message)
        case "msgEdit":
            guard let id = params["id"] as? Int else { return nil }
            return .edited(id: id, text: params["text"] as? String ?? "",
                           deleted: params["deleted"] as? Bool ?? false)
        default:
            return nil
        }
    }
}

/// One room's WebSocket (`/ws/<room>?t=<thread>`), as the person.
///
/// Reconnects on its own, backing off 1 s doubling to 30 s and reset by any
/// frame, as the desktop and the web do; pings every 25 s.
@MainActor
final class RoomSocket {
    private let url: URL
    private let token: () async throws -> String
    private let session = URLSession(configuration: .ephemeral)
    private var task: URLSessionWebSocketTask?
    private var loop: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<Void, Error>] = [:]
    private var nextID = 0
    private var lastClose = 0

    /// Every event, and `connected(false)` while the socket is down.
    var onEvent: (RoomEvent) -> Void = { _ in }
    var onConnected: (Bool) -> Void = { _ in }

    init(origin: URL, roomID: String, thread: String = "main", token: @escaping () async throws -> String) {
        var components = URLComponents(url: origin.appending(path: "/ws/\(roomID)"), resolvingAgainstBaseURL: false)!
        components.scheme = origin.scheme == "http" ? "ws" : "wss"
        components.queryItems = [URLQueryItem(name: "t", value: thread)]
        url = components.url!
        self.token = token
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in await self?.run() }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failPending("desconectado")
    }

    /// Sends a command and waits for the server's answer (`result` or a refusal).
    func send(_ method: String, _ params: [String: Any]) async throws {
        guard let task else { throw SocketError.offline }
        nextID += 1
        let id = "c-\(nextID)"
        let frame: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: frame), as: UTF8.self)
        try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            task.send(.string(text)) { error in
                guard let error else { return }
                Task { @MainActor in self.resolve(id, error: error.localizedDescription) }
            }
        }
    }

    private func run() async {
        var backoff: UInt64 = 1
        while !Task.isCancelled {
            do {
                var request = URLRequest(url: lastClose == 0 ? url : url.appendingQuery("rc", "\(lastClose)"))
                request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization")
                let task = session.webSocketTask(with: request)
                self.task = task
                task.resume()
                let ping = Task { [weak task] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 25_000_000_000)
                        task?.sendPing { _ in }
                    }
                }
                defer { ping.cancel() }
                while !Task.isCancelled {
                    let frame = try await task.receive()
                    backoff = 1
                    onConnected(true)
                    let data: Data = switch frame {
                    case let .string(text): Data(text.utf8)
                    case let .data(bytes): bytes
                    @unknown default: Data()
                    }
                    guard let event = RoomEvent.parse(data) else { continue }
                    if case let .reply(id, error) = event { resolve(id, error: error) }
                    onEvent(event)
                }
            } catch {
                lastClose = task?.closeCode.rawValue ?? 1006
                if lastClose == URLSessionWebSocketTask.CloseCode.invalid.rawValue { lastClose = 1006 }
            }
            task = nil
            failPending("desconectado")
            onConnected(false)
            guard !Task.isCancelled else { return }
            try? await Task.sleep(nanoseconds: backoff * 1_000_000_000)
            backoff = min(backoff * 2, 30)
        }
    }

    private func resolve(_ id: String, error: String?) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        if let error { continuation.resume(throwing: SocketError.refused(error)) } else { continuation.resume() }
    }

    private func failPending(_ reason: String) {
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: SocketError.refused(reason)) }
    }
}

enum SocketError: Error, LocalizedError {
    case offline
    case refused(String)

    var errorDescription: String? {
        switch self {
        case .offline: "Sem conexão com a sala."
        case let .refused(reason): reason
        }
    }
}

private extension URL {
    func appendingQuery(_ name: String, _ value: String) -> URL {
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: name, value: value)]
        return components.url!
    }
}
