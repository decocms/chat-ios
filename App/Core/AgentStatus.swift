import Foundation

/// The status of one of your agents in a room (decocms/chat shared/agentStatus.ts, deco.chat thread 7320b629): the
/// server computes it at read time and sends it in each `mine` row of GET /api/books/:id/agents. The switch is only
/// the person's intent; this is the one short line next to it, muted while the app handles it alone, strong only when
/// it needs the person, with at most one action. An older server sends none: the pane keeps its old wording then.
struct AgentStatus: Decodable, Equatable {
    /// listening, working, starting, retrying, asleep, login, ask, stuck, update, install, closed, off. A kind this
    /// build doesn't know has no line (the pane falls back to its old wording).
    let kind: String
    /// on (green), warn (amber: the app handles it), off (grey), bad (red: it needs you).
    let tone: String
    /// login, open, retry, update, install.
    var action: String? = nil
    let needs_you: Bool

    enum Tone { case on, warn, off, bad }
    var toneKind: Tone {
        switch tone {
        case "on": .on
        case "warn": .warn
        case "bad": .bad
        default: .off
        }
    }

    /// starting and retrying: the app is at it, with a spinner.
    var busy: Bool { kind == "starting" || kind == "retrying" }

    /// The row's line. `client` is the agent's client ("Claude Code", "Codex"); on the phone (`phone`), the kinds whose
    /// action is on the computer name it (" no MacBook Air"). nil: a kind this build doesn't know.
    func line(client: String, machine: String?, phone: Bool = true) -> String? {
        let base: String
        switch kind {
        case "listening": base = String(localized: "ouvindo")
        case "working": base = String(localized: "trabalhando")
        case "starting": base = String(localized: "abrindo o \(client)…")
        case "retrying": base = String(localized: "reconectando sozinho…")
        case "asleep": base = String(localized: "computador dormindo · volta sozinho")
        case "login": base = String(localized: "o \(client) pede login")
        case "ask": base = String(localized: "o \(client) espera sua resposta")
        case "stuck": base = String(localized: "não conseguiu reconectar")
        case "update": base = String(localized: "o deco.chat do computador está desatualizado")
        case "install": base = String(localized: "o \(client) não está instalado")
        case "closed": base = String(localized: "o \(client) fechou · abra de novo")
        case "off": base = String(localized: "desligado")
        default: return nil
        }
        guard phone, let machine, !machine.isEmpty, ["login", "ask", "update", "install"].contains(kind) else { return base }
        return String(localized: "\(base) no \(machine)")
    }

    /// The row's one button, by its action. nil: none.
    func button(client: String) -> String? {
        switch action {
        case "login": String(localized: "Fazer login")
        case "open": String(localized: "Abrir o \(client)")
        case "retry": String(localized: "Tentar de novo")
        case "update": String(localized: "Atualizar")
        case "install": String(localized: "Instalar")
        default: nil
        }
    }

    /// What the button does on the phone.
    enum Act: Equatable {
        /// POST /api/books/:id/focus: the person's runner brings the room's terminal to the front.
        case focus
        /// POST /api/books/:id/room-agents/:aid/retry: relaunch it without touching the switch.
        case retry
        /// Copy this command (it runs on the computer).
        case copy(String)
    }

    /// `kind`: the agent's client (claude, codex), for the install command.
    func act(kind: String) -> Act? {
        switch action {
        case "login", "open": .focus
        case "retry": .retry
        case "update": .copy(Self.updateCommand)
        case "install": .copy(Self.installCommand(kind))
        default: nil
        }
    }

    static let updateCommand = "npm i -g @decocms/chat@latest"

    /// The install command of an agent's client (`kind`: claude, codex). The phone can't tell the computer's system:
    /// macOS/Linux's, as most of them are.
    static func installCommand(_ kind: String) -> String {
        kind == "codex" ? "npm i -g @openai/codex" : "curl -fsSL https://claude.ai/install.sh | bash"
    }

    /// The summary under "Seus agents" (agentStatusSummary): how many listen, connect and need you.
    static func summary(_ all: [AgentStatus]) -> String {
        if all.isEmpty || all.allSatisfy({ $0.kind == "off" }) { return String(localized: "desligados nesta sala") }
        let on = all.filter { $0.toneKind == .on }.count
        let busy = all.filter { $0.toneKind == .warn }.count
        let need = all.filter(\.needs_you).count
        var parts: [String] = []
        if on > 0 { parts.append(String(localized: "\(on) ouvindo")) }
        if busy > 0 { parts.append(String(localized: "\(busy) conectando")) }
        if need > 0 { parts.append(String(localized: "\(need) precisa de você")) }
        return parts.isEmpty ? String(localized: "ligados · esperando o computador") : parts.joined(separator: " · ")
    }
}
