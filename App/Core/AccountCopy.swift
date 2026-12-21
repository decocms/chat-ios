import Foundation

/// The account's copy saved on the device (web state/accountCache.ts, decocms/chat#1538): /api/me as the server sent
/// it and the global Inbox's threads in page order, so a cold start draws the home at once, with no skeleton, and the
/// network's answers replace it. Server copies only, never what this device did a moment ago. Used only by the account
/// that saved it and by this version, for 7 days; signing out and a refused session wipe it with LocalCache
/// (AuthModel.signOut), and an /api/me answer for another account drops it. Its read points are older than the
/// room's: the unread line takes none from it (HomeModel.meFromCopy).
struct AccountCopy<Thread: Codable>: Codable {
    static var version: Int { 1 }
    /// The Inbox's newest threads kept (web ACCOUNT_COPY_THREADS).
    static var maxThreads: Int { 200 }
    /// How long a copy draws (web REPLICA_MAX_AGE_MS).
    static var maxAge: Double { 7 * 24 * 3600 * 1000 }
    static var file: String { "account.json" }

    enum Verdict: Equatable { case use, drop, none }

    var v: Int
    /// The email the copy was saved for, lowercased.
    var account: String
    /// When it was saved (ms since 1970).
    var saved_at: Double
    /// /api/me's bytes as the server sent them.
    var me: Data
    /// The Inbox's threads in page order; nil when the Inbox was not read yet.
    var inbox: [Thread]?

    init(account: String, me: Data, inbox: [Thread]?, now: Double) {
        v = Self.version
        self.account = account.lowercased()
        saved_at = now
        self.me = me
        self.inbox = inbox.map { Array($0.prefix(Self.maxThreads)) }
    }

    /// Whether a saved copy draws (web readAccountRow): none saved, or used, or dropped (another version, too old,
    /// unreadable, or another account's). `account`: the signed-in account when known (nil before /api/me: the
    /// session is the account, and its end wiped the copy).
    static func verdict(_ copy: AccountCopy?, account: String?, now: Double) -> Verdict {
        guard let copy else { return .none }
        if copy.v != version || copy.me.isEmpty || now - copy.saved_at > maxAge || copy.saved_at > now + maxAge { return .drop }
        if let account, account.lowercased() != copy.account { return .drop }
        return .use
    }

    /// The saved copy when it draws; one that does not is deleted.
    static func read(now: Double = Date().timeIntervalSince1970 * 1000) -> AccountCopy? {
        guard let data = LocalCache.read(file) else { return nil }
        let copy = try? JSONDecoder().decode(AccountCopy.self, from: data)
        guard verdict(copy, account: nil, now: now) == .use else {
            LocalCache.remove(file)
            return nil
        }
        return copy
    }

    func write() {
        if let data = try? JSONEncoder().encode(self) { LocalCache.write(Self.file, data) }
    }
}
