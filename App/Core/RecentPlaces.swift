import Foundation

/// navigation.search-recent (web navigation/recent.ts `place`/`places`/`forgetPlaces`): the last places you had on
/// screen (a room and its thread, with the room's and the thread's titles as they were), on this device, per account,
/// newest first. The home's search lists the first ones while nothing is typed. Cleared on sign-out: they keep titles.
enum RecentPlaces {
    struct Place: Codable, Hashable {
        let roomID: String
        let thread: String
        /// The room's title.
        let room: String
        /// The thread's title ("" for main).
        let title: String
    }

    /// web `PLACES_KEPT`: the search shows the first ones, the rest stand in when one is on screen.
    static let kept = 10
    /// web app-navigation/search.ts `RECENT_PLACES`.
    static let shown = 3
    private static let prefix = "recentPlaces."
    /// The UI tests start clean: with samples the places last until the app quits.
    @MainActor private static var sample: [String: [Place]] = [:]

    @MainActor static func places(account: String) -> [Place] {
        if HomeModel.usesSampleData { return sample[account] ?? [] }
        guard let data = UserDefaults.standard.data(forKey: prefix + account),
              let list = try? JSONDecoder().decode([Place].self, from: data) else { return [] }
        return Array(list.prefix(kept))
    }

    /// A thread of a room is on screen (web `enter`). The room's old call chat and `pre:` threads are never a place.
    @MainActor static func enter(account: String, _ place: Place) {
        guard place.thread != RoomModel.callChat, !place.thread.hasPrefix("pre:") else { return }
        let before = places(account: account), after = recorded(before, place)
        guard after != before else { return }
        if HomeModel.usesSampleData { sample[account] = after; return }
        guard let data = try? JSONEncoder().encode(after) else { return }
        UserDefaults.standard.set(data, forKey: prefix + account)
    }

    /// web `place`: the place goes to the top, once (the same room and thread drop out further down).
    static func recorded(_ places: [Place], _ next: Place) -> [Place] {
        if places.first == next { return places }
        return Array(([next] + places.filter { $0.roomID != next.roomID || $0.thread != next.thread }).prefix(kept))
    }

    @MainActor static func clearAll() {
        sample = [:]
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
