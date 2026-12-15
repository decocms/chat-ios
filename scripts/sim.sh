#!/usr/bin/env bash
# Resolves and boots one simulator, deterministically. Prints its UDID on stdout.
#
# Resolution order:
#   1. $SIM_UDID environment variable
#   2. .simulator file in repo root (pinned, machine-local, gitignored)
#   3. newest available iPhone -> written to .simulator so every later run matches
set -euo pipefail

# Works when invoked directly, not just through the Makefile. Validated by
# content: an inherited DEVELOPER_DIR pointing at CommandLineTools survives `:-`
# and then fails with "unable to find utility simctl".
if [[ ! -d "${DEVELOPER_DIR:-}/Platforms/iPhoneSimulator.platform" ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pin="$root/.simulator"

resolve() {
  if [[ -n "${SIM_UDID:-}" ]]; then
    echo "$SIM_UDID"
    return
  fi
  if [[ -s "$pin" ]]; then
    local pinned
    pinned="$(tr -d '[:space:]' <"$pin")"
    # Only trust the pin if that device still exists.
    if xcrun simctl list devices | grep -q "$pinned"; then
      echo "$pinned"
      return
    fi
    echo "warning: pinned simulator $pinned is gone, repinning" >&2
  fi
  local udid
  udid="$(xcrun simctl list devices available -j |
    /usr/bin/python3 -c '
import json, re, sys

def rank(runtime, name):
    # The iPhone Air first (the phone of Gui, AGENTS.md), so CI and a fresh Mac test
    # the same screen. Then the newest runtime, the highest-numbered iPhone, and
    # Pro over base. Models without a number (iPhone SE) sort last: they have the
    # smallest screen and make the least representative screenshots.
    version = [int(p) for p in re.findall(r"\d+", runtime)]
    model = re.search(r"iPhone (\d+)", name)
    tier = 2 if "Pro Max" in name else 1 if "Pro" in name else 0
    return (name == "iPhone Air", version, int(model.group(1)) if model else -1, tier)

best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS" not in runtime:
        continue
    for d in devices:
        if not d.get("isAvailable") or "iPhone" not in d["name"]:
            continue
        key = rank(runtime, d["name"])
        if best is None or key > best[0]:
            best = (key, d["udid"])
print(best[1] if best else "")
')"
  if [[ -z "$udid" ]]; then
    echo "error: no available iPhone simulator found. Install Xcode + an iOS runtime." >&2
    exit 1
  fi
  echo "$udid" >"$pin"
  echo "$udid"
}

udid="$(resolve)"

state="$(xcrun simctl list devices | grep "$udid" | sed -n 's/.*(\([A-Za-z]*\))$/\1/p')"
if [[ "$state" != "Booted" ]]; then
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
fi

echo "$udid"
