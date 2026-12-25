import Observation
import SwiftUI

/// Markdown as blocks: paragraphs, headings by level, bullets and numbered
/// items (nested, `- [ ]` tasks), quotes, fenced code, tables and rules.
/// Inline syntax (bold, italics, code, links) inside each block comes from
/// Foundation. The web's renderer is features/rich-text/RichNodes.svelte.
enum MarkdownBlock: Equatable {
    case paragraph(String)
    /// `depth` 0 at the margin; `task` nil = not a task item, else done or not.
    case bullet(String, marker: String, depth: Int = 0, task: Bool? = nil)
    case heading(String, level: Int = 1)
    case quote(String)
    case code(String)
    /// `delimited`: the line under the header is the `|---|` one, a real GFM table (a doc may draw it as cards).
    case table(header: [String], rows: [[String]], delimited: Bool = false)
    case rule

    /// Parsed once per text: a room redraws its rows often, and parsing each time made it slow.
    static func parse(_ text: String) -> [MarkdownBlock] {
        let key = text as NSString
        if let hit = parsed.object(forKey: key) { return hit.value }
        let blocks = parseUncached(text)
        parsed.setObject(Box(blocks), forKey: key)
        return blocks
    }

    private static let parsed: NSCache<NSString, Box<[MarkdownBlock]>> = { let c = NSCache<NSString, Box<[MarkdownBlock]>>(); c.countLimit = 2000; return c }()
    private static let inlined: NSCache<NSString, Box<AttributedString>> = { let c = NSCache<NSString, Box<AttributedString>>(); c.countLimit = 4000; return c }()

