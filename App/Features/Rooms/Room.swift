import Foundation

/// A room is a task on the board. The work and the conversation about it are the
/// same object: the card carries the status, the agent doing it, its runs and its
/// pull requests, and the timeline underneath is where people and agents talk.
///
/// Decoded from `TASK_BOARD_ITEM_LIST`.
struct Room: Identifiable, Hashable, Decodable {
    /// The assignee that means "the Super Agent", not a person. Studio uses the
    /// same sentinel in `assigneeId` and in a comment's `authorId`.
    static let superAgentID = "super-agent"

    let id: String
    let title: String
    let description: String?
    let status: Status
    let priority: Priority
    let assigneeId: String?
    let assignedBy: String?
    let dueDate: Date?
    let sortOrder: Double
    let threads: [ThreadRef]
    let createdAt: Date?
    /// The repo this task is about. Studio is adding this to the task itself;
    /// until then a task reaches its repo only through a run's thread or a PR.
    let repository: Repository?

    var isAgentAssigned: Bool { assigneeId == Self.superAgentID }

    /// A run is waiting on a human. This is the board's "Blocked" badge, and the
    /// only thing worth interrupting someone for.
    var isBlocked: Bool { threads.contains { $0.status == .requiresAction } }

    /// The card's second line is literally the agent's latest message. Agents
    /// write Markdown, so the leading syntax is stripped — a card showing
    /// "## Today's News Roundup" reads as broken rather than as a heading.
    var lastMessage: String? {
        threads.first { $0.lastMessage?.isEmpty == false }?
            .lastMessage.map(String.strippingMarkdownForPreview)
    }

    var hasPreview: Bool { threads.contains { $0.hasPreview } }

    private enum CodingKeys: String, CodingKey {
        case id, title, description, status, priority
        case assigneeId, assignedBy, dueDate, sortOrder, threads, createdAt
        // The repo field is still landing server-side, so all three spellings
        // Studio already uses elsewhere are accepted rather than guessing one.
        case repository, githubRepo, repoOwner, repoName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        description = try c.decodeIfPresent(String.self, forKey: .description)
        // Decoded via the raw string on purpose: `decodeIfPresent(Status.self)`
        // *throws* on a value it doesn't recognise, so a status added to Studio
        // later would drop the card off the board instead of parking it.
        status = try c.decodeIfPresent(String.self, forKey: .status)
            .flatMap(Status.init(rawValue:)) ?? .triage
        priority = try c.decodeIfPresent(String.self, forKey: .priority)
            .flatMap(Priority.init(rawValue:)) ?? .none
        assigneeId = try c.decodeIfPresent(String.self, forKey: .assigneeId)
        assignedBy = try c.decodeIfPresent(String.self, forKey: .assignedBy)
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate).flatMap(Date.fromISO)
        sortOrder = try c.decodeIfPresent(Double.self, forKey: .sortOrder) ?? 0
        threads = try c.decodeIfPresent([ThreadRef].self, forKey: .threads) ?? []
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt).flatMap(Date.fromISO)
        repository = Self.decodeRepository(from: c)
    }

    /// Tries each shape in turn: a `repository` object, the `githubRepo` object
    /// threads carry, then the flat `repoOwner`/`repoName` pair the PR rows use.
    private static func decodeRepository(
        from c: KeyedDecodingContainer<CodingKeys>
    ) -> Repository? {
        if let nested = try? c.decodeIfPresent(Repository.self, forKey: .repository) {
            return nested
        }
        if let nested = try? c.decodeIfPresent(Repository.self, forKey: .githubRepo) {
            return nested
        }
        // `try?` around `decodeIfPresent` yields String?? — flattened here so the
        // pair is only accepted when both halves are actually present.
        let owner = (try? c.decodeIfPresent(String.self, forKey: .repoOwner)) ?? nil
        let name = (try? c.decodeIfPresent(String.self, forKey: .repoName)) ?? nil
        if let owner, let name {
            return Repository(owner: owner, name: name)
        }
        return nil
    }

    init(id: String, title: String, description: String? = nil,
         status: Status = .triage, priority: Priority = .medium,
         assigneeId: String? = nil, assignedBy: String? = nil, dueDate: Date? = nil,
         sortOrder: Double = 0, threads: [ThreadRef] = [], createdAt: Date? = nil,
         repository: Repository? = nil)
    {
        self.repository = repository
        self.id = id
        self.title = title
        self.description = description
        self.status = status
        self.priority = priority
        self.assigneeId = assigneeId
        self.assignedBy = assignedBy
        self.dueDate = dueDate
        self.sortOrder = sortOrder
        self.threads = threads
        self.createdAt = createdAt
    }
}

