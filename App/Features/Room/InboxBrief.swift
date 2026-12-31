import Foundation
import Observation

/// What the summary does outside its room, through the routes the web uses (web room-scope `briefPort`).
struct BriefPort {
    let api: ChatAPI

    /// "Concluir": each thread is marked done (its own route; a thread done already elsewhere counts) and its waits
    /// are cleared (POST /api/waits/resolve-many). False: a part failed.
    func done(_ rows: [InboxBrief.Row]) async -> Bool {
        if HomeModel.usesSampleData { return await BriefSample.answer("done") }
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
        if HomeModel.usesSampleData { return await BriefSample.answer("dismiss") ? [] : Set(rows.map(\.key)) }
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

    /// "Adiar": hidden from the summary until then (POST /api/smart-inbox/snooze). `undo`: its "Desfazer" (until = now).
    func snooze(_ row: InboxBrief.Row, until: Double, undo: Bool = false) async -> Bool {
        if HomeModel.usesSampleData { return await BriefSample.answer(undo ? "undo" : "snooze") }
        return (try? await api.snoozeBrief(row.book, thread: row.thread, until: until, undo: undo)) != nil
    }

    /// "Não fechar" / "Manter aberta": not offered as done again until the thread has a newer line (POST
    /// /api/smart-inbox/keep). `undo`: its "Desfazer", it can be offered as done again.
    func keep(_ row: InboxBrief.Row, undo: Bool = false) async -> Bool {
        if HomeModel.usesSampleData { return await BriefSample.answer(undo ? "undo" : "keep") }
        return (try? await api.keepBrief(row.book, thread: row.thread, undo: undo)) != nil
    }

    /// A concluded thread opens again (room command `epic.status` `doing`, as "Reabrir thread"; web `briefPort.reopen`).
    /// The waits its done cleared do not come back: no route for that.
    func reopen(_ row: InboxBrief.Row) async -> Bool {
        if HomeModel.usesSampleData { return await BriefSample.answer("undo") }
        return (try? await api.roomCommand(row.book, ["t": "epic.status", "id": row.thread, "status": "doing"])) != nil
    }

    /// The way back of a private "Dispensar" (room command `thread.undismiss`, decocms/chat#1763). `via`: "undo" is the
    /// 5 s "Desfazer"; "list" is "Trazer de volta", whose row then says "voltou: você trouxe de volta".
    func undismiss(_ row: InboxBrief.Row, via: String) async -> Bool {
        if HomeModel.usesSampleData { return await BriefSample.answer(via == "undo" ? "undo" : "bring") }
        return (try? await api.roomCommand(row.book, ["t": "thread.undismiss", "id": row.thread, "via": via])) != nil
    }

    /// Takes back what was done to `row` (Brief.undoStep): the 5 s "Desfazer", and another action on a handled item.
    func undo(_ step: Brief.UndoStep, _ row: InboxBrief.Row) async -> Bool {
        switch step {
        case .reopen: await reopen(row)
        case .undismiss: await undismiss(row, via: "undo")
        case .unsnooze: await snooze(row, until: Date().timeIntervalSince1970 * 1000, undo: true)
        case .unkeep: await keep(row, undo: true)
        }
    }

    /// The continuous triage: the summary of the day built again now (POST /api/smart-inbox/brief). Its card changes in
    /// place, through the room; a failure leaves the one on screen, and the next minute tries again.
    func refresh() async {
        if HomeModel.usesSampleData { return }
        _ = try? await api.refreshBrief()
    }

    /// "Lembrar": your short line in the thread, after your confirm.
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
        if HomeModel.usesSampleData { return BriefSample.thread(row) }
        return try? await api.triageThread(row.book, thread: row.thread)
    }
}

