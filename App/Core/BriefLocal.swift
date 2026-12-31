import Foundation

/// What you did with one summary of the day on this phone (web brief.ts `BriefLocal`, decocms/chat#1763 and #1798;
/// chat-ux inbox.triage-continuous, inbox.brief-undo, inbox.brief-dismissed): what left it, the receipts ("Feito hoje"),
/// what came back, and the triage's queue. Pure: InboxBriefModel talks to the server and calls this with its answers.
struct BriefLocal: Equatable {
    /// The summary as it is drawn: the server's, plus the rows "Desfazer" reopened that it left out meanwhile.
    private(set) var brief: InboxBrief
    /// The summary as the server sent it.
    private var server: InboxBrief
    private(set) var gone: [String] = []
    private(set) var receipts: [Brief.Receipt] = []
    /// Keys that came back after you acted on them (Brief.cameBack): the triage says "voltou: nova resposta".
    private(set) var answered: Set<String> = []
    /// Keys you brought back from "Dispensadas hoje".
    private(set) var restored: Set<String> = []
    /// The rows of the triage and of what you acted on, as the summary last had them: one you settled leaves the summary
    /// when it is built again, and the triage and "Dispensadas hoje" still show it.
    private(set) var rows: [String: InboxBrief.Row] = [:]
    /// Rows a "Desfazer" of Concluir opened again. The waits its Concluir cleared do not come back, so a summary built
    /// in those 5 s does not have the row: it stays here until you act on it.
    private(set) var reopened: [String: InboxBrief.Row] = [:]
    /// The triage on screen. Nil: not triaging.
    private(set) var triage: TriageSession?
    /// Back from the triage with something done and nothing waiting ("Tudo em dia").
    var end = false
    /// "Tudo em dia" was on screen once: from then on it is one line (mock v5, note 6).
    var endSeen = false

    init(brief: InboxBrief, saved: BriefSaved? = nil) {
        self.brief = brief
        server = brief
        guard let saved else { return }
        gone = saved.gone
        receipts = saved.receipts
        answered = Set(saved.answered)
        restored = Set(saved.restored)
        endSeen = saved.endSeen
        // The summary may have changed while the app was closed.
        merge()
    }

    func saved(id: String) -> BriefSaved {
        .init(id: id, gone: gone, receipts: receipts, answered: answered.sorted(), restored: restored.sorted(), endSeen: endSeen)
    }

    var queue: [InboxBrief.Row] { Brief.triageRows(brief, gone: gone) }
    /// "Feito hoje: N".
    var doneToday: Int { Brief.doneToday(receipts) }
    /// "N dispensadas · ver".
    var dismissed: [InboxBrief.Row] {
        Brief.dismissed(brief, receipts: receipts, gone: gone, restored: restored, rows: rows)
    }

    /// A row as the summary has it now, else as it last had it.
    func row(_ key: String) -> InboxBrief.Row? { Brief.row(brief, key: key) ?? rows[key] }

    // MARK: the summary, built again

    /// The server edited the summary's message. Returns the rows to read again: what came back, and what is new in the
    /// triage.
    @discardableResult
    mutating func update(_ brief: InboxBrief) -> Merged {
        guard server != brief else { return .init() }
        server = brief
        // Once the summary has a reopened row again, it decides (you may settle it on another device).
        reopened = reopened.filter { Brief.row(brief, key: $0.key) == nil }
        draw()
        return merge()
    }

    struct Merged: Equatable {
        /// Open again after you acted on them: what was read of them is old.
        var back: Set<String> = []
        /// What joined the triage's queue.
        var fresh: [InboxBrief.Row] = []
    }

    /// What came back is open again ("voltou: nova resposta") and, in a triage, what it does not have yet goes next (web
    /// mergeBrief). What you did still counts in "Feito hoje".
    @discardableResult
    mutating func merge() -> Merged {
        let back = Set(Brief.returned(brief, gone: gone, receipts: receipts))
        if !back.isEmpty {
            gone.removeAll { back.contains($0) }
            answered.formUnion(back)
        }
        guard var t = triage else { return .init(back: back) }
        let fresh = queue.filter { !t.keys.contains($0.key) || back.contains($0.key) }
        remember(fresh)
        for key in back { t.reopen(key) }
        t.grow(fresh.map(\.key))
        triage = t
        return .init(back: back, fresh: fresh)
    }

    /// The server's summary with the reopened rows it left out.
    private mutating func draw() {
        var out = server
        for (key, row) in reopened.sorted(by: { $0.key < $1.key }) where Brief.row(server, key: key) == nil {
            switch row.group {
            case .needs:
                out.needs.insert(row, at: 0)
                out.total?.needs += 1
            case .done:
                out.done.insert(row, at: 0)
                out.total?.done += 1
            case .stuck:
                out.stuck.insert(row, at: 0)
                out.total?.stuck += 1
            }
        }
        brief = out
    }

    private mutating func remember(_ list: [InboxBrief.Row]) {
        for row in list { rows[row.key] = row }
    }

