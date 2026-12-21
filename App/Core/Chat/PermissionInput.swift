import Foundation

/// composer.agent-ask, what a permission of your Claude will do (decocms/chat
/// `web/features/chat-interactive/permissionInput.ts`, drawn by `web/features/composer/AskInput.svelte`; Android
/// core/chat/PermissionInput.kt), from the code line that claude-plugin/hooks/permission.sh puts under the tool's name:
/// Bash's command, a file path, the short fields as "key: value · key: value", else the input as JSON (cut at 220
/// characters). A tool with no arguments sends `{}`. So an empty input shows nothing and an object shows as fields, not
/// as raw JSON.
enum PermissionInput {
    struct Field: Equatable {
        let key: String
        let value: String
    }

    enum Input: Equatable {
        case none
        case code(String)
        case fields([Field])
    }

    /// A permission's body split in two: what Claude says it does (Markdown) and its input.
    struct Parts: Equatable {
        let about: String
        let input: Input
    }

    /// A field value longer than this shows cut, with the full text on a tap (web FIELD_LIMIT).
    static let fieldLimit = 120

    private static let empty = #"^(\{\s*\}|\[\s*\]|null|undefined|""|'')?$"#
    private static let pair = #"^([A-Za-z0-9_.-]{1,60}): ([\s\S]*)$"#
    /// The body's last line, in backticks (web `/(?:^|\n)[ \t]*`([^`\n]*)`\s*$/`; \z: the end of the text, as JS `$`).
    private static let lastCode = #"(?:^|\n)[ \t]*`([^`\n]*)`\s*\z"#

    /// web AskInput `cut`: a long value cut to `fieldLimit` with "…".
    static func cut(_ value: String) -> String {
        value.count > fieldLimit ? String(value.prefix(fieldLimit - 1)) + "…" : value
    }

    /// web permissionInput: the input of a permission, from its code line (without the backticks). Bash is a command.
    static func parse(_ raw: String, tool: String = "") -> Input {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if matches(text, empty) { return .none }
        if tool == "Bash" { return .code(text) }
        if let first = text.first, "{[\"".contains(first) {
            // Cut JSON (the hook keeps 220 characters): show it as it is.
            guard let value = JSON.parse(text) else { return .code(text) }
            return fromJson(value)
        }
        let parts = text.components(separatedBy: " · ")
        let pairs = parts.map { groups($0, pair) }
        if pairs.allSatisfy({ $0 != nil }) {
            return fromFields(pairs.map { Field(key: $0![0], value: $0![1]) })
        }
        return .code(text)
    }

