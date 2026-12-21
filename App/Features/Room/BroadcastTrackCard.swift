import SwiftUI

/// A broadcast's tracking card state (shared/broadcast.ts BroadcastTrack): what the sender's Inbox shows of one
/// broadcast, changed in place when a person's state changes. `rev` grows on each change.
struct BroadcastTrack: Decodable, Equatable {
    struct Counts: Decodable, Equatable {
        var queued = 0, failed = 0, pending = 0, done = 0, read = 0, replied = 0, dismissed = 0
    }

    struct Pending: Decodable, Equatable {
        let email: String
        var name: String? = nil
    }

    let id: String
    let title: String
    let mode: String
    var due: String? = nil
    let total: Int
    let created_at: Double
    var closed_at: Double? = nil
    var nudged_at: Double? = nil
    let counts: Counts
    let pending: [Pending]
    var rev: Int = 0

    /// The tracking card's key in its message's card state.
    static let key = "broadcast_track"
    /// "Lembrar pendentes" works once in 24 h (BROADCAST_NUDGE_MS).
    static let nudgeMS: Double = 24 * 60 * 60 * 1000

    /// The tracking card of a message's card (its state), or nil: not one (web trackOf).
    static func of(_ card: String?) -> BroadcastTrack? {
        guard let card, card.contains("\"\(key)\""), let data = card.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let state = root["state"] as? [String: Any], let value = state[key] as? [String: Any],
              value["v"] as? Int == 1, let raw = try? JSONSerialization.data(withJSONObject: value)
        else { return nil }
        return try? JSONDecoder().decode(BroadcastTrack.self, from: raw)
    }

    /// The people still counted: delivered or on the way, not dismissed and not failed (trackActive).
    static func active(_ c: Counts) -> Int { c.done + c.pending + c.queued }
    /// The card's progress: done of the people still counted, 0…1 (trackProgress).
    static func progress(_ c: Counts) -> Double { Double(c.done) / Double(max(1, active(c))) }
    /// When "Lembrar pendentes" works again, or nil: now (nudgeNextAt).
    static func nudgeNextAt(_ nudgedAt: Double?, now: Double) -> Double? {
        guard let nudgedAt, now - nudgedAt < nudgeMS else { return nil }
        return nudgedAt + nudgeMS
    }

    /// "1 feito · 2 pendentes", "2 cientes · 1 pendente" (trackCountLabels).
    static func countLabels(_ c: Counts, mode: String) -> (done: String, waiting: String) {
        let n = c.done, waiting = c.pending + c.queued
        let done = mode == "ack" ? (n == 1 ? String(localized: "1 ciente") : String(localized: "\(n) cientes"))
            : (n == 1 ? String(localized: "1 feito") : String(localized: "\(n) feitos"))
        return (done, waiting == 1 ? String(localized: "1 pendente") : String(localized: "\(waiting) pendentes"))
    }

    /// A time as the card and the panel show it: "14:02" today, "ter. 15:10" this week, "12/12 15:10" before (whenLabel).
    static func when(_ ts: Double, now: Date = Date()) -> String {
        let at = Date(timeIntervalSince1970: ts / 1000)
        let time = at.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(at, inSameDayAs: now) { return time }
        let day = now.timeIntervalSince(at) < 6 * 86400 ? at.formatted(.dateTime.weekday(.abbreviated))
            : at.formatted(.dateTime.day(.twoDigits).month(.twoDigits))
        return "\(day) \(time)"
    }
}

/// GET /api/broadcasts/:id: the broadcast and every recipient, as "Ver todos" reads it (shared/schemas.ts BroadcastResult).
struct BroadcastDetail: Decodable, Equatable {
    struct Summary: Decodable, Equatable {
        let id: String
        var closed_at: Double? = nil
        var nudge_next_at: Double? = nil
    }

    struct Recipient: Decodable, Equatable, Identifiable {
        let email: String
        var name: String? = nil
        var avatar: Double? = nil
        var status: String
        var error: String? = nil
        var book_id: String? = nil
        var thread: String? = nil
        var read_at: Double? = nil
        var replied_at: Double? = nil
        var last_reply: String? = nil
        var done_at: Double? = nil
        var id: String { email }
    }

    let broadcast: Summary
    var recipients: [Recipient]

    enum Filter: String, CaseIterable, Identifiable {
        case pending, done, replied, out
        var id: String { rawValue }
    }

