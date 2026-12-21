import Foundation
import Observation

/// chat's summary of the day in your smart Inbox (decocms/chat#1355, shared/inboxBrief.ts): the server (author `ai`)
/// posts it once a day in the Inbox's main, as a card whose state keeps the brief (`state.inbox_brief`, v 1). The web
/// draws it as SmartBrief; this is the same brief for the phone (SmartBriefView), with the same rules
/// (web/features/smart-inbox/brief.ts). Other rooms never get one.
struct InboxBrief: Decodable, Equatable {
    enum Verb: String, Decodable, CaseIterable { case decide, approve, review, reply }
    enum Proof: String, Decodable { case delivered, tasks, said }

    struct Person: Decodable, Equatable {
        let email: String
        let name: String
        var handle: String? = nil
    }

    /// Precisa de você: one row per conversation, its most urgent verb, since its oldest ask.
    struct Need: Decodable, Equatable {
        let key: String, book: String, room: String, thread: String, title: String
        let since: Double
        let verb: Verb
        var who: String? = nil
        var line: String? = nil
        /// The waits it clears when you conclude it (POST /api/waits/resolve-many).
        var refs: [String] = []
        /// The message to open at.
        var msg: Int? = nil
    }

    /// Parecem concluídas: only with a proof.
    struct Done: Decodable, Equatable {
        let key: String, book: String, room: String, thread: String, title: String
        let since: Double
        let proof: Proof
        var quote: String? = nil
    }

    /// Paradas: your words are the last line for 2+ days; `who` is who you wait on.
    struct Stuck: Decodable, Equatable {
        let key: String, book: String, room: String, thread: String, title: String
        let since: Double
        var who: Person? = nil
        var line: String? = nil
    }

    struct Total: Decodable, Equatable { let needs: Int; let done: Int; let stuck: Int }

    let v: Int
    let day: String
    let at: Double
    let name: String?
    let needs: [Need]
    let done: [Done]
    let stuck: [Stuck]
    let total: Total

    /// The key of the brief in its message's card state.
    static let stateKey = "inbox_brief"

    /// The brief of a message's card, or nil: not a brief (any other card draws as a card). shared/inboxBrief.ts briefOf.
    static func of(card: String?) -> InboxBrief? {
        guard let card, card.contains("\"\(stateKey)\""), let data = card.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = object["state"] as? [String: Any], let value = state[stateKey] as? [String: Any],
              value["v"] as? Int == 1,
              let raw = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(InboxBrief.self, from: raw)
    }

    /// Only chat's own message in your own Inbox draws as the brief.
    static func of(_ message: Message, room: String) -> InboxBrief? {
        guard message.author == OfficialChat.author, SmartInbox.isID(room) else { return nil }
        return of(card: message.card)
    }
}

// MARK: The rules (web smart-inbox/brief.ts)

/// A row of the summary, whatever its group: what the triage shows and what the actions take.
struct BriefRow: Equatable, Identifiable {
    enum Group: Equatable { case needs, done, stuck }
    let group: Group
    let key: String, book: String, room: String, thread: String, title: String
    let since: Double
    var verb: InboxBrief.Verb? = nil
    var who: String? = nil
    var line: String? = nil
    var refs: [String] = []
    var msg: Int? = nil
    var waitsOn: InboxBrief.Person? = nil
    /// A "parece concluída": why (its proof, and the words when it is what was said).
    var proof: InboxBrief.Proof? = nil
    var quote: String? = nil
    var id: String { key }

    init(_ n: InboxBrief.Need) {
        group = .needs; key = n.key; book = n.book; room = n.room; thread = n.thread; title = n.title; since = n.since
        verb = n.verb; who = n.who; line = n.line; refs = n.refs; msg = n.msg
    }

    init(_ d: InboxBrief.Done) {
        group = .done; key = d.key; book = d.book; room = d.room; thread = d.thread; title = d.title; since = d.since
        proof = d.proof; quote = d.quote
    }

    init(_ s: InboxBrief.Stuck) {
        group = .stuck; key = s.key; book = s.book; room = s.room; thread = s.thread; title = s.title; since = s.since
        waitsOn = s.who; line = s.line
    }

    /// The thread's link, at its message: the home opens it (AppLinks).
    var url: URL {
        var components = URLComponents(string: "https://chat.decocms.com/b/\(book)")!
        if thread != "main" { components.queryItems = [URLQueryItem(name: "t", value: thread)] }
        if group == .needs, let msg { components.fragment = "m\(msg)" }
        return components.url!
    }
}

