import SwiftUI

// "Novo comunicado" (decocms/chat web/features/broadcasts/BroadcastComposer.svelte): one message to a group, where each
// person gets their own thread in the DM with you and marks it done. Two steps, as on the web:
//   1. Para: your company's domains, rooms you are in and people. The server resolves the list as you pick
//      (POST /api/broadcasts/preview): the count, each person with why they are in it (a remove button each), and who
//      is left out and why.
//   2. Mensagem: title, text, Feito or Ciente, an optional due day. "Enviar" waits 5 s with "Desfazer", then sends
//      once: the draft's client_id makes a retry return the first broadcast. Sent, its thread in your smart Inbox opens.

/// Who a broadcast goes to (shared/schemas.ts BroadcastAudience).
struct BroadcastAudience: Equatable {
    struct Room: Equatable, Identifiable { let id: String; let title: String }
    var people: [Me.Person] = []
    var domains: [String] = []
    var rooms: [Room] = []
    var exclude: [String] = []

    var isEmpty: Bool { people.isEmpty && domains.isEmpty && rooms.isEmpty }

    var json: [String: Any] {
        ["people": people.map(\.email), "domains": domains, "rooms": rooms.map(\.id), "exclude": exclude]
    }
}

/// POST /api/broadcasts/preview (shared/schemas.ts BroadcastPreviewResult).
struct BroadcastPreview: Decodable, Equatable {
    struct Person: Decodable, Equatable, Identifiable {
        let email: String
        let name: String?
        let avatar: Double?
        let via: [String]
        var id: String { email }
    }

    struct Excluded: Decodable, Equatable, Identifiable {
        let email: String
        let name: String?
        let reason: String
        var id: String { email }
    }

    let count: Int
    let max: Int
    let over: Bool
    let recipients: [Person]
    let excluded: [Excluded]
    let excluded_count: [String: Int]
}

/// POST /api/broadcasts (shared/schemas.ts BroadcastCreateResult).
struct BroadcastCreated: Decodable, Equatable {
    let id: String
    let total: Int
}

/// A broadcast's thread in the sender's smart Inbox (BroadcastSummary.tracker).
struct BroadcastTracker: Decodable, Equatable {
    let book_id: String
    let thread: String
}

/// The web's rules and words for the create screen (web/features/broadcasts/model.ts, shared/broadcast.ts).
enum BroadcastDraft {
    /// shared/broadcast.ts
    static let maxPeople = 200
    static let dayMax = 10
    static let titleMax = 200
    static let bodyMax = 4000
    static let undoSeconds = 5.0
    static let excludedReasons = ["self", "bot", "removed", "no_account", "out_of_reach"]

    /// The rooms you can name: not a DM, a smart Inbox or a chat channel (web audienceRooms).
    static func rooms(_ me: Me?) -> [BroadcastAudience.Room] {
        (me?.books ?? []).filter { !$0.isDM && !$0.isOfficialChat }
            .map { .init(id: $0.id, title: $0.title.trimmingCharacters(in: .whitespaces).isEmpty ? $0.id : $0.title) }
    }

    /// Every word of `query` is in `text`, accents and case ignored (web matches).
    static func matches(_ text: String, _ query: String) -> Bool {
        let hay = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains($0) }
    }

    /// The people the app knows first, then the server's, each once, without the picked ones and without you (web
    /// mergePeople).
    static func merge(_ local: [Me.Person], _ server: [Me.Person], picked: [String], me: String, max: Int = 8) -> [Me.Person] {
        var seen = Set(picked.map { $0.lowercased() } + [me.lowercased()])
        var out: [Me.Person] = []
        for person in local + server where seen.insert(person.email.lowercased()).inserted {
            out.append(person)
            if out.count == max { break }
        }
        return out
    }

    /// What put a person in the list (web viaLabel).
    static func via(_ via: [String], rooms: [BroadcastAudience.Room]) -> String {
        via.compactMap { v -> String? in
            if v == "manual" { return String(localized: "escolhido por você") }
            if v.hasPrefix("domain:") { return "@" + v.dropFirst(7) }
            if v.hasPrefix("room:") {
                let id = String(v.dropFirst(5))
                return rooms.first { $0.id == id }?.title ?? String(localized: "uma sala")
            }
            return nil
        }.joined(separator: " · ")
    }

    /// Why someone was left out (web excludedLabel).
    static func excludedLabel(_ reason: String) -> String {
        switch reason {
        case "self": String(localized: "você")
        case "bot": String(localized: "bot ou agent")
        case "removed": String(localized: "removido por você")
        case "no_account": String(localized: "sem conta")
        default: String(localized: "fora do seu alcance")
        }
    }

    /// "Excluídos (4): você · 2 fora do seu alcance · 1 removido por você" (web excludedSummary); "" when nobody.
    static func excludedSummary(_ counts: [String: Int]) -> String {
        let parts = excludedReasons.compactMap { reason -> String? in
            guard let n = counts[reason], n > 0 else { return nil }
            return reason == "self" ? excludedLabel(reason) : "\(n) \(excludedLabel(reason))"
        }
        let total = counts.values.reduce(0, +)
        return total == 0 ? "" : String(localized: "Excluídos (\(total))") + ": " + parts.joined(separator: " · ")
    }

    /// A day as YYYY-MM-DD in this device's calendar (web today).
    static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// The create screen's draft: it stays while the sheet is closed, until it is sent (web BroadcastComposer, drawn once
