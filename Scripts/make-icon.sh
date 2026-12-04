#!/bin/bash
# Generates Resources/AppIcon.icns from a square source PNG (>=1024px ideal).
# Usage: ./Scripts/make-icon.sh <source.png>
set -euo pipefail

cd "$(dirname "$0")/.."

SRC="${1:?usage: make-icon.sh <source.png>}"
ICONSET="build/AppIcon.iconset"
OUT="Resources/AppIcon.icns"

[ -f "$SRC" ] || { echo "Source image not found: $SRC" >&2; exit 1; }

rm -rf "$ICONSET"
mkdir -p "$ICONSET"

# iconutil's expected name -> pixel-size pairs.
sips -z 16 16     "$SRC" --out "$ICONSET/icon_16x16.png"      >/dev/null
sips -z 32 32     "$SRC" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$SRC" --out "$ICONSET/icon_32x32.png"      >/dev/null
sips -z 64 64     "$SRC" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$SRC" --out "$ICONSET/icon_128x128.png"    >/dev/null
sips -z 256 256   "$SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$SRC" --out "$ICONSET/icon_256x256.png"    >/dev/null
sips -z 512 512   "$SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$SRC" --out "$ICONSET/icon_512x512.png"    >/dev/null
sips -z 1024 1024 "$SRC" --out "$ICONSET/icon_512x512@2x.png" >/dev/null

iconutil -c icns "$ICONSET" -o "$OUT"
rm -rf "$ICONSET"
echo "Wrote $OUT"
