# deco iOS

The native client for [deco Studio](https://studio.decocms.com) — your orgs, your
chat rooms, and the deco agents in them, on iPhone.

A **room** is an agent, and a code agent's room is its repo. You talk there with
teammates and with agents in the same place, hand a turn to an agent by
`@`-mentioning it, kick off tasks, and drive sandboxes remotely.

Rooms rather than threads, and more than one agent in them — the model comes from
[decocms/studio#5254](https://github.com/decocms/studio/pull/5254).

## Status

Early. Honestly: a working harness and a login screen.

| | |
|---|---|
| ✅ | Build / run / screenshot / test loop, all from `make` |
| ✅ | Sign-in — OAuth 2.1 + PKCE against Studio, tokens in the Keychain |
| ⚠️ | Rooms list renders, but from **sample data** — nothing is fetched yet |
| 📋 | Org picker, chat, tasks, sandbox control |

Simulator only for now. See [Toolchain ceiling](#toolchain-ceiling).

## Quick start

```bash
brew install xcodegen xcbeautify
make run          # build, boot the simulator, install, launch
make test         # 26 tests
make loop         # run + screenshot into artifacts/screen.png
```

`Deco.xcodeproj` is generated from `project.yml` and gitignored — run `make project`
after adding a file, or just `make build`, which does it for you. Never edit the
pbxproj by hand.

To reach the signed-in screens without a browser:

```bash
make run TOKEN=anything
```

## How it works

**Auth.** Studio runs Better Auth's MCP plugin: OAuth 2.1, PKCE, and dynamic client
registration. The app registers itself per install, so its custom URL scheme needs
no server-side allowlisting. Two details are load-bearing and are pinned by tests:

- Authorization starts at `/login`, not `/api/auth/mcp/authorize` — `/login` is what
  establishes the browser session through Google. Going straight to authorize skips
  sign-in.
- `redirect_uri` must be byte-identical at registration, authorization and token
  exchange; the server matches it exactly, not by prefix or scheme.

The OAuth client holds no cookies. That is deliberate: a Cloudflare cookie picked up
during registration makes Better Auth treat the token request as a browser call and
enforce a CSRF origin check a native app cannot satisfy.

**Rooms.** A room is an agent, which Studio models as a *virtual MCP*. A room is a
code room exactly when its agent carries `metadata.githubRepo`. Threads nest one
level inside a room, which is what keeps automation runs from flooding the list.

## Toolchain ceiling

This machine runs macOS 14.3.1, which caps Xcode at 15.4 — so iOS 17.5 SDK, Swift 5,
and no deployment to any device running iOS 18 or newer. Consequences, all removable:

- `deploymentTarget` is iOS 17 and `SWIFT_VERSION` is 5
- tests are XCTest rather than swift-testing
- `make project` rewrites `objectVersion` to 56, because XcodeGen emits the Xcode 16
  project format that 15.4 refuses to open

Upgrading macOS and installing a current Xcode reverses all four. `make device
TEAM=<id>` is ready for a real iPhone once that happens; a free Apple ID is enough.

## Layout

```
project.yml     XcodeGen manifest — the project definition
Makefile        every command you need
App/
  Core/         networking, auth, models, A11y identifiers
  Features/     Rooms, Auth (Chat, Tasks, Sandbox to come)
  DesignSystem/ shared components
Tests/          unit tests
UITests/        XCUITest flows, one per milestone
scripts/        simulator resolution and boot
```

## Working on this with an agent

[`CLAUDE.md`](CLAUDE.md) is the contract: the loop, the rules that keep it honest,
and what counts as verified. The short version — every assertable view gets an
accessibility identifier declared in `App/Core/A11y.swift`, and a UI change isn't
finished until someone has looked at the screenshot.
