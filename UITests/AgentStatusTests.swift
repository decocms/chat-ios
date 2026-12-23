import XCTest

/// AgentStatus (App/Core/Chat/AgentStatus.swift, compiled into this target too): the status line of "Seus agents"
/// (decocms/chat#1616, Pamela, deco.chat thread 7320b629). The switch is the person's intent, the status is one short
/// line next to it, and only a status that needs the person has a button. The cases of the web's
/// scripts/agent-status.test.ts.
final class AgentStatusTests: XCTestCase {
    private let now = 1_800_000_000_000.0

    /// A runner's agent on an online computer, switched on a minute ago.
    private func kind(_ change: (inout AgentStatus.Input) -> Void = { _ in }) -> AgentStatus.Status {
        var p = AgentStatus.Input(on: true, online: true, listening: false, managed: true, switched_at: now - 60_000,
                                  server_now: now)
        change(&p)
        return AgentStatus.of(p, now: now)
    }

    func testListeningAndWorkingAreOnWithNoButton() {
        XCTAssertEqual(kind { $0.listening = true }, .init(kind: .listening, tone: .on))
        XCTAssertEqual(kind { $0.working = true }, .init(kind: .working, tone: .on))
    }

    func testOffIsOnlyThePersonsSwitch() {
        XCTAssertEqual(kind { $0.on = false }, .init(kind: .off, tone: .off))
        // A drop never shows as off: the switch stays on and the line says what happens.
        XCTAssertEqual(kind { $0.ended = true; $0.ran = true; $0.retries = 1 }.kind, .retrying)
    }

    func testARunnersAgentThatOpensSaysSo() {
        let stages: [(inout AgentStatus.Input) -> Void] = [
            { $0.switched_at = self.now - 2_000 },
            { $0.switched_at = self.now - 6_000; $0.runner_at = self.now - 4_000 },
            { $0.switched_at = self.now - 20_000; $0.runner_at = self.now - 18_000; $0.started_at = self.now - 15_000 },
        ]
        for stage in stages {
            XCTAssertEqual(kind(stage), .init(kind: .starting, tone: .wait))
            XCTAssertTrue(kind(stage).busy, "a spinner while it opens")
        }
    }

    func testAComputerThatSleepsComesBackOnItsOwn() {
        XCTAssertEqual(kind { $0.online = false }, .init(kind: .asleep, tone: .off))
        XCTAssertEqual(kind { $0.online = false; $0.down_at = self.now - 30_000; $0.switched_at = self.now - 3_600_000 },
                       .init(kind: .asleep, tone: .off))
        // Asleep wins over a parked count: the machine coming back starts it again.
        XCTAssertEqual(kind { $0.online = false; $0.retries = AgentStatus.relaunchMax + 1; $0.fail_reason = "ended" }.kind,
                       .asleep)
    }

    func testADroppedAgentThatTheServerOpensAgainIsReconnecting() {
        XCTAssertEqual(kind { $0.switched_at = self.now - 600_000; $0.runner_at = self.now - 590_000; $0.started_at = self.now - 580_000 },
                       .init(kind: .retrying, tone: .wait))
        // In a relaunch's wait (switched_at in the future).
        XCTAssertEqual(kind { $0.switched_at = self.now + 240_000; $0.retries = 3; $0.fail_reason = "ended" },
                       .init(kind: .retrying, tone: .wait))
        XCTAssertEqual(kind { $0.switched_at = self.now - 6_000; $0.runner_at = self.now - 4_000; $0.retries = 2; $0.fail_reason = "bind" }.kind,
                       .retrying)
        XCTAssertEqual(kind { $0.retries = AgentStatus.relaunchMax; $0.fail_reason = "ended"; $0.switched_at = self.now }.kind,
                       .retrying)
    }

    func testPastRelaunchMaxItNeedsThePerson() {
        let stuck = kind { $0.retries = AgentStatus.relaunchMax + 1; $0.fail_reason = "ended"; $0.switched_at = self.now - 3_600_000 }
        XCTAssertEqual(stuck, .init(kind: .stuck, tone: .bad, action: .retry))
        XCTAssertTrue(stuck.needsYou)
    }

    func testAnOldDecoChatAndAMissingClaudeCodeNeedThePersonWithOneButton() {
        XCTAssertEqual(kind { $0.cli_old = true }, .init(kind: .update, tone: .bad, action: .update))
        XCTAssertEqual(kind { $0.retries = AgentStatus.relaunchMax + 1; $0.fail_reason = "missing"; $0.switched_at = self.now + 60_000 },
                       .init(kind: .install, tone: .bad, action: .install))
    }

    func testASessionOpenedByHandWaitsThenCloses() {
        XCTAssertEqual(kind { $0.managed = false; $0.switched_at = self.now - 10_000 }, .init(kind: .waiting, tone: .wait))
        XCTAssertEqual(kind { $0.managed = false; $0.switched_at = self.now - 3_600_000; $0.ended = true },
                       .init(kind: .closed, tone: .bad))
        // Its person turned it off and its session is gone: no switch, a grey line.
        XCTAssertEqual(kind { $0.managed = false; $0.on = false }, .init(kind: .closed, tone: .off))
        // Its session still runs (bound): its switch works.
        XCTAssertEqual(kind { $0.managed = false; $0.on = false; $0.bound = true }.kind, .off)
    }

