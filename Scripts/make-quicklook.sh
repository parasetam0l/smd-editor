#!/bin/bash
# Embeds the built Quick Look preview extension into the app bundle and signs.
# Build the extension first (QuickLookExtension) and the app first (make app).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/sMD Editor.app"
APPEX_SRC="QuickLookExtension/build/dd/Build/Products/Release/MDQuickLook.appex"

[ -d "$APP" ] || { echo "app not built: run make app" >&2; exit 1; }
[ -d "$APPEX_SRC" ] || { echo "extension not built: see QuickLookExtension" >&2; exit 1; }

mkdir -p "$APP/Contents/PlugIns"
rm -rf "$APP/Contents/PlugIns/MDQuickLook.appex"
cp -R "$APPEX_SRC" "$APP/Contents/PlugIns/"

codesign --force --sign - "$APP/Contents/PlugIns/MDQuickLook.appex"
codesign --force --sign - "$APP"
echo "Embedded MDQuickLook.appex into $APP"
