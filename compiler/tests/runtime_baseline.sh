#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/runtime_baseline.sh — the runtime of a release runs on any
#  x86-64 processor (tools/runtime_baseline.sh).
#
#  build.sh asks this of the runtime it makes with the bundled zig, which only
#  a release has at hand. Here the same is asked of one made with clang, so
#  that a change to the runtime meets the check before the release does. The
#  control is the same source built for a processor with AVX2: it has to be
#  refused, or the check sees nothing.
#
#  Exit 0 iff the baseline runtime passes and the control does not.
# ============================================================
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CLANG="${CLANG:-clang}"
[ "$(uname -m)" = x86_64 ] || { echo "runtime_baseline: skipped (not x86-64)"; exit 0; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "runtime_baseline: FAIL — $1"; exit 1; }

read -r -a flags < <(cat "$ROOT/stdlib/runtime.cflags" 2>/dev/null; echo)
for cpu in x86-64 x86-64-v3; do
    "$CLANG" -O2 -march=$cpu "${flags[@]}" -c "$ROOT/stdlib/runtime.c" -o "$WORK/$cpu.o" 2> "$WORK/err" \
        || { cat "$WORK/err"; fail "the runtime does not build for $cpu"; }
done
out="$("$ROOT/tools/runtime_baseline.sh" "$WORK/x86-64.o")"; rc=$?
[ $rc = 3 ] && { echo "runtime_baseline: skipped ($out)"; exit 0; }
[ $rc = 0 ] || { echo "$out"; fail "built for any x86-64 it needs a processor with AVX"; }
"$ROOT/tools/runtime_baseline.sh" "$WORK/x86-64-v3.o" > /dev/null
[ $? = 1 ] || fail "the control, built for a processor with AVX2, is not refused"
echo "runtime_baseline: ok"