/// for the whole app, keeps it the same way). One per account, for as long as the app runs.
struct BroadcastSavedDraft: Equatable {
    var writing = false
    var audience = BroadcastAudience()
    var title = ""
    var text = ""
    var mode = "done"
    var hasDue = false
    var due = Date()
    /// One id per draft: a retry of the same send gets the first broadcast.
    var clientID = UUID().uuidString

    @MainActor private static var byAccount: [String: BroadcastSavedDraft] = [:]
    @MainActor static func load(_ account: String) -> BroadcastSavedDraft { byAccount[account] ?? .init() }
    @MainActor static func save(_ draft: BroadcastSavedDraft?, _ account: String) { byAccount[account] = draft }
}

struct BroadcastComposerSheet: View {
    let model: HomeModel
    /// "Comunicado para a sala" (a room's menu): the room it was opened from, its chip already in the draft.
    let room: BroadcastAudience.Room?
    /// Sent: the broadcast's thread in your smart Inbox.
    let opened: (RoomLink) -> Void

    private enum Step { case audience, write }
    @State private var step: Step
    @State private var audience: BroadcastAudience
    @State private var title: String
    @State private var text: String
    @State private var mode: String
    @State private var hasDue: Bool
    @State private var due: Date
    /// One id per draft: a retry of the same send gets the first broadcast.
    @State private var clientID: String

    init(model: HomeModel, room: BroadcastAudience.Room? = nil, opened: @escaping (RoomLink) -> Void) {
        self.model = model
        self.room = room
        self.opened = opened
        var draft = BroadcastSavedDraft.load(model.me?.email ?? "")
        // The room's chip joins the draft, once (web broadcastComposerRoom).
        if let room {
            draft.writing = false
            if !draft.audience.rooms.contains(where: { $0.id == room.id }) { draft.audience.rooms.append(room) }
        }
        _step = State(initialValue: draft.writing ? .write : .audience)
        _audience = State(initialValue: draft.audience)
        _title = State(initialValue: draft.title)
        _text = State(initialValue: draft.text)
        _mode = State(initialValue: draft.mode)
        _hasDue = State(initialValue: draft.hasDue)
        _due = State(initialValue: draft.due)
        _clientID = State(initialValue: draft.clientID)
    }

    private var account: String { model.me?.email ?? "" }
    private var draft: BroadcastSavedDraft {
        .init(writing: step == .write, audience: audience, title: title, text: text, mode: mode, hasDue: hasDue, due: due,
              clientID: clientID)
    }

    @State private var query = ""
    @State private var domains: [String] = []
    @State private var found: [Me.Person] = []
    @State private var preview: BroadcastPreview?
    @State private var previewError: String?
    @State private var previewBusy = false

