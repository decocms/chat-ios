import Charts
import SwiftUI
import WebKit

/// chat-interactive.choices: the agent's options. Only its human answers; a
/// pick fills the reply, and the person sends it.
struct ChoicesView: View {
    let message: Message
    let choices: Choices
    let model: RoomModel

    var body: some View {
        let answer = model.answer(to: message)
        let picked = Set(answer?.text.components(separatedBy: " · ") ?? [])
        let canAnswer = model.canAnswer(message)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(choices.options, id: \.self) { option in
                Button {
                    // One click, no confirmation (web PermissionAsk.svelte select(), Gimenes #7427, #7430):
                    // Aprovar and Negar answer at once.
                    if message.isPermissionAsk { Task { await model.answerNow(option, to: message) } } else { model.pick(option, on: message) }
                } label: {
                    HStack {
                        Text(option).font(.inter(.subheadline).weight(.medium))
                        Spacer()
                        if picked.contains(option) { Image(systemName: "checkmark") }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(picked.contains(option) ? Theme.primary : Theme.muted))
                    .foregroundStyle(picked.contains(option) ? Theme.primaryForeground : Theme.foreground)
                }
                .buttonStyle(.plain)
                .disabled(!canAnswer || model.answerStates[message.id] == .sending)
                .accessibilityIdentifier(A11y.Interactive.option(message.id, option))
            }
            if canAnswer, !message.isPermissionAsk {
                Button("Outro…") { model.replyingTo = message; model.draft = "" }
                    .font(.inter(.caption)).accessibilityIdentifier(A11y.Interactive.other(message.id))
            }
            if answer != nil, !picked.isEmpty, !choices.options.contains(where: picked.contains) {
                Text("Outro").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
            AnswerStatusLine(model: model, message: message)
            if choices.closed == .terminal {
                Text("foi pro terminal").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            } else if !canAnswer, answer == nil {
                Text("esperando \(model.displayName(message.author))").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            }
        }
    }
}

/// The warnings standard's line under a card's or a permission's buttons (ds-aviso "Resposta a card ou permissão"):
/// "Enviando…" while the answer goes, "Não enviada · Tentar de novo" when it did not; nothing once the room took it.
struct AnswerStatusLine: View {
    let model: RoomModel
    let message: Message

    var body: some View {
        switch model.answerStates[message.id] {
        case .sending?:
            Text("Enviando…").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                .accessibilityIdentifier(A11y.Interactive.answerSending(message.id))
        case .notSent?:
            FailureLine(text: String(localized: "Não enviada"), id: A11y.Interactive.answerNotSent(message.id)) {
                Task { await model.retryAnswer(to: message.id) }
            }
        case nil:
            EmptyView()
        }
    }
}

/// chat-interactive.polls: options with counts and who voted; the author closes it.
struct PollView: View {
    let poll: Poll
    let model: RoomModel
    /// "Encerrar a votação?" is up (web PollView.svelte asks before poll.close).
    @State private var closing = false

