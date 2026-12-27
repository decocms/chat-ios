# deco iOS — agent playbook

Native SwiftUI client for deco Studio. Rooms live inside repos and a room is a
branch; inside one you chat with teammates and agents, work the task kanban, and
see a preview of the branch. The whole Studio cycle, on the phone.

This file is the contract for working here unattended. Read it before touching code.

## How changes land (merge policy)

Gui, 2026-12-02. The same section is in decocms/chat, chat-ux, chat-desktop, chat-ios and chat-android. Only "In this
repo" changes from repo to repo. The goal: fast evolution with little review deadlock. Good tests let everyone on the
team ship; a senior review is kept for the parts that are expensive to get wrong.

Two tiers:

- **Surfaces**: decocms/chat-desktop, chat-ios, chat-android and chat-ux. A green PR may be merged by its author.
  Green = every CI check passes, and each finding of the PR's review in the deco.chat room decentralized code review
  (https://chat.decocms.com/b/27bb021889d1: a thread per PR, where a Reviewer agent reviews it with the deco-pr-review
  skill) is fixed or answered. Most reviews there come after the merge, so do not wait for one: fix forward when it
  comes. cubic is no longer used (Gui, Dec 27 2026).
  Everyone on the team is invited to open PRs here and ship them to production. No human
  approval is needed; ask for one when you want a second opinion.
- **Core**: decocms/chat, the whole repo: the web app, the Workers and the server, the CLI and the plugins, the data
  model (D1 and Durable Object schemas, migrations, stored formats), the protocols and APIs that the clients depend on
  (`/api`, `/ws`, `/realtime`, `/api/rpc`, `/mcp`, OAuth) and the architecture. A PR here also needs an approving review
  from one senior engineer before it merges: Gimenes (`tlgimenes`), Dex (`vibe-dex`), Tavano (`guitavano`), Guilherme
  (Gui, `vibegui`), Camudo or França (`pedrofrxncx`). The author is not the approver. In an incident (production
  broken, `main` red) a fix may merge on green, and a senior reviews it after the merge, in the same PR.

What makes green worth trusting:

1. Tests cover the change. New behavior gets a test that fails without it; a bug fix gets a test that reproduces the
   bug. A test that still passes with the feature removed does not count. Use the repo's end-to-end tools too ("In this
   repo").
2. CI runs on every PR. Never merge red. Never skip, weaken or turn off a check to get green.
3. `main` is always shippable: a merge to `main` is a release, or goes out with the next one. If `main` breaks, fix
   forward at once before other work ("After your PR merges").
4. Risky, large or half-done work goes in behind a feature flag, off by default, so it merges early and in small PRs.
   Remove the flag when the feature is done.
5. Small PRs: one feature or one epic per PR.

After your PR merges (Gimenes, 2026-12-18). PR CI is fast (lint, compile, quick checks); the long e2e, device and
loopback tests run only on `main`, so `main` is where a change is verified:

- Watch `main`'s CI run for your merge commit until it completes (`gh run list --branch main --commit <sha>`, then
  `gh run watch <id>`). Each merge commit gets its own run on `main`; only PR runs cancel each other.
- If `main` goes red, open a follow-up fix PR at once: fix forward; revert only when a fix is not quick. Link the PR
  that broke `main` in the fix PR, and say so in the deco.chat thread.
- Never leave `main` red, and merge nothing on a red `main` except the fix.

Across repos:

- A surface change that needs a core change waits: the core PR merges and deploys first, then the surface PR.
- Core keeps protocols backward compatible: add fields and routes; do not change or remove what a released client
  reads until no supported client reads it (write the compatibility window in the PR). So each surface ships on its own.
- When what a person sees changes, update decocms/chat-ux (status, `where`, CHANGELOG) in the same delivery.
  Open that chat-ux PR with this one (steps: `skills/chat-ux-sync/SKILL.md` in decocms/chat-ux) and link it in this
  PR's body, or write a line `chat-ux: n/a — <reason>`: the `chat-ux sync` check (`.github/chat-ux-sync/`) fails a
  feature PR without one. Flip the status to `ok` when this PR merges.

In this repo:

- Tier: surface. Merge your own PR when it is green.
- Green: `CI` (`build`: `make build`) on the PR. The UI tests (`ui-tests`, `make uishots` on the iPhone Air
  simulator) run on demand only (`gh workflow run ci.yml --ref <branch>`). Put `make loop`'s screenshot of a visible change in the PR.
- Flags: none yet. `DECO_SAMPLE_DATA=1` is test data, not a flag. For a per-person flag, read the server's `flags` from
  `/api/me` (decocms/chat `src/flags.ts`; adding a flag there is a core change).
- Local signoff (`gh ci-ok`, [decocms/gh-ci-ok](https://github.com/decocms/gh-ci-ok)): the `ci-ok` commit status is
  green when either Actions or your Mac ran the checks. Push, then `gh ci-ok` runs `.github/ci-ok.yml` (`make build &&
  make test` on the pinned simulator; `gh ci-ok --quick` is `make build` only, what the PR's `build` job runs). It
  refuses a dirty tree or an unpushed HEAD, cancels the Actions runs for the commit at start, and posts `ci-ok` =
  success or failure at the end (`gh ci-ok rerun` hands a failed commit back to Actions). In `ci.yml`, the `gate` job
  skips `build` when `ci-ok` is already success or a local run is alive, and the `ci-ok-post` job posts success when the
  jobs passed. `ci-ok` is the check that branch protection will require. Trust: anyone with write access can post a
  status; the description says who signed off.
- Gaps: a PR's green is only the build, and so is `main`'s; run the UI tests yourself (above, or `make test`).
  `main` has no branch protection yet.

## The loop

You can see this app. Use that.

```bash
make build       # compile; only errors and warnings reach stdout
make run         # boot simulator, install, relaunch, print PID
make screenshot  # artifacts/screen.png — then Read that file
make loop        # run + screenshot in one step
make test        # XCUITest UI tests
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
- One PR per epic, merged by its author as soon as it is green ("How changes land"); main is where it lives.

Toolchain: Xcode 27.2 is installed (the Simulator app isn't; the simulator
runs headless). `project.yml` still targets iOS 17 / Swift 5 settings.
