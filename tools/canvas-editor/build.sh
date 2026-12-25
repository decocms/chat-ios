#!/bin/sh
# Builds the canvas bundle (chat-ux chat.doc-canvas) into the app's resources. The editor is decocms/chat's own
# (web/features/canvas/bundle.ts, `bun run build:canvas-editor`, bun as that repo pins it), so this builds it from a
# checkout of decocms/chat and stamps the commit on the first line. The page's socket is the app's (CanvasPage.swift).
# Usage: tools/canvas-editor/build.sh <path to a decocms/chat checkout>
set -e
chat="${1:?usage: build.sh <decocms/chat checkout>}"
out="$(cd "$(dirname "$0")/../.." && pwd)/App/Resources/canvas-editor.js"
cd "$chat"
bun install --frozen-lockfile >/dev/null
bun run build:canvas-editor
{ echo "// decocms/chat $(git rev-parse HEAD) web/features/canvas/bundle.ts (bun $(bun --version))"; cat dist/canvas-editor.js; } > "$out"
echo "$out"
