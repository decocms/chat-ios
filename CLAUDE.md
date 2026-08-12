# deco iOS — agent playbook

Native SwiftUI client for deco Studio. Rooms live inside repos and a room is a
branch; inside one you chat with teammates and agents, work the task kanban, and
see a preview of the branch. The whole Studio cycle, on the phone.

This file is the contract for working here unattended. Read it before touching code.

## The loop

You can see this app. Use that.

```bash
make build       # compile; only errors and warnings reach stdout
make run         # boot simulator, install, relaunch, print PID
make screenshot  # artifacts/screen.png — then Read that file
make loop        # run + screenshot in one step
make test        # unit tests + XCUITest UI tests
make uishots     # screenshots of screens behind navigation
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
   declared as a case in `App/Core/A11y.swift`.** The UI tests and AXe address the
   UI through those identifiers. Coordinate taps are flaky and waste your turns.
3. **One simulator, pinned.** `scripts/sim.sh` resolves and boots it, writing the
   UDID to `.simulator`. Override with `SIM_UDID=… make run`. Do not boot others.
4. **`make run` terminates the old process first.** Launching over a running app
   silently shows you stale UI — the most common way to fool yourself here.
5. **Build output stays inside the repo** (`.build/`), so parallel git worktrees
   never share DerivedData.

## Verification before you call something done

- `make build` clean.
- `make test` green — and the UI test for the milestone genuinely covers it. A UI
  test that would still pass with the feature removed is worse than none; break it
  on purpose once to confirm it bites.
- `make loop` + read the screenshot — does it actually look right?

## Layout

```
project.yml            XcodeGen manifest — the project definition
Makefile               every command you need
App/
  Core/                networking, auth, models, streaming, A11y identifiers
  Features/            Auth, Repos, Rooms (Chat, Tasks, Preview to come)
  DesignSystem/        tokens and shared components
Tests/                 unit tests (XCTest)
UITests/               XCUITest flows, one per milestone
scripts/               simulator resolution and boot
```

## Backend

Studio API on `decocms.com` (`/api/:org/...`). Semantics follow
[decocms/studio#5254](https://github.com/decocms/studio/pull/5254):

- **Rooms live inside repos, and a room is a branch.** `main` is always a repo's
  first room. Repos come from virtual MCPs carrying `metadata.githubRepo`; a
  virtual MCP without one is a plain agent, not a repo.
- Inside a room: chat with teammates and agents, tasks on a kanban, and a preview
  of the work on that branch.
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

M0 (harness), M1 (sign-in) and the repos -> rooms navigation are built and
verified: 35 tests green, both screens looked at.

**Sign-in is proven end to end** against production: registration, Google, the
custom-scheme callback, the PKCE exchange, and the Keychain write. Relaunching
with no injected token lands straight on Repos, which only happens if the token
came back out of the Keychain — so the restore path is proven too.

One caveat: **everything on screen is still sample data.** No Studio call is
wired up yet, and a real access token now sits unused in the Keychain.

Next: the org picker, which needs the desktop session bridge because an MCP bearer
alone cannot list organizations, then real repos and rooms, then chat.

Toolchain ceiling: macOS 14.3.1 caps Xcode at 15.4, which means iOS 17.5 SDK and
Swift 5. Upgrading macOS unlocks Xcode 16+ — then raise `deploymentTarget` and
`SWIFT_VERSION` in `project.yml`, switch tests to swift-testing, and delete the
`objectVersion` sed in the Makefile.
