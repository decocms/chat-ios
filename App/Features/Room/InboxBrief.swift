import Foundation
import Observation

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

    /// "Dispensar até precisar de você" (decocms/chat#1673, deco.chat thread 732daf8a): a thread is dismissed for you
    /// only, with no line in the room (room command `thread.dismiss`, `private: true`); it comes back by itself when
    /// someone needs you there. A room's main has no dismissal: its waits are cleared (POST /api/waits/resolve-many),
    /// and its next ask brings it back. `via`: row | triage | sweep. False: a part failed.
    func dismiss(_ rows: [(book: String, thread: String, refs: [String])], via: String) async -> Bool {
        if HomeModel.usesSampleData { return true }
        let api = api
        let threads = rows.filter { $0.thread != "main" }
        let sent = await withTaskGroup(of: Bool.self) { group in
            for row in threads {
                group.addTask { @MainActor in
                    let clientID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                    do {
                        try await RoomSocket.once(origin: api.origin, roomID: row.book, token: api.token, "thread.dismiss",
                                                  ["id": row.thread, "private": true, "via": via, "client_id": clientID])
                        return true
                    } catch { return false }
                }
            }
            var all = true
            for await ok in group where !ok { all = false }
            return all
        }
        let refs = rows.filter { $0.thread == "main" }.flatMap { row in row.refs.map { (book: row.book, ref: $0, thread: String?.none) } }
        var cleared = true
        if !refs.isEmpty {
            do { try await api.resolveWaits(refs) } catch { cleared = false }
        }
        return sent && cleared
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

    /// "Lembrar": your short line in the thread, after your confirm.
    func remind(_ row: InboxBrief.Row, text: String) async -> Bool {
        if HomeModel.usesSampleData { return true }
        return (try? await api.post(row.book, text: text, thread: row.thread)) != nil
    }
}

/// One summary's local state (web `SmartBrief.svelte` + `brief.ts`, v5): what left it here, the receipts, the triage
/// and its end. Every action goes to the server at once, with no "Desfazer" (mock v5, Pamela m7690): a row leaves now
/// and comes back with its error if the server refuses. Kept per message for the app's life ([InboxBriefs]), so
/// opening a thread from the triage and coming back finds it where it was.
@MainActor
@Observable
final class InboxBriefModel {
    struct Triage: Equatable {
        let keys: [String]
        var at: Int
    }

    /// The last triage: its keys (for "X de Y"), when it started and how long it took (minutes, at its exit).
    struct Last: Equatable {
        let keys: [String]
        let started: Date
        var took: Int? = nil
    }

    enum Act { case conclude, snooze, reply, dismiss, keep, next }

    private(set) var brief: InboxBrief
    private(set) var gone: [String] = []
    private(set) var receipts: [Brief.Receipt] = []
    private(set) var triage: Triage?
    /// After a triage: the summary shows its end in place ("Tudo em dia", or "X de Y · faltam N") until "voltar ao
    /// resumo".
    private(set) var end = false
    private(set) var last: Last?
    /// "Tudo em dia" was on screen once: from then on it is one line (mock v5, note 6).
    private(set) var endSeen = false
    /// The triage's item whose action is on its way: no stamp yet, and its buttons wait for the answer.
    private(set) var saving: String?
    /// What the server refused in the triage, on its item ("Não deu para salvar.").
    private(set) var triageError: String?
    /// "Dispensar N paradas…" is open, and the rows still checked in it.
    private(set) var sweeping = false
    var picked: Set<String> = []
    /// The stuck row whose "Lembrar" is asking for a confirm.
    var asking: String?
    private(set) var sending = false
    private(set) var failed = false
    /// What did not go, when `failed`: "Não deu para <ação>." (the warnings standard: every failure names its action).
    private(set) var failure = ""
    @ObservationIgnored private let port: BriefPort
    @ObservationIgnored private var endShown = false

    init(brief: InboxBrief, port: BriefPort) {
        self.brief = brief
        self.port = port
    }

