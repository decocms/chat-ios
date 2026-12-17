import Foundation

/// How well a typed @partial names a row of the @ list (lower is better), or nil if it does not. A mirror of the
/// web's `mentionRank` (decocms/chat `web/features/composer/model.ts`), the one rule of the @ list on every client:
/// 0 the exact @handle; 1 the start of the @handle; 2 the start of a word of the name; 3 the start of the email before
/// the @, or of a word of it or of the @handle (`claude` in `jdoe-claude`); 4 anywhere in the @handle, the name or the
/// email before the @, only from `substringMin` typed characters. Case and accents never count, and `.`, `_` and `-`
/// in a handle are optional. The email's domain never counts, so a company's domain does not match all of its people.
enum MentionRank {
    /// A substring match needs at least this many typed characters; one character matches only at a start.
    static let substringMin = 2

    /// Lower case, accents off, spaces and punctuation kept: the words of a name stay apart (the web's `loose`).
    static func loose(_ value: String) -> String {
        value.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }

    /// Lower case, accents off, only [a-z0-9._-] (the web's `fold`).
    static func fold(_ value: String) -> String {
        String(String.UnicodeScalarView(loose(value).unicodeScalars.filter {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "_" || $0 == "-"
        }))
    }

    /// Without `.`, `_` and `-`: `@anaclaude` finds `@ana-claude`.
    static func compact(_ value: String) -> String {
        value.filter { $0 != "." && $0 != "_" && $0 != "-" }
    }

    /// `query` at the start of a word of `text`: at its start or after a character that is not [a-z0-9].
    static func wordStart(_ text: String, _ query: String) -> Bool {
        let t = Array(loose(text).unicodeScalars), q = Array(query.unicodeScalars)
        guard !q.isEmpty, t.count >= q.count else { return false }
        return (0...(t.count - q.count)).contains { i in
            Array(t[i..<(i + q.count)]) == q
                && (i == 0 || !(("a"..."z").contains(t[i - 1]) || ("0"..."9").contains(t[i - 1])))
        }
    }

    static func rank(_ typed: String, handle rawHandle: String, names rawNames: [String], email: String) -> Int? {
        let query = fold(typed)
        if query.isEmpty { return 0 }
        let handle = fold(rawHandle)
        let tight = compact(query).isEmpty ? query : compact(query)
        let names = rawNames.filter { !$0.isEmpty }
        let local = (email.split(separator: "@", omittingEmptySubsequences: false).first.map(String.init) ?? "").lowercased()
        if handle == query || compact(handle) == tight { return 0 }
        if handle.hasPrefix(query) || compact(handle).hasPrefix(tight) { return 1 }
        if names.contains(where: { wordStart($0, query) }) { return 2 }
        if [handle, local].contains(where: { wordStart($0, query) }) { return 3 }
        if query.count >= substringMin,
           compact(handle).contains(tight) || fold(local).contains(query) || names.contains(where: { fold($0).contains(query) }) {
            return 4
        }
        return nil
    }

    /// The emails of `members` that `typed` names, best first; a tie keeps the members' order.
    static func people(_ typed: String, members: [String], handle: (String) -> String, name: (String) -> String) -> [String] {
        members.enumerated()
            .compactMap { index, email in
                rank(typed, handle: handle(email), names: [name(email)], email: email).map { (rank: $0, index: index, email: email) }
            }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.email)
    }
}