    private static func parseUncached(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        var table: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
            if !table.isEmpty { blocks.append(makeTable(table)); table = [] }
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(raw)
                continue
            }
            if line.hasPrefix("|") {
                if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
                table.append(line)
                continue
            }
            if line.isEmpty {
                flush()
            } else if line.range(of: #"^(-{3,}|\*{3,}|_{3,})$"#, options: .regularExpression) != nil {
                flush()
                blocks.append(.rule)
            } else if let range = line.range(of: #"^([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
                flush()
                let marker = line[range].trimmingCharacters(in: .whitespaces)
                var item = String(line[range.upperBound...])
                var task: Bool?
                if let box = item.range(of: #"^\[( |x|X)\]\s*"#, options: .regularExpression) {
                    task = item[box].lowercased().contains("x")
                    item = String(item[box.upperBound...])
                }
                let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.bullet(item, marker: "-*+".contains(marker) ? "•" : marker, depth: min(indent / 2, 4), task: task))
            } else if line.hasPrefix("#") {
                flush()
                let level = line.prefix { $0 == "#" }.count
                blocks.append(.heading(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces), level: min(level, 3)))
            } else if line.hasPrefix(">") {
                flush()
                blocks.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces)))
            } else {
                paragraph.append(raw)
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    /// `| a | b |` rows; the `|---|` line under the header is dropped.
    private static func makeTable(_ lines: [String]) -> MarkdownBlock {
        let rows = lines.map { line in
            line.trimmingCharacters(in: CharacterSet(charactersIn: "| ")).components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        func isDelimiter(_ row: [String]) -> Bool { row.allSatisfy { $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil } }
        let body = rows.dropFirst().filter { !isDelimiter($0) }
        return .table(header: rows.first ?? [], rows: Array(body), delimited: rows.count > 1 && isDelimiter(rows[1]))
    }

    static func inline(_ text: String, context: RichContext = RichContext()) -> AttributedString {
        let key = "\(context.hashValue)|\(text)" as NSString
        if let hit = inlined.object(forKey: key) { return hit.value }
        let out = inlineUncached(text, context: context)
        inlined.setObject(Box(out), forKey: key)
        return out
    }

    private static func inlineUncached(_ text: String, context: RichContext) -> AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        autolink(&out)
        chips(&out, context)
        mentions(&out, context)
        return out
    }

    /// Bare URLs become links (the Markdown parser only links [text](url)).
    private static func autolink(_ out: inout AttributedString) {
        let plain = String(out.characters)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return }
        for match in detector.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let url = match.url, let range = Range(match.range, in: plain),
                  let lower = AttributedString.Index(range.lowerBound, within: out),
                  let upper = AttributedString.Index(range.upperBound, within: out),
                  out[lower ..< upper].link == nil else { continue }
            out[lower ..< upper].link = url
        }
    }

    /// Known links read as chips: GitHub (owner/repo #n), rooms, threads,
    /// messages and room files (rich-text.github-chips, app-links, file-links).
    private static func chips(_ out: inout AttributedString, _ context: RichContext) {
        var replacements: [(Range<AttributedString.Index>, String, URL)] = []
        for run in out.runs {
            guard let url = run.link, let label = chipLabel(url, context) else { continue }
            replacements.append((run.range, label, url))
        }
        for (range, label, url) in replacements.reversed() {
            var chip = AttributedString(" \(label) ")
            let answer = appLink(url).flatMap { context.links[LinkResolution.key($0)] }
            if answer == .private {
                // "Sala privada" is no link (web AppLinkChip.svelte: a span, muted, with a lock).
                chip.foregroundColor = Theme.mutedForeground
                chip.backgroundColor = Theme.muted
            } else if appLink(url) != nil {
                // rich-text.app-links: the brand purple chip (web AppLinkChip.svelte bg-brand-purple/15
                // text-brand-purple-text), with the author's photo or the room's mark in front (ChipMarks).
                chip.link = url
                chip.foregroundColor = Theme.brandPurpleText
                chip.backgroundColor = Theme.brandPurpleChip
                if let mark = answer?.mark {
                    var lead = AttributedString(ChipMarks.placeholder)
                    lead[ChipMarkKey.self] = mark
                    chip = lead + chip
                }
            } else {
                chip.link = url
                chip.backgroundColor = Theme.muted
            }
            chip.font = .body.weight(.medium)
            out.replaceSubrange(range, with: chip)
        }
    }

    /// Rich text as one Text: a chip's mark (ChipMarkKey) becomes an inline picture, the rest stays as it is.
    /// SwiftUI's Text can't hold a view in an AttributedString, but it can join a Text(Image) in the line.
    @MainActor static func text(_ attributed: AttributedString) -> Text {
        guard attributed.runs.contains(where: { $0[ChipMarkKey.self] != nil }) else { return Text(attributed) }
        var text = Text(verbatim: "")
        for run in attributed.runs {
            if let mark = run[ChipMarkKey.self] {
                text = text + ChipMarks.shared.text(mark)
            } else {
                text = text + Text(AttributedString(attributed[run.range]))
            }
        }
        return text
    }

    static func chipLabel(_ url: URL, _ context: RichContext) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host == "github.com", parts.count >= 2 {
            let repo = "\(parts[0])/\(parts[1])"
            if parts.count >= 4, ["pull", "issues"].contains(parts[2]) { return "⌥ \(repo) #\(parts[3])" }
            if parts.count >= 4, parts[2] == "commit" { return "⌥ \(repo)@\(parts[3].prefix(7))" }
            return parts.count == 2 ? "⌥ \(repo)" : nil
        }
        guard url.host?.hasSuffix("chat.decocms.com") == true else { return nil }
        if parts.count >= 5, parts[0] == "api", parts[3] == "files" {
            return "📎 " + (context.files[parts[4]] ?? String(localized: "arquivo"))
        }
        guard let link = RoomLink(url) else { return nil }
        if let file = url.fragment.flatMap({ $0.hasPrefix("f") ? String($0.dropFirst()) : nil }) {
            return "📎 " + (context.files[file] ?? String(localized: "arquivo"))
        }
        // rich-text.app-links: where it goes, by name, once known (web AppLinkChip.svelte); the plain words meanwhile.
        if let answer = appLink(url).flatMap({ context.links[LinkResolution.key($0)] }) { return answer.words }
        if url.fragment?.hasPrefix("m") == true { return "↪ " + String(localized: "mensagem") }
        if let thread = link.thread { return "# " + (context.threads[thread] ?? String(localized: "thread")) }
        if link.roomID.hasPrefix("dm") { return "@ " + String(localized: "conversa") }
        return "# " + (context.rooms[link.roomID] ?? String(localized: "sala"))
    }

    /// A link to a room, thread or message that gets a chip by name (rich-text.app-links): not a file or an app.
    static func appLink(_ url: URL) -> RoomLink? {
        guard url.host?.hasSuffix("chat.decocms.com") == true, let link = RoomLink(url) else { return nil }
        switch link.target {
        case .file, .app: return nil
        case .doc, .canvas, nil: return link
        }
    }

    /// Every app link in a text (bare or in Markdown), to ask where each goes.
    static func appLinks(_ text: String) -> [RoomLink] {
        let pattern = #"https?://[\w.-]*chat\.decocms\.com/b/[^\s)\]>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range, in: text).flatMap { URL(string: String(text[$0])) }.flatMap(appLink)
        }
    }

    /// The room-wide tags the server treats as a mention of everyone (decocms/chat shared/refs ROOM_TAGS).
    static let roomTags: Set<String> = ["room", "sala", "todos"]

    /// @mentions in bold; yours and @room/@sala/@todos in strong purple (rich-text.mentions, decocms/chat#1404). A
    /// mention link (`[@gui](…/u/gui)`) stays a link to the profile, drawn the same way.
    private static func mentions(_ out: inout AttributedString, _ context: RichContext) {
        for run in out.runs {
            guard let url = run.link, ProfileLink(url) != nil else { continue }
            out[run.range].font = .body.weight(.bold)
            let name = String(out[run.range].characters).drop { $0 == "@" }.lowercased()
            if context.me.contains(name) { out[run.range].foregroundColor = Theme.special }
        }
        let plain = String(out.characters)
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\w@])@[A-Za-z0-9][A-Za-z0-9._-]*"#) else { return }
        for match in regex.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let range = Range(match.range, in: plain),
                  let lower = AttributedString.Index(range.lowerBound, within: out),
                  let upper = AttributedString.Index(range.upperBound, within: out),
                  out[lower ..< upper].link == nil else { continue }
            let name = plain[range].dropFirst().lowercased()
            out[lower ..< upper].font = .body.weight(.bold)
            if context.me.contains(name) || roomTags.contains(name) { out[lower ..< upper].foregroundColor = Theme.special }
        }
    }

    /// chat.jumbo-emoji: a message of one to three emoji only.
    static func isJumbo(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "")
        guard !trimmed.isEmpty, trimmed.count <= 3 else { return false }
        return trimmed.allSatisfy { char in char.unicodeScalars.contains { $0.properties.isEmojiPresentation } || char.unicodeScalars.first?.properties.isEmoji == true && char.unicodeScalars.count > 1 }
    }
}

