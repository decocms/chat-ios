#!/bin/sh
# Builds the doc editor bundle (documents.edit) into the app's resources: the same entry and pinned versions as
# chat-android tools/doc-editor, matching decocms/chat's web editor (CodeMirror 6, yjs 13, y-websocket 3,
# y-codemirror.next). The page's sockets are the app's (window.decoWs, LiveDoc.swift).
set -e
cd "$(dirname "$0")"
bun install --ignore-scripts --frozen-lockfile
bun build entry.js --outfile ../../App/Resources/doc-editor.js --minify --target browser --format iife
