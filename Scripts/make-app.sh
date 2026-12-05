#!/bin/bash
# Assembles build/md-editor.app from the SwiftPM release binary.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="md-editor"
APP_BUNDLE="build/sMarkdown Editor.app"

swift build -c release

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp ".build/release/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# Sign with Developer ID when available (needed for Quick Look extensions,
# Gatekeeper, and notarization); fall back to ad-hoc for local dev.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep -m1 "Developer ID Application" | awk '{print $2}')
fi
[ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

# The bundle is rebuilt from scratch above, which drops any previously
# embedded Quick Look extension; re-embed it so every build ships with it.
if [ -d QuickLookExtension/MDQuickLook.xcodeproj ]; then
  ./Scripts/make-quicklook.sh
fi

echo "Built $APP_BUNDLE (signed: $SIGN_IDENTITY)"