/// What rich text needs to know about the room: who you are (to light up your
/// mentions) and the names behind file, thread and room ids.
final class Box<T> {
    let value: T
    init(_ value: T) { self.value = value }
}

struct RichContext: Hashable {
    var me: Set<String> = []
    var files: [String: String] = [:]
    var threads: [String: String] = [:]
    var rooms: [String: String] = [:]
    /// Where app links go, by `LinkResolution.key`: the open room's own answers, then the server's (AppLinkNames).
    var links: [String: LinkResolution] = [:]
}

private struct RichContextKey: EnvironmentKey { static let defaultValue = RichContext() }

extension EnvironmentValues {
    var richContext: RichContext {
        get { self[RichContextKey.self] }
        set { self[RichContextKey.self] = newValue }
    }
}

struct MarkdownText: View {
    let text: String
    @Environment(\.richContext) private var roomContext
    @Environment(\.markdownStyle) private var style

    /// The room's names, and where app links go: the room's own answers first, then the server's (AppLinkNames, observed,
    /// so a chip gets its name when the answer comes).
    private var context: RichContext {
        let answers = AppLinkNames.shared.answers
        guard !answers.isEmpty else { return roomContext }
        var context = roomContext
        context.links.merge(answers) { own, _ in own }
        return context
    }

    var body: some View {
        if MarkdownBlock.isJumbo(text) {
            Text(text).font(.inter(size: 44)).accessibilityIdentifier("jumbo")
        } else {
            blocks
                // rich-text.app-links: ask once for each link the room's state can't name (web linkResolver.ts).
                .task(id: text) {
                    for link in MarkdownBlock.appLinks(text) { AppLinkNames.shared.request(link, known: roomContext.links) }
                }
        }
    }