    var body: some View {
        let total = max(1, poll.votes.map(\.count).reduce(0, +))
        VStack(alignment: .leading, spacing: 8) {
            Label(poll.question, image: "Icon-bar-chart-square-02").font(.inter(.subheadline).weight(.semibold))
            ForEach(Array(poll.options.enumerated()), id: \.offset) { i, option in
                let voters = poll.votes.indices.contains(i) ? poll.votes[i] : []
                let mine = model.me.map(voters.contains) ?? false
                HStack(alignment: .top, spacing: Spacing.md) {
                    Button { Task { await model.vote(poll, option: i) } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if poll.multi { CheckboxMark(checked: mine) } else { RadioMark(checked: mine) }
                                Text(option)
                                Spacer()
                                Text("\(voters.count)").monospacedDigit()
                            }
                            ProgressView(value: Double(voters.count), total: Double(total)).tint(Theme.special)
                        }
                        // The whole option takes the tap, the gap before the count too (a plain button only hits its ink).
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(poll.closed)
                    .accessibilityIdentifier(A11y.Interactive.vote(poll.id, i))
                    if !voters.isEmpty { PollVoters(option: option, voters: voters, model: model, id: A11y.Interactive.voters(poll.id, i)) }
                }
            }
            if poll.closed {
                Text("Votação encerrada").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            } else if poll.author == model.me || poll.author == "ai" {
                Button("Encerrar votação") { closing = true }.font(.inter(.caption))
                    .accessibilityIdentifier(A11y.Interactive.closePoll(poll.id))
                    .alert("Encerrar a votação?", isPresented: $closing) {
                        Button("Cancelar", role: .cancel) {}
                        Button("Confirmar") { Task { await model.closePoll(poll) } }
                            .accessibilityIdentifier(A11y.Interactive.confirmClosePoll)
                    }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}

/// Who voted for an option (web PollView.svelte): up to three faces and "+n"; a tap opens the hover card with the option,
/// its count and every voter.
private struct PollVoters: View {
    let option: String
    let voters: [String]
    let model: RoomModel
    let id: String

    var body: some View {
        HoverCard(label: Text("Quem votou em \(option)")) {
            HStack(spacing: -4) {
                ForEach(voters.prefix(3), id: \.self) { email in
                    Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 18)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 1.5))
                }
                if voters.count > 3 {
                    Text(verbatim: "+\(voters.count - 3)").font(.inter(size: 9, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 18, height: 18).background(Circle().fill(Theme.muted))
                        .overlay(Circle().stroke(Theme.card, lineWidth: 1.5))
                }
            }
            .padding(.top, 2)
        } content: {
            Text(verbatim: "\(option) · \(voters.count)").font(.inter(size: 14, weight: .medium)).padding(.bottom, Spacing.xs)
            ForEach(voters, id: \.self) { email in
                HStack(spacing: Spacing.md) {
                    Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 24)
                    Text(model.displayName(email))
                }
            }
        }
        .accessibilityIdentifier(id)
    }
}

/// chat-interactive.cards (+ card-charts, card-file-state): the web's card
/// catalog drawn natively. Buttons answer as replies; callTool stays off.
struct CardView: View {
    let message: Message
    let model: RoomModel
    let api: ChatAPI
    @State private var fileState: [String: Any] = [:]
    /// The card's own state (setState buttons): per viewer, in memory, never posted (web CardView `local`).
    @State private var local: [String: Any] = [:]
    @Environment(\.openURL) private var openURL
    @State private var fileLine: String?
    /// The card's file did not load: the failure, in the card (FailureLine).
    @State private var fileFailed: String?
    @State private var expanded: String?

    private var spec: CardSpec? { message.card.flatMap(CardSpec.parse) }