/// One summary's state (web `SmartBrief.svelte`, v5 and decocms/chat#1763): what you did with it (BriefLocal), what is on
/// its way to the server, and the triage (a focus mode over the screen, TriageFocusView: decocms/chat#1618, #1643,
/// #1648). Every action goes to the server at once: a row leaves now and comes back with its error if the server refuses.
/// One row's Concluir, Adiar, Dispensar or Manter aberta has 5 s of "Desfazer" (`undo`), which sends the way back.
///
/// The triage is a continuous queue: while it is open the summary is built again (on open; each minute, from
/// TriageFocusView; and 1.5 s after each action), its card changes in place, and `update` merges it: a thread that came
/// back is open again, next, with "voltou: nova resposta", and new rows join next too.
///
/// Kept per message for the app's life ([InboxBriefs]), so opening a thread from the triage and coming back finds it where
/// it was; what you did today is also kept on this phone (BriefSaved), so "Feito hoje" survives a restart.
@MainActor
@Observable
final class InboxBriefModel {
    /// One triage item: its row, its stamp (nil: still open), and whether it came back with a new answer.
    struct Item: Identifiable {
        let row: InboxBrief.Row
        let stamp: TriageStamp?
        let answered: Bool
        var id: String { row.key }
    }

    /// The last action's "Desfazer": what was done to which row, and the way back.
    struct Undo: Equatable, Identifiable {
        enum Phase { case ready, sending, failed }
        let id: Int
        let row: InboxBrief.Row
        let did: Brief.Did
        let step: Brief.UndoStep
        var phase = Phase.ready
        /// When its time ends. A date, so the time the app spends in the background counts.
        var until: Date
    }

    /// A row's thread drawn as the room draws it (MessageRow): a room model of its own, never connected, holding the
    /// messages POST /api/smart-inbox/triage/thread sent.
    struct Preview {
        let room: RoomModel
        /// The thread has older messages than these: "Mensagens anteriores estão na thread".
        let more: Bool
    }

    /// The triage's buttons (web TriageFocus E / S / R / D / M).
    enum Act { case conclude, snooze, reply, dismiss, keep }

    /// What you did with the summary, and the triage's queue. Every change is kept on this phone.
    private(set) var local: BriefLocal { didSet { save() } }
    var brief: InboxBrief { local.brief }
    var gone: [String] { local.gone }
    var receipts: [Brief.Receipt] { local.receipts }
    /// The triage on screen (TriageFocusView): its queue, the item on screen and each item's stamp. Nil: not triaging.
    var triage: TriageSession? { local.triage }
    /// The bar of the last action, for 5 s (10 s once its way back failed).
    private(set) var undo: Undo?
    /// "Dispensadas hoje" is open in place, and the rows whose "Trazer de volta" is on its way.
    private(set) var showDismissed = false
    private(set) var bringing: Set<String> = []
    /// What the server sent of each row (POST /api/smart-inbox/triage), by key.
    private(set) var peeks: [String: TriagePeek] = [:]
    /// Each row's thread (POST /api/smart-inbox/triage/thread), by key, once it came.
    private(set) var previews: [String: Preview] = [:]
    /// The rows whose thread did not come: the brief's own line shows.
    private(set) var missing: Set<String> = []
    /// The threads asked for in this triage (the item on screen and the next one, each once).
    @ObservationIgnored private var asked: Set<String> = []
    /// The triage's item whose action is on its way: no stamp yet, and its buttons wait for the answer.
    private(set) var saving: String?
    /// The triage's items whose last action the server refused: "Não deu para salvar." on the item, until you act on it
    /// again.
    private(set) var unsaved: Set<String> = []
    /// "Dispensar N paradas…" is open, and the rows still checked in it.
    private(set) var sweeping = false
    var picked: Set<String> = []
    /// The stuck row whose "Lembrar" is asking for a confirm.
    var asking: String?
    private(set) var sending = false
    private(set) var failed = false
    /// What did not go, when `failed`: "Não deu para <ação>." (the warnings standard: every failure names its action).
    private(set) var failure = ""
    /// room:message.
    let id: String
    @ObservationIgnored private let port: BriefPort
    @ObservationIgnored private var undoTimer: Task<Void, Never>?
    @ObservationIgnored private var refreshTimer: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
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

