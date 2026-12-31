#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/dyn_taken_by_a_module.sh — a module that takes a trait
#  object, in a program that makes none, is good IR when every function is
#  kept: the object's type stands before the function that takes it.
#  dyn_taken_by_a_module.nu runs the program (its golden); this asks clang
#  about its IR with --no-dce.
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"

[ -x "$NURLC" ] || { echo "dyn_taken_by_a_module: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" --no-dce compiler/tests/dyn_taken_by_a_module.nu) > "$WORK/d.ll" 2> "$WORK/d.err" \
    || { echo "dyn_taken_by_a_module: does not compile:"; cat "$WORK/d.err"; exit 1; }
grep -q '^define .*%dyn\.Shaped ' "$WORK/d.ll" || { echo "dyn_taken_by_a_module: no function takes the object"; exit 1; }
[ "$(grep -c '^%dyn\.Shaped = type' "$WORK/d.ll")" -eq 1 ] || { echo "dyn_taken_by_a_module: the object's type is not written once"; exit 1; }
"${CLANG:-clang}" -x ir -c -o "$WORK/d.o" "$WORK/d.ll" 2> "$WORK/d.err" \
    || { echo "dyn_taken_by_a_module: clang refuses the IR:"; cat "$WORK/d.err"; exit 1; }
echo "dyn_taken_by_a_module: all checks passed"
