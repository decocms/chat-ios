import Foundation

/// The pills under a list's top bar (web list-pills/model.ts, decocms/chat#1564, version B; Gimenes, deco.chat
/// df22340d msgs 4726, 4745): one row of filter pills for the Inbox's Pra você and for a room's threads. They replace
/// the ⇅ menu: a list has one filter and no sort, always newest first (msg 4594). Pure.
enum ListFilter: String, Equatable {
    /// Every row, the rows with something new for you, the rows that wait on you, or the open threads (not done, no DM).
    case all, unread, waiting, open
}

/// The Inbox's pills (web `InboxPill`). "all" is Pra você; "dms" is the DM list; the other three filter Pra você.
enum InboxPill: String, CaseIterable, Identifiable, Equatable {
    case all, dms, unread, waiting, open
    var id: String { rawValue }
}

/// A room's pills (web `RoomPill`): Pra você and Todas (the room's chips), Não lidas, and Fixados on a computer.
enum RoomPill: String, CaseIterable, Identifiable, Equatable {
    case you, all, unread, pins
    var id: String { rawValue }
}

/// What a pill needs to know of a row (web `ListRowFacts`).
struct ListRowFacts: Equatable {
    /// The newest activity.
    var at: Double
    /// Something new for you: bold, or a red number.
    var unread: Bool
    /// It waits on you: something asks you (a question, a request, a review), or a conversation unread for you.
    var waitsOnYou: Bool
    /// A thread that is not done. A DM or group is not a thread.
    var open: Bool
}

enum ListPills {
    /// web `INBOX_PILLS`.
    static let inboxPills: [InboxPill] = InboxPill.allCases
    /// The phone's Threads tab (web HomePanel `threadsPills`): the Inbox's pills without DMs, the tab bar's DMs.
    static let threadsTabPills: [InboxPill] = [.all, .unread, .waiting, .open]

    /// web `roomPills`: a phone has no Fixados (its pinned items are the room's own section).
    static func roomPills(pins: Bool) -> [RoomPill] { pins ? [.you, .all, .unread, .pins] : [.you, .all, .unread] }

    /// web `inboxFilter`: Pra você and DMs show every row of their list.
    static func inboxFilter(_ pill: InboxPill) -> ListFilter {
        switch pill {
        case .all, .dms: .all
        case .unread: .unread
        case .waiting: .waiting
        case .open: .open
        }
    }

    /// web `roomFilter`: Não lidas filters the room's threads; Pra você and Todas are the room's own chips.
    static func roomFilter(_ pill: RoomPill) -> ListFilter { pill == .unread ? .unread : .all }

    /// web `inboxPill`: a stored pill, checked; an unknown or missing one is Pra você.
    static func inboxPill(_ stored: String?) -> InboxPill { stored.flatMap(InboxPill.init(rawValue:)) ?? .all }

    /// web `listShows`: does a row pass the filter.
    static func shows(_ filter: ListFilter, _ row: ListRowFacts) -> Bool {
        switch filter {
        case .unread: row.unread
        case .waiting: row.waitsOnYou
        case .open: row.open
        case .all: true
        }
    }

    /// web `arrangeList`: the rows drawn, newest first (equal times keep the order they came in), through the filter.
    /// `keep`: the open row, never left out.
    static func arrange<T>(_ rows: [T], _ filter: ListFilter, facts: (T) -> ListRowFacts,
                           keep: ((T) -> Bool)? = nil) -> [T] {
        var lines: [(row: T, index: Int, facts: ListRowFacts)] = []
        for (index, row) in rows.enumerated() {
            let one = facts(row)
            if shows(filter, one) || keep?(row) == true { lines.append((row, index, one)) }
        }
        lines.sort { a, b in a.facts.at != b.facts.at ? a.facts.at > b.facts.at : a.index < b.index }
        return lines.map(\.row)
    }

    /// web `listCounts`: the numbers on the pills, how many rows are unread and how many wait on you.
    static func counts<T>(_ rows: [T], facts: (T) -> ListRowFacts) -> (unread: Int, waiting: Int) {
        var unread = 0, waiting = 0
        for row in rows {
            let one = facts(row)
            if one.unread { unread += 1 }
            if one.waitsOnYou { waiting += 1 }
        }
        return (unread, waiting)
    }

    /// web `conversationFacts`: a DM's or group's row is unread when bold or with a red number, waits on you with a
    /// red number, and is never open (not a thread).
    static func conversationFacts(at: Double, red: Int, unread: Bool) -> ListRowFacts {
        ListRowFacts(at: at, unread: unread || red > 0, waitsOnYou: red > 0, open: false)
    }
}
