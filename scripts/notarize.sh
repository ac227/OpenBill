#!/usr/bin/env bash
# Developer ID signing and notarization for distribution.
#
# Prerequisites:
#   - A "Developer ID Application" certificate in the login keychain.
#   - An Apple ID with an app-specific password.
#
# Environment:
#   CODESIGN_IDENTITY   e.g. "Developer ID Application: Name (TEAMID)"
#   APPLE_ID            Apple ID email
#   APPLE_TEAM_ID       Team identifier
#   APPLE_APP_PASSWORD  app-specific password
set -euo pipefail

: "${CODESIGN_IDENTITY:?set CODESIGN_IDENTITY}"
: "${APPLE_ID:?set APPLE_ID}"
: "${APPLE_TEAM_ID:?set APPLE_TEAM_ID}"
: "${APPLE_APP_PASSWORD:?set APPLE_APP_PASSWORD}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/OpenBill.app"

CODESIGN_IDENTITY="$CODESIGN_IDENTITY" "$ROOT/scripts/build-app.sh"

# Re-sign nested helpers with the hardened runtime, then the bundle.
while IFS= read -r -d '' file; do
    if file "$file" | grep -q "Mach-O"; then
        codesign --force --options runtime --timestamp \
            --sign "$CODESIGN_IDENTITY" "$file"
    fi
done < <(find "$APP/Contents/Resources/postgres" -type f -print0)

codesign --force --deep --options runtime --timestamp \
    --sign "$CODESIGN_IDENTITY" "$APP"

"$ROOT/scripts/build-dmg.sh"

xcrun notarytool submit "$ROOT/build/OpenBill.dmg" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_PASSWORD" \
    --wait
xcrun stapler staple "$ROOT/build/OpenBill.dmg"

echo "Notarized and stapled $ROOT/build/OpenBill.dmg"
