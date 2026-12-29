import CoreGraphics
import Foundation

/// chat.day-pill (web DayPill.svelte + model.ts `pillLabel`, desktop dayline.rs, Android features/chat/DayPill.kt): while
/// you scroll, a pill at the top of the chat says the day of the topmost message in view; it fades 5 s after the scroll
/// stops. Not on a scroll you did not make, not over a day divider that already says it, not in a chat that does not
/// scroll. Also the timeline's day divider's words (`day`). Compiled into DecoUITests too (UITests/DayPillTests.swift).
enum DayPill {
    /// The pill stays this long after your last scroll (dayline.rs HOLD).
    static let hold: Duration = .seconds(5)
    /// Fades: in as the web's `duration-150`, out as its `duration-400`.
    static let fadeIn = 0.15
    static let fadeOut = 0.4
    /// The pill's line under the chat's top edge (8 above it + about half its height), and its band.
    static let line: CGFloat = 20
    static let band: CGFloat = 40

    /// One row in view, in one vertical space where y grows down: a message (its time, ms) or a day divider (`ts` nil).
    struct Row: Equatable {
        var ts: Double?
        var minY: CGFloat
        var maxY: CGFloat
        var isDay: Bool { ts == nil }
    }

    /// The time of the message the pill speaks for, or nil when it hides. [top]: the chat's visible top edge. The
    /// message is the lowest one whose top is at or above the pill's line, else the topmost; a day divider inside the
    /// pill's band hides it.
    static func at(_ rows: [Row], top: CGFloat) -> Double? {
        if rows.contains(where: { $0.isDay && $0.maxY > top && $0.minY < top + band }) { return nil }
        let messages = rows.filter { !$0.isDay && $0.maxY > $0.minY }
        let reached = messages.filter { $0.minY <= top + line }
        return (reached.max { $0.minY < $1.minY } ?? messages.min { $0.minY < $1.minY })?.ts
    }

    /// The timeline's day divider (chat.messages): "Hoje", "Ontem", else "terça-feira, 1 de dezembro".
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch days(from: date, to: now, calendar: calendar) {
        case 0: return String(localized: "Hoje")
        case 1: return String(localized: "Ontem")
        default: return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    /// The floating pill's text: the divider's "Hoje" / "Ontem", the weekday 2 to 6 days ago ("Terça", "Tuesday"; 7
    /// days ago is today's weekday), else the short date ("16 dez", "29 dez 2021"; "Dec 16", "Dec 29, 2021").
    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let days = days(from: date, to: now, calendar: calendar)
        if days == 0 || days == 1 { return day(date, now: now, calendar: calendar) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        if (2...6).contains(days) {
            formatter.dateFormat = "EEEE"
            var weekday = formatter.string(from: date)
            if weekday.hasSuffix("-feira") { weekday.removeLast("-feira".count) }
            return weekday.prefix(1).uppercased(with: locale) + weekday.dropFirst()
        }
        let year = calendar.component(.year, from: date) != calendar.component(.year, from: now)
        if locale.language.languageCode?.identifier == "pt" {
            // "29 dez 2021", not "29 de dez. de 2021".
            formatter.dateFormat = "LLL"
            var month = formatter.string(from: date).lowercased(with: locale)
            if month.hasSuffix(".") { month.removeLast() }
            let d = calendar.component(.day, from: date)
            return year ? "\(d) \(month) \(calendar.component(.year, from: date))" : "\(d) \(month)"
        }
        formatter.dateFormat = year ? "MMM d, yyyy" : "MMM d"
        return formatter.string(from: date)
    }

    private static func days(from date: Date, to now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}
