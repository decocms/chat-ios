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
}
