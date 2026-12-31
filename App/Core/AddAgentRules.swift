import Foundation

/// agents.add-dialog's rules, pure (web features/agents/wizard.ts, model.ts connectPrompt and tutorial.ts; chat-android
/// Agents.kt and Tutorial.kt). The unit test compiles this file too (UITests/AddAgentRulesTests.swift).
enum AddAgentRules {
    /// The agents the runner opens now; a computer offers only these.
    static let runs = ["claude", "codex"]
    /// The names tried before a clash is said.
    static let nameTries = 5

    /// What a computer can bring: `kinds` nil = an older app that does not say (Claude assumed); off = nothing.
    static func offers(online: Bool, kinds: [String: String]?) -> [String] {
        guard online else { return [] }
        guard let kinds else { return ["claude"] }
        return runs.filter { kinds[$0] != nil }
    }

    /// The first of kind, kind-2, … that is free.
    static func freeName(_ kind: String, taken: Set<String>) -> String {
        var name = kind, n = 2
        while taken.contains(name) { name = "\(kind)-\(n)"; n += 1 }
        return name
    }

    /// One tap adds with the next free name; a name in use that the list does not show (`isClash`, e.g. a person's) goes
    /// to the next one, up to `nameTries` times. Any other refusal is thrown at once.
    static func addWithFreeName(_ kind: String, taken: Set<String>, isClash: (Error) -> Bool,
                                add: (String) async throws -> Void) async throws -> String {
        var refused: Set<String> = []
        while true {
            let name = freeName(kind, taken: taken.union(refused))
            do {
                try await add(name)
                return name
            } catch {
                refused.insert(name)
                if !isClash(error) || refused.count >= nameTries { throw error }
            }
        }
    }

    /// A computer that reports an address for a name (192.168.…, localhost) has none to show.
    static func isAddress(_ name: String) -> Bool {
        name.range(of: #"^(\d{1,3}(\.\d{1,3}){3}|localhost)?$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The short prompt: llms.txt has the steps.
    static func connectPrompt(origin: String, room: String) -> String {
        var base = origin
        while base.hasSuffix("/") { base.removeLast() }
        return "Read \(base)/llms.txt and set up deco.chat for this project. Room: \(base)/b/\(room)"
    }

    /// The film of what to do with the prompt: the picture `ms` after the start.
    struct Frame: Equatable {
        /// The shell's line, as typed so far.
        var command = ""
        /// Claude Code replaced the shell.
        var opened = false
        /// The prompt, as typed so far.
        var typed = ""
        /// Enter was pressed: the prompt is a message.
        var sent = false
        /// How many of the three answers show: connecting, Allow in the browser, connected.
        var lines = 0
    }

    private static let command = "claude"
    private static let char = 120, paste = 28
    private static let start = 700, afterCommand = 450, afterOpen = 900, afterPrompt = 600, connecting = 1400, allow = 1600, done = 3200

    /// The whole film for this prompt, in ms; it starts again after it.
    static func filmLength(_ prompt: String) -> Int {
        start + command.count * char + afterCommand + afterOpen + prompt.count * paste + afterPrompt + connecting + allow + done
    }

    static func film(at ms: Int, prompt: String) -> Frame {
        func typed(_ left: Int, _ each: Int) -> Int { max(0, Int((Double(left) / Double(each)).rounded(.up))) }
        var frame = Frame()
        var left = ms - start
        frame.command = String(command.prefix(typed(left, char)))
        left -= command.count * char + afterCommand
        frame.opened = left >= 0
        left -= afterOpen
        frame.typed = String(prompt.prefix(typed(left, paste)))
        left -= prompt.count * paste + afterPrompt
        frame.sent = left >= 0
        frame.lines = !frame.sent ? 0 : left < connecting ? 1 : left < connecting + allow ? 2 : 3
        return frame
    }
}
