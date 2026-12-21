# deco iOS

[![deco.chat: sala do projeto](https://chat.decocms.com/badge.svg)](https://chat.decocms.com/b/5eb8262ac56f)

The native client for [deco Studio](https://studio.decocms.com) — your orgs, your
rooms, and the deco agents in them, on iPhone. The whole Studio cycle, on the phone.

## The model

**Rooms live inside repos, and a room is a branch.**

`main` is always a repo's first room. Every other branch opens its own room when it
appears and archives when it merges, so the conversation about a piece of work lives
exactly as long as the work does.

Inside a room you get the full cycle:

- **Chat** with teammates and with agents, in the same place. `@`-mention an agent to
  hand it the turn.
- **Tasks** on a kanban — discuss them where the work is happening, not in a separate
  tracker.
- **Preview** of what has been built on that branch.

The model comes from [decocms/studio#5254](https://github.com/decocms/studio/pull/5254).

## Status

Early. Honestly: a working harness, sign-in, and two screens of navigation.

| | |
|---|---|
| ✅ | Build / run / screenshot / test loop, all from `make` |
| ✅ | Sign-in — OAuth 2.1 + PKCE against Studio, proven end to end, tokens in the Keychain |
| ⚠️ | Repos → rooms navigation renders, but from **sample data** — nothing is fetched yet |
| 📋 | Org picker, and the three surfaces inside a room: chat, tasks, preview |

Simulator only for now — see [Toolchain ceiling](#toolchain-ceiling).

## Quick start

```bash
brew install xcodegen xcbeautify
make run          # build, boot the simulator, install, launch
make test         # 35 tests
make loop         # run + screenshot into artifacts/screen.png
make uishots      # screenshots of screens behind navigation
```

`Deco.xcodeproj` is generated from `project.yml` and gitignored — run `make project`
after adding a file, or just `make build`, which does it for you. Never edit the
pbxproj by hand.

To reach the signed-in screens without a browser:

```bash
make run TOKEN=anything
```

## Notes for whoever works on this next

**Auth.** Studio runs Better Auth's MCP plugin: OAuth 2.1, PKCE, and dynamic client
registration, so the app registers itself per install and its custom URL scheme needs
no server-side allowlisting. Three things are load-bearing, and each is pinned by a
test because each cost a debugging round:

- Authorization starts at `/login`, not `/api/auth/mcp/authorize`. `/login` is what
  establishes the browser session through Google; going straight to authorize skips
  sign-in entirely.
- `redirect_uri` must be byte-identical at registration, authorization and token
  exchange. The server matches it exactly — not by prefix, not by scheme.
- **The OAuth client holds no cookies.** Registration's response carries a Cloudflare
  cookie; a cookie-storing session replays it on the token request, and Better Auth
  reads any `Cookie` as "this is a browser" and enforces a CSRF origin check a native
  app cannot satisfy.

**Entitlements.** Simulator builds are ad-hoc signed rather than unsigned. An app with
no entitlements cannot use the Keychain at all (`-34018`), and entitlements only exist
if something signs them in. No Apple Developer account is needed for this.

**Repos come from virtual MCPs.** Studio models agents as virtual MCPs; one carrying
`metadata.githubRepo` is a repo, one without is a plain agent. Decoding is tested
against JSON copied verbatim from live responses, so the fixtures cannot drift into
agreeing with the model by construction.

## Toolchain ceiling

This machine runs macOS 14.3.1, which caps Xcode at 15.4 — iOS 17.5 SDK, Swift 5, and
no deployment to any device running iOS 18 or newer. Consequences, all removable:

- `deploymentTarget` is iOS 17 and `SWIFT_VERSION` is 5
- tests are XCTest rather than swift-testing
- `make project` rewrites `objectVersion` to 56, because XcodeGen emits the Xcode 16
  project format that 15.4 refuses to open

Upgrading macOS and installing a current Xcode reverses all of it. `make device
TEAM=<id>` is ready for a real iPhone once that happens; a free Apple ID is enough.

## Layout

```
project.yml     XcodeGen manifest — the project definition
Makefile        every command you need
App/
  Core/         auth, networking, shared models, A11y identifiers
  Features/
    Auth/       sign-in
    Repos/      your org's repos
    Rooms/      the rooms of a repo, one per branch
  DesignSystem/ shared components
UITests/        XCUITest flows, one per milestone
scripts/        simulator resolution and boot
```

## CI, or a local signoff

Two checks, each with its own commit status: `ci-ok/build` and `ci-ok/ui-tests`. GitHub Actions posts
`ci-ok/build` when the PR's `build` job passes; it runs the UI tests only on a manual run. You can post either from
your Mac, with the same commands and the simulator `make test` uses
([decocms/gh-ci-ok](https://github.com/decocms/gh-ci-ok)):

```bash
gh extension install decocms/gh-ci-ok   # once
git push && gh ci-ok ui-tests           # make test here; the build stays in Actions
gh ci-ok                                # both checks here (make build, make test); cancels the Actions runs
gh ci-ok status                         # the statuses of HEAD
```

It refuses uncommitted changes and an unpushed HEAD, and posts success or failure per check. While a check runs here,
or after it passed, a new Actions run skips that check's job. Anyone with write access can post a status, so each one
is a statement by a named person ("local signoff by <login>") or by Actions (with a link to the run).

## Working on this with an agent

[`CLAUDE.md`](CLAUDE.md) is the contract: the loop, the rules that keep it honest, and
what counts as verified. The short version — every assertable view gets an
accessibility identifier declared in `App/Core/A11y.swift`, and a UI change isn't
finished until someone has looked at the screenshot.
