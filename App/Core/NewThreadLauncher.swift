import Foundation

/// "Nova thread" (web app-navigation/newThreadLauncher.ts and newThread.ts `threadRooms`, decocms/chat#1572; Viktor's
/// approved mock v2, deco.chat b1e9be13fb69): the pure parts of the launcher. The Inbox's + opens it with a room picker
/// in its header; a room's + opens it in that room, with no picker. Kept free of the app's views so the unit test
/// (UITests/NewThreadLauncherTests.swift) compiles it directly.
enum NewThreadLauncher {
    /// A room the launcher can make a thread in (web `RoomSummary`'s fields it reads).
    struct Room: Equatable, Identifiable {
        let id: String
        let title: String
        /// When you last opened it (`opened_at` in /api/me), 0 for never.
        var openedAt: Double = 0
        var updatedAt: Double = 0
    }

    /// Where the launcher opens (web `NewThreadTarget`). `room`: a room's + (the room is fixed).
    enum Target: Equatable {
        case inbox
        case room(id: String, title: String)
    }

    /// web newThread.ts `threadRooms`' order: the room you opened last first, then the newest. The caller passes your
    /// rooms only (no DM, no group, no smart Inbox, no chat channel).
    static func ordered(_ rooms: [Room]) -> [Room] {
        rooms.enumerated().sorted { a, b in
            if a.element.openedAt != b.element.openedAt { return a.element.openedAt > b.element.openedAt }
            if a.element.updatedAt != b.element.updatedAt { return a.element.updatedAt > b.element.updatedAt }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The recent rooms that ⌘1…⌘9 pick, in the picker's order.
    static let recentSlots = 9

    /// web `pickerGroups`: Recentes (the first nine, in `ordered`'s order) and Outras salas (the rest, by name).
    static func pickerGroups(_ rooms: [Room]) -> (recent: [Room], others: [Room]) {
        let recent = Array(rooms.prefix(recentSlots))
        let others = rooms.dropFirst(recentSlots).sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        return (recent, others)
    }

    /// web `defaultRoom`: the room on screen when you can post a thread in it, else the one you opened last.
    static func defaultRoom(_ rooms: [Room], onScreen: String?) -> String? {
        if let onScreen, rooms.contains(where: { $0.id == onScreen }) { return onScreen }
        return rooms.first?.id
    }

    /// web `cycleRoom`: ⌘↑ / ⌘↓, the room before or after `current` among `order`, around the ends.
    static func cycleRoom(_ order: [String], current: String?, step: Int) -> String? {
        guard !order.isEmpty else { return nil }
        guard let current, let at = order.firstIndex(of: current) else { return step == 1 ? order.first : order.last }
        return order[(at + step + order.count) % order.count]
    }

    /// The picker's search (web Command's filter on the title).
    static func matching(_ rooms: [Room], _ query: String) -> [Room] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return rooms }
        return rooms.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    /// The draft that closing keeps (web `LauncherDraft`): the Inbox's launcher keeps its room too; a room's launcher
    /// has one draft per room. In memory while the app lives, as the web's while the tab lives.
    struct Draft: Equatable {
        var text: String
        var room: String?
    }

    static func draftKey(_ target: Target) -> String {
        switch target {
        case .inbox: "inbox"
        case let .room(id, _): "room:\(id)"
        }
    }

    @MainActor
    final class Drafts {
        static let shared = Drafts()
        private var kept: [String: Draft] = [:]
        func read(_ key: String) -> Draft? { kept[key] }
        /// An empty text drops the draft (web `keepDraft`).
        func keep(_ key: String, _ draft: Draft) {
            if draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { kept[key] = nil } else { kept[key] = draft }
        }
        func drop(_ key: String) { kept[key] = nil }
    }
}
