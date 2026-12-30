import Foundation

/// What the triage's focus mode shows of a row beyond the brief (POST /api/smart-inbox/triage, decocms/chat#1643,
/// `shared/schemas.ts` TriagePeekItem): the thread doc's **Agora:** paragraph, the pull requests the thread names and
/// its files. One request for the whole queue.
struct TriagePeek: Decodable, Equatable {
    struct PullRequest: Decodable, Equatable {
        let url: String
        let repo: String
        let n: Int
    }

    struct File: Decodable, Equatable {
        let id: String
        let name: String
        let type: String
    }

    let bookID: String
    let thread: String
    /// The thread doc's **Agora:** (**Now:**) paragraph, as markdown; nil: the doc has none.
    var summary: String? = nil
    /// The summary is older than the thread's last line by 6 h or more (TRIAGE_STALE_MS).
    var stale = false
    /// Newest first.
    var prs: [PullRequest] = []
    /// Newest first.
    var files: [File] = []

    enum CodingKeys: String, CodingKey {
        case bookID = "book_id"
        case thread, summary, stale, prs, files
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookID = try c.decode(String.self, forKey: .bookID)
        thread = try c.decode(String.self, forKey: .thread)
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? nil
        stale = (try? c.decodeIfPresent(Bool.self, forKey: .stale)) ?? nil ?? false
        prs = (try? c.decodeIfPresent([PullRequest].self, forKey: .prs)) ?? nil ?? []
        files = (try? c.decodeIfPresent([File].self, forKey: .files)) ?? nil ?? []
    }

    init(bookID: String, thread: String, summary: String? = nil, prs: [PullRequest] = [], files: [File] = []) {
        self.bookID = bookID; self.thread = thread; self.summary = summary; self.prs = prs; self.files = files
    }

    /// The route's answer: `{ items }`.
    struct Result: Decodable { let items: [TriagePeek] }

    /// Rows in one request (TRIAGE_PEEK_MAX); the server reads no more.
    static let limit = 20
}

/// What you did with a triage item (web FocusItem `did`): its stamp while the triage lasts.
enum TriageStamp: Equatable {
    case done, snoozed, kept, replied, dismissed
}

/// The triage's queue as the focus mode walks it (web SmartBrief `local.triage` + brief.ts `nextOpen`, `growQueue`): the
/// keys in order, the item on screen, and what you did with each. The swipe goes anywhere, and going back keeps what was
/// done (Cecília, decocms/chat#1618): a handled item shows its stamp, and another action on it (TriageRules.allows)
/// replaces the stamp. It is a continuous queue (decocms/chat#1763): while it is open, `grow` adds what is new, next. Pure.
struct TriageSession: Equatable {
    private(set) var keys: [String]
    private(set) var at = 0
    private(set) var stamps: [String: TriageStamp] = [:]

    init(keys: [String]) { self.keys = keys }

    /// The item on screen.
    var key: String? { keys.indices.contains(at) ? keys[at] : nil }
    var stamp: TriageStamp? { key.flatMap { stamps[$0] } }
    /// Every item has its stamp: nothing waits in this queue.
    var finished: Bool { !keys.isEmpty && keys.allSatisfy { stamps[$0] != nil } }

    /// To another item (the swipe). False: out of the queue, or already there.
    @discardableResult
    mutating func go(_ index: Int) -> Bool {
        guard keys.indices.contains(index), index != at else { return false }
        at = index
        return true
    }

    /// `key` was handled (again: the newer action's stamp replaces the older one). The item on screen stays.
    mutating func mark(_ key: String, as stamp: TriageStamp) {
        if keys.contains(key) { stamps[key] = stamp }
    }

    /// On from the item on screen to the next one still open (wrapping around); none left: it stays.
    mutating func advance() {
        if let next = Self.nextOpen(keys, at: at, open: { stamps[$0] == nil }) { at = next }
    }

    /// `mark`, then `advance` when it is the item on screen.
    mutating func settle(_ key: String, as stamp: TriageStamp) {
        mark(key, as: stamp)
        if self.key == key { advance() }
    }

    /// `key` is open again (it came back, or "Desfazer").
    mutating func reopen(_ key: String) { stamps[key] = nil }

    /// `fresh` keys (new rows of the summary, and those that came back) go right after the item on screen, so they are
    /// next (web growQueue). One already in the queue moves there; the item on screen stays where it is.
    mutating func grow(_ fresh: [String]) {
        let current = key
        var moving = Set<String>()
        let move = fresh.filter { $0 != current && moving.insert($0).inserted }
        guard !move.isEmpty else { return }
        let rest = keys.filter { !moving.contains($0) }
        let i = current.flatMap { rest.firstIndex(of: $0) } ?? -1
        keys = Array(rest.prefix(i + 1)) + move + Array(rest.dropFirst(i + 1))
        at = max(0, i)
    }