/// A row that left: what you did, for its receipt and the end's counts.
struct BriefReceipt: Equatable, Identifiable {
    enum Did: Equatable { case done, snoozed, replied, reminded, kept }
    let key: String
    let title: String
    let did: Did
    /// A batch ("Concluir N"): how many.
    var n: Int? = nil
    /// Who "Lembrar" called.
    var who: String? = nil
    var id: String { key }
}

enum BriefRules {
    struct Groups: Equatable {
        let needs: [InboxBrief.Need]
        let done: [InboxBrief.Done]
        let stuck: [InboxBrief.Stuck]
        let total: InboxBrief.Total
    }

    /// The groups minus what left here.
    static func groups(_ brief: InboxBrief, gone: Set<String>) -> Groups {
        let needs = brief.needs.filter { !gone.contains($0.key) }
        let done = brief.done.filter { !gone.contains($0.key) }
        let stuck = brief.stuck.filter { !gone.contains($0.key) }
        func left(_ total: Int, _ shown: Int, _ all: Int) -> Int { max(0, total - (all - shown)) }
        return Groups(needs: needs, done: done, stuck: stuck,
                      total: .init(needs: left(brief.total.needs, needs.count, brief.needs.count),
                                   done: left(brief.total.done, done.count, brief.done.count),
                                   stuck: left(brief.total.stuck, stuck.count, brief.stuck.count)))
    }

    /// The triage's rows, most urgent first: what needs you, then what looks done (Concluir, Manter aberta; web
    /// brief.ts triageRows, decocms/chat#1379), then what is stuck.
    static func triageRows(_ brief: InboxBrief, gone: Set<String>) -> [BriefRow] {
        let g = groups(brief, gone: gone)
        return g.needs.map(BriefRow.init) + g.done.map(BriefRow.init) + g.stuck.map(BriefRow.init)
    }

    /// A "Parecem concluídas" row and, when it was just handled here, what was done (its receipt in its place).
    struct DoneItem: Equatable {
        let row: InboxBrief.Done
        let did: BriefReceipt.Did?
    }

    /// The "Parecem concluídas" list (web SmartBrief doneList): the rows still there and, in the place of the one just
    /// concluded or kept open from its row (`inline`, waiting for its "Desfazer"), its receipt.
    static func doneList(_ brief: InboxBrief, gone: Set<String>, inline: (key: String, did: BriefReceipt.Did)?) -> [DoneItem] {
        brief.done.compactMap { d in
            if !gone.contains(d.key) { return DoneItem(row: d, did: nil) }
            if let inline, inline.key == d.key { return DoneItem(row: d, did: inline.did) }
            return nil
        }
    }

    /// About half a minute a row.
    static func triageMinutes(_ n: Int) -> Int { max(1, Int((Double(n) / 2).rounded())) }

    /// The row of a key, in the brief.
    static func row(_ brief: InboxBrief, key: String) -> BriefRow? {
        if let n = brief.needs.first(where: { $0.key == key }) { return BriefRow(n) }
        if let s = brief.stuck.first(where: { $0.key == key }) { return BriefRow(s) }
        return brief.done.first(where: { $0.key == key }).map(BriefRow.init)
    }

    struct Counts: Equatable { let done: Int; let snoozed: Int; let replied: Int }

    /// The end's counts: done, snoozed, replied (a reminder is a reply; kept open counts in none).
    static func counts(_ receipts: [BriefReceipt]) -> Counts {
        func sum(_ dids: [BriefReceipt.Did]) -> Int { receipts.filter { dids.contains($0.did) }.reduce(0) { $0 + ($1.n ?? 1) } }
        return Counts(done: sum([.done]), snoozed: sum([.snoozed]), replied: sum([.replied, .reminded]))
    }