    @State private var sendAt: Date?
    /// The 5 s wait, then the request: its own task, so the countdown's end does not cancel the send.
    @State private var pending: Task<Void, Never>?
    @State private var sending = false
    @State private var sendError: String?
    @Environment(\.dismiss) private var dismiss

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }
    private var allRooms: [BroadcastAudience.Room] { BroadcastDraft.rooms(model.me) }
    private var count: Int { preview?.count ?? 0 }
    private var over: Bool { preview?.over ?? false }
    private var locked: Bool { sendAt != nil || sending }
    private var ready: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && count > 0 && !over
    }

    private var people: [Me.Person] {
        guard !typed.isEmpty else { return [] }
        let local = (model.me?.people ?? []).filter { BroadcastDraft.matches("\($0.name ?? "") \($0.email)", typed) }
        return BroadcastDraft.merge(local, found, picked: audience.people.map(\.email), me: model.me?.email ?? "")
    }

    private var roomHits: [BroadcastAudience.Room] {
        Array(allRooms.filter { room in
            !audience.rooms.contains { $0.id == room.id } && (typed.isEmpty || BroadcastDraft.matches(room.title, typed))
        }.prefix(typed.isEmpty ? 3 : 4))
    }

    private var domainHits: [String] {
        domains.filter { !audience.domains.contains($0) && (typed.isEmpty || BroadcastDraft.matches("@\($0)", typed)) }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .audience: audienceForm
                case .write: writeForm
                }
            }
            .navigationTitle("Novo comunicado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(locked)
        .accessibilityIdentifier(A11y.Home.broadcastComposer)
        // Your company's domains, once per opening (the server counts it as the screen being opened, and from where).
        .task { domains = (try? await model.api.broadcastDomains(from: room == nil ? nil : "room")) ?? [] }
        // The draft stays until it is sent.
        .onAppear { BroadcastSavedDraft.save(draft, account) }
        .onChange(of: draft) { _, value in BroadcastSavedDraft.save(value, account) }
        // The server's people search, past the 200 of /api/me: 250 ms after the last key, two characters at least.
        .task(id: typed) {
            let q = typed
            guard q.count >= 2 else { found = []; return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let result = try? await model.api.broadcastPeople(q), q == typed else { return }
            found = result
        }
        // The live list, 300 ms after the last change.
        .task(id: audience) {
            guard !audience.isEmpty else { preview = nil; previewError = nil; previewBusy = false; return }
            previewBusy = true
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let result = try await model.api.broadcastPreview(audience)
                guard !Task.isCancelled else { return }
                preview = result
                previewError = nil
            } catch {
                guard !Task.isCancelled else { return }
                preview = nil
                previewError = ErrorText.say(error, String(localized: "Não deu para contar as pessoas."), context: "broadcast.preview")
            }
            previewBusy = false
        }
        // Closing the sheet during the 5 s is "Desfazer".
        .onDisappear { undo() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        switch step {
        case .audience:
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Escrever") { step = .write }
                    .disabled(preview == nil || count == 0 || over || previewBusy)
                    .accessibilityIdentifier(A11y.Home.broadcastNext)
            }
        case .write:
            ToolbarItem(placement: .cancellationAction) {
                Button { step = .audience } label: { Label("Voltar", image: "Icon-chevron-left") }
                    .disabled(locked)
            }
        }
    }

    // MARK: Para

    private var audienceForm: some View {
        Form {
            Section {
                if !audience.isEmpty { chips }
                TextField("Buscar pessoas, salas ou @domínio", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(addFirst)
                    .accessibilityIdentifier(A11y.Home.broadcastSearch)
                ForEach(domainHits, id: \.self) { domain in
                    suggestion("Todos de @\(domain)", detail: "sua empresa", icon: "globe-01") { addDomain(domain) }
                }
                ForEach(roomHits) { room in
                    suggestion("Sala: \(room.title)", detail: "membros", icon: "hash-02") { addRoom(room) }
                }
                ForEach(people) { person in
                    Button { addPerson(person) } label: {
                        HStack(spacing: 10) {
                            Avatar(email: person.email, name: person.name ?? person.email, photoVersion: person.avatar, size: 30)
                            VStack(alignment: .leading) {
                                Text(person.name ?? person.email).foregroundStyle(Theme.foreground).lineLimit(1)
                                Text(person.email).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                            }
                        }
                    }
                    .accessibilityIdentifier(A11y.Home.broadcastAddPerson(person.email))
                }
                if !typed.isEmpty, people.isEmpty, roomHits.isEmpty, domainHits.isEmpty {
                    Text(typed.count < 2 ? "Digite mais uma letra" : "Ninguém que você pode chamar na DM com esse nome")
                        .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
            } header: {
                Text("Para")
            } footer: {
                Text("Cada pessoa recebe uma thread na DM com você e marca quando fizer.")
            }
            recipientsSection
        }
    }

    private func suggestion(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                DecoIcon(icon, size: IconSize.md).frame(width: 30).foregroundStyle(Theme.mutedForeground)
                Text(title).foregroundStyle(Theme.foreground).lineLimit(1)
                Spacer(minLength: 8)
                Text(detail).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
    }

    /// The picked domains, rooms and people; a tap takes one out.
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(audience.domains, id: \.self) { domain in
                    chip(String(localized: "Todos de @\(domain)")) { audience.domains.removeAll { $0 == domain } }
                }
                ForEach(audience.rooms) { room in
                    chip(String(localized: "Sala: \(room.title)")) { audience.rooms.removeAll { $0.id == room.id } }
                }
                ForEach(audience.people) { person in
                    chip(person.name ?? person.email) { audience.people.removeAll { $0.email == person.email } }
                }
            }
        }
        .accessibilityIdentifier(A11y.Home.broadcastChips)
    }

    private func chip(_ label: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(label).lineLimit(1)
                DecoIcon("x", size: 12).font(.inter(.caption2).weight(.bold))
            }
            .font(.inter(.subheadline).weight(.medium))
            .padding(.horizontal, 10).frame(height: 30)
            .background(Capsule().fill(Theme.muted))
            .foregroundStyle(Theme.foreground)
        }
        .buttonStyle(.borderless)
        .disabled(locked)
        .accessibilityLabel(String(localized: "Tirar \(label)"))
    }

    /// Quem recebe: the count, the people (each with a remove button) and who is left out.
    @ViewBuilder private var recipientsSection: some View {
        Section {
            if let preview {
                ForEach(preview.recipients) { person in
                    HStack(spacing: 10) {
                        Avatar(email: person.email, name: person.name ?? person.email, photoVersion: person.avatar, size: 30)
                        VStack(alignment: .leading) {
                            Text(person.name ?? person.email).foregroundStyle(Theme.foreground).lineLimit(1)
                            Text(BroadcastDraft.via(person.via, rooms: allRooms + audience.rooms))
                                .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Button { exclude(person.email) } label: {
                            Image(systemName: "person.badge.minus").foregroundStyle(Theme.mutedForeground)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(String(localized: "Tirar \(person.name ?? person.email) da lista"))
                    }
                }
                if preview.count > preview.recipients.count {
                    Text("e mais \(preview.count - preview.recipients.count)")
                        .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
                let summary = BroadcastDraft.excludedSummary(preview.excluded_count)
                if !summary.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(summary)
                        ForEach(preview.excluded.filter { $0.reason != "self" }) { person in
                            HStack {
                                Text("\(person.name ?? person.email) · \(BroadcastDraft.excludedLabel(person.reason))")
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if person.reason == "removed" {
                                    Button("Desfazer") { audience.exclude.removeAll { $0 == person.email } }
                                        .buttonStyle(.borderless).font(.inter(.footnote).weight(.medium))
                                }
                            }
                        }
                    }
                    .font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Home.broadcastExcluded)
                }
            }
        } header: {
            HStack {
                Group {
                    if audience.isEmpty { Text("Ninguém escolhido ainda") }
                    else if preview != nil { Text(count == 1 ? String(localized: "1 pessoa") : String(localized: "\(count) pessoas")) }
                    else { Text(" ") }
                }
                .accessibilityIdentifier(A11y.Home.broadcastCount)
                Spacer()
                if previewBusy { Spinner() }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("No máximo \(BroadcastDraft.maxPeople) pessoas por comunicado e \(BroadcastDraft.dayMax) comunicados por dia. Só quem você já pode chamar na DM.")
                if let previewError { Text(verbatim: previewError).foregroundStyle(Theme.destructive) }
                if over {
                    Text("São \(count) pessoas: o máximo é \(BroadcastDraft.maxPeople). Tire uma regra ou algumas pessoas.")
                        .foregroundStyle(Theme.destructive)
                }
            }
        }
    }

    // MARK: Mensagem

    private var writeForm: some View {
        Form {
            Section("Título") {
                TextField("Ex.: Ligar o 2FA até sexta", text: $title)
                    .onChange(of: title) { _, value in
                        if value.count > BroadcastDraft.titleMax { title = String(value.prefix(BroadcastDraft.titleMax)) }
                    }
                    .accessibilityIdentifier(A11y.Home.broadcastTitle)
            }
            Section("Mensagem") {
                TextField("O que cada pessoa precisa saber ou fazer", text: $text, axis: .vertical)
                    .lineLimit(5 ... 12)
                    .onChange(of: text) { _, value in
                        if value.count > BroadcastDraft.bodyMax { text = String(value.prefix(BroadcastDraft.bodyMax)) }
                    }
                    .accessibilityIdentifier(A11y.Home.broadcastBody)
            }
            Section {
                Picker("O que cada pessoa marca", selection: $mode) {
                    Text("Feito").tag("done")
                    Text("Ciente").tag("ack")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(A11y.Home.broadcastMode)
                Toggle("Prazo (opcional)", isOn: $hasDue)
                    .accessibilityIdentifier(A11y.Home.broadcastDue)
                if hasDue {
                    DatePicker("Prazo", selection: $due, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                }
            } footer: {
                Text(mode == "ack" ? String(localized: "Cada pessoa confirma com Ciente que leu.")
                    : String(localized: "Cada pessoa marca Feito quando terminar."))
                    + Text(" ")
                    + Text("Cada uma recebe na DM com você e é avisada uma vez. As respostas ficam só entre vocês dois.")
            }
            .disabled(locked)
            Section {
                if let sendAt {
                    TimelineView(.periodic(from: .now, by: 0.25)) { context in
                        HStack {
                            let left = max(1, Int(ceil(sendAt.timeIntervalSince(context.date))))
                            Text("Enviando para \(count) pessoas em \(left) s")
                            Spacer()
                            Button("Desfazer") { undo() }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier(A11y.Home.broadcastUndo)
                        }
                    }
                } else {
                    Button(action: startSend) {
                        HStack {
                            Text(count == 1 ? String(localized: "Enviar para 1 pessoa") : String(localized: "Enviar para \(count) pessoas"))
                                .font(.inter(.body).weight(.semibold))
                            Spacer()
                            if sending { Spinner() }
                        }
                    }
                    .disabled(!ready || sending)
                    .accessibilityIdentifier(A11y.Home.broadcastSend)
                }
                if let sendError { Text(verbatim: sendError).foregroundStyle(Theme.destructive) }
            }
        }
    }

    // MARK: Actions

    private func addPerson(_ person: Me.Person) {
        audience.people.append(person)
        audience.exclude.removeAll { $0 == person.email }
        query = ""
    }

    private func addRoom(_ room: BroadcastAudience.Room) { audience.rooms.append(room); query = "" }
    private func addDomain(_ domain: String) { audience.domains.append(domain); query = "" }

    /// Return picks the first suggestion: a person, else a room, else a domain.
    private func addFirst() {
        if let person = people.first { addPerson(person) }
        else if !typed.isEmpty, let room = roomHits.first { addRoom(room) }
        else if !typed.isEmpty, let domain = domainHits.first { addDomain(domain) }
    }

    private func exclude(_ email: String) {
        if !audience.exclude.contains(email) { audience.exclude.append(email) }
    }

    private func startSend() {
        guard ready, sendAt == nil, !sending else { return }
        sendError = nil
        sendAt = Date().addingTimeInterval(BroadcastDraft.undoSeconds)
        pending = Task { @MainActor in
            try? await Task.sleep(for: .seconds(BroadcastDraft.undoSeconds))
            guard !Task.isCancelled else { return }
            sendAt = nil
            await send()
        }
    }

    /// "Desfazer": nothing is sent.
    private func undo() {
        guard sendAt != nil else { return }
        pending?.cancel()
        pending = nil
        sendAt = nil
    }

    /// Sent: a new, empty draft (web reset).
    private func reset() {
        step = .audience
        audience = BroadcastAudience()
        title = ""
        text = ""
        query = ""
        mode = "done"
        hasDue = false
        due = Date()
        preview = nil
        clientID = UUID().uuidString
        BroadcastSavedDraft.save(nil, account)
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            let created = try await model.api.sendBroadcast(
                clientID: clientID,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: text.trimmingCharacters(in: .whitespacesAndNewlines),
                mode: mode, due: hasDue ? BroadcastDraft.day(due) : nil, audience: audience)
            reset()
            // Its thread in your smart Inbox opens; nothing opens when the read fails (web openSentBroadcast).
            let tracker = try? await model.api.broadcastTracker(created.id)
            dismiss()
            if let tracker { opened(RoomLink(roomID: tracker.book_id, thread: tracker.thread)) }
        } catch {
            sendError = ErrorText.say(error, String(localized: "Comunicado não enviado."), context: "broadcast.send")
        }
    }
}
