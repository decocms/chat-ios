import Foundation

/// chat.message-apps: a line alone in a message that is a doc's app marker (`[[app:<connection>/<tool>?a=b|p|m|g]]` or
/// `[[app:room/<name>]]`, DocAppMarker) draws that app in the bubble, as the doc does; the rest is text. Only the most
/// recent `live` embeds in the feed open live, the others wait for "Carregar app".
enum MessageApps {
    enum Part: Equatable { case text(String), app(DocAppMarker) }

    static let live = 3

    /// The message cut into text and apps; one `.text` when it has no marker. Markers inside a code fence stay text.
    static func parts(_ text: String) -> [Part] {
        guard text.contains("[[app:") else { return [.text(text)] }
        var parts: [Part] = []
        var buffer: [String] = []
        var fenced = false
        func flush() {
            let chunk = buffer.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !chunk.isEmpty { parts.append(.text(chunk)) }
            buffer = []
        }
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle() }
            if !fenced, var marker = DocAppMarker.parse(line) {
                flush()
                marker.occurrence = parts.reduce(0) { count, part in if case .app = part { count + 1 } else { count } }
                parts.append(.app(marker))
            } else {
                buffer.append(line)
            }
        }
        flush()
        return parts
    }

    static func key(_ message: Int, _ occurrence: Int) -> String { "\(message)#\(occurrence)" }

    /// The embeds that open live: the `live` most recent of the feed (messages oldest first, as shown).
    static func liveKeys(_ messages: [(id: Int, text: String)]) -> Set<String> {
        var keys: [String] = []
        for message in messages.reversed() where keys.count < live {
            let apps = parts(message.text).compactMap { part -> Int? in if case let .app(marker) = part { marker.occurrence } else { nil } }
            for occurrence in apps.reversed() where keys.count < live { keys.append(key(message.id, occurrence)) }
        }
        return Set(keys)
    }
}
