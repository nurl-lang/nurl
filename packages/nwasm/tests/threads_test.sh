#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/threads_test.sh — wasi-threads end to end.
#
#  The same NURL program is built native and as a wasm32-wasi module
#  with --threads, and both runs must print the same thing. On the wasm
#  side that means: a shared memory, `wasi.thread-spawn`, one instance
#  per thread over one linear memory, the 0xfe atomics behind the
#  guest's mutex, and a heap that survives four threads growing it.
#
#  Then what ends such a program: a trap or a proc_exit on one thread, or
#  main's return, while others compute and sleep.
#
#  Run from the package dir:  ./tests/threads_test.sh
#  NWASM and WASMBUILDER name binaries to use; without them both are built.
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then
    NURL="$REPO_ROOT/nurl.sh"
    export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}"
    if [ -x "$REPO_ROOT/build/nurlc" ]; then export NURLC="${NURLC:-$REPO_ROOT/build/nurlc}"; fi
else NURL="nurl"; fi

WORK="$(mktemp -d -t nwasm-threads-test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0

echo "[1/3] build nwasm + the probe (native)"
NW="${NWASM:-$WORK/nwasm}"
[ -n "${NWASM:-}" ] || $NURL src/main.nu "$NW" >/dev/null 2>"$WORK/nwasm.err" || { echo "FAIL: could not build nwasm:"; tail -5 "$WORK/nwasm.err"; exit 1; }
for p in threadprobe thread_ends; do
    $NURL tests/progs/$p.nu "$WORK/$p.native" >/dev/null 2>"$WORK/n.err" || { echo "FAIL: native $p:"; tail -5 "$WORK/n.err"; exit 1; }
done

echo "[2/3] build the probe for wasi-threads"
WB="${WASMBUILDER:-}"
if [ -z "$WB" ] && [ -d "$REPO_ROOT/packages/wasmbuilder" ]; then
    $NURL "$REPO_ROOT/packages/wasmbuilder/src/main.nu" "$WORK/wasmbuilder" >/dev/null 2>"$WORK/wb.err" && WB="$WORK/wasmbuilder"
fi
[ -n "$WB" ] || { echo "  SKIP (no wasmbuilder available)"; exit 0; }
for p in threadprobe thread_ends; do
    if ! "$WB" --quiet --threads tests/progs/$p.nu -o "$WORK/$p.wasm" 2>"$WORK/w.err"; then
        echo "FAIL: wasm build of $p:"; tail -5 "$WORK/w.err"; exit 1
    fi
done

echo "[3/3] native vs wasm output"
"$WORK/threadprobe.native" > "$WORK/n.out" 2>&1; nrc=$?
timeout 600 "$NW" run "$WORK/threadprobe.wasm" > "$WORK/w.out" 2>&1; wrc=$?
# Both must actually have run four threads — two identical failures would
# otherwise "match" and pass a runtime that spawns nothing at all.
if ! grep -q "^threads: 4$" "$WORK/n.out" || ! grep -q "^total: 640000$" "$WORK/n.out"; then
    echo "  FAIL native probe did not run:"; cat "$WORK/n.out"; FAIL=$((FAIL+1))
elif [ "$nrc" = "$wrc" ] && cmp -s "$WORK/n.out" "$WORK/w.out"; then
    echo "  PASS 4 threads, shared heap (rc=$nrc, output identical)"; PASS=$((PASS+1))
else
    echo "  FAIL (native rc=$nrc, wasm rc=$wrc)"; diff "$WORK/n.out" "$WORK/w.out" | head -10; FAIL=$((FAIL+1))
fi

# A panic of the native program is an abort (134); the module's is a trap,
# which nwasm ends with 1.
for want in trap:134:1 exit:7:7 main:3:3; do
    IFS=: read -r how n_want w_want <<< "$want"
    timeout 60 "$WORK/thread_ends.native" "$how" > "$WORK/n.out" 2>/dev/null; nrc=$?
    timeout 60 "$NW" run "$WORK/thread_ends.wasm" "$how" > "$WORK/w.out" 2>"$WORK/w.err"; wrc=$?
    if [ "$nrc" = "$n_want" ] && [ "$wrc" = "$w_want" ] && [ -s "$WORK/n.out" ] && cmp -s "$WORK/n.out" "$WORK/w.out"; then
        echo "  PASS ended by $how (native rc=$nrc, wasm rc=$wrc)"; PASS=$((PASS+1))
    else
        echo "  FAIL ended by $how (native rc=$nrc, want $n_want; wasm rc=$wrc, want $w_want)"
        diff "$WORK/n.out" "$WORK/w.out" | head -10; tail -5 "$WORK/w.err"; FAIL=$((FAIL+1))
    fi
done

echo "== nwasm threads tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