    func testTheLinesAndButtonsOfTheApprovedTable() {
        let agent = "Claude Code"
        let pt: [(AgentStatus.Kind, String)] = [
            (.listening, "ouvindo"), (.working, "trabalhando"), (.starting, "abrindo o Claude Code…"),
            (.waiting, "esperando a sessão do Claude Code…"), (.retrying, "reconectando sozinho…"),
            (.asleep, "computador dormindo · volta sozinho"), (.stuck, "não conseguiu reconectar"),
            (.update, "deco.chat desatualizado"), (.install, "Claude Code não instalado"),
            (.closed, "sessão fechada · reabra no terminal"), (.off, "desligado"),
        ]
        for (k, line) in pt { XCTAssertEqual(AgentStatus.text(.pt, k, agent: agent), line) }
        let en: [(AgentStatus.Kind, String)] = [
            (.listening, "listening"), (.starting, "opening Claude Code…"), (.retrying, "reconnecting on its own…"),
            (.asleep, "computer asleep · comes back on its own"), (.stuck, "couldn't reconnect"),
            (.update, "deco.chat out of date"), (.install, "Claude Code not installed"), (.off, "off"),
        ]
        for (k, line) in en { XCTAssertEqual(AgentStatus.text(.en, k, agent: agent), line) }
        XCTAssertEqual(AgentStatus.button(.pt, .retry), "Tentar de novo")
        XCTAssertEqual(AgentStatus.button(.en, .retry), "Try again")
        XCTAssertEqual(AgentStatus.button(.pt, .update), "Atualizar")
        XCTAssertEqual(AgentStatus.button(.pt, .install), "Instalar")
        // The machine only on the lines about the machine.
        XCTAssertEqual(AgentStatus.text(.pt, .asleep, agent: agent, machine: "Mac de teste"), "Mac de teste dormindo · volta sozinho")
        XCTAssertEqual(AgentStatus.text(.pt, .install, agent: agent, machine: "Mac de teste"), "Claude Code não instalado em Mac de teste")
        XCTAssertEqual(AgentStatus.text(.en, .update, agent: agent, machine: "Mac de teste"), "deco.chat out of date on Mac de teste")
        XCTAssertEqual(AgentStatus.text(.pt, .listening, agent: agent, machine: "Mac de teste"), "ouvindo")
    }

    func testTheCommandsThatUpdateAndInstallCopy() {
        XCTAssertEqual(AgentStatus.command(.update, kind: "claude"), "npm i -g @decocms/chat@latest")
        XCTAssertTrue(AgentStatus.command(.install, kind: "claude", platform: "darwin").contains("install.sh"))
        XCTAssertTrue(AgentStatus.command(.install, kind: "claude", platform: "win32").contains("install.ps1"))
        XCTAssertEqual(AgentStatus.command(.install, kind: "codex"), "npm i -g @openai/codex")
    }

    func testTheHeaderPutsWhatNeedsYouFirst() {
        let all = [
            kind { $0.listening = true },
            kind { $0.retries = 1; $0.fail_reason = "ended"; $0.switched_at = self.now + 60_000 },
            kind { $0.retries = AgentStatus.relaunchMax + 1; $0.fail_reason = "ended" },
        ]
        XCTAssertEqual(AgentStatus.summary(.pt, AgentStatus.counts(all)), "1 precisa de você · 1 ouvindo · 1 reconectando")
        XCTAssertEqual(AgentStatus.summary(.en, AgentStatus.counts(all)), "1 needs you · 1 listening · 1 reconnecting")
        let two = [kind { $0.cli_old = true }, kind { $0.cli_old = true }]
        XCTAssertEqual(AgentStatus.summary(.pt, AgentStatus.counts(two)), "2 precisam de você")
        XCTAssertEqual(AgentStatus.summary(.en, AgentStatus.counts(two)), "2 need you")
        // "desligados nesta sala" only when the person turned them all off.
        let off = [kind { $0.on = false }, kind { $0.on = false }]
        XCTAssertEqual(AgentStatus.summary(.pt, AgentStatus.counts(off)), "desligados nesta sala")
        XCTAssertEqual(AgentStatus.summary(.pt, AgentStatus.counts(off + [kind { $0.online = false }])), "1 dormindo")
        XCTAssertNil(AgentStatus.summary(.pt, AgentStatus.counts([])))
        // One agent: its own line (web AgentFoot.svelte).
        XCTAssertEqual(AgentStatus.header(.pt, [all[1]], agent: "Codex"), "reconectando sozinho…")
        XCTAssertEqual(AgentStatus.header(.pt, [off[0]], agent: "Codex"), "desligados nesta sala")
    }
}
