import Foundation

/// inbox.workspace: what an Inbox item is about when it's about a thing — a
/// file or room app the asked message carries or names, else the newest one
/// around it, else the thread's doc when the message talks about it. The room
/// offers it over the thread, so "look at the new deck" opens on the deck.
/// Web `application/itemArtifact.ts`.
enum ItemArtifact: Equatable {
    case file(Attachment)
    case doc

    static let aroundBefore = 6
    static let aroundAfter = 2

    var name: String {
        switch self {
        case let .file(file): file.name.replacingOccurrences(of: #"^apps/|\.html$"#, with: "", options: .regularExpression)
        case .doc: String(localized: "Doc")
        }
    }

    /// The files a message carries or names: its attachments (as known room files), then the room apps its text names.
    static func artifacts(of message: Message, known: [Attachment]) -> [Attachment] {
        var byName: [String: Attachment] = [:]
        for file in known where (byName[file.name]?.ts ?? -1) < file.ts { byName[file.name] = file }
        var out = message.files.compactMap { carried in known.first { $0.id == carried.id } }
        let pattern = #"\[\[app:room/([\w.-]+)\]\]|\bapps/([\w.-]+)\.html\b"#
        let regex = try? NSRegularExpression(pattern: pattern)
        let text = message.text as NSString
        for match in regex?.matches(in: message.text, range: NSRange(location: 0, length: text.length)) ?? [] {
            let r = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            if let file = byName["apps/\(text.substring(with: r)).html"], !out.contains(where: { $0.id == file.id }) {
                out.append(file)
            }
        }
        return out
    }

    /// `messages` are the thread's, oldest first.
    static func find(focus: Int?, messages: [Message], files: [Attachment], doc: String?) -> ItemArtifact? {
        let at = focus.flatMap { id in messages.firstIndex { $0.id == id } }
        if let at, let file = artifacts(of: messages[at], known: files).first { return .file(file) }
        let around = at.map { Array(messages[max(0, $0 - aroundBefore) ... min(messages.count - 1, $0 + aroundAfter)]) }
            ?? Array(messages.suffix(aroundBefore))
        if let file = around.flatMap({ artifacts(of: $0, known: files) }).max(by: { $0.ts < $1.ts }) { return .file(file) }
        if let at, doc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
           messages[at].text.range(of: #"\b(doc|documento|document)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .doc
        }
        return nil
    }
}