    /// web permissionParts: the body's last line in backticks is the input; the rest is what Claude says it does.
    static func parts(_ body: String, tool: String = "") -> Parts {
        guard let regex = try? NSRegularExpression(pattern: lastCode),
              let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let whole = Range(match.range, in: body), let code = Range(match.range(at: 1), in: body)
        else { return Parts(about: body, input: .none) }
        return Parts(about: String(body[..<whole.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines),
                     input: parse(String(body[code]), tool: tool))
    }

    // MARK: - web permissionInput.ts helpers

    private static func fromFields(_ fields: [Field]) -> Input {
        let kept = fields.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if kept.isEmpty { return .none }
        if kept.count == 1 { return .code(kept[0].value) }
        return .fields(kept)
    }

    private static func fromJson(_ value: JSON) -> Input {
        if blank(value) { return .none }
        guard case .object(let entries) = value else { return .code(flat(value)) }
        return fromFields(entries.filter { !blank($0.1) }.map { Field(key: $0.0, value: flat($0.1)) })
    }

    /// web `flat`: a string as it is, an array of plain values joined with ", ", an object (or null) as JSON.
    private static func flat(_ value: JSON) -> String {
        switch value {
        case .string(let s): return s
        case .array(let items) where items.allSatisfy(\.plain): return items.map(flat).joined(separator: ", ")
        default: return value.serialized
        }
    }

    private static func blank(_ value: JSON) -> Bool {
        switch value {
        case .null: true
        case .string(let s): s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .array(let items): items.isEmpty
        case .object(let entries): entries.isEmpty
        case .literal: false
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The capture groups of a whole-text match, or nil.
    private static func groups(_ text: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (1..<match.numberOfRanges).map { at in
            Range(match.range(at: at), in: text).map { String(text[$0]) } ?? ""
        }
    }

    /// JSON that keeps an object's keys in their order (as JS `Object.entries`; JSONSerialization does not).
    private indirect enum JSON {
        case null
        case literal(String) // a number or a boolean, as written
        case string(String)
        case array([JSON])
        case object([(String, JSON)])

        /// Not an object: `typeof item !== "object"` (null is an object to JS).
        var plain: Bool {
            switch self {
            case .literal, .string: true
            default: false
            }
        }

        /// JSON.stringify, compact.
        var serialized: String {
            switch self {
            case .null: "null"
            case .literal(let s): s
            case .string(let s): JSON.quote(s)
            case .array(let items): "[" + items.map(\.serialized).joined(separator: ",") + "]"
            case .object(let entries):
                "{" + entries.map { JSON.quote($0.0) + ":" + $0.1.serialized }.joined(separator: ",") + "}"
            }
        }

        static func quote(_ s: String) -> String {
            var out = "\""
            for scalar in s.unicodeScalars {
                switch scalar {
                case "\"": out += "\\\""
                case "\\": out += "\\\\"
                case "\n": out += "\\n"
                case "\r": out += "\\r"
                case "\t": out += "\\t"
                case "\u{8}": out += "\\b"
                case "\u{C}": out += "\\f"
                case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
                default: out.unicodeScalars.append(scalar)
                }
            }
            return out + "\""
        }

        /// The whole text as one JSON value, or nil (cut or not JSON).
        static func parse(_ text: String) -> JSON? {
            var reader = Reader(chars: Array(text.unicodeScalars))
            guard let value = reader.value() else { return nil }
            reader.space()
            return reader.at == reader.chars.count ? value : nil
        }

        private struct Reader {
            let chars: [Unicode.Scalar]
            var at = 0

            mutating func space() {
                while at < chars.count, [" ", "\n", "\r", "\t"].contains(chars[at]) { at += 1 }
            }

            mutating func word(_ w: String) -> Bool {
                let scalars = Array(w.unicodeScalars)
                guard at + scalars.count <= chars.count, Array(chars[at..<at + scalars.count]) == scalars else { return false }
                at += scalars.count
                return true
            }

            mutating func value() -> JSON? {
                space()
                guard at < chars.count else { return nil }
                switch chars[at] {
                case "{":
                    at += 1
                    var entries: [(String, JSON)] = []
                    space()
                    if at < chars.count, chars[at] == "}" { at += 1; return .object(entries) }
                    while true {
                        space()
                        guard let key = string() else { return nil }
                        space()
                        guard at < chars.count, chars[at] == ":" else { return nil }
                        at += 1
                        guard let item = value() else { return nil }
                        // A repeated key keeps its first place and its last value, as JS.
                        if let i = entries.firstIndex(where: { $0.0 == key }) { entries[i].1 = item } else { entries.append((key, item)) }
                        space()
                        guard at < chars.count else { return nil }
                        if chars[at] == "," { at += 1; continue }
                        if chars[at] == "}" { at += 1; return .object(entries) }
                        return nil
                    }
                case "[":
                    at += 1
                    var items: [JSON] = []
                    space()
                    if at < chars.count, chars[at] == "]" { at += 1; return .array(items) }
                    while true {
                        guard let item = value() else { return nil }
                        items.append(item)
                        space()
                        guard at < chars.count else { return nil }
                        if chars[at] == "," { at += 1; continue }
                        if chars[at] == "]" { at += 1; return .array(items) }
                        return nil
                    }
                case "\"":
                    return string().map(JSON.string)
                default:
                    if word("null") { return .null }
                    if word("true") { return .literal("true") }
                    if word("false") { return .literal("false") }
                    return number()
                }
            }

            mutating func number() -> JSON? {
                let start = at
                while at < chars.count, "+-0123456789.eE".unicodeScalars.contains(chars[at]) { at += 1 }
                let lexeme = String(String.UnicodeScalarView(chars[start..<at]))
                guard !lexeme.isEmpty, let number = Double(lexeme) else { return nil }
                // String(n) in JS: an integer without ".0".
                if number == number.rounded(), abs(number) < 1e15 { return .literal(String(Int64(number))) }
                return .literal(String(number))
            }

            mutating func string() -> String? {
                guard at < chars.count, chars[at] == "\"" else { return nil }
                at += 1
                var out = String.UnicodeScalarView()
                var pendingHigh: UInt32?
                while at < chars.count {
                    let c = chars[at]
                    at += 1
                    if c == "\"" { return String(out) }
                    guard c == "\\" else { out.append(c); continue }
                    guard at < chars.count else { return nil }
                    let e = chars[at]
                    at += 1
                    switch e {
                    case "\"", "\\", "/": out.append(e)
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "b": out.append("\u{8}")
                    case "f": out.append("\u{C}")
                    case "u":
                        guard at + 4 <= chars.count,
                              let code = UInt32(String(String.UnicodeScalarView(chars[at..<at + 4])), radix: 16)
                        else { return nil }
                        at += 4
                        if (0xD800...0xDBFF).contains(code) { pendingHigh = code; continue }
                        if (0xDC00...0xDFFF).contains(code), let high = pendingHigh {
                            pendingHigh = nil
                            if let s = Unicode.Scalar(0x10000 + ((high - 0xD800) << 10) + (code - 0xDC00)) { out.append(s) }
                            continue
                        }
                        if let s = Unicode.Scalar(code) { out.append(s) }
                    default: return nil
                    }
                }
                return nil
            }
        }
    }
}
