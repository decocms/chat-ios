import Foundation

/// agents.off-reason: what an agent's row says when the server turned its switch off with a reason, and what its person
/// does to fix it. A port of decocms/chat `shared/agentStageText.ts` (same texts, pt and en); the row shows
/// "desligou: {message}" and the fix under it, in full (web AgentRows.svelte agentStatus).
enum AgentStageText {
    enum Lang { case pt, en }

    struct Vars {
        /// The machine's name as the row shows it.
        var machine: String
        /// The client's kind (`claude`, `codex`, …).
        var kind: String
        /// Its machine's runner opens it; false for a session opened by hand.
        var managed: Bool
        /// What its terminal showed when its runner gave up opening it (off_detail); with `missing`, its platform.
        var detail: String?

        /// web features/agents/wizard.ts KIND_NAME.
        var agent: String {
            switch kind {
            case "codex": "Codex"
            case "agy": "Antigravity"
            case "opencode": "OpenCode"
            default: "Claude Code"
            }
        }
    }

    static var lang: Lang { Locale.current.language.languageCode?.identifier == "en" ? .en : .pt }

    static let reasons = ["offline", "cli", "runner", "bind", "listen", "ended", "session", "missing"]

    private static let message: [Lang: [String: String]] = [
        .pt: [
            "offline": "máquina offline",
            "cli": "o deco.chat da {machine} está desatualizado",
            "runner": "o runner não respondeu",
            "bind": "o {agent} abriu, mas não assumiu este agent",
            "listen": "o {agent} não começou a ouvir",
            "ended": "caiu: o {agent} parou de ouvir",
            "session": "sem sessão do {agent}",
            "missing": "o {agent} não está instalado em {machine}",
        ],
        .en: [
            "offline": "machine offline",
            "cli": "deco.chat on {machine} is out of date",
            "runner": "the runner did not answer",
            "bind": "{agent} opened but did not take this agent",
            "listen": "{agent} did not start listening",
            "ended": "dropped: {agent} stopped listening",
            "session": "no {agent} session",
            "missing": "{agent} is not installed on {machine}",
        ],
    ]

    private static let fix: [Lang: [String: String]] = [
        .pt: [
            "offline": "Abra o app deco.chat em {machine} (ou rode deco-chat watch) e ligue de novo.",
            "cli": "Atualize o app deco.chat em {machine} (ou rode npm i -g @decocms/chat@latest) e ligue de novo.",
            "runner": "Reinicie o app deco.chat (ou o deco-chat watch) em {machine} e ligue de novo.",
            "bind": "Ligue de novo. Se falhar, abra o {agent} em {machine} e veja se ele pede login ou confirmação.",
            "listen": "Ligue de novo. Se falhar, abra o {agent} na pasta da sala e {listen}.",
            "ended": "Ligue de novo: o app abre o {agent} outra vez.",
            "session": "Abra o {agent} na pasta da sala e {listen}.",
            "missing": "Instale o {agent} em {machine} e ligue de novo.",
        ],
        .en: [
            "offline": "Open the deco.chat app on {machine} (or run deco-chat watch) and turn it on again.",
            "cli": "Update the deco.chat app on {machine} (or run npm i -g @decocms/chat@latest) and turn it on again.",
            "runner": "Restart the deco.chat app (or deco-chat watch) on {machine} and turn it on again.",
            "bind": "Turn it on again. If it fails, open {agent} on {machine} and check whether it asks for a login or a confirmation.",
            "listen": "Turn it on again. If it fails, open {agent} in the room's folder and {listen}.",
            "ended": "Turn it on again: the app opens {agent} again.",
            "session": "Open {agent} in the room's folder and {listen}.",
            "missing": "Install {agent} on {machine} and turn it on again.",
        ],
    ]

    private static let claudeUnix = "curl -fsSL https://claude.ai/install.sh | bash"
    private static let claudeWin = "irm https://claude.ai/install.ps1 | iex"

    /// How to install the client of this kind on a machine of this platform (process.platform, or nil).
    static func installHint(_ lang: Lang, kind: String, platform: String?) -> String {
        if kind != "claude" {
            guard kind == "codex" else { return "" }
            return (lang == .pt ? "No terminal: {npm}" : "In a terminal: {npm}").replacingOccurrences(of: "{npm}", with: "npm i -g @openai/codex")
        }
        switch (lang, platform) {
        case (.pt, "win32"):
            return "No PowerShell: \(claudeWin) (precisa do Git for Windows). Se o instalador disser que a pasta .local\\bin não está no PATH, adicione %USERPROFILE%\\.local\\bin ao PATH."
        case (.en, "win32"):
            return "In PowerShell: \(claudeWin) (it needs Git for Windows). If the installer says .local\\bin is not in your PATH, add %USERPROFILE%\\.local\\bin to PATH."
        case (.pt, "darwin"), (.pt, "linux"): return "No terminal: \(claudeUnix)"
        case (.en, "darwin"), (.en, "linux"): return "In a terminal: \(claudeUnix)"
        case (.pt, _): return "No macOS ou Linux: \(claudeUnix). No Windows (PowerShell): \(claudeWin) (precisa do Git for Windows)."
        case (.en, _): return "On macOS or Linux: \(claudeUnix). On Windows (PowerShell): \(claudeWin) (it needs Git for Windows)."
        }
    }

    private static func fill(_ lang: Lang, _ text: String, _ vars: Vars) -> String {
        let listen = vars.kind == "claude"
            ? (lang == .pt ? "rode /deco-chat:listen" : "run /deco-chat:listen")
            : (lang == .pt ? "peça para ele ouvir esta sala" : "ask it to listen to this room")
        return text.replacingOccurrences(of: "{machine}", with: vars.machine)
            .replacingOccurrences(of: "{agent}", with: vars.agent)
            .replacingOccurrences(of: "{detail}", with: vars.detail ?? "")
            .replacingOccurrences(of: "{listen}", with: listen)
    }

    /// The fix of a session opened by hand that is not running: only its person's terminal brings it back.
    static func handFix(_ lang: Lang, _ vars: Vars) -> String { fill(lang, fix[lang]!["session"]!, vars) }

    /// The message and the fix of one reason; nil for a reason this build does not know. A session opened by hand
    /// always gets the hand fix: no runner opens it.
    static func of(_ lang: Lang = lang, reason: String, vars: Vars) -> (message: String, fix: String)? {
        guard let text = message[lang]?[reason], let fixText = fix[lang]?[reason] else { return nil }
        if reason == "missing" {
            let hint = installHint(lang, kind: vars.kind, platform: vars.detail)
            return (fill(lang, text, vars), [fill(lang, fixText, vars), hint].filter { !$0.isEmpty }.joined(separator: " "))
        }
        let showed = lang == .pt ? "O terminal mostrava: \"{detail}\"." : "The terminal showed: \"{detail}\"."
        return (fill(lang, text, vars),
                vars.managed ? fill(lang, fixText, vars) + (vars.detail.map { $0.isEmpty ? "" : " " + fill(lang, showed, vars) } ?? "")
                    : handFix(lang, vars))
    }

    /// The row's line (web roomCopy rowOffBecause): "desligou: {reason}".
    static func rowLabel(_ lang: Lang = lang, _ message: String) -> String {
        (lang == .pt ? "desligou: {reason}" : "turned off: {reason}").replacingOccurrences(of: "{reason}", with: message)
    }
}
