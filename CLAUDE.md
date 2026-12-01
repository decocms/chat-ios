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

deco.chat (`chat.decocms.com`, decocms/chat). The app signs in as the person:
OAuth with scope `person` (decocms/chat#656), dynamic registration + PKCE + a
loopback redirect on 127.0.0.1 (`App/Core/Chat/ChatOAuth.swift`,
`LoopbackListener.swift`). That Bearer works on `/api/*`, `/ws/<room>`,
`/ws-me`, `/auth/room`, `/auth/profile`; it never works on `/mcp`.

- Rooms (`/api/me` books), the room socket (JSON-RPC 2.0: `state` then
  events; commands with an id get an answer) — `App/Core/Chat/RoomSocket.swift`.
  Protocol notes: decocms/chat-desktop `docs/socket.md`.
- Requirements and their iOS status live in decocms/chat-ux
  (`data/requirements.json`); every delivery updates it and its CHANGELOG.
- Server gaps found so far: `/auth/logout-all` only takes the cookie; no
  APNs push (Web Push only); connection sign-in's callback needs the web
  cookie; no universal links (needs apple-app-site-association).

## Current state

Epics 1-8 of the iOS room are in main (PRs #1-#8), ~150 of 195 chat-ux
requirements ok. Missing: calls (needs a WebRTC package, waiting on Gui),
native push and TestFlight (need Apple keys and a server change).

Tests run on samples: `DECO_SAMPLE_DATA=1` makes every model draw from
`*.sample` data instead of the network; UI tests set it with an injected
token. `UITests/LiveLoginProbe` signs in for real (opt-in).

Gotchas learned the hard way:
- An `accessibilityIdentifier` on a container overrides its children's
  unless the container has `.accessibilityElement(children: .contain)`.
- `.help()` on iOS steals the long press from `.contextMenu`.
- Pin the iPhone Air simulator (`.simulator`), Gui's phone. The "iPhone Duo"
  lays the navigation bar out as a side column and hides toolbar buttons, so
  top-bar tests there prove nothing.
- iOS 26 folds toolbar items that don't fit into an overflow menu, and a
  centered title runs under the glass buttons: the room title sits leading
  with a width cap, and Doc/Pessoas/⋮ are one item.
- `make device TEAM=V8H62PWVV9` installs on the connected iPhone; launching
  fails while it's locked (the install still happens).
- One PR per epic, merged right away (Gui's call); main is where it lives.

Toolchain: Xcode 27.2 is installed (the Simulator app isn't; the simulator
runs headless). `project.yml` still targets iOS 17 / Swift 5 settings.
