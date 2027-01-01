#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/raw_writers.sh — every function nurlc makes itself or
#  declares of the runtime, and hands a pointer to, is known: whether safe
#  code may call it, and whether it writes through the pointer
#  (tools/tests/test_raw_writers.py, AGORA-2236).
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "raw_writers: $NURLC not found — run ./build.sh" >&2; exit 2; }
# (what nurlc knows of its own functions is the same on every platform: where
# there is no python3, as in the FreeBSD VM, the other platforms ask it)
command -v python3 > /dev/null 2>&1 || { echo "raw_writers: skipped, no python3"; exit 0; }
python3 "$ROOT/tools/tests/test_raw_writers.py" 2>&1 || { echo "raw_writers: a function that is handed a pointer is not known for what it is"; exit 1; }
echo "raw_writers: all checks passed"
