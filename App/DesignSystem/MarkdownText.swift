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

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(text):
                    Text(MarkdownBlock.inline(text))
                case let .bullet(text, marker):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker).foregroundStyle(Theme.mutedForeground)
                        Text(MarkdownBlock.inline(text))
                    }
                case let .heading(text):
                    Text(MarkdownBlock.inline(text)).font(.body.weight(.bold))
                case let .quote(text):
                    Text(MarkdownBlock.inline(text))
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
        .foregroundStyle(Theme.foreground)
        .tint(Color(hex: 0x216BF2))
    }
}
