#!/bin/sh
# What the web's "Ícone da sala" ideas answer (decocms/chat web/features/rooms/iconIdeas.ts), for RoomIconIdeasTests:
# writes UITests/room_icon_ideas.json, one [title, tint, round, "kind:text:tint|…"] per case. The same cases as
# chat-android's tools/room-icon-ideas (cases.ts).
# Usage: tools/room-icon-ideas/fixture.sh <decocms/chat checkout> [ref]   (default ref: origin/main; needs bun)
set -eu
chat=${1:?usage: fixture.sh <decocms/chat checkout> [ref]}
ref=${2:-origin/main}
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../../UITests/room_icon_ideas.json"
bun=$(command -v bun || echo "$HOME/.bun/bin/bun")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The ideas need only TINTS: the agent imports (requestAgentTag) are stubbed.
{
  echo 'const TINTS = ["blue", "green", "yellow", "orange", "pink", "purple"] as const;'
  echo 'type AgentsResult = { roster?: unknown[] };'
  echo 'const agentTagOf = (..._: unknown[]) => "";'
  echo 'const callableOf = (..._: unknown[]) => [] as never[];'
  git -C "$chat" show "$ref:web/features/rooms/iconIdeas.ts" | grep -v '^import '
} > "$work/iconIdeas.ts"
git -C "$chat" show "$ref:shared/schemas.ts" | grep -A8 '^export const TINTS' | tr -d '\n ' | grep -q '\["blue","green","yellow","orange","pink","purple",\?\]' ||
  { echo "TINTS changed in $ref: update this script" >&2; exit 1; }
cp "$here/cases.ts" "$work/cases.ts"
"$bun" "$work/cases.ts" > "$out"
echo "wrote $out ($(git -C "$chat" rev-parse --short "$ref"))"
