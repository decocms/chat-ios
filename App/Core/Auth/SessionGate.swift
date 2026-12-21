import Foundation

/// session.expiry (decocms/chat#1495, web `web/app/signedOut.ts` `createSessionCheck`): a 401 only *suspects* the
/// session. Every 401 of an authenticated call (ChatAPI's `/api/` routes, a room or /ws-me socket refused at the upgrade
/// or closed with 4401) comes here. One check at a time, at most one per `gap` (SESSION_CHECK_GAP_MS): concurrent 401s
/// share it. The check (AuthModel `confirmSession`) renews the token once and asks /api/me; only a refused refresh or a
/// 401 of /api/me signs out. A per-resource 401 (an MCP connection's own sign-in), a network error or a 5xx changes
/// nothing.
@MainActor
final class SessionGate {
    static let shared = SessionGate()
    /// web SESSION_CHECK_GAP_MS.
    nonisolated static let gap: TimeInterval = 30

    /// Set by AuthModel. True: the token was renewed and the session confirmed, so the failed call may retry once.
    var check: (() async -> Bool)?
    private var inFlight: Task<Bool, Never>?
    private var last: Date?

    /// A 401 of an authenticated call. True: worth one retry with a fresh token.
    func rejected(now: Date = Date()) async -> Bool {
        if let inFlight { return await inFlight.value }
        guard Self.due(last: last, now: now), let check else { return false }
        last = now
        let task = Task { await check() }
        inFlight = task
        defer { inFlight = nil }
        return await task.value
    }

    /// Whether a new check may run: the first one, or `gap` after the last.
    nonisolated static func due(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= gap
    }

    /// The token endpoint refused the refresh token (invalid_grant answers 400, or 401): the session is gone.
    /// 429, 5xx and network errors are not: try again later.
    nonisolated static func refused(_ error: Error) -> Bool {
        if case let AuthError.http(_, status, _) = error { return status == 400 || status == 401 }
        return false
    }

    /// Which ChatAPI paths go to the gate: the app's own `/api/` routes (web `signedOutAnswer`). /api/me does too here,
    /// since the native token can be renewed first; the gate's own /api/me read is not gated.
    nonisolated static func gated(_ path: String) -> Bool { path.hasPrefix("/api/") }
}
