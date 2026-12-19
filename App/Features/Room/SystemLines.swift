import SwiftUI

/// chat.system-lines, the pure part (web chat/model.ts isSystemLine, standaloneLines, systemJoins, presenceParts,
/// systemParts, systemSummary and foldMessages' `system`; desktop src/notices.rs): any run of system lines (presence
/// lines, chat's reminders, deploy banners) on the same day is one row. Kept apart from the view so it reads on its own
/// (the app has no unit-test target). Your Claude's answered asks (web composer/asks.ts askLines "group") do not fold
/// here yet.
enum SystemLines {
    /// What one system line says (web SystemKind), in the order a folded row counts them.
    enum Kind: Int, CaseIterable, Comparable {
        case reminder, deploy, start, stop, join, other

        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }

        /// web SystemLine `kindLabel`.
        var label: String {
            switch self {
            case .reminder: String(localized: "lembretes")
            case .deploy: String(localized: "no ar")
            case .start: String(localized: "começaram a ouvir")
            case .stop: String(localized: "pararam de ouvir")
            case .join: String(localized: "entraram na sala")
            case .other: String(localized: "outros avisos")
            }
        }
    }

    /// How a piece of a row's text is drawn (desktop notices.rs Ink): plain, a name in the foreground, or a "×N".
    enum Ink { case line, name, times }
    typealias Piece = (text: String, ink: Ink)

    /// A reminder that chat posted for its owner (web vibeReminder; src/book.ts fireReminders).
    static func isVibeReminder(_ m: Message) -> Bool { m.tag == "reminder" && m.author == "ai" }

    /// A deploy banner (web deployParts): a card whose root's title starts with 🚀. Its title without the rocket, and
    /// its first http(s) LinkButton (label, url).
    static func deploy(_ m: Message) -> (title: String, link: (label: String, url: URL)?)? {
        guard !m.deleted, let card = m.card, let data = card.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = raw["root"] as? String, let elements = raw["elements"] as? [String: Any],
              let props = (elements[root] as? [String: Any])?["props"] as? [String: Any],
              let title = (props["title"] as? String)?.drop(while: \.isWhitespace), title.hasPrefix("🚀")
        else { return nil }
        let link = elements.values.lazy.compactMap { $0 as? [String: Any] }.compactMap { element -> (String, URL)? in
            guard element["type"] as? String == "LinkButton", let props = element["props"] as? [String: Any],
                  let url = props["url"] as? String, url.hasPrefix("http://") || url.hasPrefix("https://"),
                  let parsed = URL(string: url) else { return nil }
            return ((props["label"] as? String) ?? "", parsed)
        }.first
        return (String(title.dropFirst().drop(while: \.isWhitespace)), link.map { (label: $0.0, url: $0.1) })
    }

    /// A system line of the timeline (web isSystemLine): a presence line (not a moved message's trace, which keeps its
    /// own row for its link), a reminder of chat or a deploy banner, that is not `standalone`.
    static func isSystemLine(_ m: Message, standalone: (Message) -> Bool = { _ in false }) -> Bool {
        !m.deleted
            && ((!m.text.isEmpty && ((m.tag == "presence" && m.replyTo == nil) || isVibeReminder(m))) || deploy(m) != nil)
            && !standalone(m)
    }

    /// web standaloneLines: a reminder of chat or a deploy banner with a reply in its thread, or that started a thread,
    /// is a conversation: it keeps a row of its own. `list` is the thread's messages; `started`, the messages threads
    /// came from.
    static func standalone(in list: [Message], started: Set<Int>) -> (Message) -> Bool {
        let replied = Set(list.compactMap { m in m.replyTo.map { "\(m.thread)|\($0)" } })
        return { m in
            (isVibeReminder(m) || deploy(m) != nil) && (replied.contains("\(m.thread)|\(m.id)") || started.contains(m.id))
        }
    }

    /// web systemJoins: any two system lines in a row, from anyone and of any kind, on the same day (so a day divider
    /// still shows).
    static func joins(_ previous: Message, _ current: Message, standalone: (Message) -> Bool) -> Bool {
        isSystemLine(previous, standalone: standalone) && isSystemLine(current, standalone: standalone)
            && Calendar.current.isDate(previous.date, inSameDayAs: current.date)
    }

    /// The runs of system lines in `list` (web foldMessages `system`): each run by its first message's id (the row that
    /// draws it), and each member's run head. A standalone system line is a run of one that nothing joins.
    struct Fold {
        var runs: [Int: [Message]] = [:]
        var head: [Int: Int] = [:]
        /// A member that is not its run's head: drawn inside the head's row.
        func folded(_ id: Int) -> Bool { head[id].map { $0 != id } ?? false }
    }

    static func fold(_ list: [Message], standalone: (Message) -> Bool) -> Fold {
        var out = Fold()
        var open: Int? = nil
        var last: Message? = nil
        for m in list {
            if let h = open, let p = last, joins(p, m, standalone: standalone) {
                out.runs[h, default: []].append(m)
                out.head[m.id] = h
                last = m
                continue
            }
            open = nil
            if isSystemLine(m, standalone: standalone) {
                open = m.id
                last = m
            } else if !isSystemLine(m) {
                continue
            }
            out.runs[m.id] = [m]
            out.head[m.id] = m.id
        }
        return out
    }

    /// Who and what a presence line says, read back from its text in pt or en (web presenceParts).
    static func presenceParts(_ text: String) -> (who: String?, kind: Kind) {
        func word(_ s: Substring) -> Bool { !s.isEmpty && !s.contains(where: \.isWhitespace) }
        for (end, kind) in [(" started listening.", Kind.start), (" stopped listening.", .stop)] where text.hasSuffix(end) {
            let body = text.dropLast(end.count)
            if let r = body.range(of: "'s ＠", options: .backwards), r.lowerBound > body.startIndex,
               word(body[r.upperBound...]) {
                return (String(body[..<r.lowerBound]), kind)
            }
        }
        for (end, kind) in [(" começou a ouvir.", Kind.start), (" parou de ouvir.", .stop)]
            where text.hasSuffix(end) && text.hasPrefix("＠") {
            let body = text.dropFirst().dropLast(end.count)
            if let r = body.range(of: " de "), word(body[..<r.lowerBound]), r.upperBound < body.endIndex {
                return (String(body[r.upperBound...]), kind)
            }
        }
        for end in [" joined the room.", " entrou na sala."] where text.hasSuffix(end) && text.count > end.count {
            return (String(text.dropLast(end.count)), .join)
        }
        return (nil, .other)
    }

    /// A reminder's parts (web reminderParts): `⏰ **name** · lembrete de X\n\nbody`.
    static func reminderParts(_ text: String) -> (name: String?, head: String, body: String) {
        let blocks = text.components(separatedBy: "\n\n")
        let heading = blocks[0]
        let head = String(heading.hasPrefix("⏰") ? heading.dropFirst().drop(while: \.isWhitespace) : Substring(heading))
        let body = blocks.dropFirst().joined(separator: "\n\n")
        if head.hasPrefix("**"), !head.contains("\n"), let close = head.dropFirst(2).range(of: "**"),
           close.lowerBound > head.index(head.startIndex, offsetBy: 2) {
            let name = String(head[head.index(head.startIndex, offsetBy: 2) ..< close.lowerBound])
            return (name, String(head[close.upperBound...].drop(while: \.isWhitespace)), body)
        }
        return (nil, head, body)
    }

    /// Who and what one system line says (web systemParts): a reminder's owner as its line writes it ("· lembrete de
    /// Ana"), or a presence line's person and kind.
    static func parts(_ m: Message) -> (who: String?, kind: Kind) {
        if deploy(m) != nil { return (nil, .deploy) }
        guard m.tag == "reminder" else { return presenceParts(m.text) }
        let head = reminderParts(m.text).head
        guard head.hasPrefix("·") else { return (nil, .reminder) }
        let rest = head.dropFirst().drop(while: \.isWhitespace)
        for lead in ["lembrete de", "reminder from"] where rest.hasPrefix(lead) {
            let who = rest.dropFirst(lead.count)
            if who.first?.isWhitespace == true {
                let name = who.drop(while: \.isWhitespace)
                if !name.isEmpty { return (String(name), .reminder) }
            }
        }
        return (nil, .reminder)
    }

    /// One line's words (web SystemLine `text`): a deploy's title, a reminder's name and what it says, else the text.
    static func text(_ m: Message) -> [Piece] {
        if let d = deploy(m) { return [(d.title, .name)] }
        guard m.tag == "reminder" else { return [(m.text, .line)] }
        let p = reminderParts(m.text)
        if let name = p.name { return [(name, .name), (" " + p.head, .line)] }
        return [(p.head, .line)]
    }

    /// A run in brief (web systemSummary and SystemLine's button): the line itself when all say the same ("… ×3"), else
    /// the people in order of appearance and how many lines of each kind ("Ana e Bia · entraram na sala ×2").
    static func summary(_ lines: [Message]) -> [Piece] {
        guard let first = lines.first else { return [] }
        func head(_ m: Message) -> String { deploy(m)?.title ?? String(m.text.split(separator: "\n", omittingEmptySubsequences: false).first ?? "") }
        if lines.allSatisfy({ head($0) == head(first) }) {
            return text(first) + (lines.count > 1 ? [(" ×\(lines.count)", .times)] : [])
        }
        var people: [String] = []
        var counts: [Kind: Int] = [:]
        for line in lines {
            let (who, kind) = parts(line)
            counts[kind, default: 0] += 1
            if let who, !people.contains(who) { people.append(who) }
        }
        let who: String = switch people.count {
        case 0: ""
        case 1: people[0]
        case 2: String(localized: "\(people[0]) e \(people[1])")
        case 3: String(localized: "\(people[0]), \(people[1]) e \(people[2])")
        default: String(localized: "\(people[0]), \(people[1]) e mais \(people.count - 2)")
        }
        var out: [Piece] = who.isEmpty ? [] : [(who, .line)]
        for kind in Kind.allCases {
            guard let n = counts[kind] else { continue }
            out.append(((out.isEmpty ? "" : " · ") + kind.label, .line))
            out.append((" ×\(n)", .times))
        }
        return out
    }

    /// The time span of a run (web SystemLine `span`): "14:02" or "14:02–14:30".
    static func span(_ lines: [Message]) -> String {
        guard let first = lines.first, let last = lines.last else { return "" }
        let a = first.date.formatted(.dateTime.hour().minute()), b = last.date.formatted(.dateTime.hour().minute())
        return a == b ? b : "\(a)–\(b)"
    }
}

