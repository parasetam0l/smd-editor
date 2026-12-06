#!/bin/bash
# Builds the Quick Look preview extension (universal), embeds it in the app
# bundle and signs both under the hardened runtime.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/sMarkdown Editor.app"
APPEX_SRC="QuickLookExtension/build/dd/Build/Products/Release/SMarkdownQuickLook.appex"
ENTITLEMENTS="QuickLookExtension/SMarkdownQuickLook.entitlements"

# The Xcode project is generated from project.yml and not checked in; a
# clean checkout regenerates it instead of silently skipping the extension.
if [ ! -d QuickLookExtension/SMarkdownQuickLook.xcodeproj ]; then
  command -v xcodegen >/dev/null || {
    echo "xcodegen missing: brew install xcodegen" >&2
    exit 1
  }
  (cd QuickLookExtension && xcodegen generate)
fi

xcodebuild -project QuickLookExtension/SMarkdownQuickLook.xcodeproj \
  -scheme SMarkdownQuickLook -configuration Release \
  -derivedDataPath QuickLookExtension/build/dd \
  -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build

[ -d "$APP" ] || { echo "app not built: run make app" >&2; exit 1; }
[ -d "$APPEX_SRC" ] || { echo "extension not built: see QuickLookExtension" >&2; exit 1; }

mkdir -p "$APP/Contents/PlugIns"
rm -rf "$APP/Contents/PlugIns/SMarkdownQuickLook.appex"
cp -R "$APPEX_SRC" "$APP/Contents/PlugIns/"

if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep -m1 "Developer ID Application" | awk '{print $2}' || true)
fi
[ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"
codesign --force --timestamp --options runtime --entitlements "$ENTITLEMENTS" \
  --sign "$SIGN_IDENTITY" "$APP/Contents/PlugIns/SMarkdownQuickLook.appex"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP"
echo "Embedded + signed SMarkdownQuickLook.appex into $APP ($SIGN_IDENTITY)"