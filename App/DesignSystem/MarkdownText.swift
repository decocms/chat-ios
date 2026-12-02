import SwiftUI

/// Message Markdown as blocks: paragraphs, bullets, numbered items, headings,
/// quotes and fenced code. Inline syntax (bold, italics, code, links) inside
/// each block comes from Foundation. ponytail: tables show as their source in a
/// code block; a real table view when an agent's tables matter on the phone.
enum MarkdownBlock: Equatable {
    case paragraph(String)
    case bullet(String, marker: String)
    case heading(String)
    case quote(String)
    case code(String)

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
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
            if line.isEmpty {
                flush()
            } else if let range = line.range(of: #"^([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
                flush()
                let marker = line[range].trimmingCharacters(in: .whitespaces)
                blocks.append(.bullet(String(line[range.upperBound...]), marker: "-*+".contains(marker) ? "•" : marker))
            } else if line.hasPrefix("#") {
                flush()
                blocks.append(.heading(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix(">") {
                flush()
                blocks.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("|") {
                flush()
                if case let .code(previous)? = blocks.last, previous.hasPrefix("|") {
                    blocks[blocks.count - 1] = .code(previous + "\n" + line)
                } else {
                    blocks.append(.code(line))
                }
            } else {
                paragraph.append(raw)
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    static func inline(_ text: String, context: RichContext = RichContext()) -> AttributedString {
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
            chip.link = url
            chip.font = .body.weight(.medium)
            chip.backgroundColor = Theme.muted
            out.replaceSubrange(range, with: chip)
        }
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
        if url.fragment?.hasPrefix("m") == true { return "↪ " + String(localized: "mensagem") }
        if let thread = link.thread { return "# " + (context.threads[thread] ?? String(localized: "thread")) }
        if link.roomID.hasPrefix("dm") { return "@ " + String(localized: "conversa") }
        return "# " + (context.rooms[link.roomID] ?? String(localized: "sala"))
    }

    /// @mentions in bold; yours in strong purple (rich-text.mentions).
    private static func mentions(_ out: inout AttributedString, _ context: RichContext) {
        let plain = String(out.characters)
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\w@])@[A-Za-z0-9][A-Za-z0-9._-]*"#) else { return }
        for match in regex.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let range = Range(match.range, in: plain),
                  let lower = AttributedString.Index(range.lowerBound, within: out),
                  let upper = AttributedString.Index(range.upperBound, within: out),
                  out[lower ..< upper].link == nil else { continue }
            let name = plain[range].dropFirst().lowercased()
            out[lower ..< upper].font = .body.weight(.bold)
            if context.me.contains(name) { out[lower ..< upper].foregroundColor = Color(hex: 0x6F5FE0) }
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
struct RichContext {
    var me: Set<String> = []
    var files: [String: String] = [:]
    var threads: [String: String] = [:]
    var rooms: [String: String] = [:]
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
    @Environment(\.richContext) private var context

    var body: some View {
        if MarkdownBlock.isJumbo(text) {
            Text(text).font(.system(size: 44)).accessibilityIdentifier("jumbo")
        } else {
            blocks
        }
    }

    private var blocks: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(text):
                    Text(MarkdownBlock.inline(text, context: context))
                case let .bullet(text, marker):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker).foregroundStyle(Theme.mutedForeground)
                        Text(MarkdownBlock.inline(text, context: context))
                    }
                case let .heading(text):
                    Text(MarkdownBlock.inline(text, context: context)).font(.body.weight(.bold))
                case let .quote(text):
                    Text(MarkdownBlock.inline(text, context: context))
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 3) }
                case let .code(text):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(text).font(.system(.footnote, design: .monospaced)).padding(10)
                    }
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                }
            }
        }
        .font(.body)
        .lineSpacing(3)  // web: 17/24
        .foregroundStyle(Theme.foreground)
        .tint(Color(hex: 0x216BF2))
    }
}
