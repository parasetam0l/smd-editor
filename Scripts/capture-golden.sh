#!/bin/bash
# Captures the running sMarkdown Editor window to a PNG "golden" (visual baseline).
# Requires the app to be running and Screen Recording permission granted.
# Usage: ./Scripts/capture-golden.sh <out.png>
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:?usage: capture-golden.sh <out.png>}"
PID="$(pgrep -x md-editor | head -1)"
[ -n "$PID" ] || { echo "md-editor is not running" >&2; exit 1; }

BIN="build/WinId"
mkdir -p build
[ -x "$BIN" ] || swiftc -O Scripts/WinId.swift -o "$BIN"

WID="$("$BIN" "$PID" | head -1 | cut -d' ' -f1)"
[ -n "$WID" ] || { echo "no on-screen window for pid $PID" >&2; exit 1; }

screencapture -x -o -l "$WID" "$OUT"
echo "Wrote $OUT"
