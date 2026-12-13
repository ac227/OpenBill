#!/usr/bin/env bash
# Assembles OpenBill.app from the Swift package plus the embedded PostgreSQL.
#
# Usage:
#   scripts/build-app.sh              # release build for this Mac
#   UNIVERSAL=1 scripts/build-app.sh  # arm64 + x86_64 (needs a full Xcode
#                                     # toolchain; the Command Line Tools do
#                                     # not ship x86_64 Swift back-deploy libs)
#   CODESIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT/macos"
APP_NAME="OpenBill"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
CONFIG="${CONFIG:-release}"

ARCH_FLAGS=""
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    ARCH_FLAGS="--arch arm64 --arch x86_64"
fi

# shellcheck disable=SC2086
BIN_DIR="$(swift build --package-path "$MACOS_DIR" -c "$CONFIG" $ARCH_FLAGS --show-bin-path)"
# shellcheck disable=SC2086
swift build --package-path "$MACOS_DIR" -c "$CONFIG" $ARCH_FLAGS

if [[ ! -x "$ROOT/vendor/postgres/bin/postgres" ]]; then
    "$ROOT/scripts/fetch-postgres.sh"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/OpenBill" "$APP/Contents/MacOS/OpenBill"
cp "$MACOS_DIR/Resources/Info.plist" "$APP/Contents/Info.plist"

shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
    cp -R "$bundle" "$APP/Contents/Resources/"
done
for lproj in "$MACOS_DIR/Resources"/*.lproj; do
    cp -R "$lproj" "$APP/Contents/Resources/"
done
shopt -u nullglob

mkdir -p "$APP/Contents/Resources/postgres"
ditto "$ROOT/vendor/postgres" "$APP/Contents/Resources/postgres"
"$ROOT/scripts/make-icon.sh" "$APP/Contents/Resources/AppIcon.icns"

xattr -cr "$APP" 2>/dev/null || true

IDENTITY="${CODESIGN_IDENTITY:--}"
# Nested Mach-O files must be signed before the enclosing bundle.
while IFS= read -r -d '' file; do
    if file "$file" | grep -q "Mach-O"; then
        codesign --force --sign "$IDENTITY" --timestamp=none "$file" >/dev/null 2>&1 || true
    fi
done < <(find "$APP/Contents/Resources/postgres" -type f -print0)

codesign --force --sign "$IDENTITY" --timestamp=none "$APP/Contents/MacOS/OpenBill"
codesign --force --deep --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --deep --strict "$APP" 2>/dev/null || true

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/OpenBill"))"
