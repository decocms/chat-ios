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
    case done, snoozed, kept, replied
}

/// The triage's queue as the focus mode walks it (web SmartBrief `local.triage` + brief.ts `nextOpen`): the keys in
/// order when it started, the item on screen, and what you did with each. ‹ › and the swipe go anywhere, and going
/// back never undoes (Cecília, decocms/chat#1618): a handled item keeps its stamp. Pure.
struct TriageSession: Equatable {
    let keys: [String]
    private(set) var at = 0
    private(set) var stamps: [String: TriageStamp] = [:]

    init(keys: [String]) { self.keys = keys }

    /// The item on screen.
    var key: String? { keys.indices.contains(at) ? keys[at] : nil }
    var stamp: TriageStamp? { key.flatMap { stamps[$0] } }
    /// Every item has its stamp: the triage ends by itself.
    var finished: Bool { !keys.isEmpty && keys.allSatisfy { stamps[$0] != nil } }

    /// To another item (the dots, ‹ ›, the swipe). False: out of the queue, or already there.
    @discardableResult
    mutating func go(_ index: Int) -> Bool {
        guard keys.indices.contains(index), index != at else { return false }
        at = index
        return true
    }

    /// `key` was handled. When it is the item on screen, on to the next one still open (wrapping around).
    mutating func settle(_ key: String, as stamp: TriageStamp) {
        guard keys.contains(key), stamps[key] == nil else { return }
        stamps[key] = stamp
        if self.key == key, let next = Self.nextOpen(keys, at: at, open: { stamps[$0] == nil }) { at = next }
    }

    /// "Desfazer" after the exit: these items are open again.
    mutating func reopen(_ keys: [String]) { for key in keys { stamps[key] = nil } }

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
    /// What you settle in the triage (Concluir, Adiar, Manter aberta) goes to the server this long after the exit, with
    /// "Desfazer" meanwhile (web SmartBrief HOLD_MS). A reply goes at once.
    static let hold: Double = 8
    /// After the last item, the triage closes by itself this long after its stamp shows.
    static let closeAfter: Double = 0.45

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

    /// "k de n" over the item (web `{i} de {n}`).
    static func position(_ at: Int, of count: Int) -> String { String(localized: "\(at + 1) de \(count)") }

    /// The 2–3 short answers shown only while you reply (web TriageFocus `suggestions`): to what needs you, to what
    /// looks done, to what is stuck (the reminder first, when it has who to remind).
    static func suggestions(done: Bool, stuck: Bool, remind: String?) -> [String] {
        if done { return [String(localized: "Pode fechar."), String(localized: "Falta algo?")] }
        if stuck { return [remind, String(localized: "Ainda precisa disso?")].compactMap { $0 } }
        return [String(localized: "Pode seguir."), String(localized: "Vou olhar e volto aqui."), String(localized: "Me explica melhor?")]
    }

    /// What the exit's line says was done (web SmartBrief `exitTriage`): "Triagem: 1 concluída, 2 adiadas". Nil: nothing.
    static func note(done: Int, snoozed: Int, replied: Int, kept: Int) -> String? {
        let parts = [
            done == 1 ? String(localized: "1 concluída") : done > 0 ? String(localized: "\(done) concluídas") : "",
            snoozed == 1 ? String(localized: "1 adiada") : snoozed > 0 ? String(localized: "\(snoozed) adiadas") : "",
            replied == 1 ? String(localized: "1 respondida") : replied > 0 ? String(localized: "\(replied) respondidas") : "",
            kept == 1 ? String(localized: "1 mantida aberta") : kept > 0 ? String(localized: "\(kept) mantidas abertas") : "",
        ].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : String(localized: "Triagem: \(parts.joined(separator: ", "))")
    }
}