    /// "Adiar" goes to tomorrow, 9h on this phone.
    static func tomorrowAt9(_ now: Date = Date(), calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// The mention that "Lembrar" writes: the person's @handle (or the first part of their e-mail).
    static func remindTag(_ who: InboxBrief.Person) -> String {
        let handle = who.handle.flatMap { $0.isEmpty ? nil : $0 } ?? who.email.split(separator: "@").first.map(String.init) ?? who.email
        return "@\(handle)"
    }

    static func remindText(_ who: InboxBrief.Person) -> String {
        String(localized: "\(remindTag(who)) consegue dar uma olhada aqui?")
    }

    /// The greeting by the message's hour.
    static func hello(_ date: Date, calendar: Calendar = .current) -> String {
        let h = calendar.component(.hour, from: date)
        return h < 12 ? String(localized: "Bom dia") : h < 18 ? String(localized: "Boa tarde") : String(localized: "Boa noite")
    }

    /// The counts after the greeting: [("3 precisam de você", strong), …].
    static func parts(_ total: InboxBrief.Total) -> [(text: String, strong: Bool)] {
        var out: [(String, Bool)] = []
        if total.needs > 0 {
            out.append((total.needs == 1 ? String(localized: "1 precisa de você") : String(localized: "\(total.needs) precisam de você"), true))
        }
        if total.done > 0 {
            out.append((total.done == 1 ? String(localized: "1 parece concluída") : String(localized: "\(total.done) parecem concluídas"), false))
        }
        if total.stuck > 0 {
            out.append((total.stuck == 1 ? String(localized: "1 está parada") : String(localized: "\(total.stuck) estão paradas"), false))
        }
        return out
    }

    /// "1 concluída, 1 adiada · próximo resumo amanhã": the end of the triage, with what is left.
    static func endLine(_ counts: Counts, left: Int) -> String {
        var parts: [String] = []
        if counts.done == 1 { parts.append(String(localized: "1 concluída")) }
        else if counts.done > 1 { parts.append(String(localized: "\(counts.done) concluídas")) }
        if counts.snoozed == 1 { parts.append(String(localized: "1 adiada")) }
        else if counts.snoozed > 1 { parts.append(String(localized: "\(counts.snoozed) adiadas")) }
        if counts.replied == 1 { parts.append(String(localized: "1 respondida")) }
        else if counts.replied > 1 { parts.append(String(localized: "\(counts.replied) respondidas")) }
        if left == 1 { parts.append(String(localized: "1 para depois")) }
        else if left > 1 { parts.append(String(localized: "\(left) para depois")) }
        return [parts.joined(separator: ", "), String(localized: "próximo resumo amanhã")].filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    static func verb(_ verb: InboxBrief.Verb) -> String {
        switch verb {
        case .decide: String(localized: "decidir")
        case .approve: String(localized: "aprovar")
        case .review: String(localized: "revisar")
        case .reply: String(localized: "responder")
        }
    }

    /// "6 min", "3 h", "2 d": how long it waits.
    static func age(_ since: Double, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince1970 - since / 1000)
        if seconds < 3600 { return String(localized: "\(max(1, Int(seconds / 60))) min") }
        if seconds < 86400 { return String(localized: "\(Int(seconds / 3600)) h") }
        return String(localized: "\(Int(seconds / 86400)) d")
    }

    /// Decidir for more than a day is red.
    static func late(_ need: InboxBrief.Need, now: Date = Date()) -> Bool {
        need.verb == .decide && now.timeIntervalSince1970 * 1000 - need.since > 86_400_000
    }
}

// MARK: What the summary does outside its room

/// What SmartBriefView does in your other rooms, through the Inbox's routes (web room-scope controller briefPort). No
/// new route: the thread's done, the waits' resolve-many, the summary's snooze, and a plain message.
@MainActor protocol InboxBriefPort {
    /// "Concluir": each thread is done (POST /api/books/:id/threads/:epic/done; a 404 is done already) and its waits
    /// are cleared (POST /api/waits/resolve-many). False: a part failed.
    func done(_ rows: [BriefRow]) async -> Bool
    /// "Adiar": hidden from the summary until then (POST /api/smart-inbox/snooze).
    func snooze(_ row: BriefRow, until: Date) async -> Bool
    /// "Lembrar": your short line in the thread, after your confirm (the room's `msg` command).
    func remind(_ row: BriefRow, text: String) async -> Bool
    /// "Não fechar" / "Manter aberta": not offered as done again until the thread has a newer line
    /// (POST /api/smart-inbox/keep).
    func keep(_ row: BriefRow) async -> Bool
}

struct LiveBriefPort: InboxBriefPort {
    let api: ChatAPI

    func done(_ rows: [BriefRow]) async -> Bool {
        var ok = true
        for row in rows where row.thread != "main" {
            do { try await api.threadDone(row.book, row.thread) } catch let error as APIError where error.status == 404 {
                // Done already, elsewhere or by someone else.
            } catch { ok = false }
        }
        let refs = rows.flatMap { row in row.refs.map { (book: row.book, ref: $0, thread: row.thread) } }
        if !refs.isEmpty {
            do { try await api.resolveWaits(refs) } catch { ok = false }
        }
        return ok
    }