    // MARK: what you do with rows

    /// `keys` leave the summary with `receipt` in place of what you did with them before: a thread counts once. Returns
    /// what `putBack` needs if the server refuses.
    @discardableResult
    mutating func leave(_ keys: [String], _ receipt: Brief.Receipt) -> [Brief.Receipt] {
        let out = Set(keys)
        let before = Brief.receipts(receipts, of: out)
        remember(keys.compactMap { row($0) })
        gone += keys.filter { !gone.contains($0) }
        receipts = Brief.receipts(receipts, without: out) + [receipt]
        // Dismissed again after "Trazer de volta": in "Dispensadas hoje" again.
        if receipt.did == .dismissed { restored.subtract(out) }
        return before
    }

    /// The server refused `keys` (all of a `leave`, or some rows of a batch): they are open again, with what you did with
    /// them `before`.
    mutating func putBack(_ keys: Set<String>, before: [Brief.Receipt]) {
        gone.removeAll { keys.contains($0) }
        receipts = Brief.receipts(receipts, without: keys) + before.filter { keys.contains($0.key) }
    }

    /// `key` is open again and what you did with it no longer counts: its "Desfazer", or an action that was taken back
    /// and whose next one the server refused. `keep`: a new summary may no longer have it (a concluded thread).
    mutating func reopen(_ key: String, keep: Bool = false) {
        if keep, let row = self.row(key) {
            reopened[key] = row
            draw()
        }
        gone.removeAll { $0 == key }
        receipts = Brief.receipts(receipts, without: [key])
        triage?.reopen(key)
    }

    /// "Trazer de volta" went: back in the summary at once; the summary built again says "voltou: você trouxe de volta".
    mutating func bringBack(_ key: String) {
        restored.insert(key)
        if gone.contains(key) { reopen(key) }
    }

    // MARK: the triage

    /// "Triar agora" or "Continuar triagem": the rows still here, in order. False: none.
    mutating func startTriage() -> Bool {
        let queue = queue
        guard !queue.isEmpty else { return false }
        end = false
        remember(queue)
        triage = TriageSession(keys: queue.map(\.key))
        return true
    }

    /// Back to the summary: "Tudo em dia" only when nothing waits and something was done here (`saving`: an action still
    /// on its way counts).
    mutating func stopTriage(saving: String?) {
        guard let t = triage else { return }
        triage = nil
        let mine = !Brief.receipts(receipts, of: Set(t.keys)).isEmpty || saving.map(t.keys.contains) == true
        end = queue.isEmpty && mine
    }

    /// To an item; false when there is none, or it is the one on screen.
    mutating func go(_ index: Int) -> Bool { triage?.go(index) ?? false }

    /// To the item of `key`, when the triage has it.
    mutating func show(_ key: String) {
        if let i = triage?.keys.firstIndex(of: key) { _ = triage?.go(i) }
    }

    /// The server took an action of the triage: the item has its stamp and its receipt, the summary's news come in, and
    /// the triage goes on when it is the item on screen. An answer after you left: "Tudo em dia" when nothing waits.
    @discardableResult
    mutating func settle(_ receipt: Brief.Receipt, as stamp: TriageStamp) -> Merged {
        leave([receipt.key], receipt)
        triage?.mark(receipt.key, as: stamp)
        let merged = merge()
        if triage == nil {
            if queue.isEmpty { end = true }
        } else if triage?.key == receipt.key {
            triage?.advance()
        }
        return merged
    }

    /// The last stamp has shown: on to what came meanwhile. True: nothing did, and the triage is over.
    mutating func finishOrAdvance() -> Bool {
        guard let t = triage else { return false }
        if t.finished { return true }
        if t.stamp != nil { triage?.advance() }
        return false
    }
}

/// What you did with the newest summary, kept on this phone (web `localStorage` `vb.smartBrief`; Android
/// `inbox-brief.json`): "Feito hoje" survives a restart; another device starts at 0. Signing out clears it (LocalCache).
struct BriefSaved: Codable, Equatable {
    /// room:message.
    let id: String
    var gone: [String] = []
    var receipts: [Brief.Receipt] = []
    var answered: [String] = []
    var restored: [String] = []
    var endSeen = false

    static let file = "inbox-brief.json"

    /// The message of an id: a later one is a newer day's summary.
    private static func message(_ id: String) -> Int { id.split(separator: ":").last.flatMap { Int($0) } ?? 0 }

    /// What `data` (the file) has of summary `id`; nil: none, or another summary's.
    static func read(_ data: Data?, id: String) -> BriefSaved? {
        guard let saved = decode(data), saved.id == id else { return nil }
        return saved
    }

    private static func decode(_ data: Data?) -> BriefSaved? {
        data.flatMap { try? JSONDecoder().decode(BriefSaved.self, from: $0) }
    }

    /// An older day's summary on screen never takes the newest one's place.
    func replaces(_ data: Data?) -> Bool {
        guard let was = Self.decode(data), was.id != id else { return true }
        return Self.message(was.id) <= Self.message(id)
    }
}
