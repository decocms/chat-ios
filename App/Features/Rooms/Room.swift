import Foundation

/// A room is a branch of a repo — the place the work on that branch is discussed.
/// `main` is always a repo's first room and cannot be closed; every other room
/// arrives with its branch and archives when the branch merges.
///
/// Inside a room live the three surfaces of a Studio cycle: the conversation with
/// teammates and agents, the tasks, and the preview of what has been built.
struct Room: Identifiable, Hashable {
    /// The default branch. Kept as a constant because "is this the first room"
    /// is asked in both ordering and UI, and a stray literal would drift.
    static let defaultBranch = "main"

    let repoID: String
    let branch: String
    let summary: String?
    let openTasks: Int
    /// Something in this room is waiting on a person — Studio marks the
    /// underlying thread `requires_action`.
    let needsAttention: Bool

    /// Unique within a repo, and stable across refetches, unlike an index.
    var id: String { "\(repoID)#\(branch)" }

    var isDefault: Bool { branch == Self.defaultBranch }
}

extension [Room] {
    /// `main` first, then the rest alphabetically. Ordering lives here rather than
    /// in the view so the list cannot reorder itself between refreshes.
    func inRoomOrder() -> [Room] {
        sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.branch.localizedStandardCompare(rhs.branch) == .orderedAscending
        }
    }
}

extension Room {
    static func samples(repoID: String = "vir_deco_ios") -> [Room] {
        [
            Room(repoID: repoID, branch: "vibegui/rooms-are-branches",
                 summary: "Mario pushed 3 commits", openTasks: 2, needsAttention: true),
            Room(repoID: repoID, branch: Room.defaultBranch,
                 summary: "Harness is green — build, run, screenshot",
                 openTasks: 0, needsAttention: false),
            Room(repoID: repoID, branch: "fix/keychain-entitlement",
                 summary: "Preview ready", openTasks: 1, needsAttention: false),
        ]
    }
}