    /// The item after `at` that is still open, wrapping around (web brief.ts `nextOpen`); nil: none left.
    static func nextOpen(_ keys: [String], at: Int, open: (String) -> Bool) -> Int? {
        guard !keys.isEmpty else { return nil }
        for step in 1 ... keys.count {
            let i = (at + step) % keys.count
            if open(keys[i]) { return i }
        }
        return nil
    }
}

/// The focus mode's rules that are not state (web TriageFocus.svelte, brief.ts). Pure.
enum TriageRules {
    /// After the last item, the triage closes by itself this long after its stamp shows.
    static let closeAfter: Double = 0.45

    /// While the triage is open the summary is built again this often, and this long after each action (web REFRESH_MS,
    /// SETTLED_REFRESH_MS), in seconds.
    static let refreshEvery: Double = 60
    static let refreshAfterAction: Double = 1.5

    // MARK: what an item still takes

    /// Whether `action` may be taken on an item whose stamp is `stamp` (nil: still open). Every action goes to the
    /// server at once, so a change is one more request (`before`; web brief.ts `canSettle`): Manter aberta only on a
    /// "parece concluída" (`looksDone`); after Dispensar only Concluir; the same action twice only for Adiar (another
    /// day) and Responder.
    static func allows(_ action: TriageStamp, after stamp: TriageStamp?, looksDone: Bool) -> Bool {
        if action == .kept, !looksDone { return false }
        if stamp == .dismissed { return action == .done }
        if action == stamp { return action == .snoozed || action == .replied }
        return true
    }

    /// What is taken back before another action on a handled item (web settleSteps): a concluded thread opens again; a
    /// snooze ends before anything but another Adiar. A kept, replied or dismissed one has nothing to take back, and a
    /// room's main is never done.
    static func before(_ action: TriageStamp, after stamp: TriageStamp?, thread: String) -> Brief.UndoStep? {
        if stamp == .done, action != .replied, thread != "main" { return .reopen }
        if stamp == .snoozed, action != .snoozed, action != .replied { return .unsnooze }
        return nil
    }

    // MARK: Adiar: Amanhã 9h, Segunda 9h, Escolher… (a day, at 9h)

    /// 9h of `day` on this phone, in ms.
    static func at9(_ day: Date, calendar: Calendar = .current) -> Double {
        (calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day).timeIntervalSince1970 * 1000
    }

    /// "Amanhã 9h".
    static func tomorrowAt9(_ now: Date = Date(), calendar: Calendar = .current) -> Double {
        at9(calendar.date(byAdding: .day, value: 1, to: now) ?? now, calendar: calendar)
    }

    /// "Segunda 9h": the next Monday, never today (web brief.ts `nextMondayAt9`).
    static func nextMondayAt9(_ now: Date = Date(), calendar: Calendar = .current) -> Double {
        // Calendar weekdays: 1 Sunday … 2 Monday … 7 Saturday. Days to the next Monday, 7 when today is Monday.
        let weekday = calendar.component(.weekday, from: now)
        let ahead = (9 - weekday) % 7 == 0 ? 7 : (9 - weekday) % 7
        return at9(calendar.date(byAdding: .day, value: ahead, to: now) ?? now, calendar: calendar)
    }

    // MARK: the phone's swipe (web swipeStyle.ts): the item follows the finger

    /// How far the finger goes before letting go moves to the next or the previous item (web `up`: 70 px).
    static let swipeTrigger: Double = 70

    /// Where a swipe that ends `dx` points sideways lands: left is the next item, right the previous one. Nil: it stays.
    static func swipeTarget(dx: Double, at: Int, count: Int) -> Int? {
        guard abs(dx) > swipeTrigger else { return nil }
        let to = at + (dx < 0 ? 1 : -1)
        return to >= 0 && to < count ? to : nil
    }

    /// The item's tilt while it follows the finger (web `--swipe-r`: dx / 60 degrees).
    static func swipeTilt(_ dx: Double) -> Double { dx / 60 }

    /// The item fades as it goes, never under half (web `--swipe-o`).
    static func swipeOpacity(_ dx: Double) -> Double { 1 - min(0.5, abs(dx) / 500) }

    // MARK: words

    /// "Feito hoje: N" and "N esperando" over the item: the queue has no size (decocms/chat#1763).
    static func doneToday(_ n: Int) -> String { String(localized: "Feito hoje: \(n)") }
    static func waiting(_ n: Int) -> String { String(localized: "\(n) esperando") }
    /// Beside "Continuar triagem".
    static func progress(done: Int, waiting: Int) -> String { String(localized: "Feito hoje: \(done) · \(waiting) esperando") }

    /// The 2–3 short answers shown only while you reply (web TriageFocus `suggestions`): to what needs you, to what
    /// looks done, to what is stuck (the reminder first, when it has who to remind).
    static func suggestions(done: Bool, stuck: Bool, remind: String?) -> [String] {
        if done { return [String(localized: "Pode fechar."), String(localized: "Falta algo?")] }
        if stuck { return [remind, String(localized: "Ainda precisa disso?")].compactMap { $0 } }
        return [String(localized: "Pode seguir."), String(localized: "Vou olhar e volto aqui."), String(localized: "Me explica melhor?")]
    }

}
