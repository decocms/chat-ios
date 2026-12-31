import Foundation

/// chat's summary of the day in the smart Inbox (decocms/chat `shared/inboxBrief.ts`, #1355): a message from chat
/// (author "ai") whose card keeps the brief in its state (`inbox_brief`, v 1). Three groups: what needs you, what looks
/// done (with a proof) and what is stuck (your words last for 2+ days). The server builds it; this only reads it.
/// Same shape as chat-android `core/chat/InboxBrief.kt`.
struct InboxBrief: Decodable, Equatable {
    enum Group { case needs, done, stuck }

    /// A row of the brief: one conversation (a thread of a room). `since` (ms): the oldest ask (needs), the last line
    /// (done, stuck).
    struct Row: Decodable, Equatable, Identifiable {
        let key: String
        let book: String
        var room: String = ""
        var thread: String = "main"
        var title: String = ""
        var since: Double = 0
        // needs
        /// decide | approve | review | do | confirm | reply.
        var verb: String = "reply"
        /// needs: who asked (a name).
        var asker: String? = nil
        /// needs: what was asked; stuck: your last line.
        var line: String? = nil
        /// The waits it clears when you conclude it (and, on a room's main, when you dismiss it).
        var refs: [String] = []
        /// needs: you dismissed it and it came back, and why (mention | agent | review | task | reminder | broadcast |
        /// restored, "Trazer de volta"): the row's "voltou: …" (decocms/chat#1673, #1763 `BriefNeed.back`).
        var back: String? = nil
        var msg: Int? = nil
        // done
        /// delivered | tasks | said.
        var proof: String = "delivered"
        var quote: String? = nil
        // stuck
        /// The person you wait on.
        var waitsOn: Person? = nil
        /// Set by the brief: the group it came from.
        var group: Group = .needs

        var id: String { key }

        enum CodingKeys: String, CodingKey { case key, book, room, thread, title, since, verb, who, line, refs, msg, proof, quote, back }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            book = try c.decode(String.self, forKey: .book)
            room = (try? c.decodeIfPresent(String.self, forKey: .room)) ?? nil ?? ""
            thread = (try? c.decodeIfPresent(String.self, forKey: .thread)) ?? nil ?? "main"
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil ?? ""
            since = (try? c.decodeIfPresent(Double.self, forKey: .since)) ?? nil ?? 0
            verb = (try? c.decodeIfPresent(String.self, forKey: .verb)) ?? nil ?? "reply"
            // `who` is a name on a need and a person on a stuck row.
            asker = (try? c.decodeIfPresent(String.self, forKey: .who)) ?? nil
            waitsOn = (try? c.decodeIfPresent(Person.self, forKey: .who)) ?? nil
            line = (try? c.decodeIfPresent(String.self, forKey: .line)) ?? nil
            refs = (try? c.decodeIfPresent([String].self, forKey: .refs)) ?? nil ?? []
            back = (try? c.decodeIfPresent(String.self, forKey: .back)) ?? nil
            msg = (try? c.decodeIfPresent(Int.self, forKey: .msg)) ?? nil
            proof = (try? c.decodeIfPresent(String.self, forKey: .proof)) ?? nil ?? "delivered"
            quote = (try? c.decodeIfPresent(String.self, forKey: .quote)) ?? nil
        }

