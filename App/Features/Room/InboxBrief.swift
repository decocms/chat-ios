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
    /// and its next ask brings it back. `via`: row | triage | sweep. The commands go one at a time over the content API
    /// (`room.command`, as the web), not a room socket each. Returns the keys that did not go.
    func dismiss(_ rows: [(key: String, book: String, thread: String, refs: [String])], via: String) async -> Set<String> {
        if HomeModel.usesSampleData { return [] }
        var failed = Set<String>()
        for row in rows where row.thread != "main" {
            let clientID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            let command: [String: Any] = ["t": "thread.dismiss", "id": row.thread, "private": true, "via": via, "client_id": clientID]
            do { try await api.roomCommand(row.book, command) } catch { failed.insert(row.key) }
        }
        let mains = rows.filter { $0.thread == "main" }
        let refs = mains.flatMap { row in row.refs.map { (book: row.book, ref: $0, thread: String?.none) } }
        if !refs.isEmpty {
            do { try await api.resolveWaits(refs) } catch { failed.formUnion(mains.map(\.key)) }
        }
        return failed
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

    /// "Responder" in the triage (decocms/chat#1677; Pamela, thread 2ab5c1c0, m7815 and m7825): the room's own composer
    /// pipeline bound to the item's room and thread (a RoomModel, as RoomView's: its draft, its @ list, its optimistic
    /// send and outbox). The reply shows under the item at once, dimmed with "enviando…", while the item's other
    /// actions wait; the room's copy (the same client id) takes its place, the item gets "respondida", and after
    /// `replyBeat` the triage goes on. A refusal stays as "Não enviada" with Tentar de novo and Apagar, and no stamp.
    struct Reply {
        let key: String
        let room: RoomModel
        /// The send under way or refused (its outbox client id); nil while typing.
        var clientID: String?
        /// The room took it: the item shows "respondida" until the triage goes on.
        var landed = false
    }

    private(set) var reply: Reply?
    @ObservationIgnored private var replyWatch: Task<Void, Never>?
    /// How long the item stays after its reply landed, before the triage goes on (web REPLY_BEAT_MS).
    static let replyBeat: Double = 0.9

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

    /// The server edited the message (a later open the same day): keep what was done here, except a row that came
    /// back since (Brief.returned): it shows again, and its earlier receipt goes.
    func update(_ brief: InboxBrief) {
        guard self.brief != brief else { return }
        let back = Set(Brief.returned(old: self.brief, new: brief, gone: gone))
        if !back.isEmpty {
            gone.removeAll { back.contains($0) }
            receipts.removeAll { back.contains($0.key) }
        }
        self.brief = brief
    }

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
            await port.dismiss([(key: row.key, book: row.book, thread: row.thread, refs: refs)], via: "row").isEmpty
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
        let port = port, keys = rows.map(\.key)
        let receipt = Brief.Receipt(key: "sweep:\(rows.count):\(Date().timeIntervalSince1970)", title: "", did: .dismissed, n: rows.count)
        failed = false
        gone += keys
        receipts.append(receipt)
        Task {
            let missed = await port.dismiss(rows.map { (key: $0.key, book: $0.book, thread: $0.thread, refs: $0.refs) }, via: "sweep")
            guard !missed.isEmpty else { return }
            // Only the rows that did not go come back; the receipt counts the rest.
            gone.removeAll { missed.contains($0) }
            receipts.removeAll { $0.key == receipt.key }
            let went = rows.count - missed.count
            if went > 0 { receipts.append(.init(key: receipt.key, title: "", did: .dismissed, n: went)) }
            failure = String(localized: "Não deu para dispensar.")
            failed = true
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
        closeReply()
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
            openReply(row)
            return nil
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
                case .dismiss: ok = await port.dismiss([(key: row.key, book: row.book, thread: row.thread, refs: refs)], via: "triage").isEmpty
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

    // MARK: "Responder": the room's composer, bound to the item's room and thread

    /// Opens the reply field under the current item, with the room's draft for that thread (kept as the room keeps it).
    func openReply(_ row: InboxBrief.Row) {
        if reply?.key == row.key { return }
        closeReply()
        let room = RoomModel(book: Book(id: row.book, title: row.room, updatedAt: 0), thread: row.thread)
        room.start(origin: port.api.origin, token: port.api.token)
        reply = Reply(key: row.key, room: room)
    }

    /// The field goes (another item, Parar, the end): its room's socket closes; an unsent draft stays in the room.
    func closeReply() {
        replyWatch?.cancel()
        replyWatch = nil
        // A reply that landed counts, even when you leave during its beat.
        if let r = reply, r.landed, !gone.contains(r.key) {
            gone.append(r.key)
            receipts.append(.init(key: r.key, title: Brief.row(brief, key: r.key)?.title ?? "", did: .replied))
        }
        reply?.room.stop()
        reply = nil
    }

    /// Sends the field through the room's own send (chat.optimistic-send), then watches its outbox row.
    func sendReply() async {
        // A refused one on screen goes again only by Tentar de novo, or leaves by Apagar.
        guard var r = reply, r.clientID == nil, saving == nil, let index = current?.index else { return }
        let before = Set(r.room.outbox.map(\.clientID))
        await r.room.send()
        guard let item = r.room.outbox.first(where: { !before.contains($0.clientID) }) else { return }
        r.clientID = item.clientID
        reply = r
        saving = r.key
        triageError = nil
        watchReply(index: index)
    }

    /// The reply's outbox row, while it is sending or was refused.
    var replyOutgoing: Outbox.Item? {
        guard let r = reply, let id = r.clientID else { return nil }
        return r.room.outbox.first { $0.clientID == id }
    }

    /// The room's copy of the reply, once it is here.
    var replyLanded: Message? {
        guard let r = reply, let id = r.clientID else { return nil }
        return r.room.messages(in: r.room.thread).last { $0.clientID == id }
    }

    var failedReply: Outbox.Item? { replyOutgoing.flatMap { $0.failed ? $0 : nil } }

    /// "Tentar de novo" on a refused reply: the same client id, so the room keeps one if the first landed.
    func retryReply() async {
        guard let r = reply, let item = failedReply, let index = current?.index else { return }
        saving = r.key
        await r.room.retry(item.clientID)
        watchReply(index: index)
    }

    /// "Apagar" on a refused reply: it leaves the outbox, and the item's actions are free again.
    func discardReply() {
        guard var r = reply, let item = failedReply else { return }
        replyWatch?.cancel()
        r.room.discard(item.clientID)
        r.clientID = nil
        reply = r
        saving = nil
    }

    /// Until the room answers: its copy (or a confirmed send that left the outbox) lands it; a refusal frees the item.
    private func watchReply(index: Int) {
        replyWatch?.cancel()
        replyWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let r = self.reply, r.clientID != nil else { return }
                if self.replyLanded != nil || self.replyOutgoing == nil {
                    await self.landReply(index: index)
                    return
                }
                if self.failedReply != nil {
                    self.saving = nil
                    return
                }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }
    }

    private func landReply(index: Int) async {
        guard var r = reply else { return }
        r.landed = true
        reply = r
        saving = nil
        try? await Task.sleep(nanoseconds: UInt64(Self.replyBeat * 1_000_000_000))
        guard !Task.isCancelled, reply?.key == r.key else { return }
        if let t = triage, t.at == index { advance(from: index) } else { closeReply() }
    }

    /// On to the next item still open; none left, the triage ends by itself.
    private func advance(from index: Int) {
        guard var t = triage else { return }
        closeReply()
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