    var groups: Brief.Groups { Brief.groups(brief, gone: gone) }
    var queue: [InboxBrief.Row] { Brief.triageRows(brief, gone: gone) }
    var sweep: [InboxBrief.Sweep] { Brief.sweep(brief, gone: gone) }
    var counts: Brief.Counts { Brief.counts(receipts) }

    /// The last triage: how many there were, how many were settled, and the rows still here.
    var rest: (total: Int, done: Int, rows: [InboxBrief.Row]) {
        let keys = last?.keys ?? []
        let rows = keys.compactMap { gone.contains($0) ? nil : Brief.row(brief, key: $0) }
        return (keys.count, keys.count - rows.count, rows)
    }

    /// The triage's row on screen and its index, or nil (not triaging, or at its end).
    var current: (row: InboxBrief.Row, index: Int)? {
        guard let triage else { return nil }
        for i in triage.at ..< max(triage.at, triage.keys.count) {
            let key = triage.keys[i]
            if gone.contains(key) { continue }
            if let row = Brief.row(brief, key: key) { return (row, i) }
        }
        return nil
    }

    /// Each item of the triage: settled here (its dot filled) or not.
    var triageDone: [Bool] {
        guard let triage else { return [] }
        return triage.keys.map { gone.contains($0) }
    }

    /// The server edited the message (a later open the same day): keep what was done here.
    func update(_ brief: InboxBrief) { if self.brief != brief { self.brief = brief } }

    // MARK: actions on the rows: at once to the server, no undo. The row leaves now; a refusal brings it back

    private func act(_ keys: [String], _ receipts: [Brief.Receipt], failure: String, _ run: @escaping () async -> Bool) {
        failed = false
        gone += keys
        self.receipts += receipts
        Task {
            if await run() { return }
            let out = Set(keys), left = Set(receipts.map(\.key))
            gone.removeAll { out.contains($0) }
            self.receipts.removeAll { left.contains($0.key) }
            self.failure = failure
            failed = true
        }
    }

    private static func refs(_ row: InboxBrief.Row) -> [String] { row.group == .needs ? row.refs : [] }

    func conclude(_ row: InboxBrief.Row) {
        let port = port
        act([row.key], [.init(key: row.key, title: row.title, did: .done)], failure: String(localized: "Não deu para concluir.")) {
            await port.done([row])
        }
    }

    func snooze(_ row: InboxBrief.Row) {
        let port = port, until = Brief.tomorrowAt9()
        act([row.key], [.init(key: row.key, title: row.title, did: .snoozed)], failure: String(localized: "Não deu para adiar.")) {
            await port.snooze(row, until: until)
        }
    }

    /// "Dispensar até precisar de você": only for you, it comes back by itself; on a room's main, its waits clear.
    func dismiss(_ row: InboxBrief.Row) {
        let port = port, refs = Self.refs(row)
        act([row.key], [.init(key: row.key, title: row.title, did: .dismissed)], failure: String(localized: "Não deu para dispensar.")) {
            await port.dismiss([(book: row.book, thread: row.thread, refs: refs)], via: "row")
        }
    }

    /// "Não fechar": this thread is not offered as done again until a newer line.
    func keep(_ row: InboxBrief.Row) {
        let port = port
        act([row.key], [.init(key: row.key, title: row.title, did: .kept)], failure: String(localized: "Não deu para manter aberta.")) {
            await port.keep(row)
        }
    }

    func concludeAll() {
        let rows = groups.done
        guard !rows.isEmpty else { return }
        let port = port
        act(rows.map(\.key), [.init(key: "batch:\(rows.count):\(Date().timeIntervalSince1970)", title: "", did: .done, n: rows.count)],
            failure: String(localized: "Não deu para concluir.")) {
            await port.done(rows)
        }
    }

    // MARK: "Dispensar N paradas…": a list to review, every row checked; uncheck what stays

    func openSweep() {
        picked = Set(sweep.map(\.key))
        sweeping = true
        failed = false
    }

    func cancelSweep() { sweeping = false }