    func snooze(_ row: BriefRow, until: Date) async -> Bool {
        (try? await api.smartSnooze(row.book, thread: row.thread, until: until)) != nil
    }

    func keep(_ row: BriefRow) async -> Bool {
        (try? await api.smartKeep(row.book, thread: row.thread)) != nil
    }

    func remind(_ row: BriefRow, text: String) async -> Bool {
        do {
            try await RoomSocket.once(origin: api.origin, roomID: row.book, token: api.token, "msg",
                                      ["thread": row.thread, "text": text, "client_id": UUID().uuidString])
            return true
        } catch { return false }
    }
}

/// The UI tests' port: every action lands.
struct SampleBriefPort: InboxBriefPort {
    func done(_ rows: [BriefRow]) async -> Bool { true }
    func snooze(_ row: BriefRow, until: Date) async -> Bool { true }
    func remind(_ row: BriefRow, text: String) async -> Bool { true }
    func keep(_ row: BriefRow) async -> Bool { true }
}

// MARK: One summary's state

/// The state of one summary (its message), kept for the app's session per room and message, so a reply in a thread
/// and back finds the triage where it was (web briefLocal). What removes rows waits 5 s with "Desfazer" before it goes
/// to the server; a newer action sends the waiting one at once.
@MainActor @Observable final class BriefSession {
    struct Triage: Equatable { var keys: [String]; var at: Int }
    struct Pending {
        let label: String
        let keys: [String]
        let receipts: [BriefReceipt]
        /// From its own row in "Parecem concluídas": its receipt and "Desfazer" show in the row's place.
        var inline = false
        let run: () async -> Bool
        let id = UUID()
    }

    private(set) var brief: InboxBrief
    private(set) var gone: [String] = []
    private(set) var receipts: [BriefReceipt] = []
    private(set) var triage: Triage?
    private(set) var pending: Pending?
    var error: String?
    var sending = false
    /// The stuck row whose "Lembrar" asks first.
    var asking: String?
    var allNeeds = false

    let port: InboxBriefPort
    let undoSeconds: Double
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(brief: InboxBrief, port: InboxBriefPort, undoSeconds: Double = 5) {
        self.brief = brief
        self.port = port
        self.undoSeconds = undoSeconds
    }

    private static var sessions: [String: BriefSession] = [:]

    /// The session of a summary on screen: the same one while the app runs. A summary edited in place (the same day,
    /// with new data) keeps what you did.
    static func of(room: String, message: Int, brief: InboxBrief, port: @autoclosure () -> InboxBriefPort) -> BriefSession {
        let key = "\(room):\(message)"
        if let session = sessions[key] {
            if session.brief != brief { session.brief = brief }
            return session
        }
        let session = BriefSession(brief: brief, port: port())
        sessions[key] = session
        return session
    }

    var groups: BriefRules.Groups { BriefRules.groups(brief, gone: Set(gone)) }
    var queue: [BriefRow] { BriefRules.triageRows(brief, gone: Set(gone)) }

    /// "Parecem concluídas": its rows, and the receipt of the one just handled in it.
    var doneList: [BriefRules.DoneItem] {
        let inline = pending.flatMap { p -> (key: String, did: BriefReceipt.Did)? in
            guard p.inline, p.keys.count == 1 else { return nil }
            return (p.keys[0], p.receipts.first?.did ?? .done)
        }
        return BriefRules.doneList(brief, gone: Set(gone), inline: inline)
    }

    /// The triage's row on screen, and where it is in the keys.
    var current: (row: BriefRow, index: Int)? {
        guard let triage else { return nil }
        var i = triage.at
        while i < triage.keys.count {
            let key = triage.keys[i]
            if !gone.contains(key), let row = BriefRules.row(brief, key: key) { return (row, i) }
            i += 1
        }
        return nil
    }

    /// "3 de 8".
    var progress: (at: Int, of: Int) {
        guard let triage, let current else { return (0, 0) }
        return (current.index + 1, triage.keys.count)
    }

    var ended: Bool { triage != nil && current == nil }
    var counts: BriefRules.Counts { BriefRules.counts(receipts) }

    // MARK: Actions that remove rows

    private func later(_ label: String, keys: [String], receipts new: [BriefReceipt], inline: Bool = false,
                       run: @escaping () async -> Bool) {
        flush()
        error = nil
        gone += keys
        receipts += new
        let pending = Pending(label: label, keys: keys, receipts: new, inline: inline, run: run)
        self.pending = pending
        let delay = undoSeconds
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.pending?.id == pending.id else { return }
            await self.send(pending)
        }
    }