    var body: some View {
        if let spec {
            VStack(alignment: .leading, spacing: 8) {
                element(spec.root, spec)
                if let fileLine { Text(fileLine).font(.inter(.caption2)).foregroundStyle(Theme.mutedForeground) }
                if let fileFailed { FailureLine(text: fileFailed) { Task { await loadFile(spec) } } }
                AnswerStatusLine(model: model, message: message)
            }
            // Web CardView: up to 576 wide, the web's Card (radius 16, shadow-edge), 16 inside.
            .frame(maxWidth: 576 - 32, alignment: .leading)
            .decoCard(.tile)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Interactive.card(message.id))
            .task { await loadFile(spec) }
            .sheet(item: Binding(get: { expanded.map(Expanded.init) }, set: { expanded = $0?.id })) { item in
                NavigationStack { ScrollView { element(item.id, spec).padding() }.navigationTitle("Card") }
            }
        }
    }

    private struct Expanded: Identifiable { let id: String }

    private func value(_ raw: Any?, _ spec: CardSpec) -> Any? {
        spec.resolve(raw, state: fileState.merging(local) { _, new in new })
    }

    private func text(_ raw: Any?, _ spec: CardSpec) -> String {
        switch value(raw, spec) {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: ""
        }
    }

    private func numbers(_ raw: Any?, _ spec: CardSpec) -> [Double] {
        (value(raw, spec) as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
    }

    private func element(_ id: String, _ spec: CardSpec) -> AnyView {
        guard let node = spec.elements[id] else { return AnyView(EmptyView()) }
        let props = node.props
        let children = node.children.map { element($0, spec) }
        switch node.type {
        case "Card":
            return AnyView(VStack(alignment: .leading, spacing: 8) {
                if !text(props["title"], spec).isEmpty { Text(text(props["title"], spec)).font(.inter(.headline)) }
                if !text(props["subtitle"], spec).isEmpty {
                    Text(text(props["subtitle"], spec)).font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                }
                ForEach(children.indices, id: \.self) { children[$0] }
            })
        case "Section":
            return AnyView(VStack(alignment: .leading, spacing: 6) {
                if !text(props["title"], spec).isEmpty { Text(text(props["title"], spec)).font(.inter(.subheadline).weight(.semibold)) }
                ForEach(children.indices, id: \.self) { children[$0] }
            })
        case "Text":
            let style = props["style"] as? String
            return AnyView(Text(MarkdownBlock.inline(text(props["content"], spec)))
                .font(style == "code" ? .inter(.footnote, design: .monospaced) : style == "bold" ? .inter(.body).weight(.semibold) : .inter(.body))
                .foregroundStyle(style == "muted" ? Theme.mutedForeground : Theme.foreground))
        case "Fields":
            return AnyView(LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                                     alignment: .leading, spacing: 8) { ForEach(children.indices, id: \.self) { children[$0] } })
        case "Field", "Stat":
            return AnyView(VStack(alignment: .leading, spacing: 2) {
                Text(text(props["label"], spec)).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                Text(text(props["value"], spec)).font(.inter(.headline)).monospacedDigit()
                if !text(props["delta"], spec).isEmpty { Text(text(props["delta"], spec)).font(.inter(.caption2)) }
            })
        case "Table":
            let headers = (value(props["headers"], spec) as? [Any] ?? []).map { "\($0)" }
            let rows = (value(props["rows"], spec) as? [[Any]] ?? []).prefix(50).map { $0.map { "\($0)" } }
            return AnyView(ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow { ForEach(headers, id: \.self) { Text($0).font(.inter(.caption).weight(.semibold)) } }
                    Separator()
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow { ForEach(Array(row.enumerated()), id: \.offset) { Text($0.element).font(.inter(.caption)) } }
                    }
                }
            })
        case "Chart", "LineChart", "AreaChart", "BarChart", "Sparkline":
            return AnyView(chart(node, spec).frame(height: node.type == "Sparkline" ? 40 : 160)
                .onTapGesture { expanded = id }
                .accessibilityIdentifier(A11y.Interactive.chart(message.id)))
        case "Divider":
            return AnyView(Separator())
        case "Image":
            return AnyView(FileChip(file: Message.File(id: (text(props["url"], spec) as NSString).lastPathComponent,
                                                      name: text(props["alt"], spec), type: "image/png"), room: model.book.id) {})
        case "Actions":
            return AnyView(HStack { ForEach(children.indices, id: \.self) { children[$0] } })
        case "Button":
            let action = props["action"] as? [String: Any]
            let tone: DecoButtonStyle.Variant = props["style"] as? String == "danger" ? .destructive
                : props["style"] as? String == "primary" ? .primary : .outline
            // A button with an action that is not a reply (a webhook's setState, an agent's callTool): web CardView
            // `run` — setState changes the card's own state here; callTool does not run in the app.
            if let action, action["reply"] == nil {
                let label = text(props["label"], spec)
                return AnyView(Button {
                    if let changes = action["setState"] as? [String: Any] {
                        for (bind, value) in changes { local = CardSpec.setting(local, bind, value) }
                    }
                } label: { Text(label).multilineTextAlignment(.leading) }
                    .buttonStyle(.deco(tone)).controlSize(.small)
                    .disabled(action["callTool"] != nil)
                    .accessibilityIdentifier(A11y.Interactive.button(message.id, label)))
            }
            let answer = (action?["reply"] as? String) ?? (props["value"] as? String) ?? text(props["label"], spec)
            let off = action?["callTool"] != nil || action?["setState"] != nil
            return AnyView(Button(text(props["label"], spec)) { Task { await model.answerNow(answer, to: message) } }
                .buttonStyle(.deco(props["style"] as? String == "danger" ? .destructive : .primary))
                .controlSize(.small)
                .disabled(off || !model.canAnswer(message) || model.answerStates[message.id] == .sending)
                .accessibilityIdentifier(A11y.Interactive.button(message.id, text(props["label"], spec))))
        case "LinkButton":
            // web CardView: the same DS pill as the card's buttons (outline, primary with style "primary"), → for a link
            // inside the room (#m, #e), ↗ for a page outside; a long label wraps.
            let url = text(props["url"], spec)
            let label = text(props["label"], spec)
            return AnyView(Button { openURL(Self.link(url, room: model.book.id)) } label: {
                HStack(spacing: 6) {
                    Text(label).multilineTextAlignment(.leading)
                    DecoIcon(url.hasPrefix("#") ? "arrow-right" : "link-external-01", size: 14)
                }
            }
            .buttonStyle(.deco(props["style"] as? String == "primary" ? .primary : .outline)).controlSize(.small)
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier(A11y.Interactive.link(message.id, label)))
        case "List":
            return AnyView(VStack(alignment: .leading) { ForEach(children.indices, id: \.self) { children[$0] } })
        default:
            return AnyView(VStack(alignment: .leading) { ForEach(children.indices, id: \.self) { children[$0] } })
        }
    }

    private struct Point: Identifiable { let id = UUID(); let label: String; let value: Double; let series: String }

    @ViewBuilder private func chart(_ node: CardSpec.Element, _ spec: CardSpec) -> some View {
        let props = node.props
        let points: [Point] = {
            if let data = value(props["data"], spec) as? [[String: Any]] {
                return data.map { row in
                    let label = row["label"].map { "\($0)" } ?? ""
                    return Point(label: label, value: (row["value"] as? NSNumber)?.doubleValue ?? 0, series: "")
                }
            }
            if node.type == "Sparkline" {
                return numbers(props["values"], spec).enumerated().map { Point(label: "\($0.offset)", value: $0.element, series: "") }
            }
            let labels = (value(props["labels"], spec) as? [Any] ?? []).map { "\($0)" }
            let series = value(props["series"], spec) as? [[String: Any]] ?? []
            return series.flatMap { s in
                let name = (s["name"] ?? s["label"]).map { "\($0)" } ?? ""
                let values = (s["values"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
                return zip(labels, values).map { Point(label: $0, value: $1, series: name) }
            }
        }()
        let bar = node.type == "BarChart" || props["kind"] as? String == "bar"
        Chart(points) { point in
            if bar {
                BarMark(x: .value("x", point.label), y: .value("y", point.value)).foregroundStyle(by: .value("s", point.series))
            } else if node.type == "AreaChart" {
                AreaMark(x: .value("x", point.label), y: .value("y", point.value)).foregroundStyle(by: .value("s", point.series))
            } else {
                LineMark(x: .value("x", point.label), y: .value("y", point.value)).foregroundStyle(by: .value("s", point.series))
            }
        }
        .chartLegend(points.contains { !$0.series.isEmpty } ? .visible : .hidden)
        .chartXAxis(node.type == "Sparkline" ? .hidden : .automatic)
        .chartYAxis(node.type == "Sparkline" ? .hidden : .automatic)
    }

    /// card-file-state: a card bound to a room JSON file reads it and says when it changed.
    private func loadFile(_ spec: CardSpec) async {
        guard let name = spec.state["$file"] as? String else { return }
        let base = (name as NSString).lastPathComponent
        let candidates = [base, base.replacingOccurrences(of: "/", with: "_"), "data_" + base]
        guard let file = model.files.filter({ candidates.contains($0.name) }).max(by: { $0.ts < $1.ts }) else {
            fileLine = String(localized: "Carregando \(name)…")
            return
        }
        fileFailed = nil
        do {
            let data = HomeModel.usesSampleData ? Data("{}".utf8) : try await api.file(model.book.id, file.id)
            guard data.count <= 256_000, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw APIError(status: 0, message: String(localized: "não é um objeto JSON"))
            }
            fileState = object
            let ago = Date(timeIntervalSince1970: file.ts / 1000).formatted(.relative(presentation: .named))
            fileLine = String(localized: "Atualizado \(ago) · \(name)")
        } catch {
            // The warnings standard: the card is on screen, so its failure shows in it, with "Tentar de novo"; never
            // the error's raw text (it goes to the log).
            fileLine = nil
            fileFailed = ErrorText.say(error, String(localized: "Não deu para carregar o card."), context: "card file")
        }
    }

    static func link(_ raw: String, room: String) -> URL {
        if raw.hasPrefix("#m") || raw.hasPrefix("#e") || raw.hasPrefix("#doc") {
            let fragment = raw.dropFirst()
            if fragment.hasPrefix("e") { return URL(string: "https://chat.decocms.com/b/\(room)?t=\(fragment.dropFirst())")! }
            return URL(string: "https://chat.decocms.com/b/\(room)#\(fragment)")!
        }
        return URL(string: raw) ?? URL(string: "https://chat.decocms.com/b/\(room)")!
    }
}

