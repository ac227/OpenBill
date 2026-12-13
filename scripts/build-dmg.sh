#!/usr/bin/env bash
# Packages the assembled OpenBill.app into a distributable DMG.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/OpenBill.app"
DMG="$ROOT/build/OpenBill.dmg"
STAGE="$ROOT/build/dmg"

if [[ ! -d "$APP" ]]; then
    "$ROOT/scripts/build-app.sh"
fi

rm -rf "$STAGE"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/OpenBill.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname OpenBill -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "Created $DMG"
