import Foundation
import Observation

/// rich-text.app-links: where a link to this app goes, for its chip (web shared/schemas.ts `LinkResolution`).
/// `private` when you can't see it: no name, person or text of it.
enum LinkResolution: Decodable, Equatable, Hashable {
    case message(room: String, id: Int, thread: String, author: String, name: String, threadTitle: String?, roomTitle: String)
    /// `title` is empty for the call chat (the chip says "Chat da call").
    case thread(room: String, thread: String, title: String, ownerName: String?)
    case room(room: String, title: String)
    case dm(room: String, email: String, name: String)
    case `private`

    private enum Key: String, CodingKey {
        case kind, room, id, thread, author, name, threadTitle, roomTitle, title, ownerName, email
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "message":
            self = .message(room: try c.decode(String.self, forKey: .room), id: try c.decode(Int.self, forKey: .id),
                            thread: try c.decode(String.self, forKey: .thread),
                            author: try c.decode(String.self, forKey: .author), name: try c.decode(String.self, forKey: .name),
                            threadTitle: try c.decodeIfPresent(String.self, forKey: .threadTitle),
                            roomTitle: try c.decode(String.self, forKey: .roomTitle))
        case "thread":
            self = .thread(room: try c.decode(String.self, forKey: .room), thread: try c.decode(String.self, forKey: .thread),
                           title: try c.decode(String.self, forKey: .title),
                           ownerName: try c.decodeIfPresent(String.self, forKey: .ownerName))
        case "room":
            self = .room(room: try c.decode(String.self, forKey: .room), title: try c.decode(String.self, forKey: .title))
        case "dm":
            self = .dm(room: try c.decode(String.self, forKey: .room), email: try c.decode(String.self, forKey: .email),
                       name: try c.decode(String.self, forKey: .name))
        default:
            self = .private
        }
    }

    /// The call chat's thread id (web shared/call.ts CALL_THREAD).
    static let callThread = "call"

    /// The chip's words (web AppLinkChip.svelte `label`): a message's author "em" where it is, a thread's title and its
    /// owner's first name, a room's title, a DM's person, or "Sala privada".
    var label: String {
        switch self {
        case let .message(_, _, thread, author, name, threadTitle, roomTitle):
            let who = author == "ai" ? "chat" : name
            let place = threadTitle ?? (thread == Self.callThread ? String(localized: "Chat da call")
                                                                   : roomTitle.isEmpty ? String(localized: "Você") : roomTitle)
            return "↪ \(who) " + String(localized: "em") + " \(place)"
        case let .thread(_, thread, title, ownerName):
            let name = thread == Self.callThread ? String(localized: "Chat da call") : title
            let owner = ownerName.map { $0.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? $0 }
            return "# " + name + (owner.map { " · \($0)" } ?? "")
        case let .room(_, title):
            return "# " + title
        case let .dm(_, _, name):
            return "@ " + (name.isEmpty ? String(localized: "Você") : name)
        case .private:
            return "🔒 " + String(localized: "Sala privada")
        }
    }

    /// The cache key of a link (web shared/inline/urls.ts `appLinkKey`).
    static func key(_ link: RoomLink) -> String {
        "\(link.roomID)|\(link.thread ?? "")|\(link.message.map(String.init) ?? "")"
    }
}

/// One cache for the app (web rich-text/linkResolver.ts): the open room answers what its own state has (RoomView
/// `richContext`); anything else asks GET /api/books/:id/link once per place. A failed request is not kept, so the
/// next draw of that link asks again; meanwhile the chip shows its plain words.
@MainActor @Observable
final class AppLinkNames {
    static let shared = AppLinkNames()

    private(set) var answers: [String: LinkResolution] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    /// The signed-in person's API, set by the room on screen; links asked for before it is known go then.
    @ObservationIgnored var api: ChatAPI? {
        didSet { let waiting = self.waiting; self.waiting = [:]; waiting.values.forEach { request($0, known: [:]) } }
    }
    @ObservationIgnored private var waiting: [String: RoomLink] = [:]

    /// Ask the server once for a link the room's state can't answer (`known`: what it already has).
    func request(_ link: RoomLink, known: [String: LinkResolution]) {
        let key = LinkResolution.key(link)
        guard known[key] == nil, answers[key] == nil, !asking.contains(key) else { return }
        guard let api else { waiting[key] = link; return }
        asking.insert(key)
        Task {
            defer { asking.remove(key) }
            if let answer = try? await api.link(link) { answers[key] = answer }
        }
    }
}