/// The card JSON (shared/card.ts): elements by id, a root, optional state.
struct CardSpec {
    struct Element {
        let type: String
        let props: [String: Any]
        let children: [String]
    }

    let root: String
    let elements: [String: Element]
    let state: [String: Any]

    static func parse(_ json: String) -> CardSpec? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = object["root"] as? String,
              let raw = object["elements"] as? [String: [String: Any]] else { return nil }
        var elements: [String: Element] = [:]
        for (id, element) in raw {
            elements[id] = Element(type: element["type"] as? String ?? "", props: element["props"] as? [String: Any] ?? [:],
                                   children: element["children"] as? [String] ?? [])
        }
        return CardSpec(root: root, elements: elements, state: object["state"] as? [String: Any] ?? [:])
    }

    /// `state` with `value` at the JSON pointer `bind` ("/a/b"), its dictionaries made on the way (web setPtr).
    static func setting(_ state: [String: Any], _ bind: String, _ value: Any) -> [String: Any] {
        let keys = bind.split(separator: "/").map(String.init)
        func set(_ node: [String: Any], _ rest: ArraySlice<String>) -> [String: Any] {
            guard let key = rest.first else { return node }
            var node = node
            node[key] = rest.count == 1 ? value : set(node[key] as? [String: Any] ?? [:], rest.dropFirst())
            return node
        }
        return keys.isEmpty ? state : set(state, keys[...])
    }

    /// `{"$state": "/ptr"}` and `${/ptr}` templates, against the card's state
    /// merged with the bound file's.
    func resolve(_ raw: Any?, state extra: [String: Any]) -> Any? {
        let merged = state.merging(extra) { _, new in new }
        func pointer(_ path: String) -> Any? {
            path.split(separator: "/").reduce(merged as Any?) { node, key in
                if let dict = node as? [String: Any] { return dict[String(key)] }
                if let list = node as? [Any], let i = Int(key), list.indices.contains(i) { return list[i] }
                return nil
            }
        }
        if let dict = raw as? [String: Any], let path = dict["$state"] as? String { return pointer(path) }
        if let text = raw as? String, text.contains("${") {
            var out = text
            while let start = out.range(of: "${"), let end = out.range(of: "}", range: start.upperBound ..< out.endIndex) {
                let value = pointer(String(out[start.upperBound ..< end.lowerBound])).map { "\($0)" } ?? ""
                out.replaceSubrange(start.lowerBound ..< end.upperBound, with: value)
            }
            return out
        }
        return raw
    }
}