/// chat.system-lines, the row (web SystemLine.svelte): a run of system lines as one small centred line with a summary,
/// the time span and the faces of who it woke. A tap opens a popover with each line, its time and, for a reminder, who
/// ran it and how it ended. A single presence line that woke nobody stays plain text.
struct SystemLineRow: View {
    let lines: [Message]
    let model: RoomModel
    /// The faces seen on the run's lines (RoomModel.seenFaces), deduplicated.
    var faces: [RoomModel.SeenFace] = []
    @State private var open = false

    private var kinds: Set<SystemLines.Kind> { Set(lines.map { SystemLines.parts($0).kind }) }

    var body: some View {
        let first = lines[0]
        Group {
            if lines.count == 1, !kinds.contains(.reminder), !kinds.contains(.deploy), faces.isEmpty {
                Text(verbatim: "\(String.strippingMarkdownForPreview(first.text)) \(SystemLines.span(lines))")
                    .lineLimit(2)
            } else {
                Button { open = true } label: { trigger }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(A11y.Room.systemLine(first.id))
                    .popover(isPresented: $open) {
                        events.presentationCompactAdaptation(.popover)
                    }
            }
        }
        .font(.caption).foregroundStyle(Theme.mutedForeground)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.message(first.id))
    }

    private var trigger: some View {
        HStack(spacing: 6) {
            if kinds.contains(.reminder) { Image(systemName: "bell").imageScale(.small) }
            if kinds.contains(.deploy) { Text(verbatim: "🚀") }
            Self.draw(SystemLines.summary(lines)).lineLimit(1)
            Text(verbatim: SystemLines.span(lines)).monospacedDigit().layoutPriority(1)
            if !faces.isEmpty { SeenFaces(faces: faces, model: model).layoutPriority(1) }
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 6).fill(open ? Theme.muted : .clear))
        .contentShape(Rectangle())
    }

    /// The popover (web SystemLine `data-system-popover`): one flat row per line, then who saw it.
    private var events: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines) { line in event(line) }
                let readers = faces.filter { $0.read == true }
                if !readers.isEmpty {
                    Divider().padding(.vertical, 4)
                    let names = ListFormatter.localizedString(byJoining: readers.map { face in
                        face.agent.map { model.agentLabel($0, of: face.email) } ?? model.displayName(face.email)
                    })
                    Text("Visto por \(names)").padding(.horizontal, 6)
                }
            }
            .padding(8)
        }
        .font(.caption).foregroundStyle(Theme.mutedForeground)
        .frame(width: 340).frame(maxHeight: 320)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(A11y.Room.systemPopover)
    }

    private func event(_ line: Message) -> some View {
        let kind = SystemLines.parts(line).kind
        let runs = kind == .reminder ? model.acks(for: line).filter { $0.status != "dismissed" } : []
        return HStack(spacing: 6) {
            Group {
                switch kind {
                case .reminder: Image(systemName: "bell").imageScale(.small)
                case .deploy: Text(verbatim: "🚀")
                default: Color.clear
                }
            }
            .frame(width: 14)
            Self.draw(SystemLines.text(line)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if kind == .deploy, let link = SystemLines.deploy(line)?.link {
                Link(link.label.isEmpty ? (link.url.host ?? link.url.absoluteString) : link.label, destination: link.url)
                    .lineLimit(1).frame(maxWidth: 96).foregroundStyle(Theme.foreground).underline()
            }
            ForEach(runs, id: \.ts) { ack in
                HStack(spacing: 3) {
                    AgentTile(via: ack.kind ?? ack.who, size: 14)
                    Text(Self.state(ack))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: model.agentLabel(ack.name ?? ack.who, of: ack.email) + " " + Self.state(ack)))
            }
            Text(line.date, format: .dateTime.hour().minute()).monospacedDigit()
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Room.systemEvent(line.id))
    }

    /// How an agent's run of a reminder ended, in a word (web SystemLine `stateLabel`).
    private static func state(_ ack: Ack) -> String {
        switch ack.status {
        case "done": String(localized: "fez")
        case "idle": String(localized: "parou")
        case "doing": String(localized: "fazendo")
        case "blocked": String(localized: "espera você")
        default: String(localized: "aguardando")
        }
    }

    private static func draw(_ pieces: [SystemLines.Piece]) -> Text {
        pieces.reduce(Text(verbatim: "")) { text, piece in
            // One line, without the markdown marks a reminder's heading carries; spaces between pieces stay.
            let plain = String(piece.text.split(separator: "\n", omittingEmptySubsequences: false).first ?? "")
                .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            switch piece.ink {
            case .line: return text + Text(verbatim: plain)
            case .name: return text + Text(verbatim: plain).fontWeight(.medium).foregroundColor(Theme.foreground)
            case .times: return text + Text(verbatim: piece.text).fontWeight(.medium).monospacedDigit()
            }
        }
    }
}
