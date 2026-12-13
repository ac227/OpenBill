#!/usr/bin/env bash
# Renders the app icon and converts it to .icns using only command line tools.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT="${1:-$ROOT/build/AppIcon.icns}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swift "$ROOT/scripts/make-icon.swift" "$TMP/icon.png"

ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"

emit() {
    local size="$1"
    local name="$2"
    sips -z "$size" "$size" "$TMP/icon.png" --out "$ICONSET/$name" >/dev/null
}

emit 16 icon_16x16.png
emit 32 icon_16x16@2x.png
emit 32 icon_32x32.png
emit 64 icon_32x32@2x.png
emit 128 icon_128x128.png
emit 256 icon_128x128@2x.png
emit 256 icon_256x256.png
emit 512 icon_256x256@2x.png
emit 512 icon_512x512.png
emit 1024 icon_512x512@2x.png

mkdir -p "$(dirname "$OUTPUT")"
iconutil -c icns "$ICONSET" -o "$OUTPUT"
echo "Icon written to $OUTPUT"
