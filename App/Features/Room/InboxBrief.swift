import Foundation
import Observation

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
        /// The waits it clears when you conclude it.
        var refs: [String] = []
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

        enum CodingKeys: String, CodingKey { case key, book, room, thread, title, since, verb, who, line, refs, msg, proof, quote }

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

    enum CodingKeys: String, CodingKey { case v, day, at, name, needs, done, stuck, total }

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
    }

    init(name: String?, needs: [Row], done: [Row], stuck: [Row]) {
        v = 1; self.name = name; self.needs = needs; self.done = done; self.stuck = stuck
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
    enum Did { case done, snoozed, replied, reminded, kept }

    /// A row that left the summary: what you did, for its receipt and the end's counts.
    struct Receipt: Equatable, Identifiable {
        let key: String
        let title: String
        let did: Did
        /// A batch ("Concluir todas"): how many.
        var n: Int? = nil
        /// Who "Lembrar" called.
        var who: String? = nil
        /// "Adiar": until when (ms).
        var until: Double? = nil
        var id: String { key }
    }

    struct Groups {
        let needs: [InboxBrief.Row]
        let done: [InboxBrief.Row]
        let stuck: [InboxBrief.Row]
        let total: InboxBrief.Total
    }

    /// The groups minus what left here; the totals keep what the server capped away (briefGroups).
    static func groups(_ brief: InboxBrief, gone: [String]) -> Groups {
        let out = Set(gone)
        let needs = brief.needs.filter { !out.contains($0.key) }
        let done = brief.done.filter { !out.contains($0.key) }
        let stuck = brief.stuck.filter { !out.contains($0.key) }
        let total = brief.total ?? .init(needs: brief.needs.count, done: brief.done.count, stuck: brief.stuck.count)
        func left(_ all: Int, _ shown: Int, _ listed: Int) -> Int { max(0, all - (listed - shown)) }
        return Groups(needs: needs, done: done, stuck: stuck, total: .init(
            needs: left(total.needs, needs.count, brief.needs.count),
            done: left(total.done, done.count, brief.done.count),
            stuck: left(total.stuck, stuck.count, brief.stuck.count)))
    }

    /// The triage's rows, most urgent first: what needs you, then what looks done, then what is stuck (triageRows).
    static func triageRows(_ brief: InboxBrief, gone: [String]) -> [InboxBrief.Row] {
        let g = groups(brief, gone: gone)
        return g.needs + g.done + g.stuck
    }

    /// The "Parecem concluídas" list (SmartBrief doneList): the rows still there, and in the place of the one just
    /// concluded or kept open in it (waiting its "Desfazer"), its receipt.
    static func doneList(_ brief: InboxBrief, gone: [String], inline: (key: String, did: Did)?) -> [(row: InboxBrief.Row, did: Did?)] {
        let out = Set(gone)
        return brief.done.compactMap { d in
            if !out.contains(d.key) { return (d, nil) }
            if inline?.key == d.key { return (d, inline?.did) }
            return nil
        }
    }

    /// About half a minute a row.
    static func triageMinutes(_ n: Int) -> Int { max(1, Int((Double(n) / 2).rounded())) }

    static func row(_ brief: InboxBrief, key: String) -> InboxBrief.Row? {
        brief.needs.first { $0.key == key } ?? brief.stuck.first { $0.key == key } ?? brief.done.first { $0.key == key }
    }

    /// The end's counts: done, snoozed, replied (a reminder is a reply) and kept open (web receiptCounts).
    static func counts(_ receipts: [Receipt]) -> (done: Int, snoozed: Int, replied: Int, kept: Int) {
        func sum(_ dids: [Did]) -> Int { receipts.filter { dids.contains($0.did) }.reduce(0) { $0 + ($1.n ?? 1) } }
        return (sum([.done]), sum([.snoozed]), sum([.replied, .reminded]), sum([.kept]))
    }

    /// "Adiar" goes to tomorrow, 9h on this phone.
    static func tomorrowAt9(_ now: Date = Date()) -> Double { TriageRules.tomorrowAt9(now) }

    /// The mention that "Lembrar" writes: the person's @handle, or the first part of their e-mail.
    static func remindTag(_ who: InboxBrief.Person) -> String {
        "@" + ((who.handle?.isEmpty == false ? who.handle : nil) ?? String(who.email.split(separator: "@").first ?? ""))
    }

    /// "Decidir" waiting more than a day reads red.
    static func late(_ need: InboxBrief.Row, now: Double) -> Bool { need.verb == "decide" && now - need.since > 86_400_000 }
}

