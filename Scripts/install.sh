#!/bin/bash
# Installs build/sMarkdown Editor.app into /Applications (quitting any running copy
# first) so the app you actually launch is the one just built. Run after
# make-app.sh. The bundle is already signed by make-app.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/sMarkdown Editor.app"
DEST="/Applications/sMarkdown Editor.app"

[ -d "$APP" ] || { echo "not built: run make-app.sh" >&2; exit 1; }

osascript -e 'tell application id "local.smdeditor" to quit' 2>/dev/null || true
sleep 1

rm -rf "$DEST"
# Remove a previous install under the old name so no duplicate lingers.
rm -rf "/Applications/sMD Editor.app"
cp -R "$APP" "$DEST"
echo "Installed $DEST"