/// chat.receipts on the row under the message (chat.under-row, web MessageFooter.svelte + ReaderFace.svelte): up to
/// three faces of who saw it or got it, "+N" for the rest, at the right. A person's own face; an agent's tile in its
/// model's colour with its person's face on the corner. ✓✓ once a person saw it, ✓ when only agents read it or it was
/// only delivered (web MessageFooter `personRead`, decocms/chat#1627).
struct SeenFaces: View {
    let faces: [RoomModel.SeenFace]
    let model: RoomModel

    var body: some View {
        let readers = faces.filter { $0.read != nil }
        let read = readers.filter { $0.read == true }
        HStack(spacing: 4) {
            HStack(spacing: -5) {
                ForEach(faces.prefix(3), id: \.key) { face in
                    Group {
                        if face.person {
                            Avatar(email: face.email, name: model.displayName(face.email), photoVersion: model.avatars[face.email], size: 16)
                        } else {
                            AgentTile(via: face.kind, size: 16)
                                .overlay(alignment: .bottomLeading) {
                                    Avatar(email: face.email, name: model.displayName(face.email),
                                           photoVersion: model.avatars[face.email], size: 8)
                                        .overlay(Circle().stroke(Theme.background, lineWidth: 1))
                                        .offset(x: -2, y: 2)
                                }
                        }
                    }
                    .overlay(Circle().stroke(Theme.background, lineWidth: 1.5))
                }
            }
            if faces.count > 3 {
                Text(verbatim: "+\(faces.count - 3)").font(.inter(.caption2).weight(.medium)).foregroundStyle(Theme.mutedForeground)
            }
            // web MessageFooter `check`: after the faces, ✓✓ once a person saw it (an agent's read is its own face), ✓
            // otherwise.
            if !readers.isEmpty {
                Text(verbatim: read.contains(where: \.person) ? "✓✓" : "✓").font(.inter(size: 7, weight: .bold)).foregroundStyle(Theme.mutedForeground)
                    .frame(minWidth: 12, minHeight: 12).padding(.horizontal, 2)
                    .background(Capsule().fill(Theme.muted))
            }
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(readers: readers, read: read))
        .accessibilityIdentifier(A11y.Interactive.seen(faces.first?.email ?? ""))
    }

