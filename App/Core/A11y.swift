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

    /// Home: your rooms.
    enum Home {
        static let list = "home.list"
        static func row(_ roomID: String) -> String { "home.row.\(roomID)" }
        static func unread(_ roomID: String) -> String { "home.unread.\(roomID)" }
        static let loading = "home.loading"
        static let empty = "home.empty"
        static let error = "home.error"
        static let account = "home.account"
        static let signOut = "home.signOut"
    }

    /// Inside one room.
    enum Room {
        static let timeline = "room.timeline"
        static let composer = "room.composer"
        static let send = "room.send"
        static let sendError = "room.sendError"
        static let offline = "room.offline"
        static func message(_ id: Int) -> String { "room.message.\(id)" }
    }
}