    private var blocks: some View {
        let doc = style == .doc
        return VStack(alignment: .leading, spacing: doc ? 10 : 6) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(text):
                    MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
                case let .bullet(text, marker, depth, task):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker).foregroundStyle(Theme.mutedForeground)
                        if let task {
                            CheckboxMark(checked: task)
                        }
                        MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
                            .strikethrough(task == true, color: Theme.mutedForeground)
                            .foregroundStyle(task == true ? Theme.mutedForeground : Theme.foreground)
                    }
                    .padding(.leading, CGFloat(depth) * 20)
                case let .heading(text, level):
                    // Web: h1 20/28, h2 17/24, h3 15/24, weight 500, 12 above and below.
                    MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
                        .font(.inter(size: doc ? [20, 17, 15][level - 1] : 17, weight: .semibold))
                        .padding(.top, doc ? 6 : 0)
                case let .quote(text):
                    MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 2) }
                case let .code(text):
                    CodeBlock(text: text)
                case let .table(header, rows, delimited):
                    // A doc's table may turn into cards on a phone; a message's table stays the grid it always was.
                    if doc, delimited, header.count >= 3, !rows.isEmpty {
                        DocTableBlock(header: header, rows: rows, context: context)
                    } else {
                        TableBlock(header: header, rows: rows, context: context)
                    }
                case .rule:
                    Rectangle().fill(Theme.border).frame(height: 1).padding(.vertical, 6)
                }
            }
        }
        .font(doc ? .inter(size: 15) : .body)
        .lineSpacing(doc ? 6 : 3)  // web: chat 17/24; doc 15 on 24
        .foregroundStyle(Theme.foreground)
        .tint(Theme.link)
    }
}

/// A chip's mark in rich text (rich-text.app-links), on the one character it stands for.
enum ChipMarkKey: AttributedStringKey {
    typealias Value = ChipMark
    static let name = "decoChipMark"
}

/// The chips' marks as small pictures for a line of text: the photo once it loads (observed, so the line redraws), the
/// face, initial or chat mark meanwhile, as Avatar and RoomIcon draw them. On the chip's purple, so the chip runs on.
@MainActor @Observable
final class ChipMarks {
    static let shared = ChipMarks()
    /// Stands for the mark in the text until `MarkdownBlock.text` puts the picture there.
    nonisolated static let placeholder = "\u{FFFC}"

    private var photos: [String: UIImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var drawn: [String: CGImage] = [:]

    func text(_ mark: ChipMark) -> Text {
        let path = mark.path
        var photo: UIImage?
        if let path {
            photo = photos[path] ?? RemoteImages.shared.cached(path)
            if photo == nil, !asked.contains(path) {
                asked.insert(path)
                Task { if let image = await RemoteImages.shared.load(path) { photos[path] = image } }
            }
        }
        let font = UIFont.preferredFont(forTextStyle: .body)
        let key = "\(mark)|\(photo != nil)|\(font.lineHeight)"
        let image = drawn[key] ?? draw(mark, photo: photo, height: font.lineHeight)
        drawn[key] = image
        guard let image else { return Text(verbatim: "") }
        return Text(Image(decorative: image, scale: 3)).baselineOffset(font.descender)
    }

    /// Web AppLinkChip: a 16 pt avatar (size 2xs) with the chip's 6 pt padding before it, as tall as the line.
    private func draw(_ mark: ChipMark, photo: UIImage?, height: CGFloat) -> CGImage? {
        let size: CGFloat = 16
        let face = Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                switch mark {
                case .chat: Image("Mark").resizable().scaledToFit()
                case let .person(email, _):
                    let face = Generated.Face(email)
                    Canvas { context, size in face.draw(&context, size: size) }
                case let .room(_, title, _):
                    let marble = Generated.Marble(title)
                    Canvas { context, size in marble.draw(&context, size: size) }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: mark.round ? size / 2 : size * 0.3))
        let view = face.padding(.leading, 6).frame(height: height).background(Theme.brandPurpleChip)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.cgImage
    }
}

/// Where Markdown is drawn: the chat (17/24) or a doc (the web's prose sizes).
enum MarkdownStyle { case chat, doc }