    /// web MessageFooter `label`: "Visto por Ana, Bia e claude de Ana" (who read it, people first), with "visto por 2 de
    /// 3" when some only got it; "Agents que olharam" when only agents passed by.
    private func label(readers: [RoomModel.SeenFace], read: [RoomModel.SeenFace]) -> Text {
        let list = ListFormatter.localizedString(byJoining: read.map { face in
            face.agent.map { model.agentLabel($0, of: face.email) } ?? model.displayName(face.email)
        })
        if readers.isEmpty { return Text("Agents que olharam") }
        // "Ana, Bia e claude de Ana" in the app's language.
        let count = read.count == readers.count ? Text("visto por \(read.count)") : Text("visto por \(read.count) de \(readers.count)")
        if read.isEmpty { return count }
        return read.count < readers.count ? Text("Visto por \(list)") + Text(verbatim: " · ") + count : Text("Visto por \(list)")
    }
}

/// chat.acks: who is on it, who finished. Under your own request an agent stopped on: "– X parou" with "Pedir de novo"
/// (or "Ligar X" when it is your agent and off here), web MessageFooter.svelte (decocms/chat feat/pedir-de-novo).
struct MessageFooter: View {
    let message: Message
    let model: RoomModel
    var api: ChatAPI? = nil
    /// One try at a time: the button waits for the room's answer; the room's copy of the reply then turns the line to
    /// "está fazendo isso" (RoomModel.ackStates).
    @State private var asking = false

    var body: some View {
        // Each minute again: a "doing" goes stale at 20 minutes, and an unanswered "Pedir de novo" turns back into
        // "parou" at 5 (RoomModel.resumeWait), with nothing new in the room to redraw the row.
        TimelineView(.everyMinute) { context in lines(now: context.date) }
    }

    private func lines(now: Date) -> some View {
        let states = model.footerStates(for: message, now: now)
        return VStack(alignment: .leading, spacing: 3) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(states.filter { $0.resume == nil }.enumerated()), id: \.offset) { _, state in
                    let ack = state.ack
                    let who = model.agentLabel(ack.name ?? ack.who, of: ack.email)
                    if state.kind == .blocked {
                        Text("⏸ \(who) espera você no terminal\(ack.note.map { ": \($0)" } ?? "")")
                    } else if state.kind == .doing {
                        HStack(spacing: 4) {
                            Spinner().controlSize(.mini)
                            Text("\(who) está fazendo isso · \(Date(timeIntervalSince1970: ack.ts / 1000), format: .relative(presentation: .named))")
                        }
                    }
                    // An agent that stopped or finished is a face in the row under the message (SeenFaces), not a line
                    // (web model.ts messageFooters `passed`, Valls: no "✓ claude-2 did it" line).
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(A11y.Interactive.footer(message.id))
            ForEach(Array(states.filter { $0.resume != nil }.enumerated()), id: \.offset) { _, state in
                resumeLine(state)
            }
        }
        .font(.inter(.caption2))
        .foregroundStyle(Theme.mutedForeground)
    }

    /// "– claude de Leo parou · há 25 min" (or "· sem resposta" after `RoomModel.resumeTries`), then its button.
    private func resumeLine(_ state: RoomModel.AckState) -> some View {
        let ack = state.ack
        let agent = ack.name ?? ack.who
        let who = model.agentLabel(agent, of: ack.email)
        let unanswered = (state.resume?.tries ?? 0) >= RoomModel.resumeTries
        return HStack(spacing: 6) {
            (Text("– \(who) parou") + Text(verbatim: " · ")
                + (unanswered ? Text("sem resposta")
                    : Text(Date(timeIntervalSince1970: ack.ts / 1000), format: .relative(presentation: .named))))
                .accessibilityIdentifier(A11y.Interactive.resumeLine(message.id, agent))
            if model.agentOff(ack) {
                Button("Ligar \(agent)") { Task { await turnOn(ack) } }
                    .buttonStyle(.deco(.outline)).controlSize(.mini)
                    .accessibilityIdentifier(A11y.Interactive.resumeTurnOn(message.id, agent))
            } else {
                Button {
                    Task { await ask(state) }
                } label: {
                    HStack(spacing: 4) {
                        DecoIcon("refresh-cw-01", size: 12)
                        Text("Pedir de novo")
                    }
                }
                .buttonStyle(.deco(.outline)).controlSize(.mini)
                .disabled(asking)
                .accessibilityIdentifier(A11y.Interactive.resumeAsk(message.id, agent))
            }
        }
    }

    private func ask(_ state: RoomModel.AckState) async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        await model.askAgain(state, on: message)
    }

    /// The same switch as "Seus agents aqui" (AgentsPane, web room-scope `agentSwitch.turnOn`): delivery on for that
    /// agent, or for its sandbox's machine; then the room's agents are read again, so the button turns back.
    private func turnOn(_ ack: Ack) async {
        guard let api, let row = model.ownAgentRow(ack), !HomeModel.usesSampleData else { return }
        let sandbox = row.source == "sandbox" ? row.machine : nil
        try? await api.setDelivery(model.book.id, on: true, machine: sandbox, agent: sandbox == nil ? row.id : nil)
        _ = try? await model.agentsReads.refresh()
    }
}

