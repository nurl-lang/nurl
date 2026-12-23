#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/stdlib_eager.sh — every non-generic function of the standard
#  library compiles (AGORA-1114).
#
#  A program compiles only the library functions it reaches, so the
#  corpus compiles only those the tests reach. A library function with no
#  raw memory in it is safe code, held to every rule a program's is
#  (docs/MEMORY.md §6.4): one the tests never reach could break a rule,
#  or touch raw memory the scan that decides it did not see, and only the
#  first program that calls it would be told. This compiles each library
#  file with --no-dce, every function of it and of what it imports, and
#  fails on any refusal, and on a module LLVM's verifier refuses (clang
#  does not run it on a module it is given).
#
#  A generic function is compiled here only at the type arguments the
#  library itself instantiates it with; tools/stdlib_generics.py makes the
#  instances nobody makes.
#
#  Usage: tools/stdlib_eager.sh [-j N]     (NURLC overrides build/nurlc)
#  Exit 0 iff every file compiles.
# ============================================================
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
JOBS="$(nproc 2>/dev/null || echo 4)"
[ "${1:-}" = "-j" ] && JOBS="$2"
[ -x "$NURLC" ] || { echo "stdlib_eager: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$ROOT" || exit 2
export NURLC NURL_STDLIB="$ROOT" WORK
find stdlib -name '*.nu' | sort | xargs -P "$JOBS" -I{} sh -c '
    out="$WORK/$(echo "{}" | tr / _).err"
    ll="${out%.err}.ll"
    if "$NURLC" --no-dce "{}" > "$ll" 2> "$out" && llvm-as "$ll" -o /dev/null 2>> "$out"; then rm -f "$out"; else echo "{}" >> "$WORK/failed.$$"; fi
    rm -f "$ll"
'
# (A refusal is a failed.* marker; anything else that stops the pipeline —
# xargs given a bad -j, a worker that could not start — fails it too.)
st=$?
[ $st -eq 0 ] || { echo "stdlib_eager: the compile pipeline failed (exit $st)" >&2; exit 2; }
if ls "$WORK"/failed.* > /dev/null 2>&1; then
    n=$(cat "$WORK"/failed.* | wc -l)
    echo "stdlib_eager: $n library file(s) do not compile with every function:"
    cat "$WORK"/*.err
    exit 1
fi
echo "stdlib_eager: every library file compiles with every function ($(find stdlib -name '*.nu' | wc -l) files)"