private struct MarkdownStyleKey: EnvironmentKey { static let defaultValue = MarkdownStyle.chat }

extension EnvironmentValues {
    var markdownStyle: MarkdownStyle {
        get { self[MarkdownStyleKey.self] }
        set { self[MarkdownStyleKey.self] = newValue }
    }
}

/// Told when a control inside the text takes a tap, so a doc that edits on a tap leaves that one alone.
private struct TapClaimedKey: EnvironmentKey { static let defaultValue: () -> Void = {} }

extension EnvironmentValues {
    var tapClaimed: () -> Void {
        get { self[TapClaimedKey.self] }
        set { self[TapClaimedKey.self] = newValue }
    }
}

/// Web CodeBlock: mono 12/20 on muted, radius 10, scrolls sideways, Copiar at the corner.
private struct CodeBlock: View {
    let text: String
    @State private var copied = false
    @Environment(\.tapClaimed) private var tapClaimed

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text).font(.inter(size: 12, design: .monospaced)).lineSpacing(8)
                .padding(12).padding(.trailing, 32)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.muted))
        .overlay(alignment: .topTrailing) {
            Button {
                tapClaimed()
                UIPasteboard.general.string = text
                copied = true
                Task { try? await Task.sleep(nanoseconds: 2_000_000_000); copied = false }
            } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.inter(size: 13)) }
                .foregroundStyle(Theme.mutedForeground).padding(8)
                .accessibilityLabel("Copiar código")
        }
    }
}

/// Web table: hairline borders, header weight 500, 12×8 cells, scrolls sideways when wide.
private struct TableBlock: View {
    let header: [String]
    let rows: [[String]]
    let context: RichContext

    var body: some View {
        let columns = max(header.count, rows.map(\.count).max() ?? 0)
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { ForEach(0 ..< columns, id: \.self) { cell(header[safe: $0] ?? "", head: true) } }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow { ForEach(0 ..< columns, id: \.self) { cell(row[safe: $0] ?? "", head: false) } }
                }
            }
            .overlay(Rectangle().stroke(Theme.border, lineWidth: 1))
        }
        .font(.inter(size: 14))
        .lineSpacing(2)
    }

    private func cell(_ text: String, head: Bool) -> some View {
        MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
            .fontWeight(head ? .semibold : .regular)
            .frame(minWidth: 60, maxWidth: 260, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .border(Theme.border, width: 0.5)
    }
}

/// A doc's table on a phone (deco.chat unified, thread f1559c1d): with the doc under 600 pt wide, each row is a card,
/// the 1st column its title and the others label and value. "Tabela" turns it back into the grid, which scrolls
/// sideways with the 1st column fixed. 600 pt and wider, the grid as before. Only the doc in read mode draws this
/// (`MarkdownStyle.doc`, 3+ columns, a body and the `|---|` line); Copiar doc copies the Markdown, not this.
private struct DocTableBlock: View {
    let header: [String]
    let rows: [[String]]
    let context: RichContext
    @State private var width: CGFloat?
    @State private var grid = false
    @Environment(\.tapClaimed) private var tapClaimed

    /// The web's breakpoint for the doc's container (same in chat and chat-android).
    static let compact: CGFloat = 600

    private var columns: Int { max(header.count, rows.map(\.count).max() ?? 0) }

