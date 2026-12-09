#!/bin/bash
# Assembles build/sMarkdown Editor.app from the SwiftPM release binaries.
# Universal (arm64 + x86_64), signed with the Developer ID when present
# (ad-hoc otherwise), hardened runtime, strict-verified; the Quick Look
# extension is re-embedded so every build ships with it.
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
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "build/$APP_NAME.universal" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# Sign with Developer ID when available (needed for Quick Look extensions,
# Gatekeeper, and notarization); fall back to ad-hoc for local dev. The
# lookup must not kill the script when no identity exists.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep -m1 "Developer ID Application" | awk '{print $2}' || true)
fi
[ -n "$SIGN_IDENTITY" ] || SIGN_IDENTITY="-"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

# The bundle was rebuilt from scratch, which drops any previously embedded
# extension; re-embed it (this also re-signs the app afterwards).
./Scripts/make-quicklook.sh

# A bundle that fails strict verification is not shippable.
codesign --verify --deep --strict "$APP_BUNDLE"
if [ -d "$APP_BUNDLE/Contents/PlugIns/SMarkdownQuickLook.appex" ]; then
  codesign --verify --deep --strict \
    "$APP_BUNDLE/Contents/PlugIns/SMarkdownQuickLook.appex"
fi

# Notarization only makes sense with a Developer ID; NOTARIZE=1 plus
# credentials (a keychain profile or Apple ID vars) enables the round trip.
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