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
        static let plus = "home.plus"
        static let newRoom = "home.newRoom"
        static let newRoomText = "home.newRoomText"
        static let newRoomCreate = "home.newRoomCreate"
        static let newMessage = "home.newMessage"
        static let newMessageSearch = "home.newMessageSearch"
        static let writeTo = "home.writeTo"
        static let requestSent = "home.requestSent"
        static let archived = "home.archived"
        static let archivedList = "home.archivedList"
        static let company = "home.company"
        static let markRead = "home.markRead"
        static let edit = "home.edit"
        static let editTitle = "home.editTitle"
        static let editSave = "home.editSave"
        static let archive = "home.archive"
        static let leave = "home.leave"
        static let confirmLeave = "home.confirmLeave"
        static let ask = "home.ask"
        static let askSend = "home.askSend"
        static let routeNew = "home.routeNew"
        static let centerCount = "home.centerCount"
        static func routePick(_ id: String) -> String { "home.routePick.\(id)" }
        static func preview(_ id: String) -> String { "home.preview.\(id)" }
        static func waits(_ id: String) -> String { "home.waits.\(id)" }
        static func busy(_ id: String) -> String { "home.busy.\(id)" }
        static func online(_ id: String) -> String { "home.online.\(id)" }
        static func offline(_ id: String) -> String { "home.offline.\(id)" }
        static func request(_ email: String) -> String { "home.request.\(email)" }
        static func accept(_ email: String) -> String { "home.accept.\(email)" }
        static func decline(_ email: String) -> String { "home.decline.\(email)" }
        static func sent(_ email: String) -> String { "home.sent.\(email)" }
        static func person(_ email: String) -> String { "home.person.\(email)" }
        static func restore(_ id: String) -> String { "home.restore.\(id)" }
        static func join(_ id: String) -> String { "home.join.\(id)" }
        static func searchThread(_ id: String) -> String { "home.searchThread.\(id)" }
        static func searchMessage(_ id: Int) -> String { "home.searchMessage.\(id)" }
        static func invite(_ id: String) -> String { "home.invite.\(id)" }
        static func chip(_ id: String) -> String { "home.chip.\(id)" }
    }

    /// Esperando você.
    enum Inbox {
        static let list = "inbox.list"
        static let filter = "inbox.filter"
        static let undo = "inbox.undo"
        static let replyField = "inbox.replyField"
        static let send = "inbox.send"
        static func item(_ id: String) -> String { "inbox.item.\(id)" }
        static func reply(_ id: String) -> String { "inbox.reply.\(id)" }
        static func resolve(_ id: String) -> String { "inbox.resolve.\(id)" }
        static func approve(_ id: String) -> String { "inbox.approve.\(id)" }
        static func reject(_ id: String) -> String { "inbox.reject.\(id)" }
    }

    enum Onboarding {
        static let step = "onboarding.step"
        static let name = "onboarding.name"
        static let room = "onboarding.room"
        static let agentConnected = "onboarding.agentConnected"
        static let back = "onboarding.back"
        static let skip = "onboarding.skip"
        static let next = "onboarding.next"
    }

    /// Configurações, perfil, trava.
    enum Account {
        static let settings = "account.settings"
        static let open = "account.open"
        static let done = "account.done"
        static let status = "account.status"
        static let photo = "account.photo"
        static let name = "account.name"
        static let handle = "account.handle"
        static let publicProfile = "account.public"
        static let theme = "account.theme"
        static let language = "account.language"
        static let faceID = "account.faceID"
        static let readReceipts = "account.readReceipts"
        static let logins = "account.logins"
        static let profile = "account.profile"
        static let unlock = "account.unlock"
    }

    /// A room opened from a link: access, invite, missing.
    enum Gate {
        static let ask = "gate.ask"
        static let asked = "gate.asked"
        static let accept = "gate.accept"
        static let decline = "gate.decline"
        static let missing = "gate.missing"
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
        static let unconfirmed = "room.unconfirmed"
        static let resend = "room.resend"
        static let checked = "room.checked"
        static func thread(_ id: String) -> String { "room.thread.\(id)" }
        static func message(_ id: Int) -> String { "room.message.\(id)" }
        static func quote(_ id: Int) -> String { "room.quote.\(id)" }
        static func avatar(_ id: Int) -> String { "room.avatar.\(id)" }
        static func reaction(_ id: Int, _ emoji: String) -> String { "room.reaction.\(id).\(emoji)" }
    }
}
