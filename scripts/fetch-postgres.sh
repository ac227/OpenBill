#!/usr/bin/env bash
# Downloads the embedded PostgreSQL build used by OpenBill.app.
#
# The `darwin-arm64v8` artifact from zonky is a universal binary (arm64 +
# x86_64) and contains everything needed to run a server: initdb, pg_ctl and
# postgres. It intentionally excludes client tools such as psql and pg_dump,
# which is why the app talks to PostgreSQL through PostgresNIO only.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PG_VERSION="${PG_VERSION:-16.14.0}"
ARTIFACT="embedded-postgres-binaries-darwin-arm64v8"
DEST="$ROOT/vendor/postgres"

if [[ -x "$DEST/bin/postgres" && "${1:-}" != "--force" ]]; then
    echo "PostgreSQL already present at $DEST"
    "$DEST/bin/postgres" --version
    exit 0
fi

URL="https://repo1.maven.org/maven2/io/zonky/test/postgres/$ARTIFACT/$PG_VERSION/$ARTIFACT-$PG_VERSION.jar"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading PostgreSQL ${PG_VERSION}..."
curl -fL --retry 3 --max-time 600 -o "$TMP/postgres.jar" "$URL"

mkdir -p "$TMP/extract"
(
    cd "$TMP/extract"
    unzip -q "$TMP/postgres.jar" "postgres-*.txz"
    tar -xJf ./*.txz
)

rm -rf "$DEST"
mkdir -p "$DEST"
cp -R "$TMP/extract/." "$DEST/"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "Installed into $DEST"
"$DEST/bin/postgres" --version
