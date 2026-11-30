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
        static let search = "home.search"
        static func chip(_ id: String) -> String { "home.chip.\(id)" }
    }

    /// Inside one room.
    enum Room {
        static let timeline = "room.timeline"
        static let composer = "room.composer"
        static let send = "room.send"
        static let sendError = "room.sendError"
        static let offline = "room.offline"
        static let presence = "room.presence"
        static let title = "room.title"
        static let threads = "room.threads"
        static let threadTabs = "room.threadTabs"
        static let older = "room.older"
        static let replyBar = "room.replyBar"
        static func thread(_ id: String) -> String { "room.thread.\(id)" }
        static func message(_ id: Int) -> String { "room.message.\(id)" }
        static func quote(_ id: Int) -> String { "room.quote.\(id)" }
        static func reaction(_ id: Int, _ emoji: String) -> String { "room.reaction.\(id).\(emoji)" }
    }
}
