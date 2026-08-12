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

    /// The board: rooms grouped into kanban columns.
    enum Rooms {
        /// Navigation titles are asserted by their visible text, not an identifier.
        static let title = "Rooms"
        static let list = "rooms.list"
        static func row(_ roomID: String) -> String { "rooms.row.\(roomID)" }
        static func column(_ status: String) -> String { "rooms.column.\(status)" }
        static func blocked(_ roomID: String) -> String { "rooms.blocked.\(roomID)" }
        static func agent(_ roomID: String) -> String { "rooms.agent.\(roomID)" }
        static let loading = "rooms.loading"
        static let empty = "rooms.empty"
        static let error = "rooms.error"
        static let orgPicker = "rooms.orgPicker"
    }

    /// Inside one room.
    enum Room {
        static let title = "room.title"
        static let timeline = "room.timeline"
        static let composer = "room.composer"
        static let send = "room.send"
        static func comment(_ id: String) -> String { "room.comment.\(id)" }
        static func activity(_ id: String) -> String { "room.activity.\(id)" }
    }
}
