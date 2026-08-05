import Foundation

/// A room is an agent. Studio models agents as "virtual MCPs", so that listing is
/// the room list (see decocms/studio#5254). A room whose agent carries a
/// `githubRepo` is a code room and its subject is that repo.
struct Room: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    let icon: RoomIcon?
    let repository: Repository?
    let pinned: Bool

    var isRepo: Bool { repository != nil }

    /// What to show under the name until real last-message data lands in M3.
    var subtitle: String? { repository?.slug }

    private enum CodingKeys: String, CodingKey {
        case id, title, icon, pinned, metadata
    }

    private enum MetadataKeys: String, CodingKey {
        case githubRepo
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        // Absent, null and unrecognised icons all mean "fall back to a symbol".
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
            .flatMap(RoomIcon.init(raw:))
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false

        let metadata = try? container.nestedContainer(
            keyedBy: MetadataKeys.self, forKey: .metadata
        )
        repository = try? metadata?.decodeIfPresent(Repository.self, forKey: .githubRepo)
    }

    init(id: String, title: String, icon: RoomIcon? = nil,
         repository: Repository? = nil, pinned: Bool = false)
    {
        self.id = id
        self.title = title
        self.icon = icon
        self.repository = repository
        self.pinned = pinned
    }
}

struct Repository: Hashable, Decodable {
    let owner: String
    let name: String

    var slug: String { "\(owner)/\(name)" }
}

/// Studio sends an icon in one of two forms, and both appear in real data:
/// a token like `icon://Globe01?color=sky`, or an https URL to an uploaded image.
enum RoomIcon: Hashable {
    case token(name: String, color: String?)
    case remote(URL)

    init?(raw: String) {
        guard let components = URLComponents(string: raw) else { return nil }

        if components.scheme == "icon" {
            // `icon://Globe01?color=sky` parses the name into the *host*, not the path.
            guard let name = components.host, !name.isEmpty else { return nil }
            let color = components.queryItems?.first { $0.name == "color" }?.value
            self = .token(name: name, color: color)
            return
        }

        guard components.scheme == "https" || components.scheme == "http",
              let url = components.url
        else { return nil }
        self = .remote(url)
    }
}

extension Room {
    /// Stand-in for previews and for the simulator before a token is present.
    /// Mirrors the real shape of this org: a few repo rooms among plain agents.
    static let samples: [Room] = [
        Room(id: "vir_deco_ios", title: "deco-ios",
             icon: RoomIcon(raw: "icon://Globe01?color=sky"),
             repository: Repository(owner: "decocms", name: "deco-ios")),
        Room(id: "vir_studio", title: "studio",
             icon: RoomIcon(raw: "icon://Globe01?color=indigo"),
             repository: Repository(owner: "decocms", name: "studio")),
        Room(id: "vir_context", title: "context",
             icon: RoomIcon(raw: "icon://Flag01?color=blue")),
        Room(id: "vir_automation", title: "Automation Manager",
             icon: RoomIcon(raw: "icon://Zap?color=amber")),
    ]
}
