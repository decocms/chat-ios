# deco iOS — agent playbook

Native SwiftUI client for deco Studio. Rooms (one per repo/agent), chat with
teammates and agents, kick off tasks, drive sandboxes remotely.

This file is the contract for working here unattended. Read it before touching code.

## The loop

You can see this app. Use that.

```bash
make build       # compile; only errors and warnings reach stdout
make run         # boot simulator, install, relaunch, print PID
make screenshot  # artifacts/screen.png — then Read that file
make loop        # run + screenshot in one step
make test        # unit tests
make e2e         # Maestro flows in Maestro/
make logs        # os_log stream for subsystem cx.deco.ios
```

After any UI change: `make loop`, then **Read `artifacts/screen.png`** and judge it.
A change you have not looked at is not finished.

The Makefile is the primary interface — plain `xcodebuild` and `simctl`, no
dependencies to drift. `.mcp.json` also registers **XcodeBuildMCP**, which is
worth reaching for when you need what the CLI doesn't give you: a stateful LLDB
session, or UI automation richer than a screenshot. Install **AXe**
(`brew install cameroncooke/axe/axe`) for identifier-based taps and swipes.

## Rules that keep the loop working

1. **Added a Swift file? Run `make project`** (or just `make build`, which does it).
   `project.yml` is the source of truth; `Deco.xcodeproj` is generated and gitignored.
   Never hand-edit the pbxproj.
2. **Every interactive or assertable view gets an `accessibilityIdentifier`,
   declared as a case in `App/Core/A11y.swift`.** AXe and Maestro address the UI
   through those identifiers. Coordinate taps are flaky and will waste your turns.
3. **One simulator, pinned.** `scripts/sim.sh` resolves and boots it, writing the
   UDID to `.simulator`. Override with `SIM_UDID=… make run`. Do not boot others.
4. **`make run` terminates the old process first.** Launching over a running app
   silently shows you stale UI — the most common way to fool yourself here.
5. **Build output stays inside the repo** (`.build/`), so parallel git worktrees
   never share DerivedData.

## Verification before you call something done

- `make build` clean.
- `make test` green.
- `make loop` + read the screenshot — does it actually look right?
- A Maestro flow covering the milestone exists and passes (`Maestro/mN-*.yml`).
- Drive the new UI through AXe by identifier, not coordinates.

## Layout

```
project.yml            XcodeGen manifest — the project definition
Makefile               every command you need
App/
  Core/                networking, auth, models, streaming, A11y identifiers
  Features/            Rooms, Chat, Tasks, Sandbox, Settings
  DesignSystem/        tokens and shared components (lands M2)
Tests/                 unit tests (swift-testing)
Maestro/               E2E flows, one per milestone
scripts/               simulator resolution and boot
```

## Backend

Studio API on `decocms.com` (`/api/:org/...`). Semantics follow
[decocms/studio#5254](https://github.com/decocms/studio/pull/5254):

- A **room** is an agent; a code agent's room is its repo. Threads nest one level
  inside a room.
- `@agent` in a message **hands the turn** to that agent; authorship rides in
  `metadata.agent` on the user message.
- `metadata.shared` on a thread opens it to the org. Mirror the server's
  `canWriteToThread` rule client-side so the composer never offers a write the
  server will reject; deny on unknown actor rather than assume.
- Threads written before that PR have no `metadata.agent` — handle their absence,
  don't require it.

Sandboxes: `SANDBOX_START` / `SANDBOX_DELETE`, preview opens in
`SFSafariViewController`.

## Current state

M0 (harness) is written but **not yet verified**: this machine runs macOS 14.3.1,
which caps Xcode at 15.x, so there is no iOS 18 SDK and no simulator here yet.
Nothing below M0 has been observed passing. First task once Xcode is installed:
run `make build`, `make test`, `make e2e` and fix whatever the harness got wrong.