/// What the summary does outside its room, through the routes the web uses (web room-scope `briefPort`).
struct BriefPort {
    let api: ChatAPI

    /// "Concluir": each thread is marked done (its own route; a thread done already elsewhere counts) and its waits
    /// are cleared (POST /api/waits/resolve-many). False: a part failed.
    func done(_ rows: [InboxBrief.Row]) async -> Bool {
        if HomeModel.usesSampleData { return true }
        var ok = true
        for row in rows where row.thread != "main" {
            do { try await api.threadDone(row.book, row.thread) } catch let e as APIError where e.status == 404 {} catch { ok = false }
        }
        let refs = rows.flatMap { row in row.refs.map { (book: row.book, ref: $0, thread: row.thread == "main" ? nil : row.thread) } }
        if !refs.isEmpty {
            do { try await api.resolveWaits(refs) } catch { ok = false }
        }
        return ok
    }

    /// "Adiar": hidden from the summary until then (POST /api/smart-inbox/snooze).
    func snooze(_ row: InboxBrief.Row, until: Double) async -> Bool {
        if HomeModel.usesSampleData { return true }
        return (try? await api.snoozeBrief(row.book, thread: row.thread, until: until)) != nil
    }

    /// "Não fechar" / "Manter aberta": not offered as done again until the thread has a newer line (POST
    /// /api/smart-inbox/keep).
    func keep(_ row: InboxBrief.Row) async -> Bool {
        if HomeModel.usesSampleData { return true }
        return (try? await api.keepBrief(row.book, thread: row.thread)) != nil
    }

    /// "Lembrar": your short line in the thread, after your confirm. The triage's "Responder" sends its reply the same
    /// way.
    func remind(_ row: InboxBrief.Row, text: String) async -> Bool {
        if HomeModel.usesSampleData { return true }
        return (try? await api.post(row.book, text: text, thread: row.thread)) != nil
    }

    /// The triage's focus mode: what it shows of each row (POST /api/smart-inbox/triage), in one request. Nil: it did
    /// not come; the triage shows the brief's own line.
    func peek(_ rows: [InboxBrief.Row]) async -> [TriagePeek]? {
        if HomeModel.usesSampleData { return nil }
        return try? await api.triagePeek(rows.map { (book: $0.book, thread: $0.thread) })
    }

    /// The triage's preview of one row's thread (POST /api/smart-inbox/triage/thread). Nil: it did not come; the
    /// triage shows the brief's own line.
    func thread(_ row: InboxBrief.Row) async -> TriageThread? {
        if HomeModel.usesSampleData { return nil }
        return try? await api.triageThread(row.book, thread: row.thread)
    }
}

/// One summary's local state (web `SmartBrief.svelte` + `brief.ts`): what left it here, the receipts, the action
/// waiting its 5 s of "Desfazer" before it goes to the server, and the triage (TriageFocusView, decocms/chat#1618,
/// #1643, #1648): its queue, what the server sent of each row (the **Agora:** summary, pull requests, files, the
/// thread), and what was done there, each action sent to the server at once (Pamela, m7349: no "Desfazer" at the end
/// of a triage). Kept per message for the app's life ([InboxBriefs]), so opening a thread and coming back finds it
/// where it was.
@MainActor
@Observable
final class InboxBriefModel {
    enum Label { case doneMany, doneOne, snoozed, kept }

    /// What "Desfazer" undoes. `inline`: a "parece concluída" row handled in its list, whose receipt takes the row's
    /// place (not the line under the summary).
    struct Pending {
        let id = UUID()
        let label: Label
        let n: Int
        let keys: [String]
        let receipts: [Brief.Receipt]
        var inline = false
        let run: () async -> Bool
    }

    /// One triage item: its row as it was when the triage started, and its stamp (nil: still open).
    struct Item: Identifiable {
        let row: InboxBrief.Row
        let stamp: TriageStamp?
        var id: String { row.key }
    }

    /// A row's thread drawn as the room draws it (MessageRow): a room model of its own, never connected, holding the
    /// messages POST /api/smart-inbox/triage/thread sent.
    struct Preview {
        let room: RoomModel
        /// The thread has older messages than these: "Mensagens anteriores estão na thread".
        let more: Bool
    }

