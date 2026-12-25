#!/usr/bin/env bash
# packages/nproxy/tests/build.sh DIR SOURCE OUT — builds SOURCE (a path in the
# package) in DIR, with the packages nproxy needs linked there: by the `nurl`
# that $NURL names, or by this checkout's compiler.
set -euo pipefail
PACKAGE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$PACKAGE/../.." && pwd)"
"$PACKAGE/tests/deps.sh" "$1"
cd "$1"
if [ -n "${NURL:-}" ]; then exec "$NURL" "$PACKAGE/$2" "$3"; fi
NURL_STDLIB="$ROOT" exec "$ROOT/nurl.sh" "$PACKAGE/$2" "$3"
