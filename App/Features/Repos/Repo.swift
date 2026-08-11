import Foundation

/// A repository. Studio models these as "virtual MCPs" that carry a
/// `metadata.githubRepo`; a virtual MCP without one is a plain agent, not a repo.
///
/// A repo is not itself a place you talk — it is the container for rooms.
struct Repo: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    let icon: StudioIcon?
    let repository: Repository?

    /// `decocms/deco-ios`, when this is a real code repo.
    var slug: String? { repository?.slug }

    private enum CodingKeys: String, CodingKey {
        case id, title, icon, metadata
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
            .flatMap(StudioIcon.init(raw:))

        let metadata = try? container.nestedContainer(
            keyedBy: MetadataKeys.self, forKey: .metadata
        )
        repository = try? metadata?.decodeIfPresent(Repository.self, forKey: .githubRepo)
    }

    init(id: String, title: String, icon: StudioIcon? = nil, repository: Repository? = nil) {
        self.id = id
        self.title = title
        self.icon = icon
        self.repository = repository
    }
}

struct Repository: Hashable, Decodable {
    let owner: String
    let name: String

    var slug: String { "\(owner)/\(name)" }
}

extension Repo {
    /// Stand-in until the live fetch lands. Shaped like this org's real data.
    static let samples: [Repo] = [
        Repo(id: "vir_deco_ios", title: "deco-ios",
             icon: StudioIcon(raw: "icon://Globe01?color=sky"),
             repository: Repository(owner: "decocms", name: "deco-ios")),
        Repo(id: "vir_studio", title: "studio",
             icon: StudioIcon(raw: "icon://Globe01?color=indigo"),
             repository: Repository(owner: "decocms", name: "studio")),
    ]
}
