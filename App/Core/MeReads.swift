import Foundation

/// When the app reads /api/me (web features/state/account.ts ME_GAP_MS, decocms/chat#1562; chat-desktop live.rs
/// me_poke_due / me_alert_due, decocms/chat-desktop#379). A busy room pokes every person several times a second, and
/// each read after a poke is a new uncached run of the server's `meFor` on D1 (D1 overloaded twice on 2026-12-21). So
/// a burst of pokes is one read, never sooner than `gap` after the previous read started; after a reconnect the read
/// waits a random 0…`reconnectSpread`, and the socket's retry is jittered ×0.5–1.5, so the apps a deploy disconnected
/// do not all come back, and read, in the same second. Times are seconds (Date's).
enum MeReads {
    /// A "me" poke's read waits this long, so a burst of pokes is one read.
    static let pokeWait: TimeInterval = 0.3
    /// And never starts sooner than this after the previous read started.
    static let gap: TimeInterval = 1.5
    /// After a reconnect (not the first connect), /api/me waits a random 0..this.
    static let reconnectSpread: TimeInterval = 10

    /// When a "me" poke's read is due: a read already due stays; else `pokeWait` from now, and not before `gap` after
    /// the last read started.
    static func pokeDue(now: Date, due: Date?, last: Date?) -> Date {
        if let due { return due }
        let at = now.addingTimeInterval(pokeWait)
        guard let last else { return at }
        return max(at, last.addingTimeInterval(gap))
    }

    /// When an alert's read is due: now, but not before `gap` after the last read started, and never later than a read
    /// already due.
    static func alertDue(now: Date, due: Date?, last: Date?) -> Date {
        let at = last.map { max(now, $0.addingTimeInterval(gap)) } ?? now
        return due.map { min($0, at) } ?? at
    }

    /// When the socket's connect reads: the first connect as an alert does (at once, unless a read just started); a
    /// reconnect keeps a read already due, else waits a random 0..`reconnectSpread` (`random`: a number in [0, 1)).
    static func connectDue(now: Date, due: Date?, last: Date?, reconnect: Bool,
                           random: Double = Double.random(in: 0 ..< 1)) -> Date {
        guard reconnect else { return alertDue(now: now, due: due, last: last) }
        return due ?? now.addingTimeInterval(spread(reconnectSpread, random: random))
    }

    /// A random duration in [0, max) (`random`: a number in [0, 1)).
    static func spread(_ max: TimeInterval, random: Double = Double.random(in: 0 ..< 1)) -> TimeInterval {
        max * Swift.min(Swift.max(random, 0), 0.999_999)
    }

    /// The socket's retry, jittered ×0.5–1.5 as the web's (`random`: a number in [0, 1)).
    static func jittered(_ backoff: TimeInterval, random: Double = Double.random(in: 0 ..< 1)) -> TimeInterval {
        backoff / 2 + spread(backoff, random: random)
    }
}