    /// The row is in this filter; Pendentes has the people on the way too (inFilter).
    static func isIn(_ row: Recipient, _ filter: Filter) -> Bool {
        switch filter {
        case .pending: row.status == "pending" || row.status == "queued"
        case .done: row.status == "done"
        case .replied: row.replied_at != nil
        case .out: ["dismissed", "failed", "cancelled"].contains(row.status)
        }
    }

    /// The filter "Ver todos" opens on: Pendentes while anyone is pending, else Feitos (firstFilter).
    static func first(_ rows: [Recipient]) -> Filter {
        rows.contains { isIn($0, .pending) } ? .pending : rows.contains { isIn($0, .done) } ? .done : .replied
    }

    /// "feito sex. 10:02", "pendente · leu ter. 15:10", "pendente · não leu", "dispensado", "não entregue" (recipientState).
    static func state(_ row: Recipient, mode: String) -> String {
        let ack = mode == "ack"
        switch row.status {
        case "done":
            guard let at = row.done_at else { return ack ? String(localized: "ciente") : String(localized: "feito") }
            let when = BroadcastTrack.when(at)
            return ack ? String(localized: "ciente \(when)") : String(localized: "feito \(when)")
        case "pending":
            let read = row.read_at.map { String(localized: "leu \(BroadcastTrack.when($0))") } ?? String(localized: "não leu")
            return "\(String(localized: "pendente")) · \(read)"
        case "queued": return String(localized: "enviando")
        case "dismissed": return String(localized: "dispensado")
        case "cancelled": return String(localized: "não enviado: encerrado antes")
        default:
            return row.error == "out_of_reach" ? String(localized: "não entregue: fora do seu alcance") : String(localized: "não entregue")
        }
    }

    /// The panel's sample, for the UI tests.
    static func sample(_ track: BroadcastTrack) -> BroadcastDetail {
        BroadcastDetail(broadcast: .init(id: track.id), recipients: [
            .init(email: "rafael@deco.cx", name: "Rafael", status: "pending", book_id: "d1", thread: "t1", read_at: Date().timeIntervalSince1970 * 1000 - 600_000),
            .init(email: "ana@deco.cx", name: "Ana", status: "done", book_id: "d2", thread: "t2", replied_at: Date().timeIntervalSince1970 * 1000 - 300_000,
                  last_reply: "Feito!", done_at: Date().timeIntervalSince1970 * 1000 - 300_000),
        ])
    }
}

/// A broadcast's tracking card, on its line in the sender's Inbox (web broadcasts/BroadcastTracker.svelte): how many
/// did it, are pending, read it and replied, the due day, the first pending people, and the actions in sight: "Ver
/// todos" (BroadcastPanelView), "Lembrar pendentes" (once in 24 h) and "Encerrar" (with a confirm).
struct BroadcastTrackCard: View {
    let track: BroadcastTrack
    let api: ChatAPI
    /// Opens a person's thread in your DM with them.
    let open: (_ book: String, _ thread: String) -> Void

    @State private var now = Date().timeIntervalSince1970 * 1000
    @State private var nudgeBusy = false
    @State private var nudgeAt: Double?
    @State private var nudged: Int?
    @State private var error: String?
    @State private var closing = false
    @State private var closeBusy = false
    @State private var closedHere: Double?
    @State private var panel = false

    private var closedAt: Double? { track.closed_at ?? closedHere }
    private var nextAt: Double? {
        let next = max(nudgeAt ?? 0, BroadcastTrack.nudgeNextAt(track.nudged_at, now: now) ?? 0)
        return next > now ? next : nil
    }

