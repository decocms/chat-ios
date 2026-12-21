import Foundation

extension String {
    /// Flattens Markdown into one line of prose, for previews where the real
    /// formatting cannot be rendered — a list row, a card's second line.
    ///
    /// Deliberately not a parser: it strips the leading block syntax that would
    /// otherwise be read as literal text, and leaves everything else alone.
    static func strippingMarkdownForPreview(_ markdown: String) -> String {
        let firstMeaningfulLine = markdown
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""

        var line = String(firstMeaningfulLine).trimmingCharacters(in: .whitespaces)

        // Heading markers, block quotes, and list bullets.
        while let first = line.first, "#>-*+".contains(first) {
            line.removeFirst()
            line = line.trimmingCharacters(in: .whitespaces)
        }
        // Emphasis and code spans, which are paired rather than leading.
        line = line.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")

        return line
    }

    /// A reply's quote line (web chat/model.ts quoteSnippet): a message that opens with a ```card fence reads as the
    /// card's title, not as its JSON; any text after the fence follows it. Else the usual one-line preview.
    static func quotePreview(_ text: String) -> String {
        guard let fence = cardFence(text) else { return strippingMarkdownForPreview(text) }
        let after = strippingMarkdownForPreview(fence.rest)
        return after.isEmpty ? fence.title : "\(fence.title) \(after)"
    }

    /// The title of the ```card fence a text opens with (its top `title`, else its root element's `props.title`) and
    /// the text after the fence. Nil: no fence first, JSON that does not parse, or no title.
    static func cardFence(_ text: String) -> (title: String, rest: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```card") else { return nil }
        let body = trimmed.dropFirst("```card".count)
        guard let next = body.first, next.isNewline || next == " " || next == "{" else { return nil }
        let end = body.range(of: "```")
        let json = end.map { body[..<$0.lowerBound] } ?? body
        let rest = end.map { body[$0.upperBound...] } ?? ""
        guard let data = json.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let spec = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var title = spec["title"] as? String
        if title?.isEmpty ?? true, let root = spec["root"] as? String,
           let element = (spec["elements"] as? [String: Any])?[root] as? [String: Any],
           let props = element["props"] as? [String: Any] {
            title = props["title"] as? String
        }
        guard let found = title?.trimmingCharacters(in: .whitespacesAndNewlines), !found.isEmpty else { return nil }
        return (found, String(rest))
    }
}
