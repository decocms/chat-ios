import Foundation

/// The pictures that did not load (RemoteImages): when one is asked again. A 403 or a 404 is the server's answer for
/// that URL (no photo, not yours to see) and stays one: never asked again for the same path, and a new version is a new
/// path (`?v=`). Anything else (no network, a 5xx, a token that did not come) is a moment's failure: asked again after
/// `wait`, or at once when the app comes back (`retry`: the person's socket reconnected, the app came to the
/// foreground). Before, every failure waited a minute, so an icon that failed once stayed blank for that minute even
/// after the network came back (decocms/chat-ios, deco.chat thread 13af137f, bug 7).
struct ImageFailures {
    /// How long a moment's failure waits before the same path is asked again on its own.
    static let wait: TimeInterval = 60

    /// Paths the server answered 403 or 404 for.
    private(set) var denied: Set<String> = []
    /// Paths that failed for a moment, and when.
    private(set) var failed: [String: Date] = [:]

    /// The server's answer for the path, not a moment's failure: 403 (not yours) and 404 (none).
    static func isFinal(status: Int?) -> Bool { status == 403 || status == 404 }

    /// Whether the path is not to be asked now.
    func blocks(_ path: String, now: Date) -> Bool {
        if denied.contains(path) { return true }
        if let at = failed[path] { return now.timeIntervalSince(at) < Self.wait }
        return false
    }

    /// The path did not load. `status`: the HTTP status, nil when no answer came.
    mutating func failed(_ path: String, status: Int?, now: Date) {
        if Self.isFinal(status: status) {
            denied.insert(path)
            failed[path] = nil
        } else {
            failed[path] = now
        }
    }

    /// The path loaded.
    mutating func loaded(_ path: String) {
        denied.remove(path)
        failed[path] = nil
    }

    /// The app is back (reconnect, foreground): the moment's failures may be asked again at once; 403s and 404s stay.
    /// Returns whether any was forgotten (the pictures on screen then ask again).
    @discardableResult
    mutating func retry() -> Bool {
        guard !failed.isEmpty else { return false }
        failed = [:]
        return true
    }
}