/// chat.embeds + chat.embed-permission: an agent's HTML embed runs inline on
/// the MCP Apps bridge, as the room's apps do — its height follows the page up
/// to 420 pt / 55% of the screen, Expandir opens it full screen, and whatever it
/// wants to do as you asks Permitir / Cancelar first.
struct EmbedView: View {
    let file: Message.File
    let model: RoomModel
    let api: ChatAPI

    var body: some View {
        AppFrame(host: {
            let host = AppHost(source: .room(name: file.name.replacingOccurrences(of: ".html", with: ""), fileID: file.id), model: model, api: api)
            host.maxHeight = min(420, UIScreen.main.bounds.height * 0.55)
            host.height = min(host.height, host.maxHeight)
            return host
        }())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Interactive.embed(file.id))
    }
}

struct WebHTML: UIViewRepresentable {
    let html: String

    func makeUIView(context _: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        return view
    }

    func makeCoordinator() -> Loaded { Loaded() }

    /// Load only when the HTML changes: every SwiftUI redraw used to reload the
    /// page, so a diagram never finished drawing (and the room paid for it).
    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
    }

    final class Loaded { var html: String? }
}

/// chat.history: a message's earlier versions (the room owner only).
struct HistorySheet: View {
    let versions: [MessageVersion]
    let model: RoomModel

    var body: some View {
        NavigationStack {
            List(Array(versions.enumerated()), id: \.offset) { _, version in
                VStack(alignment: .leading, spacing: 4) {
                    Text(version.kind == "delete" ? "Apagada" : "Editada").font(.inter(.caption).weight(.semibold))
                    Text(version.text.isEmpty ? "—" : version.text)
                    Text("\(model.displayName(version.by)) · \(Date(timeIntervalSince1970: version.ts / 1000), format: .dateTime.day().month().hour().minute())")
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                }
            }
            .navigationTitle("Histórico da mensagem").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier(A11y.Interactive.history)
        }
        .presentationDetents([.medium, .large])
    }
}

/// composer.poll-create: a question, two or more options, single or multiple.
struct PollCreateSheet: View {
    let model: RoomModel
    @State private var question = ""
    @State private var options = ["", ""]
    @State private var multi = false
    @Environment(\.dismiss) private var dismiss

    private var valid: Bool {
        !question.trimmingCharacters(in: .whitespaces).isEmpty
            && options.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count >= 2
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Pergunta", text: $question).accessibilityIdentifier(A11y.Interactive.pollQuestion)
                Section("Opções") {
                    ForEach(options.indices, id: \.self) { i in
                        TextField("Opção \(i + 1)", text: $options[i]).accessibilityIdentifier(A11y.Interactive.pollOption(i))
                    }
                    if options.count < 10 { Button("Adicionar opção") { options.append("") } }
                }
                Toggle("Várias respostas", isOn: $multi)
            }
            .navigationTitle("Nova votação").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Postar") {
                        Task {
                            await model.createPoll(question: question, options: options.filter { !$0.isEmpty }, multi: multi)
                            dismiss()
                        }
                    }
                    .disabled(!valid)
                    .accessibilityIdentifier(A11y.Interactive.pollPost)
                }
            }
        }
    }
}

/// composer.mentions: typing @ lists the room's people; # lists its threads.
struct MentionSuggestions: View {
    let model: RoomModel

