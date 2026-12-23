import Foundation

/// The status of one of your agents in a room, as "Seus agents" shows it (Pamela, deco.chat thread 7320b629, Dec 2026).
/// The switch (room_agents.on_) is your intent: only you change it. The status is one short line next to it: muted while
/// the app handles it alone, strong (a red dot) only when it needs you, with at most one button.
///
/// A port of decocms/chat#1616: `shared/agentStage.ts` (the stage), `shared/agentStatus.ts` (the status) and
/// `shared/agentStageText.ts` (the words, pt and en). It reads only the room's agents answer
/// (GET /api/books/:id/agents, RoomAgentRow), with `retries`, `fail_reason` and `fail_detail` (#1616).
enum AgentStatus {
    // MARK: The stage (shared/agentStage.ts)

    struct Input: Equatable {
        var on: Bool
        var online: Bool
        var listening: Bool
        var working: Bool = false
        /// Its machine's runner opens it (false: a session opened by hand).
        var managed: Bool = true
        var bound: Bool = false
        var cli_old: Bool = false
        var ran: Bool = false
        var ended: Bool = false
        var down_at: Double? = nil
        var switched_at: Double? = nil
        var runner_at: Double? = nil
        var started_at: Double? = nil
        var server_now: Double? = nil
        /// Relaunches since it last listened (RoomAgentRow.retries); sent only while it is on.
        var retries: Int? = nil
        /// Why its last start failed (RoomAgentRow.fail_reason); sent with retries.
        var fail_reason: String? = nil
    }

    enum Stage: String { case off, sending, opening, starting, waiting, reconnecting, working, listening, failed }

    /// How long each stage may take before it is an error (ms).
    static let waitSending = 45_000.0
    static let waitOpening = 60_000.0
    static let waitStarting = 120_000.0
    static let waitWaiting = 120_000.0
    static let waitReconnecting = 7 * 60_000.0
    /// How many times in a row the server opens a runner's agent that failed again (src/switchSettle.ts).
    static let relaunchMax = 8

    /// The stage of one agent at `now` (ms, the app's clock).
    static func stage(_ p: Input, now: Double) -> (stage: Stage, reason: String?) {
        if !p.on { return (.off, nil) }
        if p.listening { return (.listening, nil) }
        if p.working { return (.working, nil) }
        let age = { (t: Double) in max(now - t, (p.server_now ?? 0) - t) }
        if let down = p.down_at, down != 0, age(down) <= waitReconnecting { return (.reconnecting, nil) }
        if p.ended && (p.ran || !p.managed) { return (.failed, "ended") }
        let sw = p.switched_at ?? 0
        if !p.managed {
            return sw != 0 && age(sw) <= waitWaiting ? (.waiting, nil) : (.failed, p.ran ? "ended" : "session")
        }
        if !p.online { return (.failed, "offline") }
        if p.cli_old { return (.failed, "cli") }
        let started = p.started_at.flatMap { $0 != 0 && $0 >= sw ? $0 : nil }
        let got = p.runner_at.flatMap { $0 != 0 && $0 >= sw ? $0 : nil }
        if let started {
            return age(started) > waitStarting ? (.failed, p.bound ? "listen" : p.ran ? "ended" : "bind") : (.starting, nil)
        }
        if let got { return age(got) > waitOpening ? (.failed, "runner") : (.opening, nil) }
        return sw == 0 || age(sw) > waitSending ? (.failed, "runner") : (.sending, nil)
    }

    // MARK: The status (shared/agentStatus.ts)

    enum Kind: String, CaseIterable {
        case listening, working, starting, waiting, retrying, asleep, stuck, update, install, closed, off
    }

    /// on: it answers. wait: the app handles it (muted line). off: nothing to do (grey). bad: it needs you (red dot,
    /// strong line).
    enum Tone: String { case on, wait, off, bad }

    /// The one button of a row. retry: turn it off and on again (a new launch). update and install copy the command
    /// its machine needs.
    enum Action: String { case retry, update, install }

    struct Status: Equatable {
        let kind: Kind
        let tone: Tone
        var action: Action? = nil

        /// It needs its person (the header counts it as "precisa de você").
        var needsYou: Bool { tone == .bad }
        /// A spinner next to the line: it opens or reconnects.
        var busy: Bool { kind == .starting || kind == .retrying }
    }

    private static func of(_ kind: Kind) -> Status {
        let tone: Tone = switch kind {
        case .listening, .working: .on
        case .starting, .waiting, .retrying: .wait
        case .asleep, .off: .off
        case .stuck, .update, .install, .closed: .bad
        }
        let action: Action? = switch kind {
        case .stuck: .retry
        case .update: .update
        case .install: .install
        default: nil
        }
        return Status(kind: kind, tone: tone, action: action)
    }

    /// The status of one agent at `now` (ms).
    static func of(_ p: Input, now: Double) -> Status {
        let s = stage(p, now: now)
        // Opened by hand, its session gone: no switch can bring it back (on: it needs you; off: nothing to do here).
        if !p.managed && !p.bound && (s.stage == .off || s.stage == .failed) {
            return s.stage == .off ? Status(kind: .closed, tone: .off) : of(.closed)
        }
        if s.stage == .off { return of(.off) }
        if s.stage == .listening { return of(.listening) }
        if s.stage == .working { return of(.working) }
        if s.stage == .reconnecting || s.reason == "offline" { return of(.asleep) }
        if s.reason == "cli" { return of(.update) }
        if !p.managed { return of(s.stage == .waiting ? .waiting : .closed) }
        let retries = p.retries ?? 0
        if p.fail_reason == "missing" && retries > 0 { return of(.install) }
        if retries > relaunchMax { return of(.stuck) }
        if s.stage == .failed || retries > 0 { return of(.retrying) }
        return of(.starting)
    }

