import Foundation

/// One entry in a room's timeline.
///
/// Studio keeps two separate lists for a task — `TASK_BOARD_COMMENT_LIST` and
/// `TASK_BOARD_ACTIVITY_LIST` — but they are one conversation: the agent posts its
/// PR write-up as a *comment*, while a reviewer's verdict (with its notes) arrives
/// as *activity*. Read apart, either one is missing half the story, so they merge
/// on time into a single list.
enum RoomMessage: Identifiable, Hashable {
    case comment(Comment)
    case event(Activity)

    var id: String {
        switch self {
        case let .comment(comment): comment.id
        case let .event(activity): activity.id
        }
    }

    var date: Date {
        switch self {
        case let .comment(comment): comment.createdAt ?? .distantPast
        case let .event(activity): activity.occurredAt ?? .distantPast
        }
    }
}

extension RoomMessage {
    /// A message. `authorId` is the only human/agent discriminator there is —
    /// Studio sends no author type, name or avatar.
    struct Comment: Identifiable, Hashable, Decodable {
        let id: String
        let taskBoardItemId: String?
        let parentId: String?
        let authorId: String
        let body: String
        let resolved: Bool
        let createdAt: Date?

        var isFromAgent: Bool { authorId == Room.superAgentID }
        var isReply: Bool { parentId != nil }

        private enum CodingKeys: String, CodingKey {
            case id, taskBoardItemId, parentId, authorId, body, resolved, createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            taskBoardItemId = try c.decodeIfPresent(String.self, forKey: .taskBoardItemId)
            parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
            authorId = try c.decodeIfPresent(String.self, forKey: .authorId) ?? "unknown"
            body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
            resolved = try c.decodeIfPresent(Bool.self, forKey: .resolved) ?? false
            createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt).flatMap(Date.fromISO)
        }

        init(id: String, authorId: String, body: String, parentId: String? = nil,
             resolved: Bool = false, createdAt: Date? = nil)
        {
            self.id = id
            taskBoardItemId = nil
            self.parentId = parentId
            self.authorId = authorId
            self.body = body
            self.resolved = resolved
            self.createdAt = createdAt
        }
    }

    /// A change to the task. `actorId` is nil when the system or an agent did it.
    struct Activity: Identifiable, Hashable, Decodable {
        let id: String
        let action: String
        let actorId: String?
        let occurredAt: Date?
        /// Action-specific payload, kept as strings because the server's shape
        /// varies per action and unknown actions must still render.
        let data: [String: String]

        var reviewer: String? { data["reviewer"] }
        /// Reviewers put their real prose here, so it reads as a message body.
        var notes: String? { data["notes"] }

        /// A summary a person can read, without needing to know the action names.
        var summary: String {
            switch action {
            case "status_changed":
                let to = data["to"].map(Self.statusLabel) ?? "another column"
                if let reason = data["reason"] {
                    return reason == "rerun" ? "Re-ran the task" : "Retried after an error"
                }
                return "Moved to \(to)"
            case "assignee_changed":
                let to = data["to"]
                return to == Room.superAgentID
                    ? "Handed to the Super Agent"
                    : (to == nil ? "Unassigned" : "Reassigned")
            case "review_requested":
                return "Requested \(Self.reviewerLabel(data["reviewer"])) review"
            case "review_approved":
                return "\(Self.reviewerLabel(data["reviewer"])) approved"
            case "review_changes_requested":
                return "\(Self.reviewerLabel(data["reviewer"])) requested changes"
            case "merge_failed":
                return "Merge failed"
            default:
                // Unknown actions still say something rather than vanishing.
                return action.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }

        var symbol: String {
            switch action {
            case "status_changed": "arrow.right.circle"
            case "assignee_changed": "person.crop.circle"
            case "review_requested": "eye"
            case "review_approved": "checkmark.seal.fill"
            case "review_changes_requested": "exclamationmark.bubble"
            case "merge_failed": "exclamationmark.triangle.fill"
            default: "circle.dotted"
            }
        }

        var isFailure: Bool {
            action == "merge_failed" || action == "review_changes_requested"
        }

        private static func statusLabel(_ raw: String) -> String {
            Room.Status(rawValue: raw)?.label ?? raw
        }

        private static func reviewerLabel(_ raw: String?) -> String {
            switch raw {
            case "qa": "QA"
            case "code_review": "Code review"
            default: raw?.capitalized ?? "A reviewer"
            }
        }

        private enum CodingKeys: String, CodingKey {
            case id, action, actorId, occurredAt, data
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            action = try c.decodeIfPresent(String.self, forKey: .action) ?? "unknown"
            actorId = try c.decodeIfPresent(String.self, forKey: .actorId)
            occurredAt = try c.decodeIfPresent(String.self, forKey: .occurredAt).flatMap(Date.fromISO)
            data = try c.decodeIfPresent(LooseStringMap.self, forKey: .data)?.values ?? [:]
        }

        init(id: String, action: String, actorId: String? = nil,
             data: [String: String] = [:], occurredAt: Date? = nil)
        {
            self.id = id
            self.action = action
            self.actorId = actorId
            self.data = data
            self.occurredAt = occurredAt
        }
    }
}

/// `activity.data` mixes strings, numbers, booleans and nulls depending on the
/// action, so every value is flattened to a string rather than modelled per action.
/// A new action on the server then costs nothing here.
private struct LooseStringMap: Decodable {
    let values: [String: String]

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue _: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var result: [String: String] = [:]
        for key in container.allKeys {
            if let string = try? container.decode(String.self, forKey: key) {
                result[key.stringValue] = string
            } else if let bool = try? container.decode(Bool.self, forKey: key) {
                result[key.stringValue] = String(bool)
            } else if let number = try? container.decode(Double.self, forKey: key) {
                // Whole numbers read as "1", not "1.0".
                result[key.stringValue] = number == number.rounded()
                    ? String(Int(number)) : String(number)
            }
            // null and nested objects are simply absent.
        }
        values = result
    }
}

extension RoomMessage {
    /// One timeline, oldest first — which is how both endpoints already return.
    static func timeline(comments: [Comment], activity: [Activity]) -> [RoomMessage] {
        (comments.map(RoomMessage.comment) + activity.map(RoomMessage.event))
            .sorted { $0.date < $1.date }
    }
}
