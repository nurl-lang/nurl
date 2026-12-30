#!/usr/bin/env bash
# tests/holes_test.sh — this package's soundness probes (tests/holes/*.nu), run
# by the gpu package's runner, which says how they are written.
#   Run from the package dir:  ./tests/holes_test.sh
here="$(cd "$(dirname "$0")/.." && pwd)" || exit 1
exec bash "$here/../gpu/tests/holes_test.sh" "$here"
