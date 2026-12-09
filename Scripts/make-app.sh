#!/bin/bash
# Assembles build/sMarkdown Editor.app from the SwiftPM release binaries.
# Universal (arm64 + x86_64), signed with the Developer ID when present
# (ad-hoc otherwise), hardened runtime, strict-verified. Embeds the Quick Look
# extension and the Sparkle framework so every build ships with both.
#
# Optional environment, set by the release workflow (docs/RELEASING.md):
#   VERSION       CFBundleShortVersionString, e.g. 1.0.0
#   BUILD_NUMBER  CFBundleVersion; a higher value per release so Sparkle sees
#                 each build as newer than the last
#   FEED_URL      the Sparkle appcast URL to stamp into the bundle
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="md-editor"
APP_BUNDLE="build/sMarkdown Editor.app"

# SwiftPM builds one architecture per invocation, so build both and lipo
# them into one universal binary.
swift build -c release --arch arm64 --scratch-path .build/arm64
swift build -c release --arch x86_64 --scratch-path .build/x86_64
mkdir -p build
lipo -create .build/arm64/release/$APP_NAME .build/x86_64/release/$APP_NAME \
  -output "build/$APP_NAME.universal"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" \
  "$APP_BUNDLE/Contents/Frameworks"

cp "build/$APP_NAME.universal" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# The executable loads Sparkle from Contents/Frameworks at runtime. The rpath
# is added before any signing, since modifying the binary invalidates it.
install_name_tool -add_rpath "@executable_path/../Frameworks" \
  "$APP_BUNDLE/Contents/MacOS/$APP_NAME" 2>/dev/null || true

# Stamp release metadata into the copied Info.plist; plain local builds keep
# the checked-in defaults.
PB=/usr/libexec/PlistBuddy
if [ -n "${VERSION:-}" ]; then
  "$PB" -c "Set :CFBundleShortVersionString $VERSION" "$APP_BUNDLE/Contents/Info.plist"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
  "$PB" -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"
fi
if [ -n "${FEED_URL:-}" ]; then
  "$PB" -c "Set :SUFeedURL $FEED_URL" "$APP_BUNDLE/Contents/Info.plist"
fi

# Sign with Developer ID when available (needed for the Quick Look extension,
# Gatekeeper, notarization and Sparkle); fall back to ad-hoc for local dev. The
# lookup must not kill the script when no identity exists.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep -m1 "Developer ID Application" | awk '{print $2}' || true)
fi
[ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"

# Embed Sparkle. SwiftPM keeps it as an xcframework binary artifact and does
# not copy it into a hand-assembled bundle, so place the universal slice here.
SPARKLE_SRC=$(find .build -type d -path '*Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework' 2>/dev/null | head -1)
[ -n "$SPARKLE_SRC" ] || SPARKLE_SRC=$(find .build -type d -path '*Sparkle.xcframework*/Sparkle.framework' 2>/dev/null | head -1)
[ -n "$SPARKLE_SRC" ] || {
  echo "Sparkle.framework not found in .build — is the Sparkle dependency resolved?" >&2
  exit 1
}
rm -rf "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
cp -R "$SPARKLE_SRC" "$APP_BUNDLE/Contents/Frameworks/"

# Sparkle's helpers ship ad-hoc signed; notarization needs every executable
# signed with the Developer ID, the hardened runtime and a secure timestamp.
# Inner code first, the framework last. The Downloader keeps its entitlements.
SPARKLE_B="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" \
  "$SPARKLE_B/XPCServices/Installer.xpc"
codesign --force --timestamp --options runtime --preserve-metadata=entitlements --sign "$SIGN_IDENTITY" \
  "$SPARKLE_B/XPCServices/Downloader.xpc"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" \
  "$SPARKLE_B/Autoupdate"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" \
  "$SPARKLE_B/Updater.app"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" \
  "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"

codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

# The bundle was rebuilt from scratch, which drops any previously embedded
# extension; re-embed it (this also re-signs the app afterwards).
./Scripts/make-quicklook.sh

# A bundle that fails strict verification is not shippable.
codesign --verify --deep --strict "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE/Contents/PlugIns/SMarkdownQuickLook.appex"
codesign --verify --deep --strict "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"

# Notarization only makes sense with a Developer ID; NOTARIZE=1 plus
# credentials (a keychain profile or Apple ID vars) enables the local round
# trip. The release workflow notarizes through Scripts/notarize.sh instead.
if [ "$SIGN_IDENTITY" != "-" ] && [ "${NOTARIZE:-0}" = "1" ]; then
  ditto -c -k --keepParent "$APP_BUNDLE" build/notary.zip
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit build/notary.zip \
      --keychain-profile "$NOTARY_PROFILE" --wait
  else
    xcrun notarytool submit build/notary.zip --apple-id "$APPLE_ID" \
      --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --wait
  fi
  xcrun stapler staple "$APP_BUNDLE"
fi

echo "Built $APP_BUNDLE (signed: $SIGN_IDENTITY, universal, verified)"