    var body: some View {
        if let token = Self.token(model.draft) {
            let q = token.dropFirst().lowercased()
            // Ranked as the web's @ list (MentionRank): a piece of a handle finds the person, the handle's start first.
            let people = token.hasPrefix("@")
                ? MentionRank.people(String(q), members: model.members, me: model.me, handle: handle(of:), name: model.displayName)
                : []
            // chat.channel-bots: a channel bot by the roster's tag (web composer/model.ts), found by its tag and name.
            let bots = token.hasPrefix("@")
                ? model.mentionBots.enumerated()
                    .compactMap { i, bot in MentionRank.rank(String(q), handle: bot.handle, names: [bot.name], email: bot.email).map { ($0, i, bot) } }
                    .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
                : []
            // Every agent by its full form, yours first; found by the person's handle and name and by the agent's name.
            let agents = token.hasPrefix("@")
                ? (model.mentionRoster?.agents(me: model.me, handles: model.handles) ?? []).enumerated()
                    .compactMap { i, agent in
                        MentionRank.rank(String(q), handle: agent.handle, names: [model.displayName(agent.email), agent.name],
                                         email: agent.email).map { ($0, i, agent) }
                    }
                    .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
                : []
            let threads = token.hasPrefix("#") ? model.epics.filter { q.isEmpty || $0.title.lowercased().contains(q) } : []
            let suggestsChat = token.hasPrefix("@") && !q.isEmpty && OfficialChat.name.hasPrefix(String(q))
            if suggestsChat || !people.isEmpty || !agents.isEmpty || !bots.isEmpty || !threads.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if suggestsChat {
                            Button { insert("@chat ") } label: {
                                HStack(spacing: 6) {
                                    OfficialChatFace(size: 22)
                                    Text("@chat").font(.inter(.caption).weight(.medium)).foregroundStyle(Theme.special)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Theme.muted))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Interactive.mention(OfficialChat.author))
                        }
                        ForEach(people.prefix(8), id: \.self) { email in
                            Button { insert("@\(handle(of: email)) ") } label: {
                                HStack(spacing: 6) {
                                    Avatar(email: email, name: model.displayName(email), photoVersion: model.avatars[email], size: 22)
                                    Text(model.displayName(email)).font(.inter(.caption).weight(.medium))
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Theme.muted))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Interactive.mention(email))
                        }
                        ForEach(agents.prefix(8), id: \.handle) { agent in
                            Button { insert("@\(agent.handle) ") } label: {
                                HStack(spacing: 6) {
                                    Text("✻").foregroundStyle(Theme.agentName(nil))
                                    Text("@\(agent.handle)").font(.inter(.caption).weight(.medium))
                                    Text(agent.mine
                                         ? (agent.sandbox ? String(localized: "seu agent no sandbox") : String(localized: "seu agent nesta sala"))
                                         : "\(model.displayName(agent.email)) · \(agent.name)")
                                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Theme.muted))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Interactive.mention("agent:\(agent.handle)"))
                        }
                        ForEach(bots.prefix(8), id: \.handle) { bot in
                            Button { insert("@\(bot.handle) ") } label: {
                                HStack(spacing: 6) {
                                    HookFace(path: Self.botPicture(bot.email, room: model.book.id), size: 22)
                                    Text(bot.name).font(.inter(.caption).weight(.medium))
                                    Text("@\(bot.handle)").font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(Theme.muted))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Interactive.mention(bot.email))
                        }
                        ForEach(threads.prefix(8)) { epic in
                            Button { insert("https://chat.decocms.com/b/\(model.book.id)?t=\(epic.id) ") } label: {
                                Text("# \(epic.title)").font(.inter(.caption).weight(.medium)).lineLimit(1)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Capsule().fill(Theme.muted))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Interactive.threadMention(epic.id))
                        }
                    }
                }
            }
        }
    }

    /// A channel bot's picture (web shared/avatar.ts botAvatarUrl), from its `bot-<id>@channel.invalid`.
    static func botPicture(_ email: String, room: String) -> String? {
        guard let match = email.wholeMatch(of: /bot-([0-9a-f]{16})@channel\.invalid/) else { return nil }
        return "/api/books/\(room)/bot-avatar/\(match.1)"
    }

    /// The word being typed, when it starts with @ or #.
    static func token(_ draft: String) -> String? {
        guard let last = draft.split(separator: " ", omittingEmptySubsequences: false).last,
              last.hasPrefix("@") || last.hasPrefix("#") else { return nil }
        return String(last)
    }

    /// What a pick inserts: the person's @handle, else the email before the @.
    private func handle(of email: String) -> String {
        model.handles[email] ?? String(email.split(separator: "@").first ?? "")
    }

    private func insert(_ text: String) {
        guard let token = Self.token(model.draft) else { return }
        model.draft = String(model.draft.dropLast(token.count)) + text
    }
}
