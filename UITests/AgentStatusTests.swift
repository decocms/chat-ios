import XCTest

/// AgentStatus (App/Core/AgentStatus.swift, compiled into this target too): the status the server sends in each `mine`
/// row of GET /api/books/:id/agents (decocms/chat shared/agentStatus.ts), its line on the phone, its one button and
/// what it does, and the summary under "Seus agents". The test bundle has no catalog: the lines read in Portuguese.
final class AgentStatusTests: XCTestCase {
    private func status(_ json: String) throws -> AgentStatus {
        try JSONDecoder().decode(AgentStatus.self, from: Data(json.utf8))
    }

    func testItDecodesWithAndWithoutItsAction() throws {
        XCTAssertEqual(try status(#"{"kind":"stuck","tone":"bad","action":"retry","needs_you":true}"#),
                       AgentStatus(kind: "stuck", tone: "bad", action: "retry", needs_you: true))
        let listening = try status(#"{"kind":"listening","tone":"on","needs_you":false}"#)
        XCTAssertNil(listening.action)
        XCTAssertEqual(listening.toneKind, .on)
    }

    func testTheLineNamesTheComputerOnlyWhenTheActionIsThere() throws {
        let login = try status(#"{"kind":"login","tone":"bad","action":"login","needs_you":true}"#)
        XCTAssertEqual(login.line(client: "Claude Code", machine: "MacBook Air"), "o Claude Code pede login no MacBook Air")
        XCTAssertEqual(login.line(client: "Claude Code", machine: "MacBook Air", phone: false), "o Claude Code pede login")
        XCTAssertEqual(login.line(client: "Claude Code", machine: nil), "o Claude Code pede login")
        let ask = try status(#"{"kind":"ask","tone":"bad","action":"open","needs_you":true}"#)
        XCTAssertEqual(ask.line(client: "Codex", machine: "Mac mini"), "o Codex espera sua resposta no Mac mini")
        let stuck = try status(#"{"kind":"stuck","tone":"bad","action":"retry","needs_you":true}"#)
        XCTAssertEqual(stuck.line(client: "Claude Code", machine: "MacBook Air"), "não conseguiu reconectar")
        let starting = try status(#"{"kind":"starting","tone":"warn","needs_you":false}"#)
        XCTAssertEqual(starting.line(client: "Claude Code", machine: "MacBook Air"), "abrindo o Claude Code…")
        XCTAssertTrue(starting.busy)
        XCTAssertEqual(try status(#"{"kind":"listening","tone":"on","needs_you":false}"#).line(client: "Codex", machine: "x"), "ouvindo")
        XCTAssertEqual(try status(#"{"kind":"off","tone":"off","needs_you":false}"#).line(client: "Codex", machine: "x"), "desligado")
        // A kind this build doesn't know: no line, the pane says what it said before.
        XCTAssertNil(try status(#"{"kind":"someday","tone":"warn","needs_you":false}"#).line(client: "Codex", machine: "x"))
    }

    func testAtMostOneButtonAndWhatItDoes() throws {
        let login = try status(#"{"kind":"login","tone":"bad","action":"login","needs_you":true}"#)
        XCTAssertEqual(login.button(client: "Claude Code"), "Fazer login")
        XCTAssertEqual(login.act(kind: "claude"), .focus)
        let ask = try status(#"{"kind":"ask","tone":"bad","action":"open","needs_you":true}"#)
        XCTAssertEqual(ask.button(client: "Claude Code"), "Abrir o Claude Code")
        XCTAssertEqual(ask.act(kind: "claude"), .focus)
        let stuck = try status(#"{"kind":"stuck","tone":"bad","action":"retry","needs_you":true}"#)
        XCTAssertEqual(stuck.button(client: "Claude Code"), "Tentar de novo")
        XCTAssertEqual(stuck.act(kind: "claude"), .retry)
        let update = try status(#"{"kind":"update","tone":"bad","action":"update","needs_you":true}"#)
        XCTAssertEqual(update.act(kind: "claude"), .copy("npm i -g @decocms/chat@latest"))
        let install = try status(#"{"kind":"install","tone":"bad","action":"install","needs_you":true}"#)
        XCTAssertEqual(install.button(client: "Codex"), "Instalar")
        XCTAssertEqual(install.act(kind: "codex"), .copy("npm i -g @openai/codex"))
        XCTAssertEqual(install.act(kind: "claude"), .copy("curl -fsSL https://claude.ai/install.sh | bash"))
        let closed = try status(#"{"kind":"closed","tone":"bad","needs_you":true}"#)
        XCTAssertNil(closed.button(client: "Claude Code"))
        XCTAssertNil(closed.act(kind: "claude"))
    }

    func testTheSummaryCountsListeningConnectingAndNeedsYou() {
        let on = AgentStatus(kind: "listening", tone: "on", needs_you: false)
        let working = AgentStatus(kind: "working", tone: "on", needs_you: false)
        let retrying = AgentStatus(kind: "retrying", tone: "warn", needs_you: false)
        let login = AgentStatus(kind: "login", tone: "bad", action: "login", needs_you: true)
        let asleep = AgentStatus(kind: "asleep", tone: "off", needs_you: false)
        let off = AgentStatus(kind: "off", tone: "off", needs_you: false)
        XCTAssertEqual(AgentStatus.summary([on, working, retrying, login]), "2 ouvindo · 1 conectando · 1 precisa de você")
        XCTAssertEqual(AgentStatus.summary([login, retrying]), "1 conectando · 1 precisa de você")
        XCTAssertEqual(AgentStatus.summary([off, off]), "desligados nesta sala")
        XCTAssertEqual(AgentStatus.summary([]), "desligados nesta sala")
        XCTAssertEqual(AgentStatus.summary([asleep, off]), "ligados · esperando o computador")
    }
}