    /// The waiting action goes to the server; if it fails, its rows come back.
    private func send(_ p: Pending) async {
        // Not the timer's cancel: this may run on the timer's own task, and a cancelled task cancels its request.
        if pending?.id == p.id { pending = nil }
        if !(await p.run()) {
            putBack(p)
            error = String(localized: "Não deu certo. Tente de novo.")
        }
    }

    private func putBack(_ p: Pending) {
        gone.removeAll { p.keys.contains($0) }
        receipts.removeAll { r in p.receipts.contains(r) }
    }

    func undo() {
        guard let p = pending else { return }
        timer?.cancel()
        pending = nil
        putBack(p)
        // In the triage, the row comes back as the current one.
        if var triage, p.keys.count == 1, let at = triage.keys.firstIndex(of: p.keys[0]) {
            triage.at = at
            self.triage = triage
        }
    }

    /// A newer action, or leaving, sends the waiting one now.
    func flush() {
        guard let p = pending else { return }
        timer?.cancel()
        pending = nil
        Task { await send(p) }
    }

    func concludeAll() {
        let rows = groups.done.map(BriefRow.init)
        guard !rows.isEmpty else { return }
        let label = String(localized: "\(rows.count) concluídas")
        later(label, keys: rows.map(\.key),
              receipts: [BriefReceipt(key: "batch:\(rows.count):\(Date().timeIntervalSince1970)", title: label, did: .done, n: rows.count)]) {
            [port] in await port.done(rows)
        }
    }

    /// `inline`: from its row in "Parecem concluídas" (✓), its receipt in the row's place.
    func conclude(_ row: BriefRow, inline: Bool = false) {
        later(String(localized: "Concluída"), keys: [row.key], receipts: [BriefReceipt(key: row.key, title: row.title, did: .done)],
              inline: inline) { [port] in await port.done([row]) }
    }

    /// "Não fechar" (x on its row, `inline`) or "Manter aberta" (the triage): 5 s of "Desfazer", then the server.
    func keep(_ row: BriefRow, inline: Bool = false) {
        later(String(localized: "Mantida aberta"), keys: [row.key], receipts: [BriefReceipt(key: row.key, title: row.title, did: .kept)],
              inline: inline) { [port] in await port.keep(row) }
    }

    func snooze(_ row: BriefRow, now: Date = Date()) {
        let until = BriefRules.tomorrowAt9(now)
        later(String(localized: "Adiada até amanhã"), keys: [row.key],
              receipts: [BriefReceipt(key: row.key, title: row.title, did: .snoozed)]) {
            [port] in await port.snooze(row, until: until)
        }
    }

    func remind(_ row: BriefRow) async {
        guard row.group == .stuck, let who = row.waitsOn, !sending else { return }
        sending = true
        error = nil
        let ok = await port.remind(row, text: BriefRules.remindText(who))
        sending = false
        asking = nil
        guard ok else { error = String(localized: "Não deu certo. Tente de novo."); return }
        gone.append(row.key)
        receipts.append(BriefReceipt(key: row.key, title: row.title, did: .reminded, who: who.name))
        if let at = triage?.keys.firstIndex(of: row.key) { next(at) }
    }

    // MARK: The triage

    func startTriage() {
        guard !queue.isEmpty else { return }
        flush()
        triage = Triage(keys: queue.map(\.key), at: 0)
    }

    func stopTriage() { triage = nil }

    /// On to the row after `index` (the current one before the action moved it).
    func next(_ index: Int? = nil) {
        guard var triage, let index = index ?? current?.index else { return }
        triage.at = index + 1
        self.triage = triage
    }

    enum Key { case conclude, snooze, reply, keep, open, next }

    /// A "parece concluída" takes no Adiar nor Responder; the other rows no Manter aberta nor Abrir (web SmartBrief act).
    static func allows(_ row: BriefRow, _ key: Key) -> Bool {
        row.group == .done ? key != .snooze && key != .reply : key != .keep && key != .open
    }

    /// One of the triage's buttons. `open`: Responder and Abrir open the thread; Abrir stays on the row.
    func act(_ key: Key, open: (BriefRow) -> Void = { _ in }) {
        guard let current, Self.allows(current.row, key) else { return }
        let row = current.row, index = current.index
        switch key {
        case .conclude: conclude(row)
        case .snooze: snooze(row)
        case .keep: keep(row)
        case .open:
            open(row)
            return
        case .reply:
            gone.append(row.key)
            receipts.append(BriefReceipt(key: row.key, title: row.title, did: .replied))
            next(index)
            open(row)
            return
        case .next: break
        }
        next(index)
    }

