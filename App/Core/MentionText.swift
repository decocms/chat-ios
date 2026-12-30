import Foundation

/// The text fallback of RowAttention.mentions (web shared/threadForYou.ts `mentionedIn`, for a message with no refs
/// stored): a person link to the reader's uid (`[@label](https://chat.decocms.com/u/<uid>)`, whatever its label), or
/// the reader's @handle (or email's local part) typed as a plain @tag. A link's label is not a tag (web
/// shared/refs/parse.ts `parseRefs`, desktop notify.rs `tags`, Android Markdown.kt `mentions`): `[@dex](…/a/<id>)`
/// names the agent or bot of that id, not the person whose handle is dex. Compiled into DecoUITests too
/// (UITests/MentionTextTests.swift).
enum MentionText {
    private static let tag = try? NSRegularExpression(pattern: #"(?<![\w@])@[A-Za-z0-9][A-Za-z0-9._-]*"#)
    /// shared/inline/mention.ts LINK: `[@label](http…)`.
    private static let link = try? NSRegularExpression(pattern: #"\[(@(?:[^\]\\\n]|\\.){1,64})\]\((https?://[^\s)]+)\)"#)
    /// web parseRefs: an `@` right after `[` whose `]` is followed by `(` opens a link's label.
    private static let label = try? NSRegularExpression(pattern: #"[^\]\n]*\]\("#)

    static func mentions(_ text: String, reader: String, handle: String?, uid: String?, origin: URL? = nil) -> Bool {
        guard text.contains("@") else { return false }
        let range = NSRange(text.startIndex..., in: text)
        if let uid, !uid.isEmpty, text.contains("[@"), let link {
            let ours = Set(["https://chat.decocms.com", origin.flatMap { u in u.host.map { "\(u.scheme ?? "https")://\($0)" + (u.port.map { ":\($0)" } ?? "") } }].compactMap { $0 })
            for match in link.matches(in: text, range: range) {
                guard let r = Range(match.range(at: 2), in: text), let url = URL(string: String(text[r])),
                      let host = url.host, let scheme = url.scheme else { continue }
                let at = "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
                if ours.contains(at), url.path == "/u/\(uid)" { return true }
            }
        }
        return tags(text).contains { names(reader: reader, handle: handle).contains($0) }
    }

    /// The plain @tags of `text`, lowercased and without a trailing `.`: not a link's label.
    static func tags(_ text: String) -> [String] {
        guard text.contains("@"), let tag else { return [] }
        let ns = text as NSString
        return tag.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let start = match.range.location
            if start > 0, ns.character(at: start - 1) == UInt16(UInt8(ascii: "[")), let label,
               label.firstMatch(in: text, options: .anchored, range: NSRange(location: start, length: ns.length - start)) != nil {
                return nil
            }
            let name = ns.substring(with: match.range).dropFirst().lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return name.isEmpty ? nil : name
        }
    }

    private static func names(reader: String, handle: String?) -> Set<String> {
        Set([handle, reader.split(separator: "@").first.map(String.init)].compactMap { $0?.lowercased() }.filter { !$0.isEmpty })
    }
}