        init(key: String, book: String, room: String, thread: String = "main", title: String, since: Double, group: Group) {
            self.key = key; self.book = book; self.room = room; self.thread = thread; self.title = title
            self.since = since; self.group = group
        }
    }

    struct Person: Decodable, Equatable {
        let email: String
        var name: String = ""
        var handle: String? = nil

        enum CodingKeys: String, CodingKey { case email, name, handle }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            email = try c.decode(String.self, forKey: .email)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil ?? ""
            handle = (try? c.decodeIfPresent(String.self, forKey: .handle)) ?? nil
        }

        init(email: String, name: String, handle: String? = nil) { self.email = email; self.name = name; self.handle = handle }
    }

    /// A row "Dispensar N paradas…" offers (decocms/chat#1673 `BriefSweep`): a need you read and moved on from
    /// (`read`), that went on without you (`moved`) or that its asker solved (`resolved`). A thread is dismissed; a
    /// room's main has its `refs` resolved instead.
    struct Sweep: Decodable, Equatable, Identifiable {
        let key: String
        let book: String
        var room: String = ""
        var thread: String = "main"
        var title: String = ""
        var since: Double = 0
        var verb: String = "reply"
        var why: String = "read"
        var refs: [String] = []

        var id: String { key }

        enum CodingKeys: String, CodingKey { case key, book, room, thread, title, since, verb, why, refs }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            book = try c.decode(String.self, forKey: .book)
            room = (try? c.decodeIfPresent(String.self, forKey: .room)) ?? nil ?? ""
            thread = (try? c.decodeIfPresent(String.self, forKey: .thread)) ?? nil ?? "main"
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil ?? ""
            since = (try? c.decodeIfPresent(Double.self, forKey: .since)) ?? nil ?? 0
            verb = (try? c.decodeIfPresent(String.self, forKey: .verb)) ?? nil ?? "reply"
            why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? nil ?? "read"
            refs = (try? c.decodeIfPresent([String].self, forKey: .refs)) ?? nil ?? []
        }

        init(key: String, book: String, room: String, thread: String, title: String, verb: String, why: String, refs: [String] = []) {
            self.key = key; self.book = book; self.room = room; self.thread = thread; self.title = title
            self.verb = verb; self.why = why; self.refs = refs
        }
    }

    struct Total: Decodable, Equatable {
        var needs = 0, done = 0, stuck = 0
    }

    let v: Int
    var day: String = ""
    var at: Double = 0
    /// The owner's first name, for the greeting.
    var name: String? = nil
    var needs: [Row]
    var done: [Row]
    var stuck: [Row]
    /// How many there are in all (the lists are capped by the server).
    var total: Total? = nil
    /// "Dispensar N paradas…": the needs the server offers to dismiss (also past the card's 12), oldest first. Empty
    /// on a brief from before it.
    var sweep: [Sweep] = []
    /// "N dispensadas · ver" (decocms/chat#1763 `BriefDismissed`): what you dismissed privately today and is still out,
    /// newest first; `since` is when you dismissed it. Empty on a brief from before it.
    var dismissed: [Row] = []

    enum CodingKeys: String, CodingKey { case v, day, at, name, needs, done, stuck, total, sweep, dismissed }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decode(Int.self, forKey: .v)
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil ?? ""
        at = (try? c.decodeIfPresent(Double.self, forKey: .at)) ?? nil ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil
        needs = ((try? c.decodeIfPresent([Row].self, forKey: .needs)) ?? nil ?? []).map { var r = $0; r.group = .needs; return r }
        done = ((try? c.decodeIfPresent([Row].self, forKey: .done)) ?? nil ?? []).map { var r = $0; r.group = .done; r.asker = nil; return r }
        stuck = ((try? c.decodeIfPresent([Row].self, forKey: .stuck)) ?? nil ?? []).map { var r = $0; r.group = .stuck; r.asker = nil; return r }
        total = (try? c.decodeIfPresent(Total.self, forKey: .total)) ?? nil
        sweep = (try? c.decodeIfPresent([Sweep].self, forKey: .sweep)) ?? nil ?? []
        dismissed = (try? c.decodeIfPresent([Row].self, forKey: .dismissed)) ?? nil ?? []
    }

    init(name: String?, needs: [Row], done: [Row], stuck: [Row], sweep: [Sweep] = [], dismissed: [Row] = []) {
        v = 1; self.name = name; self.needs = needs; self.done = done; self.stuck = stuck; self.sweep = sweep
        self.dismissed = dismissed
    }

    /// The key of the brief in its message's card state.
    static let key = "inbox_brief"

    /// The brief of a message's card (its state), or nil: not a brief, or a version this app does not know (web briefOf).
    static func of(_ card: String?) -> InboxBrief? {
        guard let card, card.contains("\"\(key)\""), let data = card.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = root["state"] as? [String: Any], let value = state[key] as? [String: Any],
              value["v"] as? Int == 1, let raw = try? JSONSerialization.data(withJSONObject: value)
        else { return nil }
        return try? JSONDecoder().decode(InboxBrief.self, from: raw)
    }
}


/// What the summary does with its rows, as pure functions (web `web/features/smart-inbox/brief.ts`).
enum Brief {
    enum Did: String, Codable { case done, snoozed, replied, reminded, kept, dismissed }

    /// A row that left the summary: what you did, for the end's counts and "Feito hoje".
    struct Receipt: Equatable, Identifiable, Codable {
        /// One row of a batch: what needed you in it then.
        struct Part: Equatable, Codable {
            let key: String
            var refs: [String]? = nil
            var back: String? = nil
        }

        let key: String
        let title: String
        let did: Did
        /// A batch ("Concluir todas", "Dispensar N"): how many.
        var n: Int? = nil
        /// Who "Lembrar" called.
        var who: String? = nil
        /// When you did it (ms): a later line brings the row back (cameBack). Nil never brings one back.
        var at: Double? = nil
        /// What needed you then (the need's refs and back): a new ask, or a new "voltou", brings the row back.
        var refs: [String]? = nil
        var back: String? = nil
        /// A batch: what each of its `n` rows needed then, so each comes back on its own (decocms/chat#1798).
        var rows: [Part]? = nil
        var id: String { key }
    }