    func confirmSweep() {
        let rows = sweep.filter { picked.contains($0.key) }
        sweeping = false
        guard !rows.isEmpty else { return }
        let port = port
        act(rows.map(\.key), [.init(key: "sweep:\(rows.count):\(Date().timeIntervalSince1970)", title: "", did: .dismissed, n: rows.count)],
            failure: String(localized: "Não deu para dispensar.")) {
            await port.dismiss(rows.map { (book: $0.book, thread: $0.thread, refs: $0.refs) }, via: "sweep")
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
        if var t = triage, let at = t.keys.firstIndex(of: row.key) {
            t.at = at + 1
            triage = t
        }
    }

    // MARK: the triage: one row at a time, in this message

    /// "Triar agora", or "Continuar (N)" after a stop (`resume`: it keeps its first start).
    func startTriage(resume: Bool = false) {
        let queue = queue
        guard !queue.isEmpty else { return }
        failed = false
        triageError = nil
        saving = nil
        sweeping = false
        end = false
        let keys = queue.map(\.key)
        if resume, var l = last { l.took = nil; last = l } else { last = Last(keys: keys, started: Date()) }
        triage = Triage(keys: keys, at: 0)
        asking = nil
    }

    /// Back to the summary, which shows the end in place. Everything already went to the server: nothing to undo.
    func stopTriage() {
        guard let t = triage else { return }
        triage = nil
        triageError = nil
        if var l = last {
            l.took = max(1, Int((Date().timeIntervalSince(l.started) / 60).rounded()))
            last = l
        }
        if receipts.contains(where: { t.keys.contains($0.key) }) { end = true }
    }

    /// "Voltar ao resumo".
    func backToSummary() {
        end = false
        endSeen = true
    }

    /// "Tudo em dia" was drawn; once it leaves the screen it is one line from then on (web SmartBrief endShown).
    func endCardShown() { endShown = true }
    func endCardGone() { if endShown { endSeen = true } }

    /// Every button of the triage takes every row, but M ("Manter") is for what looks done only (web TriageFocus act).
    static func allows(_ row: InboxBrief.Row, _ act: Act) -> Bool { act != .keep || row.group == .done }

    /// A triage button (web TriageFocus E / S / R / D / M and J). E, S, D and M go to the server at once: the item moves
    /// on once the server took it; a refusal keeps it on screen with "Não deu para salvar.". Responder returns the row
    /// whose thread to open.
    func act(_ act: Act) -> InboxBrief.Row? {
        guard let (row, index) = current, saving == nil, Self.allows(row, act) else { return nil }
        triageError = nil
        let port = port
        switch act {
        case .reply:
            gone.append(row.key)
            receipts.append(.init(key: row.key, title: row.title, did: .replied))
            advance(from: index)
            return row
        case .next:
            advance(from: index)
            return nil
        case .conclude, .snooze, .dismiss, .keep:
            let did: Brief.Did = act == .conclude ? .done : act == .snooze ? .snoozed : act == .dismiss ? .dismissed : .kept
            let until = Brief.tomorrowAt9(), refs = Self.refs(row)
            saving = row.key
            Task {
                var ok = false
                switch act {
                case .conclude: ok = await port.done([row])
                case .snooze: ok = await port.snooze(row, until: until)
                case .dismiss: ok = await port.dismiss([(book: row.book, thread: row.thread, refs: refs)], via: "triage")
                default: ok = await port.keep(row)
                }
                saving = nil
                guard ok else {
                    if triage != nil { triageError = String(localized: "Não deu para salvar.") } else {
                        failure = String(localized: "Não deu para salvar.")
                        failed = true
                    }
                    return
                }
                gone.append(row.key)
                receipts.append(.init(key: row.key, title: row.title, did: did))
                // An answer after you left: the summary shows the end. Still here: on to the next one.
                if let t = triage { if t.at == index { advance(from: index) } } else { end = true }
            }
            return nil
        }
    }

    /// On to the next item still open; none left, the triage ends by itself.
    private func advance(from index: Int) {
        guard var t = triage else { return }
        t.at = index + 1
        triage = t
        if current == nil { stopTriage() }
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
