import Foundation

/// Broadcasts ("Comunicados", decocms/chat shared/broadcast.ts and web/features/broadcasts/model.ts), the recipient's
/// side. A person sends one message to many; each recipient gets a thread in their DM with the sender, with one task
/// they own and no thread owner. The thread carries `broadcast {mode, due, sender}` (Epic.broadcast), and the recipient
/// has a `c<task>` wait (text `mode|due`, author the sender) until the task or the thread is done. Reading it does not
/// clear it: "Marcar como feito" / "Ciente" (`epic.status` done, `via: "broadcast"`) or a ✓ on the wait does.
struct Broadcast: Codable, Equatable {
    /// "done" (Feito) or "ack" (Ciente); anything else reads as "done".
    let mode: String
    /// The due day, YYYY-MM-DD.
    var due: String? = nil
    /// The sender's email.
    let sender: String

    enum Mode: Equatable { case done, ack }

    var kind: Mode { Self.mode(mode) }

    static func mode(_ raw: String?) -> Mode { raw == "ack" ? .ack : .done }

    /// The app's language is English (the strings catalog picked it), else Portuguese.
    static var english: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true }

    // MARK: The c wait

    /// A `c<task>` wait read back (shared/broadcast.ts broadcastWait): its mode and due day; nil for any other wait.
    static func wait(_ wait: Me.Wait) -> (mode: Mode, due: String?)? {
        guard wait.ref.hasPrefix("c") else { return nil }
        let parts = (wait.text ?? "").split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (mode(parts.first), parts.count > 1 ? day(parts[1]) : nil)
    }

    /// A YYYY-MM-DD day, or nil.
    static func day(_ text: String?) -> String? {
        guard let text, text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              date(text) != nil else { return nil }
        return text
    }

    private static func date(_ day: String) -> DateComponents? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let when = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day, .weekday], from: when)
        // 2026-02-30 rolls over to March: not a day
        guard back.year == p[0], back.month == p[1], back.day == p[2] else { return nil }
        return back
    }

    /// A due day as the web shows it (toLocaleDateString weekday short, 2-digit day and month): "sex., 19/12" in
    /// Portuguese, "Fri, 12/19" in English. Anything that is not a day comes back as it is.
    static func dueLabel(_ due: String, english: Bool = Broadcast.english) -> String {
        guard let d = date(due), let weekday = d.weekday, let day = d.day, let month = d.month else { return due }
        let pt = ["dom.", "seg.", "ter.", "qua.", "qui.", "sex.", "sáb."], en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let two = { (n: Int) in String(format: "%02d", n) }
        return english ? "\(en[weekday - 1]), \(two(month))/\(two(day))" : "\(pt[weekday - 1]), \(two(day))/\(two(month))"
    }

    /// A `c` wait as one line (web broadcastWaitLabel): "Comunicado de Ana · prazo sex., 19/12". nil for other waits.
    static func waitLabel(_ wait: Me.Wait, english: Bool = Broadcast.english) -> String? {
        guard let parsed = Self.wait(wait) else { return nil }
        let author = wait.author ?? ""
        let from = wait.author_name.flatMap { $0.isEmpty ? nil : $0 }
            ?? author.split(separator: "@").first.map(String.init) ?? author
        let head = String(localized: "Comunicado de \(from)")
        guard let due = parsed.due else { return head }
        return head + " · " + String(localized: "prazo \(dueLabel(due, english: english))")
    }

    /// What the recipient's button says (web doneLabel).
    static func doneLabel(_ mode: Mode) -> String {
        mode == .ack ? String(localized: "Ciente") : String(localized: "Marcar como feito")
    }

    // MARK: The thread

    /// A broadcast's thread as its card sees it (web broadcastCardState).
    struct Card: Equatable {
        let mode: Mode
        let due: String?
        let sender: String
        /// The owner of the thread's one task.
        let recipient: String?
        /// You are its recipient: the button is yours.
        let mine: Bool
        let done: Bool
    }

    /// nil: not a broadcast's thread. `me`: your email.
    static func card(_ epic: Epic, me: String?) -> Card? {
        guard let b = epic.broadcast else { return nil }
        let task = epic.tasks.first
        let recipient = task?.owner.flatMap { $0.isEmpty ? nil : $0 }
        let done = epic.isDone || epic.done || task?.done == true
        let mine = recipient != nil && !(me ?? "").isEmpty && recipient?.lowercased() == me?.lowercased()
        return Card(mode: b.kind, due: day(b.due), sender: b.sender, recipient: recipient, mine: mine, done: done)
    }

    /// The card's small line (web BroadcastCard): the due day and where it stands, "prazo sex., 19/12 · marque quando
    /// terminar".
    static func stateLine(_ card: Card, english: Bool = Broadcast.english) -> String {
        let state: String
        switch (card.done, card.mine, card.mode) {
        case (true, _, .ack): state = String(localized: "ciente")
        case (true, _, .done): state = String(localized: "feito")
        case (false, true, .ack): state = String(localized: "confirme que leu")
        case (false, true, .done): state = String(localized: "marque quando terminar")
        case (false, false, _): state = String(localized: "pendente")
        }
        guard let due = card.due else { return state }
        return String(localized: "prazo \(dueLabel(due, english: english))") + " · " + state
    }

    /// The thread card's line under the DM's line (web ThreadCards broadcastLine): "Comunicado · prazo … · pendente".
    static func threadCardLine(_ card: Card, english: Bool = Broadcast.english) -> String {
        String(localized: "Comunicado") + " · " + stateLine(card, english: english)
    }

    /// The card's head (web BroadcastCard): "Para você", "Para <name>" for the sender, else "Comunicado".
    static func head(_ card: Card, name: (String) -> String) -> String {
        if card.mine { return String(localized: "Para você") }
        if let recipient = card.recipient { return String(localized: "Para \(name(recipient))") }
        return String(localized: "Comunicado")
    }

    /// The end of a done broadcast thread names who did it, its recipient (web broadcastDoneLine): "Ana fez isso", or
    /// "Ana está ciente". nil: not a broadcast, or not done.
    static func doneLine(_ epic: Epic, name: (String) -> String) -> String? {
        guard let card = card(epic, me: nil), card.done, let recipient = card.recipient else { return nil }
        let who = name(recipient)
        return card.mode == .ack ? String(localized: "\(who) está ciente") : String(localized: "\(who) fez isso")
    }
}
