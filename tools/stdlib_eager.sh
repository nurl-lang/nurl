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
#  fails on any refusal.
#
#  A generic function is not covered: nurlc keeps its body as a template
#  and compiles and checks it only once it is instantiated, here only at
#  the type arguments the library itself instantiates it with. Each
#  instantiation a program makes is checked when that program compiles,
#  so nothing unchecked is run; this check just does not report those
#  bodies ahead of the first program that uses them.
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
    if ! "$NURLC" --no-dce "{}" > /dev/null 2> "$out"; then echo "{}" >> "$WORK/failed.$$"; else rm -f "$out"; fi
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