    private(set) var brief: InboxBrief
    private(set) var gone: [String] = []
    private(set) var receipts: [Brief.Receipt] = []
    private(set) var pending: Pending?
    /// The stuck row whose "Lembrar" is asking for a confirm.
    var asking: String?
    private(set) var sending = false
    private(set) var failed = false
    /// What did not go, when `failed`: "Não deu para <ação>." (the warnings standard: every failure names its action).
    private(set) var failure = ""

    /// The triage on screen (TriageFocusView); nil: not triaging.
    private(set) var triage: TriageSession?
    /// The triage's rows by key, as they were when it started.
    private(set) var triageRows: [String: InboxBrief.Row] = [:]
    /// After a triage: the summary shows its receipts and its end line in place, until "voltar ao resumo".
    private(set) var end = false
    /// The items whose last action the server refused: "Não deu para salvar." on the item, its stamp back to what it
    /// was.
    private(set) var unsaved: Set<String> = []
    /// What the server sent of each row (POST /api/smart-inbox/triage), by key.
    private(set) var peeks: [String: TriagePeek] = [:]
    /// Each row's thread (POST /api/smart-inbox/triage/thread), by key, once it came.
    private(set) var previews: [String: Preview] = [:]
    /// The rows whose thread did not come: the brief's own line shows.
    private(set) var missing: Set<String> = []
    /// What did not go inside the triage ("Não deu para enviar.").
    private(set) var triageError: String?

    @ObservationIgnored private var timer: Task<Void, Never>?
    /// Each item's newest action: an older one's late answer never rolls back a newer one.
    @ObservationIgnored private var sends: [String: Int] = [:]
    /// The threads asked for in this triage (the item on screen and the next one, each once).
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private let port: BriefPort
    @ObservationIgnored private let window: Double

    init(brief: InboxBrief, port: BriefPort, window: Double = 5) {
        self.brief = brief
        self.port = port
        self.window = window
    }

    var groups: Brief.Groups { Brief.groups(brief, gone: gone) }
    var queue: [InboxBrief.Row] { Brief.triageRows(brief, gone: gone) }
    var doneList: [(row: InboxBrief.Row, did: Brief.Did?)] {
        let inline = pending.flatMap { p in p.inline && p.keys.count == 1 ? (p.keys[0], p.receipts.first?.did ?? .done) : nil }
        return Brief.doneList(brief, gone: gone, inline: inline)
    }

    /// The triage's items in its order, each with its stamp.
    var items: [Item] {
        guard let triage else { return [] }
        return triage.keys.compactMap { key in triageRows[key].map { Item(row: $0, stamp: triage.stamps[key]) } }
    }

    /// The item on screen.
    var current: Item? {
        guard let triage, let key = triage.key, let row = triageRows[key] else { return nil }
        return Item(row: row, stamp: triage.stamps[key])
    }

    /// The server edited the message (a later open the same day): keep what was done here.
    func update(_ brief: InboxBrief) { if self.brief != brief { self.brief = brief } }

    // MARK: what removes rows: 5 s of "Desfazer", then the server

    private func later(_ label: Label, n: Int, keys: [String], receipts: [Brief.Receipt], inline: Bool = false,
                       run: @escaping () async -> Bool) {
        flush()
        let p = Pending(label: label, n: n, keys: keys, receipts: receipts, inline: inline, run: run)
        gone += keys
        self.receipts += receipts
        pending = p
        failed = false
        let window = window
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(window * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.commit(p)
        }
    }

    private func commit(_ p: Pending) async {
        if pending?.id == p.id { pending = nil }
        if await p.run() { return }
        let keys = Set(p.keys)
        gone.removeAll { keys.contains($0) }
        receipts.removeAll { p.receipts.contains($0) }
        failure = switch p.label {
        case .doneMany, .doneOne: String(localized: "Não deu para concluir.")
        case .snoozed: String(localized: "Não deu para adiar.")
        case .kept: String(localized: "Não deu para manter aberta.")
        }
        failed = true
    }

    /// A newer action sends the waiting one now.
    func flush() {
        guard let p = pending else { return }
        timer?.cancel()
        timer = nil
        pending = nil
        Task { await commit(p) }
    }

    func undo() {
        guard let p = pending else { return }
        timer?.cancel()
        timer = nil
        pending = nil
        let keys = Set(p.keys)
        gone.removeAll { keys.contains($0) }
        receipts.removeAll { p.receipts.contains($0) }
    }

