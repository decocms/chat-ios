import Foundation

/// What a task in review asks of you (decocms/chat shared/reviewAsk.ts): a `t` wait's `about` as JSON, every field
/// optional. An older row has none, or something else: every field is then missing.
struct ReviewAsk: Equatable {
    /// The @name of the agent that put the task in review, without the `@`.
    var agent: String?
    /// The id of the agent's message that asks for the ok (tasks.review_msg): the chip and the Inbox go to it.
    var msg: Int?

    init(_ about: String?) {
        guard let data = about?.data(using: .utf8),
              let value = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any]
        else { return }
        if let raw = value["agent"] as? String {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let bare = name.hasPrefix("@") ? String(name.dropFirst()) : name
            agent = bare.isEmpty ? nil : bare
        }
        // A whole number only (a JSON true is an NSNumber too).
        if let number = value["msg"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           number.doubleValue == number.doubleValue.rounded(), number.doubleValue > 0 {
            msg = number.intValue
        }
    }

    /// The agent's name as the chip shows it: "claude" → "Claude" (web reviewAgentName).
    static func name(_ agent: String) -> String { agent.prefix(1).uppercased() + agent.dropFirst() }
}

/// "Pedido de ok" (web waits/doneAction.ts reviewJumps / reviewChip, decocms/chat#1660; Pamela, deco.chat thread
/// 3bf05c29): a task of yours in review has no card; a chip over the composer goes to the agent's message that asks
/// for the ok, scrolled to and lit, and with several each tap goes to the next one, the oldest first.
enum ReviewJumps {
    struct Jump<Item> {
        let item: Item
        let msg: Int
    }

    /// The tasks in review (`t` waits) that have a message to go to (about.msg), the oldest ask first. A wait with no
    /// message (an older row, a review a person chose) is not in the chip: the Inbox still lists it.
    static func order<Item>(_ items: [Item], ref: (Item) -> String, about: (Item) -> String?) -> [Jump<Item>] {
        items.filter { ref($0).hasPrefix("t") }
            .compactMap { item in ReviewAsk(about(item)).msg.map { Jump(item: item, msg: $0) } }
            .sorted { $0.msg < $1.msg }
    }

    /// The chip's words: "<agent> pede seu ok · <task>" for one, "N esperando você" for two or more.
    static func label(count: Int, about: String?, title: String) -> String {
        guard count > 0 else { return "" }
        if count > 1 { return String(localized: "\(count) esperando você") }
        let name = ReviewAsk(about).agent.map(ReviewAsk.name) ?? String(localized: "Um agent")
        return String(localized: "\(name) pede seu ok") + " · " + title
    }

    /// The hint after the words: "Ver", or "Próximo" once a tap went and others wait (web `jumpAt > 0`).
    static func hint(count: Int, at: Int) -> String {
        count > 1 && at > 0 ? String(localized: "Próximo") : String(localized: "Ver")
    }
}