    var body: some View {
        Group {
            if let width, width >= Self.compact {
                TableBlock(header: header, rows: rows, context: context)
            } else {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    toggle.frame(maxWidth: .infinity, alignment: .trailing)
                    if grid {
                        StickyTable(header: header, rows: rows, columns: columns, context: context)
                    } else {
                        cards
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// ds.toggle-group `segmented`, size sm: muted track, the chosen one on a card pill. A tap here never opens the editor.
    private var toggle: some View {
        HStack(spacing: Spacing.xxs) {
            option(Text("Cartões"), table: false, id: A11y.Doc.tableCards)
            option(Text("Tabela"), table: true, id: A11y.Doc.tableGrid)
        }
        .padding(Spacing.xxs)
        .background(Capsule().fill(Theme.muted))
    }

    private func option(_ label: Text, table: Bool, id: String) -> some View {
        let on = grid == table
        return Button {
            tapClaimed()
            grid = table
        } label: {
            label.font(.inter(size: 14, weight: .medium)).lineSpacing(0)
                .foregroundStyle(on ? Theme.foreground : Theme.mutedForeground)
                .padding(.horizontal, 10).frame(minHeight: 28)
                .background { if on { Capsule().fill(Theme.card).decoShadow(.edge, in: Capsule()) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// One card per row, lazily: a doc with 100 rows scrolls without drawing them all.
    private var cards: some View {
        LazyVStack(alignment: .leading, spacing: Spacing.md) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                card(row, index: index)
            }
        }
    }

    /// Mock tabela-celular-cartoes: title 15 medium, label 12 muted (84 wide), value 14; card radius 14, 12×14 padding.
    private func card(_ row: [String], index: Int) -> some View {
        let title = row[safe: 0] ?? ""
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            Group {
                if title.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Linha \(index + 1)").foregroundStyle(Theme.mutedForeground)
                } else {
                    MarkdownBlock.text(MarkdownBlock.inline(title, context: context))
                }
            }
            .font(.inter(size: 15, weight: .medium))
            .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .topLeading, horizontalSpacing: Spacing.lg, verticalSpacing: Spacing.xs) {
                ForEach(1 ..< max(columns, 1), id: \.self) { column in
                    if let value = row[safe: column], !value.isEmpty {
                        GridRow {
                            label(column)
                            MarkdownBlock.text(MarkdownBlock.inline(value, context: context))
                                .font(.inter(size: 14))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .lineSpacing(2)
        .padding(.horizontal, 14).padding(.vertical, Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(Theme.card))
        .decoShadow(.edge, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11y.Doc.tableCard)
    }

    /// The column's name as the value's label; repeated on every card, so it is left out of a text selection.
    private func label(_ column: Int) -> some View {
        let name = header[safe: column] ?? ""
        return Group {
            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Coluna \(column + 1)")
            } else {
                MarkdownBlock.text(MarkdownBlock.inline(name, context: context))
            }
        }
        .font(.inter(size: 12))
        .foregroundStyle(Theme.mutedForeground)
        .frame(width: 84, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.disabled)
    }
}

/// The doc's table with "Tabela" on, on a phone: the grid scrolls sideways and its 1st column stays put (drawn over the
/// others, moved by the scroll), with a fade at the right edge while there is more to see.
private struct StickyTable: View {
    let header: [String]
    let rows: [[String]]
    let columns: Int
    let context: RichContext
    @State private var scrolled: CGFloat = 0
    @State private var content: CGFloat = 0
    @State private var viewport: CGFloat = 0
    private static let space = "docTableScroll"

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { ForEach(0 ..< columns, id: \.self) { cell(header[safe: $0] ?? "", head: true, first: $0 == 0) } }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow { ForEach(0 ..< columns, id: \.self) { cell(row[safe: $0] ?? "", head: false, first: $0 == 0) } }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
                scrolled = max(0, -frame.minX)
                content = frame.width
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
        .overlay(alignment: .trailing) {
            if content - scrolled > viewport + 1 {
                LinearGradient(colors: [Theme.card.opacity(0), Theme.card], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 32).allowsHitTesting(false)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).stroke(Theme.border, lineWidth: 1))
        .font(.inter(size: 14))
        .lineSpacing(2)
    }

    private func cell(_ text: String, head: Bool, first: Bool) -> some View {
        MarkdownBlock.text(MarkdownBlock.inline(text, context: context))
            .font(head ? .inter(size: 12, weight: .medium) : .inter(size: 14, weight: first ? .medium : .regular))
            .foregroundStyle(head ? Theme.mutedForeground : Theme.foreground)
            .frame(minWidth: first ? 96 : 120, maxWidth: first ? 140 : 220, alignment: .leading)
            .padding(.horizontal, Spacing.lg).padding(.vertical, Spacing.md)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(head ? Theme.muted : Theme.card)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
            .overlay(alignment: .trailing) { if first { Rectangle().fill(Theme.border).frame(width: 1) } }
            .offset(x: first ? scrolled : 0)
            .zIndex(first ? 1 : 0)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