    init(id: String, brief: InboxBrief, port: BriefPort) {
        self.id = id
        self.port = port
        // The UI tests start clean.
        local = BriefLocal(brief: brief, saved: HomeModel.usesSampleData ? nil : BriefSaved.read(LocalCache.read(BriefSaved.file), id: id))
    }

    private func save() {
        // An answer that comes after you signed out writes nothing.
        guard !HomeModel.usesSampleData, InboxBriefs.keeps(self) else { return }
        let saved = local.saved(id: id)
        guard saved != lastSaved, saved.replaces(LocalCache.read(BriefSaved.file)), let data = try? JSONEncoder().encode(saved) else { return }
        lastSaved = saved
        LocalCache.write(BriefSaved.file, data)
    }

    @ObservationIgnored private var lastSaved: BriefSaved?

    var groups: Brief.Groups { Brief.groups(brief, gone: gone) }
    var queue: [InboxBrief.Row] { local.queue }
    var sweep: [InboxBrief.Sweep] { Brief.sweep(brief, gone: gone) }
    var counts: Brief.Counts { Brief.counts(receipts) }
    /// "Feito hoje: N".
    var doneToday: Int { local.doneToday }
    /// "N dispensadas · ver".
    var dismissed: [InboxBrief.Row] { local.dismissed }

    /// "Tudo em dia" in the summary's place: nothing waits after a triage. A row that arrives later takes it back.
    var end: Bool { local.end && queue.isEmpty }
    /// It was on screen once: one line from then on.
    var endSeen: Bool { local.endSeen }

    /// The triage's items in its order, each with its stamp.
    var items: [Item] { (triage?.keys ?? []).compactMap(item) }

    /// The item on screen.
    var current: Item? { triage?.key.flatMap(item) }

    private func item(_ key: String) -> Item? {
        guard let triage, let row = local.row(key) else { return nil }
        return Item(row: row, stamp: triage.stamps[key], answered: local.answered.contains(key))
    }

    /// The server edited the message (built again, or a later open the same day): keep what was done here, and merge.
    func update(_ brief: InboxBrief) {
        var next = local
        let merged = next.update(brief)
        guard next != local else { return }
        local = next
        joined(merged)
    }

    /// What came back is read again (its thread and its summary are from before the new answer), and what is new.
    private func joined(_ merged: BriefLocal.Merged) {
        asked.subtract(merged.back)
        missing.subtract(merged.back)
        guard triage != nil, !merged.fresh.isEmpty else { return }
        loadPeeks(merged.fresh, again: merged.back)
        loadThreads()
    }

    /// The summary built again now; its card comes back through the room (`update`).
    func refresh() {
        refreshTimer?.cancel()
        let port = port
        Task { await port.refresh() }
        BriefSample.refreshed(self)
    }

