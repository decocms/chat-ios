import Foundation

/// ⇅ "Ordenar e mostrar" (web/desktop/Android twins; mock ordenar.html `arrange()`): what a list of threads or DMs
/// shows and in which order. Each list keeps its own choice, per person, on this device: Pra você (`inbox`), the DMs
/// (`dms`) and each room's threads (`room:<id>`). Default: Todas, Recentes.
struct ListPrefs: Equatable {
    enum Show: String, CaseIterable, Identifiable {
        /// Todas: everything.
        case all
        /// Esperando você: the rows that wait on you (an @, a red number, an ask: what makes a row "Pra você").
        case you
        /// Esperando resposta: you wrote last and the row is not done. An approximation: the "waiting on the other
        /// person" clock does not exist yet.
        case them
        var id: String { rawValue }
    }

    enum Sort: String, CaseIterable, Identifiable {
        /// Recentes: the newest first, unread plays no part (web conversationOrder, decocms/chat#1523).
        case recent
        /// Notificações primeiro: the rows with an @ or a red number first, then the rest (`notifiedFirst`, #1545).
        case notif
        /// Abertas primeiro: open rows first, done ones at the end (decocms/chat#1090). Not in the DMs (no "done").
        case open
        var id: String { rawValue }
    }

    var show: Show = .all
    var sort: Sort = .recent

    static let standard = ListPrefs()
    var isDefault: Bool { self == .standard }

    /// The list a choice belongs to.
    enum List: Equatable {
        case inbox, dms
        case room(String)

        var key: String {
            switch self {
            case .inbox: "inbox"
            case .dms: "dms"
            case let .room(id): "room:\(id)"
            }
        }

        /// DMs have no "done": no "Abertas primeiro" there.
        var hasDone: Bool { self != .dms }

        func sorts() -> [Sort] { Sort.allCases.filter { hasDone || $0 != .open } }
    }

    /// What the list honours: a stored "open" in the DMs reads as "recent".
    func effective(for list: List) -> ListPrefs {
        var out = self
        if !list.hasDone, out.sort == .open { out.sort = .recent }
        return out
    }

    // MARK: On this device, per person and per list (UserDefaults)

    static func storageKey(user: String, list: List) -> String { "listPrefs.\(user.lowercased()).\(list.key)" }

    static func load(user: String?, list: List, defaults: UserDefaults = .standard) -> ListPrefs {
        guard let user, !user.isEmpty,
              let saved = defaults.dictionary(forKey: storageKey(user: user, list: list)) as? [String: String]
        else { return .standard }
        return ListPrefs(show: saved["show"].flatMap(Show.init) ?? .all, sort: saved["sort"].flatMap(Sort.init) ?? .recent)
            .effective(for: list)
    }

    static func save(_ prefs: ListPrefs, user: String?, list: List, defaults: UserDefaults = .standard) {
        guard let user, !user.isEmpty else { return }
        let key = storageKey(user: user, list: list)
        if prefs.isDefault { defaults.removeObject(forKey: key) }
        else { defaults.set(["show": prefs.show.rawValue, "sort": prefs.sort.rawValue], forKey: key) }
    }
}

/// What the order and the filter read of one row.
struct RowFacts: Equatable {
    /// A red number or an @ on the row.
    var badge = false
    /// It waits on you (the list's "Pra você" notion: an @, a red number, an ask of you).
    var waitsOnYou = false
    /// You wrote its last line (not your agent).
    var youWroteLast = false
    /// Marked done.
    var done = false
}

enum ListArrange {
    /// The rows to draw. `rows` come newest first (the list's own recency order, Recentes); each sort is a stable
    /// partition, so recency holds inside each part. `keep`, the open row, is never filtered out (it keeps its place
    /// with `HeldRow` where the list has one). A pinned row (the room's main) is drawn apart, outside all this.
    static func apply<T>(_ rows: [T], prefs: ListPrefs, list: ListPrefs.List, id: (T) -> String, keep: String? = nil,
                         facts: (T) -> RowFacts) -> [T] {
        let prefs = prefs.effective(for: list)
        let shown: [T]
        switch prefs.show {
        case .all: shown = rows
        case .you: shown = rows.filter { id($0) == keep || facts($0).waitsOnYou }
        case .them: shown = rows.filter { row in
            let f = facts(row)
            return id(row) == keep || (f.youWroteLast && !f.done)
        }
        }
        switch prefs.sort {
        case .recent: return shown
        case .notif: return notifiedFirst(shown) { facts($0).badge ? 1 : 0 }
        case .open: return shown.filter { !facts($0).done } + shown.filter { facts($0).done }
        }
    }
}