/// A GitHub repository, in the shape Studio uses wherever one appears.
struct Repository: Hashable, Decodable {
    let owner: String
    let name: String

    var slug: String { "\(owner)/\(name)" }
}

extension Room {
    /// The kanban columns, in board order. Note the label/value mismatch on
    /// `triage`, which Studio shows as "Backlog" — the wire value is not the name.
    enum Status: String, Decodable, CaseIterable, Hashable {
        case triage
        case todo
        case inProgress = "in_progress"
        case inReview = "in_review"
        case done

        var label: String {
            switch self {
            case .triage: "Backlog"
            case .todo: "To Do"
            case .inProgress: "In Progress"
            case .inReview: "In Review"
            case .done: "Done"
            }
        }

        var symbol: String {
            switch self {
            case .triage: "tray"
            case .todo: "circle"
            case .inProgress: "circle.dotted"
            case .inReview: "eye"
            case .done: "checkmark.circle.fill"
            }
        }

        /// Studio's automated transitions only ever move forward.
        var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    }

    enum Priority: String, Decodable, Hashable {
        case none, low, medium, high, urgent

        /// `none` is deliberately not shown — the board hides that pill.
        var isWorthShowing: Bool { self != .none }

        var label: String { rawValue.capitalized }
    }

    /// One agent run attached to this task. A task can accumulate several.
    struct ThreadRef: Hashable, Decodable {
        enum Status: String, Decodable, Hashable {
            case inProgress = "in_progress"
            case requiresAction = "requires_action"
            case failed, completed, expired

            var label: String {
                switch self {
                case .inProgress: "Running"
                case .requiresAction: "Needs input"
                case .failed: "Error"
                case .completed: "Completed"
                case .expired: "Expired"
                }
            }
        }

        let threadId: String
        let virtualMcpId: String?
        let status: Status?
        let title: String?
        let lastMessage: String?
        let hasPreview: Bool
        let hasMessages: Bool

        /// Declared here, not inherited: without it these keys resolve against
        /// `Room.CodingKeys` in the enclosing scope and fail to compile.
        private enum CodingKeys: String, CodingKey {
            case threadId, virtualMcpId, status, title, lastMessage
            case hasPreview, hasMessages
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            threadId = try c.decode(String.self, forKey: .threadId)
            virtualMcpId = try c.decodeIfPresent(String.self, forKey: .virtualMcpId)
            // Same reason as the board status: an unknown run state must not
            // throw away the whole room.
            status = try c.decodeIfPresent(String.self, forKey: .status)
                .flatMap(Status.init(rawValue:))
            title = try c.decodeIfPresent(String.self, forKey: .title)
            lastMessage = try c.decodeIfPresent(String.self, forKey: .lastMessage)
            hasPreview = try c.decodeIfPresent(Bool.self, forKey: .hasPreview) ?? false
            hasMessages = try c.decodeIfPresent(Bool.self, forKey: .hasMessages) ?? false
        }

        init(threadId: String, virtualMcpId: String? = nil, status: Status? = nil,
             title: String? = nil, lastMessage: String? = nil,
             hasPreview: Bool = false, hasMessages: Bool = false)
        {
            self.threadId = threadId
            self.virtualMcpId = virtualMcpId
            self.status = status
            self.title = title
            self.lastMessage = lastMessage
            self.hasPreview = hasPreview
            self.hasMessages = hasMessages
        }
    }
}

extension [Room] {
    /// Grouped into the board's columns, each ordered by `sortOrder` descending —
    /// Studio's manual rank, which is roughly newest-first.
    func byColumn() -> [(status: Room.Status, rooms: [Room])] {
        Room.Status.allCases.map { status in
            (status, filter { $0.status == status }
                .sorted { $0.sortOrder > $1.sortOrder })
        }
    }
}

extension Date {
    static func fromISO(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}
