/// Accessibility identifiers used to drive the app from AXe and the UI tests.
///
/// Every interactive or assertable element gets one. Coordinate-based taps are
/// flaky; identifier-based taps are not. Adding a case here is part of adding a
/// view — the UI tests and the agent loop both address the UI through this list.
enum A11y {
    enum Auth {
        static let title = "auth.title"
        static let signIn = "auth.signIn"
        static let error = "auth.error"
    }

    enum Repos {
        /// Navigation titles are asserted by their visible text, not an identifier.
        static let title = "Repos"
        static let list = "repos.list"
        static func row(_ repoID: String) -> String { "repos.row.\(repoID)" }
    }

    enum Rooms {
        static let list = "rooms.list"
        static func row(_ roomID: String) -> String { "rooms.row.\(roomID)" }
        static func attention(_ roomID: String) -> String { "rooms.attention.\(roomID)" }
    }
}