    /// The receipt of one row, now (web SmartBrief `one`).
    static func receipt(_ row: InboxBrief.Row, _ did: Did, at: Double, who: String? = nil) -> Receipt {
        let needs = row.group == .needs
        return Receipt(key: row.key, title: row.title, did: did, who: who, at: at,
                       refs: needs ? row.refs : nil, back: needs ? row.back : nil)
    }

    /// One receipt for a batch ("Concluir todas"): it counts each row, and each can come back on its own (batchReceipt).
    static func batch(_ rows: [InboxBrief.Row], _ did: Did, at: Double) -> Receipt {
        Receipt(key: "batch:\(rows.count):\(Int64(at))", title: "", did: did, n: rows.count, at: at,
                rows: rows.map { .init(key: $0.key, refs: $0.group == .needs ? $0.refs : nil, back: $0.group == .needs ? $0.back : nil) })
    }

    /// The same for "Dispensar N paradas…".
    static func batch(_ rows: [InboxBrief.Sweep], at: Double) -> Receipt {
        Receipt(key: "sweep:\(rows.count):\(Int64(at))", title: "", did: .dismissed, n: rows.count, at: at,
                rows: rows.map { .init(key: $0.key, refs: $0.refs) })
    }

    /// What you did with each of `keys`, one receipt a thread (a batch's row as its own; receiptsOf).
    static func receipts(_ receipts: [Receipt], of keys: Set<String>) -> [Receipt] {
        receipts.flatMap { r -> [Receipt] in
            guard let rows = r.rows else { return keys.contains(r.key) ? [r] : [] }
            return rows.filter { keys.contains($0.key) }
                .map { Receipt(key: $0.key, title: "", did: r.did, at: r.at, refs: $0.refs, back: $0.back) }
        }
    }

    /// `receipts` without what you did with `keys`: a batch keeps, and counts, its other rows (withoutReceipts).
    static func receipts(_ receipts: [Receipt], without keys: Set<String>) -> [Receipt] {
        receipts.compactMap { r in
            guard let rows = r.rows else { return keys.contains(r.key) ? nil : r }
            let left = rows.filter { !keys.contains($0.key) }
            if left.count == rows.count { return r }
            if left.isEmpty { return nil }
            var part = r
            part.n = left.count
            part.rows = left
            return part
        }
    }

    /// "Feito hoje": what you did with this summary; a batch counts each row (doneToday).
    static func doneToday(_ receipts: [Receipt]) -> Int { receipts.reduce(0) { $0 + ($1.n ?? 1) } }

    /// How many rows each box shows before its "+N mais" (mock v5: every box at once, each one short).
    static let boxRows = (needs: 3, done: 2, stuck: 2)

    struct Groups {
        let needs: [InboxBrief.Row]
        let done: [InboxBrief.Row]
        let stuck: [InboxBrief.Row]
        let total: InboxBrief.Total
    }

    /// The groups minus what left here; the totals keep what the server capped away (briefGroups). "Dispensar N
    /// paradas…" also reaches needs past the card's 12: they leave the count too.
    static func groups(_ brief: InboxBrief, gone: [String]) -> Groups {
        let out = Set(gone)
        let needs = brief.needs.filter { !out.contains($0.key) }
        let done = brief.done.filter { !out.contains($0.key) }
        let stuck = brief.stuck.filter { !out.contains($0.key) }
        let total = brief.total ?? .init(needs: brief.needs.count, done: brief.done.count, stuck: brief.stuck.count)
        func left(_ all: Int, _ shown: Int, _ listed: Int) -> Int { max(0, all - (listed - shown)) }
        let inCard = Set(brief.needs.map(\.key))
        let beyond = brief.sweep.filter { out.contains($0.key) && !inCard.contains($0.key) }.count
        return Groups(needs: needs, done: done, stuck: stuck, total: .init(
            needs: max(0, left(total.needs, needs.count, brief.needs.count) - beyond),
            done: left(total.done, done.count, brief.done.count),
            stuck: left(total.stuck, stuck.count, brief.stuck.count)))
    }

    /// "Dispensar N paradas…": the rows the brief offers that are still here (sweepRows).
    static func sweep(_ brief: InboxBrief, gone: [String]) -> [InboxBrief.Sweep] {
        let out = Set(gone)
        return brief.sweep.filter { !out.contains($0.key) }
    }

    /// The triage's rows, most urgent first: what needs you, then what looks done, then what is stuck (triageRows).
    static func triageRows(_ brief: InboxBrief, gone: [String]) -> [InboxBrief.Row] {
        let g = groups(brief, gone: gone)
        return g.needs + g.done + g.stuck
    }

    /// About half a minute a row.
    static func triageMinutes(_ n: Int) -> Int { max(1, Int((Double(n) / 2).rounded())) }

    static func row(_ brief: InboxBrief, key: String) -> InboxBrief.Row? {
        brief.needs.first { $0.key == key } ?? brief.stuck.first { $0.key == key } ?? brief.done.first { $0.key == key }
    }