    func concludeAll() {
        let rows = groups.done
        guard !rows.isEmpty else { return }
        let port = port
        later(.doneMany, n: rows.count, keys: rows.map(\.key),
              receipts: [.init(key: "batch:\(rows.count):\(Date().timeIntervalSince1970)", title: "", did: .done, n: rows.count)]) {
            await port.done(rows)
        }
    }

    /// `inline`: from its row in "Parecem concluídas" (✓), its receipt in the row's place.
    func conclude(_ row: InboxBrief.Row, inline: Bool = false) {
        let port = port
        later(.doneOne, n: 1, keys: [row.key], receipts: [.init(key: row.key, title: row.title, did: .done)], inline: inline) {
            await port.done([row])
        }
    }

    /// "Não fechar" (x on its row, `inline`).
    func keep(_ row: InboxBrief.Row, inline: Bool = false) {
        let port = port
        later(.kept, n: 1, keys: [row.key], receipts: [.init(key: row.key, title: row.title, did: .kept)], inline: inline) {
            await port.keep(row)
        }
    }

    // MARK: "Lembrar": a confirm, then your line in the thread

    func ask(_ key: String?) {
        asking = key
        failed = false
    }

    func remind(_ row: InboxBrief.Row, text: String) async {
        guard let who = row.waitsOn, !sending else { return }
        sending = true
        failed = false
        let ok = await port.remind(row, text: text)
        sending = false
        asking = nil
        guard ok else { failure = String(localized: "Não deu para lembrar."); failed = true; return }
        gone.append(row.key)
        receipts.append(.init(key: row.key, title: row.title, did: .reminded, who: who.name))
    }

    // MARK: the triage: a focus mode, one item at a time (TriageFocusView)

    /// "Triar agora": what needs you, then what looks done, then what is stuck.
    func startTriage() {
        let queue = queue
        guard !queue.isEmpty else { return }
        flush()
        end = false
        failed = false
        triageError = nil
        asking = nil
        triageRows = Dictionary(queue.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        triage = TriageSession(keys: queue.map(\.key))
        unsaved = []
        // Each triage reads its rows fresh.
        peeks = [:]
        previews = [:]
        missing = []
        asked = []
        let port = port
        Task { [weak self] in
            let got = await port.peek(queue)
            self?.took(got, for: queue)
        }
        loadThreads()
    }

    /// To another item (the dots, ‹ ›, the swipe): going back keeps what was done, and offers what can still be done.
    func go(_ index: Int) {
        guard var t = triage, t.go(index) else { return }
        triage = t
        loadThreads()
    }

    /// Whether the item on screen takes `action` now (TriageRules.allows).
    func allows(_ action: TriageStamp) -> Bool {
        guard let t = triage, let key = t.key, let row = triageRows[key] else { return false }
        return TriageRules.allows(action, after: t.stamp, looksDone: row.group == .done)
    }

    /// Concluir, Adiar (`until`, ms; Amanhã 9h when nil) or Manter aberta (only on a "parece concluída") on the item on
    /// screen. It goes to the server now; the item gets its stamp at once and the triage goes on. If the server refuses
    /// it, the stamp goes back and the item says "Não deu para salvar.".
    func settle(_ stamp: TriageStamp, until: Double? = nil) {
        guard stamp != .replied, allows(stamp), var t = triage, let key = t.key, let row = triageRows[key] else { return }
        let port = port
        let did: Brief.Did
        let run: () async -> Bool
        var when: Double? = nil
        switch stamp {
        case .done:
            did = .done
            run = { await port.done([row]) }
        case .kept:
            did = .kept
            run = { await port.keep(row) }
        case .snoozed:
            let at = until ?? Brief.tomorrowAt9()
            did = .snoozed
            when = at
            run = { await port.snooze(row, until: at) }
        case .replied:
            return
        }
        let before = (stamp: t.stamp, receipt: receipts.last(where: { $0.key == key }))
        record(Brief.Receipt(key: key, title: row.title, did: did, until: when))
        triageError = nil
        t.settle(key, as: stamp)
        triage = t
        moved(t)
        let n = (sends[key] ?? 0) + 1
        sends[key] = n
        Task { [weak self] in
            let ok = await run()
            self?.sent(ok, key: key, n: n, stamp: before.stamp, receipt: before.receipt)
        }
    }

    /// "Responder": your reply goes into the thread now (as "Lembrar" sends), then the triage goes on. False: it did
    /// not go, and the field keeps your text.
    func reply(_ text: String) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, allows(.replied), let t = triage, let key = t.key, let row = triageRows[key] else { return false }
        triageError = nil
        guard await port.remind(row, text: body) else {
            triageError = String(localized: "Não deu para enviar.")
            return false
        }
        // A reply on a concluded item keeps it concluded: its receipt and stamp stay.
        guard t.stamp != .done else { return true }
        sends[key] = (sends[key] ?? 0) + 1
        record(.init(key: key, title: row.title, did: .replied))
        // The triage may have moved, or closed, while it went.
        guard var now = triage, now.keys == t.keys else { return true }
        now.settle(key, as: .replied)
        triage = now
        moved(now)
        return true
    }