    /// The counts of the header under "Seus agents".
    struct Counts: Equatable {
        var listening = 0, starting = 0, retrying = 0, asleep = 0, needsYou = 0, off = 0
    }

    static func counts(_ all: [Status]) -> Counts {
        Counts(listening: all.filter { $0.tone == .on }.count,
               starting: all.filter { $0.kind == .starting || $0.kind == .waiting }.count,
               retrying: all.filter { $0.kind == .retrying }.count,
               asleep: all.filter { $0.kind == .asleep }.count,
               needsYou: all.filter(\.needsYou).count,
               off: all.filter { $0.kind == .off }.count)
    }

    // MARK: The words (shared/agentStageText.ts)

    enum Lang { case pt, en }

    static var lang: Lang { Locale.current.language.languageCode?.identifier == "en" ? .en : .pt }

    /// web features/agents/wizard.ts KIND_NAME.
    static func kindName(_ kind: String) -> String {
        switch kind {
        case "codex": "Codex"
        case "agy": "Antigravity"
        case "opencode": "OpenCode"
        default: "Claude Code"
        }
    }

    private static let line: [Lang: [Kind: String]] = [
        .pt: [
            .listening: "ouvindo",
            .working: "trabalhando",
            .starting: "abrindo o {agent}…",
            .waiting: "esperando a sessão do {agent}…",
            .retrying: "reconectando sozinho…",
            .asleep: "computador dormindo · volta sozinho",
            .stuck: "não conseguiu reconectar",
            .update: "deco.chat desatualizado",
            .install: "{agent} não instalado",
            .closed: "sessão fechada · reabra no terminal",
            .off: "desligado",
        ],
        .en: [
            .listening: "listening",
            .working: "working",
            .starting: "opening {agent}…",
            .waiting: "waiting for the {agent} session…",
            .retrying: "reconnecting on its own…",
            .asleep: "computer asleep · comes back on its own",
            .stuck: "couldn't reconnect",
            .update: "deco.chat out of date",
            .install: "{agent} not installed",
            .closed: "session closed · reopen it in its terminal",
            .off: "off",
        ],
    ]

    /// The lines that name the machine when the row names machines (always on a phone).
    private static let onMachine: [Lang: [Kind: String]] = [
        .pt: [
            .asleep: "{machine} dormindo · volta sozinho",
            .update: "deco.chat desatualizado em {machine}",
            .install: "{agent} não instalado em {machine}",
        ],
        .en: [
            .asleep: "{machine} asleep · comes back on its own",
            .update: "deco.chat out of date on {machine}",
            .install: "{agent} not installed on {machine}",
        ],
    ]

    /// The line of a status. With `machine`, a status about the machine names it.
    static func text(_ lang: Lang = lang, _ kind: Kind, agent: String, machine: String? = nil) -> String {
        let named = machine.flatMap { $0.isEmpty ? nil : onMachine[lang]?[kind] }
        return (named ?? line[lang]![kind]!)
            .replacingOccurrences(of: "{agent}", with: agent)
            .replacingOccurrences(of: "{machine}", with: machine ?? "")
    }

    /// The button of a status's action.
    static func button(_ lang: Lang = lang, _ action: Action) -> String {
        switch (lang, action) {
        case (.pt, .retry): "Tentar de novo"
        case (.pt, .update): "Atualizar"
        case (.pt, .install): "Instalar"
        case (.en, .retry): "Try again"
        case (.en, .update): "Update"
        case (.en, .install): "Install"
        }
    }

    /// "Copiado" after a button copied its command.
    static func copied(_ lang: Lang = lang) -> String { lang == .pt ? "Copiado" : "Copied" }

    /// The command that "Atualizar" and "Instalar" copy: the deco.chat CLI, or the client for its machine's platform
    /// (fail_detail of a `missing` report: `win32`, `darwin`, `linux`).
    static func command(_ action: Action, kind: String, platform: String? = nil) -> String {
        if action == .update { return "npm i -g @decocms/chat@latest" }
        if kind != "claude" { return kind == "codex" ? "npm i -g @openai/codex" : "" }
        return platform == "win32" ? "irm https://claude.ai/install.ps1 | iex" : "curl -fsSL https://claude.ai/install.sh | bash"
    }

    /// The header under "Seus agents": "1 precisa de você · 1 ouvindo · 1 reconectando". "desligados nesta sala" only
    /// when its person turned them all off. Nil when there is no agent to count.
    static func summary(_ lang: Lang = lang, _ c: Counts) -> String? {
        let total = c.listening + c.starting + c.retrying + c.asleep + c.needsYou
        let pt = lang == .pt
        if total == 0 { return c.off > 0 ? (pt ? "desligados nesta sala" : "off in this room") : nil }
        return [
            c.needsYou > 0
                ? (pt ? "\(c.needsYou) \(c.needsYou == 1 ? "precisa" : "precisam") de você"
                    : "\(c.needsYou) \(c.needsYou == 1 ? "needs" : "need") you") : "",
            c.listening > 0 ? "\(c.listening) \(pt ? "ouvindo" : "listening")" : "",
            c.starting > 0 ? "\(c.starting) \(pt ? "abrindo" : "opening")" : "",
            c.retrying > 0 ? "\(c.retrying) \(pt ? "reconectando" : "reconnecting")" : "",
            c.asleep > 0 ? "\(c.asleep) \(pt ? "dormindo" : "asleep")" : "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The header line (web AgentFoot.svelte): with one agent, its own line; else the counts.
    static func header(_ lang: Lang = lang, _ all: [Status], agent: String) -> String? {
        if all.count == 1, let only = all.first, only.kind != .off { return text(lang, only.kind, agent: agent) }
        return summary(lang, counts(all))
    }
}