    var body: some View {
        let c = track.counts
        let labels = BroadcastTrack.countLabels(c, mode: track.mode)
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: headLine(total: BroadcastTrack.active(c)))
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, 12).padding(.top, 12)
            HStack(spacing: 8) {
                ProgressView(value: BroadcastTrack.progress(c)).tint(Theme.foreground)
                (Text(verbatim: labels.done).bold() + Text(verbatim: " · \(labels.waiting)"))
                    .font(.inter(.subheadline)).monospacedDigit()
                    .accessibilityIdentifier(A11y.Room.broadcastTrackCounts)
            }
            .padding(.horizontal, 12).padding(.top, 8)
            Text(verbatim: countLine(c)).font(.inter(.caption)).monospacedDigit().foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, 12).padding(.top, 4)
            if !track.pending.isEmpty {
                let names = track.pending.map { $0.name?.trimmingCharacters(in: .whitespaces).nonEmpty ?? String($0.email.split(separator: "@").first ?? "") }
                let more = c.pending > track.pending.count ? " +\(c.pending - track.pending.count)" : ""
                (Text("Faltam").foregroundStyle(Theme.mutedForeground) + Text(verbatim: ": \(names.joined(separator: ", "))\(more)"))
                    .font(.inter(.subheadline)).lineLimit(1)
                    .padding(.horizontal, 12).padding(.top, 8)
            }
            Divider().padding(.top, 12)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    allButton
                    actions(pending: c.pending)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) { allButton; Spacer(minLength: 0) }
                    HStack(spacing: 4) { actions(pending: c.pending) }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(Theme.muted.opacity(0.4))
            if let nextAt, closedAt == nil { nudgeLine(nextAt).padding(.horizontal, 12).padding(.bottom, 6) }
            if let error {
                Text(verbatim: error).font(.inter(.caption)).foregroundStyle(Theme.destructive)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Comunicado: \(track.title)"))
        .accessibilityIdentifier(A11y.Room.broadcastTrack(track.id))
        .sheet(isPresented: $panel) {
            BroadcastPanelView(track: track, api: api, closedAt: closedAt, open: { book, thread in
                panel = false
                open(book, thread)
            }) { pending in actions(pending: pending, inPanel: true) }
        }
        .confirmationDialog("Encerrar o comunicado?", isPresented: $closing, titleVisibility: .visible) {
            Button("Encerrar", role: .destructive) { Task { await close() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Ninguém mais recebe nem é lembrado, e os pendentes saem de “Esperam por você”. As threads continuam.")
        }
        .task(id: nextAt) {
            guard let nextAt else { return }
            let wait = min(60_000, max(1000, nextAt - Date().timeIntervalSince1970 * 1000))
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000))
            now = Date().timeIntervalSince1970 * 1000
        }
    }

    private func headLine(total: Int) -> String {
        [total == 1 ? String(localized: "1 pessoa") : String(localized: "\(total) pessoas"),
         track.due.map { String(localized: "prazo \(Broadcast.dueLabel($0))") } ?? "",
         String(localized: "enviado \(BroadcastTrack.when(track.created_at))")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func countLine(_ c: BroadcastTrack.Counts) -> String {
        [String(localized: "leram \(c.read)"), String(localized: "responderam \(c.replied)"),
         c.queued > 0 ? String(localized: "enviando \(c.queued)") : "",
         c.failed > 0 ? String(localized: "não entregue \(c.failed)") : "",
         c.dismissed > 0 ? String(localized: "dispensados \(c.dismissed)") : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var allButton: some View {
        Button { panel = true } label: { Label("Ver todos", systemImage: "person.2").font(.inter(.footnote).weight(.semibold)) }
            .buttonStyle(.borderless)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .accessibilityIdentifier(A11y.Room.broadcastTrackAll)
    }

    /// "Lembrar pendentes" and "Encerrar", on the card and in "Ver todos"; once closed, "Encerrado <quando>".
    @ViewBuilder private func actions(pending: Int, inPanel: Bool = false) -> some View {
        if let closedAt {
            Label("Encerrado \(BroadcastTrack.when(closedAt))", systemImage: "stop.circle")
                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, 6)
                .accessibilityIdentifier(A11y.Room.broadcastTrackClosed)
        } else {
            Button { Task { await nudge(pending) } } label: {
                Label(pending == 1 ? String(localized: "Lembrar 1 pendente") : String(localized: "Lembrar \(pending) pendentes"),
                      systemImage: "bell").font(.inter(.footnote))
            }
            .buttonStyle(.borderless)
            .disabled(nudgeBusy || nextAt != nil || pending == 0)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .accessibilityIdentifier(A11y.Room.broadcastTrackNudge)
            if inPanel, let nextAt { nudgeLine(nextAt) }
            Spacer(minLength: 0)
            Button { closing = true } label: { Label("Encerrar", systemImage: "stop.circle").font(.inter(.footnote)) }
                .buttonStyle(.borderless)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .accessibilityIdentifier(A11y.Room.broadcastTrackClose)
        }
    }

    private func nudgeLine(_ nextAt: Double) -> some View {
        let when = BroadcastTrack.when(nextAt)
        return Text(nudged != nil ? String(localized: "Lembrete enviado. De novo \(when)") : String(localized: "Lembrar de novo \(when)"))
            .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
    }

    private func nudge(_ pending: Int) async {
        guard !nudgeBusy, closedAt == nil, nextAt == nil, pending > 0 else { return }
        nudgeBusy = true
        error = nil
        defer { nudgeBusy = false }
        if HomeModel.usesSampleData {
            nudged = pending
            nudgeAt = Date().timeIntervalSince1970 * 1000 + BroadcastTrack.nudgeMS
        } else {
            do {
                let out = try await api.broadcastNudge(track.id)
                nudged = out.nudged
                nudgeAt = out.next_at
            } catch let failure as APIError where failure.status == 429 {
                // Too soon: the broadcast says when it works again.
                nudgeAt = (try? await api.broadcastDetail(track.id))?.broadcast.nudge_next_at
            } catch {
                self.error = (error as? APIError)?.message.nonEmpty ?? String(localized: "Não deu certo. Tente de novo.")
            }
        }
        now = Date().timeIntervalSince1970 * 1000
    }

    private func close() async {
        guard !closeBusy else { return }
        closeBusy = true
        defer { closeBusy = false }
        do {
            if !HomeModel.usesSampleData { try await api.broadcastClose(track.id) }
            closedHere = Date().timeIntervalSince1970 * 1000
        } catch {
            self.error = (error as? APIError)?.message.nonEmpty ?? String(localized: "Não deu certo. Tente de novo.")
        }
    }
}

/// "Ver todos" of a broadcast's tracking card (web broadcasts/BroadcastPanel.svelte): one row per person with their
/// face, name, state and time, and their last reply. Filters Pendentes, Feitos, Com resposta (and "Fora da conta" when
/// anyone was dismissed or not delivered). A row opens the person's thread in your DM with them. "Dispensar" takes one
/// person out of the count, with "Desfazer". It reads GET /api/broadcasts/:id when it opens and on each change of the
/// card (`rev`).
struct BroadcastPanelView<Footer: View>: View {
    let track: BroadcastTrack
    let api: ChatAPI
    let closedAt: Double?
    let open: (_ book: String, _ thread: String) -> Void
    @ViewBuilder let footer: (_ pending: Int) -> Footer

    @Environment(\.dismiss) private var dismissSheet
    @State private var detail: BroadcastDetail?
    @State private var loadError: String?
    @State private var filter: BroadcastDetail.Filter?
    @State private var busy: String?
    @State private var undo: (email: String, name: String)?
    @State private var rowError: String?
    @State private var opened = false

    var body: some View {
        let rows = detail?.recipients ?? []
        let shown = filter ?? BroadcastDetail.first(rows)
        let list = rows.filter { BroadcastDetail.isIn($0, shown) }
        let closed = detail?.broadcast.closed_at ?? closedAt
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(BroadcastDetail.Filter.allCases) { f in
                            if f != .out || rows.contains(where: { BroadcastDetail.isIn($0, .out) }) {
                                Button { filter = f } label: {
                                    Text(label(f)).font(.inter(.footnote).weight(shown == f ? .semibold : .regular))
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Capsule().fill(shown == f ? Theme.foreground.opacity(0.12) : Theme.muted))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(shown == f ? .isSelected : [])
                                .accessibilityIdentifier(A11y.Room.broadcastFilter(f.rawValue))
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                if detail == nil, let loadError {
                    Text(verbatim: loadError).font(.inter(.footnote)).foregroundStyle(Theme.destructive).padding(16)
                } else if detail == nil {
                    HStack(spacing: 8) { ProgressView(); Text("Carregando…") }.padding(16)
                } else if list.isEmpty {
                    Text(empty(shown)).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground).padding(16)
                        .accessibilityIdentifier(A11y.Room.broadcastEmpty)
                } else {
                    List(list) { person in row(person, closed: closed) }
                        .listStyle(.plain)
                }
                Spacer(minLength: 0)
                if let undo {
                    HStack {
                        Text("\(undo.name) saiu da conta: sem lembrete e sem pendência.").font(.inter(.footnote))
                        Button("Desfazer") { Task { await dismiss(undo.email, undo.name, back: true) } }
                            .font(.inter(.footnote).weight(.semibold))
                            .accessibilityIdentifier(A11y.Room.broadcastUndismissUndo)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                }
                if let rowError {
                    Text(verbatim: rowError).font(.inter(.caption)).foregroundStyle(Theme.destructive).padding(.horizontal, 16)
                }
                Divider()
                HStack(spacing: 4) { footer(detail.map { $0.recipients.filter { $0.status == "pending" }.count } ?? track.counts.pending) }
                    .padding(.horizontal, 10).padding(.vertical, 8)
            }
            .navigationTitle(Text("Comunicado: \(track.title)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismissSheet() } }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Text(verbatim: description).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 4)
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier(A11y.Room.broadcastPanel)
        .task(id: track.rev) { await load() }
    }

    private var description: String {
        [track.total == 1 ? String(localized: "1 pessoa") : String(localized: "\(track.total) pessoas"),
         track.due.map { String(localized: "prazo \(Broadcast.dueLabel($0))") } ?? "",
         String(localized: "enviado \(BroadcastTrack.when(track.created_at))")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func label(_ f: BroadcastDetail.Filter) -> String {
        switch f {
        case .pending: String(localized: "Pendentes")
        case .done: track.mode == "ack" ? String(localized: "Cientes") : String(localized: "Feitos")
        case .replied: String(localized: "Com resposta")
        case .out: String(localized: "Fora da conta")
        }
    }

    private func empty(_ f: BroadcastDetail.Filter) -> String {
        switch f {
        case .pending: String(localized: "Ninguém pendente.")
        case .done: String(localized: "Ninguém marcou ainda.")
        case .replied: String(localized: "Ninguém respondeu ainda.")
        case .out: String(localized: "Ninguém fora da conta.")
        }
    }

    private func row(_ person: BroadcastDetail.Recipient, closed: Double?) -> some View {
        let name = person.name?.nonEmpty ?? person.email
        return HStack(spacing: 8) {
            Button {
                if let book = person.book_id, let thread = person.thread { open(book, thread) }
            } label: {
                HStack(spacing: 10) {
                    Avatar(email: person.email, name: name, photoVersion: person.avatar, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: name).font(.inter(.subheadline)).lineLimit(1)
                        Text(verbatim: BroadcastDetail.state(person, mode: track.mode)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                        if let reply = person.last_reply {
                            Label { Text(verbatim: "“\(reply)”").lineLimit(1) } icon: { Image(systemName: "arrow.turn.down.right") }
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(person.book_id == nil || person.thread == nil)
            .accessibilityIdentifier(A11y.Room.broadcastPerson(person.email))
            if closed == nil, person.status == "pending" || person.status == "queued" {
                Button { Task { await dismiss(person.email, name, back: false) } } label: { Image(systemName: "person.badge.minus") }
                    .buttonStyle(.borderless)
                    .disabled(busy == person.email)
                    .accessibilityLabel(Text("Dispensar \(name)"))
                    .accessibilityIdentifier(A11y.Room.broadcastDismiss(person.email))
            } else if closed == nil, person.status == "dismissed" {
                Button("Trazer de volta") { Task { await dismiss(person.email, name, back: true) } }
                    .font(.inter(.caption)).buttonStyle(.borderless)
                    .disabled(busy == person.email)
            }
        }
    }

    private func load() async {
        if HomeModel.usesSampleData { detail = detail ?? BroadcastDetail.sample(track); return }
        let first = !opened
        opened = true
        do {
            detail = try await api.broadcastDetail(track.id, fromPanel: first)
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.message.nonEmpty ?? String(localized: "Não deu certo. Tente de novo.")
        }
    }

    /// "Dispensar" (and "Desfazer"): the row changes at once; the card follows from the server.
    private func dismiss(_ email: String, _ name: String, back: Bool) async {
        guard busy == nil else { return }
        busy = email
        rowError = nil
        defer { busy = nil }
        do {
            if !HomeModel.usesSampleData { try await api.broadcastDismiss(track.id, email: email, undo: back) }
            detail?.recipients = (detail?.recipients ?? []).map { row in
                guard row.email == email else { return row }
                var copy = row
                copy.status = back ? (row.done_at != nil ? "done" : row.book_id != nil ? "pending" : "queued") : "dismissed"
                return copy
            }
            undo = back ? nil : (email, name)
        } catch {
            rowError = (error as? APIError)?.message.nonEmpty ?? String(localized: "Não deu certo. Tente de novo.")
        }
    }
}

extension String {
    /// The string, or nil when it is empty.
    var nonEmpty: String? { isEmpty ? nil : self }
}