    /// "Sair" (or the last item handled, or "Abrir a thread"): back to the chat. What was done is already on the server;
    /// the summary shows the receipts and the end line in place.
    func exitTriage() {
        guard let t = triage else { return }
        triage = nil
        triageError = nil
        let keys = Set(t.keys)
        if receipts.contains(where: { keys.contains($0.key) }) { end = true }
    }

    /// "voltar ao resumo".
    func backToSummary() { end = false }

    /// An item's newest action: it leaves the summary, with one receipt (a newer action replaces the older one's).
    private func record(_ receipt: Brief.Receipt) {
        unsaved.remove(receipt.key)
        receipts.removeAll { $0.key == receipt.key }
        receipts.append(receipt)
        if !gone.contains(receipt.key) { gone.append(receipt.key) }
    }

    /// The server's answer to an item's action. Refused, and still its newest action: the item goes back to what it was
    /// (open again, or its earlier action) and says "Não deu para salvar."; out of the triage, the summary says it.
    private func sent(_ ok: Bool, key: String, n: Int, stamp: TriageStamp?, receipt: Brief.Receipt?) {
        guard !ok, sends[key] == n else { return }
        receipts.removeAll { $0.key == key }
        if let receipt { receipts.append(receipt) } else { gone.removeAll { $0 == key } }
        unsaved.insert(key)
        if var t = triage, t.keys.contains(key) {
            t.restore(key, to: stamp)
            triage = t
        } else {
            if receipts.isEmpty { end = false }
            failure = String(localized: "Não deu para salvar.")
            failed = true
        }
    }

    /// After a stamp: the last one closes the triage a moment later (its stamp shows first); else the threads of the
    /// new item and the next one load.
    private func moved(_ t: TriageSession) {
        guard t.finished else { loadThreads(); return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(TriageRules.closeAfter * 1_000_000_000))
            guard let self, self.triage == t else { return }
            self.exitTriage()
        }
    }

    private func took(_ got: [TriagePeek]?, for rows: [InboxBrief.Row]) {
        guard let got else { return }
        for p in got {
            for row in rows where row.book == p.bookID && row.thread == p.thread { peeks[row.key] = p }
        }
    }

    /// The thread of the item on screen and of the next one, each asked once per triage.
    private func loadThreads() {
        guard let t = triage else { return }
        for i in [t.at, t.at + 1] where t.keys.indices.contains(i) {
            let key = t.keys[i]
            guard let row = triageRows[key], !asked.contains(key) else { continue }
            asked.insert(key)
            let port = port
            Task { [weak self] in
                let got = await port.thread(row)
                self?.took(got, for: row)
            }
        }
    }

    private func took(_ got: TriageThread?, for row: InboxBrief.Row) {
        guard let got, !got.messages.isEmpty else { missing.insert(row.key); return }
        let room = RoomModel(book: Book(id: row.book, title: row.room, updatedAt: 0), thread: row.thread)
        room.apply(.state(RoomSnapshot(me: got.me, title: row.room, messages: got.messages, names: got.names,
                                       full: got.more ? [] : [row.thread])))
        previews[row.key] = Preview(room: room, more: got.more)
    }
}

/// The summaries' models for the app's life, by room and message (the web keeps them per tab).
@MainActor
enum InboxBriefs {
    private static var models: [String: InboxBriefModel] = [:]

    static func model(room: String, message: Int, brief: InboxBrief, api: ChatAPI) -> InboxBriefModel {
        let key = "\(room):\(message)"
        if let model = models[key] {
            model.update(brief)
            return model
        }
        let model = InboxBriefModel(brief: brief, port: BriefPort(api: api))
        models[key] = model
        return model
    }

    /// Sign-out: nothing of the last account stays.
    static func clear() { models.removeAll() }
}
