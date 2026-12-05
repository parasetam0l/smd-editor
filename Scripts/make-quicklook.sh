#!/bin/bash
# Embeds the built Quick Look preview extension into the app bundle and signs.
# Build the extension first (QuickLookExtension) and the app first (make app).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/sMarkdown Editor.app"
APPEX_SRC="QuickLookExtension/build/dd/Build/Products/Release/MDQuickLook.appex"
ENTITLEMENTS="QuickLookExtension/MDQuickLook.entitlements"

# Rebuild the extension first so the embedded appex always matches sources.
xcodebuild -project QuickLookExtension/MDQuickLook.xcodeproj \
  -scheme MDQuickLook -configuration Release \
  -derivedDataPath QuickLookExtension/build/dd build

[ -d "$APP" ] || { echo "app not built: run make app" >&2; exit 1; }
[ -d "$APPEX_SRC" ] || { echo "extension not built: see QuickLookExtension" >&2; exit 1; }

mkdir -p "$APP/Contents/PlugIns"
rm -rf "$APP/Contents/PlugIns/MDQuickLook.appex"
cp -R "$APPEX_SRC" "$APP/Contents/PlugIns/"

if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep -m1 "Developer ID Application" | awk '{print $2}')
fi
[ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"
codesign --force --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP/Contents/PlugIns/MDQuickLook.appex"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$APP"
echo "Embedded + signed MDQuickLook.appex into $APP ($SIGN_IDENTITY)"