    /// A row of the summary as it is now came back after what you did with it (web cameBack): what needs you has a new
    /// ask (a wait you did not have then) or a new "voltou"; what looks done or is stuck has a newer line.
    static func cameBack(_ row: InboxBrief.Row, after receipt: Receipt) -> Bool {
        guard let at = receipt.at else { return false }
        guard row.group == .needs else { return row.since > at }
        let had = Set(receipt.refs ?? [])
        return row.refs.contains { !had.contains($0) } || (row.back != nil && row.back != receipt.back)
    }

    /// The keys you acted on here (`gone`) that the summary, built again, has back (web returnedKeys).
    static func returned(_ brief: InboxBrief, gone: [String], receipts all: [Receipt]) -> [String] {
        let out = Set(gone)
        let last = Dictionary(receipts(all, of: out).map { ($0.key, $0) }, uniquingKeysWith: { $1 })
        return triageRows(brief, gone: []).compactMap { row in
            guard let r = last[row.key], cameBack(row, after: r) else { return nil }
            return row.key
        }
    }

    // MARK: "Desfazer" (inbox.brief-undo)

    /// The way back of an action (web undoStep).
    enum UndoStep { case reopen, undismiss, unsnooze, unkeep }

    /// How long "Desfazer" stays, and a failed one with "Tentar de novo" (web UNDO_MS, UNDO_FAILED_MS), in seconds.
    static let undoLife: Double = 5
    static let undoFailedLife: Double = 10

    /// A concluded thread opens again (the waits the done cleared do not come back: no route for that), a private
    /// dismissal ends, a snooze ends now, "Manter aberta" is forgotten. Nil: a room's main is never done nor dismissed
    /// (its waits are cleared), and a reply or a reminder stays in the thread.
    static func undoStep(_ did: Did, thread: String) -> UndoStep? {
        switch did {
        case .snoozed: .unsnooze
        case .kept: .unkeep
        case .done: thread == "main" ? nil : .reopen
        case .dismissed: thread == "main" ? nil : .undismiss
        case .replied, .reminded: nil
        }
    }

    // MARK: "N dispensadas · ver" (inbox.brief-dismissed)

    /// What you dismissed privately today, newest first (web dismissedList): what you dismissed here (one row, not a
    /// batch) and the summary's own list, minus what you brought back (`restored`) or what is in the summary again.
    /// `rows`: the rows as you dismissed them (the summary built again no longer has them). `since`: when it left.
    static func dismissed(_ brief: InboxBrief, receipts: [Receipt], gone: [String], restored: Set<String>,
                          rows: [String: InboxBrief.Row]) -> [InboxBrief.Row] {
        let shown = Set(triageRows(brief, gone: gone).map(\.key))
        let here = receipts.filter { $0.did == .dismissed && $0.n == nil }
            .sorted { ($0.at ?? 0) > ($1.at ?? 0) }
            .compactMap { r -> InboxBrief.Row? in
                guard let row = rows[r.key] ?? Brief.row(brief, key: r.key) else { return nil }
                return .init(key: row.key, book: row.book, room: row.room, thread: row.thread, title: row.title,
                             since: r.at ?? 0, group: .needs)
            }
        var seen = Set<String>()
        return (here + brief.dismissed).filter {
            $0.thread != "main" && !restored.contains($0.key) && !shown.contains($0.key) && seen.insert($0.key).inserted
        }
    }

    struct Counts: Equatable {
        var done = 0, snoozed = 0, replied = 0, dismissed = 0, kept = 0
    }

    /// The end's counts: done, snoozed, replied (a reminder is a reply), dismissed, kept open (receiptCounts).
    static func counts(_ receipts: [Receipt]) -> Counts {
        func sum(_ dids: [Did]) -> Int { receipts.filter { dids.contains($0.did) }.reduce(0) { $0 + ($1.n ?? 1) } }
        return Counts(done: sum([.done]), snoozed: sum([.snoozed]), replied: sum([.replied, .reminded]),
                      dismissed: sum([.dismissed]), kept: sum([.kept]))
    }

    /// "Adiar" goes to tomorrow, 9h on this phone.
    static func tomorrowAt9(_ now: Date = Date()) -> Double {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let at9 = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return at9.timeIntervalSince1970 * 1000
    }

    /// The mention that "Lembrar" writes: the person's @handle, or the first part of their e-mail.
    static func remindTag(_ who: InboxBrief.Person) -> String {
        "@" + ((who.handle?.isEmpty == false ? who.handle : nil) ?? String(who.email.split(separator: "@").first ?? ""))
    }

    /// "Decidir" waiting more than a day reads red.
    static func late(_ need: InboxBrief.Row, now: Double) -> Bool { need.verb == "decide" && now - need.since > 86_400_000 }
}