    private func refreshSoon() {
        refreshTimer?.cancel()
        refreshTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TriageRules.refreshAfterAction))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private static var now: Double { Date().timeIntervalSince1970 * 1000 }

    // MARK: actions on the rows: at once to the server. The row leaves now; a refusal brings it back

    private func act(_ keys: [String], _ receipt: Brief.Receipt, failure: String, row: InboxBrief.Row? = nil, _ run: @escaping () async -> Set<String>) {
        failed = false
        let before = local.leave(keys, receipt)
        Task {
            let missed = await run()
            if !missed.isEmpty {
                // Only the rows that did not go come back; a batch's receipt counts the rest.
                local.putBack(missed, before: before)
                self.failure = failure
                failed = true
            } else if let row {
                offerUndo(row, receipt.did)
            }
        }
    }

    private func act(_ row: InboxBrief.Row, _ did: Brief.Did, failure: String, _ run: @escaping () async -> Bool) {
        act([row.key], Brief.receipt(row, did, at: Self.now), failure: failure, row: row) { await run() ? [] : [row.key] }
    }

    private static func refs(_ row: InboxBrief.Row) -> [String] { row.group == .needs ? row.refs : [] }

    func conclude(_ row: InboxBrief.Row) {
        let port = port
        act(row, .done, failure: String(localized: "Não deu para concluir.")) { await port.done([row]) }
    }

    func snooze(_ row: InboxBrief.Row) {
        let port = port, until = Brief.tomorrowAt9()
        act(row, .snoozed, failure: String(localized: "Não deu para adiar.")) { await port.snooze(row, until: until) }
    }

    /// "Dispensar até precisar de você": only for you, it comes back by itself; on a room's main, its waits clear.
    func dismiss(_ row: InboxBrief.Row) {
        let port = port, refs = Self.refs(row)
        act(row, .dismissed, failure: String(localized: "Não deu para dispensar.")) {
            await port.dismiss([(key: row.key, book: row.book, thread: row.thread, refs: refs)], via: "row").isEmpty
        }
    }

    /// "Não fechar": this thread is not offered as done again until a newer line.
    func keep(_ row: InboxBrief.Row) {
        let port = port
        act(row, .kept, failure: String(localized: "Não deu para manter aberta.")) { await port.keep(row) }
    }

    func concludeAll() {
        let rows = groups.done
        guard !rows.isEmpty else { return }
        let port = port
        act(rows.map(\.key), Brief.batch(rows, .done, at: Self.now), failure: String(localized: "Não deu para concluir.")) {
            await port.done(rows) ? [] : Set(rows.map(\.key))
        }
    }

    // MARK: "Desfazer" (inbox.brief-undo): the last action of one row, on the server already, sent back

    private func offerUndo(_ row: InboxBrief.Row, _ did: Brief.Did) {
        guard let step = Brief.undoStep(did, thread: row.thread) else { return closeUndo() }
        InboxBriefs.undoIDs += 1
        undo = Undo(id: InboxBriefs.undoIDs, row: row, did: did, step: step, until: Date().addingTimeInterval(BriefSample.undoLife ?? Brief.undoLife))
        InboxBriefs.bar.model = self
        timeUndo()
    }

    /// The bar goes when its time ends; a way back on its way waits for its answer.
    private func timeUndo() {
        undoTimer?.cancel()
        guard let undo else { return }
        undoTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, undo.until.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.expireUndo()
        }
    }

    /// Its time ended (also while the app was in the background: called again when it is back).
    func expireUndo(now: Date = Date()) {
        guard let undo, undo.phase != .sending, undo.until <= now else { return }
        closeUndo()
    }

    /// The ✕, its time, or a reply (it has no "Desfazer").
    func closeUndo() {
        undoTimer?.cancel()
        undo = nil
    }

    /// "Desfazer", or its "Tentar de novo". Done, the row is open again and, in the triage, on screen. Refused: what you
    /// did stays, and the bar says so.
    func runUndo() {
        guard var u = undo, u.phase != .sending else { return }
        undoTimer?.cancel()
        u.phase = .sending
        undo = u
        let port = port
        Task {
            let ok = await port.undo(u.step, u.row)
            let latest = undo?.id == u.id
            guard ok else {
                guard latest else { return }
                u.phase = .failed
                u.until = Date().addingTimeInterval(BriefSample.undoLife ?? Brief.undoFailedLife)
                undo = u
                timeUndo()
                return
            }
            if latest { closeUndo() }
            closing?.cancel()
            let key = u.row.key
            unsaved.remove(key)
            var next = local
            next.reopen(key, keep: u.step == .reopen)
            if next.triage == nil { next.end = false }
            // A reply on its way, or that just landed, keeps its item on screen.
            let replying = reply.map { $0.clientID != nil || $0.landed } == true
            if !replying { next.show(key) }
            local = next
            if !replying, let r = reply, r.key != triage?.key { closeReply() }
            if triage != nil { loadThreads() }
            // The summary may have been built without the row, or with it among the dismissed. Not for a reopened thread:
            // its waits are gone, so a new summary would not have it (BriefLocal keeps it).
            if u.step != .reopen { refresh() }
        }
    }

    // MARK: "N dispensadas · ver" (inbox.brief-dismissed): what you dismissed today; "Trazer de volta"

    func openDismissed(_ on: Bool) {
        showDismissed = on
        if on { sweeping = false }
    }

    func bringBack(_ row: InboxBrief.Row) {
        guard !bringing.contains(row.key) else { return }
        failed = false
        bringing.insert(row.key)
        let port = port
        Task {
            let ok = await port.undismiss(row, via: "list")
            bringing.remove(row.key)
            guard ok else {
                failure = String(localized: "Não deu para trazer de volta.")
                failed = true
                return
            }
            // Its "Desfazer", if it still shows, has nothing left to take back.
            if undo?.row.key == row.key { closeUndo() }
            local.bringBack(row.key)
            if dismissed.isEmpty { showDismissed = false }
            refresh()
        }
    }

    // MARK: "Dispensar N paradas…": a list to review, every row checked; uncheck what stays

    func openSweep() {
        picked = Set(sweep.map(\.key))
        sweeping = true
        showDismissed = false
        failed = false
    }

    func cancelSweep() { sweeping = false }

    func confirmSweep() {
        let rows = sweep.filter { picked.contains($0.key) }
        sweeping = false
        guard !rows.isEmpty else { return }
        let port = port
        act(rows.map(\.key), Brief.batch(rows, at: Self.now), failure: String(localized: "Não deu para dispensar.")) {
            await port.dismiss(rows.map { (key: $0.key, book: $0.book, thread: $0.thread, refs: $0.refs) }, via: "sweep")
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
        local.leave([row.key], Brief.receipt(row, .reminded, at: Self.now, who: who.name))
        // A reminder has no "Desfazer": the one of the action before it goes.
        closeUndo()
    }

    // MARK: the triage: a focus mode over the screen, one item at a time (TriageFocusView)

    /// "Triar agora", or "Continuar triagem": the rows still here, most urgent first. The queue then grows as the summary
    /// does.
    func startTriage() {
        guard local.startTriage() else { return }
        failed = false
        unsaved = []
        saving = nil
        sweeping = false
        showDismissed = false
        asking = nil
        // Each triage reads its threads fresh; the summaries already read stay.
        previews = [:]
        missing = []
        asked = []
        loadPeeks(queue)
        loadThreads()
        refresh()
    }

    /// "Sair" (or nothing waiting, or "Abrir a thread"): back to the summary, or to "Tudo em dia" when nothing waits.
    /// Everything already went to the server; the last action's "Desfazer" keeps its 5 s.
    func stopTriage() {
        guard triage != nil else { return }
        closeReply()
        closing?.cancel()
        local.stopTriage(saving: saving)
        // An item whose last action was refused is back in the summary: its line says so there.
        if !unsaved.isEmpty {
            failure = String(localized: "Não deu para salvar.")
            failed = true
        }
    }

    /// "Voltar ao resumo".
    func backToSummary() {
        local.end = false
        local.endSeen = true
    }

    /// "Tudo em dia" was drawn; once it leaves the screen it is one line from then on (web SmartBrief endShown).
    func endCardShown() { endShown = true }
    func endCardGone() { if endShown { local.endSeen = true } }

    /// To another item (the swipe): going back shows what was done, and offers what can still be done.
    func go(_ index: Int) {
        var next = local
        guard next.go(index) else { return }
        closing?.cancel()
        local = next
        // The reply field belongs to the item it was opened on.
        if reply?.key != triage?.key { closeReply() }
        loadThreads()
    }

    /// VoiceOver takes the swipe for itself: the same move, as an action.
    var canGoBack: Bool { (triage?.at ?? 0) > 0 }
    var canGoOn: Bool { triage.map { $0.at < $0.keys.count - 1 } ?? false }
    func step(_ by: Int) { go((triage?.at ?? 0) + by) }

    private static func stamp(_ act: Act) -> TriageStamp {
        switch act {
        case .conclude: .done
        case .snooze: .snoozed
        case .reply: .replied
        case .dismiss: .dismissed
        case .keep: .kept
        }
    }

    /// Whether the item on screen takes `act` now (TriageRules.allows); nothing while its last action is on its way.
    func allows(_ act: Act) -> Bool {
        guard saving == nil, let item = current else { return false }
        return TriageRules.allows(Self.stamp(act), after: item.stamp, looksDone: item.row.group == .done)
    }

    /// A triage button (web TriageFocus E / S / R / D / M). E, S (`until`, ms; Amanhã 9h when nil), D and M go to the
    /// server at once: the item gets its stamp and the triage goes on once the server took it; a refusal keeps it as it
    /// was, with "Não deu para salvar.". R opens the reply field (the room's composer) for the item.
    func act(_ act: Act, until: Double? = nil) {
        guard allows(act), let item = current else { return }
        let row = item.row
        if act == .reply {
            openReply(row)
            return
        }
        let port = port
        let stamp = Self.stamp(act)
        let did: Brief.Did = act == .conclude ? .done : act == .snooze ? .snoozed : act == .dismiss ? .dismissed : .kept
        let at = until ?? Brief.tomorrowAt9(), refs = Self.refs(row)
        let receipt = Brief.receipt(row, did, at: Self.now)
        let first = TriageRules.before(stamp, after: item.stamp, thread: row.thread)
        unsaved.remove(row.key)
        saving = row.key
        Task {
            var ok = true
            if let first { ok = await port.undo(first, row) }
            let took = ok && first != nil
            if ok {
                switch act {
                case .conclude: ok = await port.done([row])
                case .snooze: ok = await port.snooze(row, until: at)
                case .dismiss: ok = await port.dismiss([(key: row.key, book: row.book, thread: row.thread, refs: refs)], via: "triage").isEmpty
                default: ok = await port.keep(row)
                }
            }
            if saving == row.key { saving = nil }
            guard ok else {
                // What it had was taken back and the rest did not go: it is open again.
                if took { local.reopen(row.key, keep: first == .reopen) }
                if triage != nil { unsaved.insert(row.key) } else {
                    failure = String(localized: "Não deu para salvar.")
                    failed = true
                }
                return
            }
            settled(receipt, as: stamp)
            offerUndo(row, did)
        }
    }

    /// The server took an action of the triage: its stamp, what is new in the summary, and on to the next one open. The
    /// summary is built again soon.
    private func settled(_ receipt: Brief.Receipt, as stamp: TriageStamp) {
        var next = local
        let merged = next.settle(receipt, as: stamp)
        local = next
        refreshSoon()
        joined(merged)
        moved()
    }

    /// After a stamp: the reply field of another item goes, and the threads of the item on screen and the next one load.
    /// Nothing left: the triage closes a moment later (its stamp shows first), or goes on to what came meanwhile.
    private func moved() {
        guard let t = triage else { return }
        if let r = reply, r.key != t.key, r.clientID == nil, !r.landed { closeReply() }
        guard t.finished else { loadThreads(); return }
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TriageRules.closeAfter))
            guard !Task.isCancelled, let self, self.triage != nil else { return }
            var next = self.local
            let over = next.finishOrAdvance()
            if over { self.stopTriage() } else {
                self.local = next
                self.loadThreads()
            }
        }
    }

    /// What the server knows of each row (Resumo da thread, files); `again`: read already, but from before a new answer.
    private func loadPeeks(_ rows: [InboxBrief.Row], again: Set<String> = []) {
        let want = rows.filter { peeks[$0.key] == nil || again.contains($0.key) }
        guard !want.isEmpty else { return }
        let port = port
        Task { [weak self] in
            let got = await port.peek(want)
            self?.took(got, for: want)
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
            guard let row = local.row(key), !asked.contains(key) else { continue }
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

    // MARK: "Responder": the room's composer, bound to the item's room and thread

    /// Opens the reply field for the current item, with the room's draft for that thread (kept as the room keeps it).
    func openReply(_ row: InboxBrief.Row) {
        if reply?.key == row.key { return }
        closeReply()
        let room = RoomModel(book: Book(id: row.book, title: row.room, updatedAt: 0), thread: row.thread)
        // A peek: the item on screen is not read and your "seen" there does not move; only your reply reads it.
        room.start(origin: port.api.origin, token: port.api.token, open: SocketURL.triageReply)
        reply = Reply(key: row.key, room: room)
    }

    /// The field goes (another item, Parar, the end): its room's socket closes; an unsent draft stays in the room.
    func closeReply() {
        replyWatch?.cancel()
        replyWatch = nil
        // A reply that landed counts, even when you leave during its beat: its receipt, and its stamp (which moves the
        // triage on when it is the item on screen).
        let landed = reply.flatMap { $0.landed ? $0.key : nil }
        reply?.room.stop()
        reply = nil
        guard let key = landed, let row = local.row(key) else { return }
        settled(Brief.receipt(row, .replied, at: Self.now), as: .replied)
    }

    /// Sends the field through the room's own send (chat.optimistic-send), then watches its outbox row.
    func sendReply() async {
        // A refused one on screen goes again only by Tentar de novo, or leaves by Apagar.
        guard var r = reply, r.clientID == nil, saving == nil else { return }
        let before = Set(r.room.outbox.map(\.clientID))
        await r.room.send()
        guard let item = r.room.outbox.first(where: { !before.contains($0.clientID) }) else { return }
        r.clientID = item.clientID
        reply = r
        saving = r.key
        unsaved.remove(r.key)
        watchReply(key: r.key)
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
        guard let r = reply, let item = failedReply else { return }
        saving = r.key
        await r.room.retry(item.clientID)
        watchReply(key: r.key)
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
    private func watchReply(key: String) {
        replyWatch?.cancel()
        replyWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let r = self.reply, r.clientID != nil else { return }
                if self.replyLanded != nil || self.replyOutgoing == nil {
                    await self.landReply(key: key)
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

    /// The reply landed: "respondida" under it for `replyBeat`, then its stamp, and the triage goes on.
    private func landReply(key: String) async {
        guard var r = reply, r.key == key else { return }
        r.landed = true
        reply = r
        saving = nil
        // A reply has no "Desfazer": it is in the thread. The one of the action before it goes.
        closeUndo()
        try? await Task.sleep(nanoseconds: UInt64(Self.replyBeat * 1_000_000_000))
        guard !Task.isCancelled, reply?.key == key else { return }
        closeReply()
    }
}

/// The summaries' models for the app's life, by room and message (the web keeps them per tab).
@MainActor
enum InboxBriefs {
    /// The summary whose "Desfazer" shows: the summary is a message in the timeline, so the room draws the bar at its
    /// foot (RoomView), and the triage over its buttons.
    @MainActor
    @Observable
    final class Bar {
        fileprivate(set) var model: InboxBriefModel?

        /// The bar of a room's summary, while no triage covers it.
        func shown(in room: String) -> InboxBriefModel? {
            guard let model, model.id.hasPrefix("\(room):"), model.undo != nil, model.triage == nil else { return nil }
            return model
        }
    }

    static let bar = Bar()
    fileprivate static var undoIDs = 0
    private static var models: [String: InboxBriefModel] = [:]

    static func model(room: String, message: Int, brief: InboxBrief, api: ChatAPI) -> InboxBriefModel {
        let key = "\(room):\(message)"
        if let model = models[key] {
            model.update(brief)
            return model
        }
        let model = InboxBriefModel(id: key, brief: brief, port: BriefPort(api: api))
        models[key] = model
        return model
    }

    static func keeps(_ model: InboxBriefModel) -> Bool { models[model.id] === model }

    /// Sign-out: nothing of the last account stays.
    static func clear() {
        bar.model?.closeUndo()
        bar.model = nil
        models.removeAll()
    }
}
