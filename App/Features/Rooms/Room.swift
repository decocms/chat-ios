import Foundation

/// A room is an agent: a code agent is its repo, a plain agent its subject.
/// Mirrors how Studio groups threads by virtual MCP (see decocms/studio#5254).
struct Room: Identifiable, Hashable {
    enum Kind: Hashable {
        case repo
        case subject
    }

    let id: String
    let name: String
    let kind: Kind
    let lastMessage: String?

    var symbol: String {
        switch kind {
        case .repo: "chevron.left.forwardslash.chevron.right"
        case .subject: "sparkles"
        }
    }
}

extension Room {
    /// Stand-in until the Studio API client lands in M1/M2.
    static let samples: [Room] = [
        Room(id: "decocms/studio", name: "decocms/studio", kind: .repo,
             lastMessage: "Mario opened a PR on rooms-not-threads"),
        Room(id: "deco-cx/deco-ios", name: "deco-cx/deco-ios", kind: .repo,
             lastMessage: "Harness is green — build, run, screenshot"),
        Room(id: "growth", name: "Growth", kind: .subject,
             lastMessage: "Scout summarised this week's signups"),
    ]
}