    /// The end's line: what was done, what is left, and when the next summary comes.
    var endLine: String { BriefRules.endLine(counts, left: queue.count) }
}

// MARK: Samples

extension InboxBrief {
    /// The UI tests' summary (DECO_SAMPLE_DATA): the web's screens (decocms/chat#1355 --inbox-brief), in the sample
    /// rooms: four that need you, two that look done, one stuck on Bia. DECO_SAMPLE_BRIEF_MANY: eight that need you.
    static func sampleMessage(id: Int = 1, now: Date = Date()) -> Message {
        let ms = Int(now.timeIntervalSince1970 * 1000)
        let many = ProcessInfo.processInfo.environment["DECO_SAMPLE_BRIEF_MANY"] != nil
        func ago(_ minutes: Int) -> Int { ms - minutes * 60_000 }
        var needs = [
            #"{"key":"5eb8262ac56f/a5671a52","book":"5eb8262ac56f","room":"deco.chat iOS (Swift)","thread":"a5671a52","title":"Plano do Q1","since":\#(ago(6)),"verb":"decide","who":"claude-2","line":"Fecho o escopo do Q1 com os três épicos?","refs":["a5"],"msg":5}"#,
            #"{"key":"e557920a4fe6/e5e5e5e5","book":"e557920a4fe6","room":"deco.chat desktop (Rust)","thread":"e5e5e5e5","title":"Frete grátis","since":\#(ago(3)),"verb":"approve","who":"claude","line":"Seu Claude pede permissão para rodar o deploy","refs":["a12"]}"#,
            #"{"key":"5eb8262ac56f/c2c2c2c2","book":"5eb8262ac56f","room":"deco.chat iOS (Swift)","thread":"c2c2c2c2","title":"Loja","since":\#(ago(180)),"verb":"review","who":"Bia","line":"Revisar o texto da busca vazia","refs":["t9"]}"#,
            #"{"key":"f94aedb83899/d4d4d4d4","book":"f94aedb83899","room":"chat-ux","thread":"d4d4d4d4","title":"Preço do plano anual","since":\#(ago(12)),"verb":"reply","who":"Bia","line":"Fica R$ 990 ou arredondo?","refs":["m41"]}"#,
        ]
        if many {
            needs += (1 ... 4).map { i in
                #"{"key":"f94aedb83899/many\#(i)","book":"f94aedb83899","room":"chat-ux","thread":"many\#(i)","title":"Pedido \#(i)","since":\#(ago(60 * i)),"verb":"reply","refs":["m\#(100 + i)"]}"#
            }
        }
        let done = [
            #"{"key":"5eb8262ac56f/8fc27f3c","book":"5eb8262ac56f","room":"deco.chat iOS (Swift)","thread":"8fc27f3c","title":"Ícone do app","since":\#(ago(300)),"proof":"delivered"}"#,
            #"{"key":"e557920a4fe6/b7b7b7b7","book":"e557920a4fe6","room":"deco.chat desktop (Rust)","thread":"b7b7b7b7","title":"Paridade do layout","since":\#(ago(1200)),"proof":"said","quote":"Os dois lados batem, pronto pra fechar"}"#,
        ]
        let stuck = #"{"key":"f94aedb83899/f6f6f6f6","book":"f94aedb83899","room":"chat-ux","thread":"f6f6f6f6","title":"Webhook do PR feed","since":\#(ago(3 * 1440)),"who":{"email":"bia@deco.cx","name":"Bia","handle":"bia"},"line":"Bia, é por sala. Consegue trocar a URL?"}"#
        let brief = #"{"v":1,"day":"2026-12-17","at":\#(ago(1)),"name":"Gui","needs":[\#(needs.joined(separator: ","))],"done":[\#(done.joined(separator: ","))],"stuck":[\#(stuck)],"total":{"needs":\#(needs.count),"done":2,"stuck":1}}"#
        var message = Message(id: id, author: OfficialChat.author, ts: Double(ago(1)),
                              text: "Bom dia, Gui. **\(needs.count) precisam de você**, 2 parecem concluídas e 1 está parada.")
        message.card = #"{"root":"card","elements":{"card":{"type":"Card","props":{"title":"Resumo do dia"},"children":[]}},"state":{"\#(stateKey)":\#(brief)}}"#
        return message
    }
}
