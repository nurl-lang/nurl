#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/arc_race.sh — the runtime's Arc count primitives under real
#  threads (AGORA-1065).
#
#  stdlib/std/arc.nu's release decides "I am the only owner and no Weak
#  exists" without a locked instruction, on a load of each of the two
#  words.
#  formal/B/ArcSteps.lean proves that decision for every interleaving of
#  the primitives' instructions. This gate runs the compiled primitives:
#  tools/arc_race.c, built together with stdlib/runtime_core.c, puts three
#  owners of one block on three threads and checks that no holder of a
#  Weak sees the block freed, that an upgrade never yields a dropped
#  value, and that every block is freed once and its value dropped once.
#  Twice: optimised, and under ThreadSanitizer (which also reports any
#  access to the two words that is not atomic).
#
#  Usage:  tools/arc_race.sh
#  Env:    CLANG            the C compiler (default: clang)
#          ARC_RACE_ROUNDS  rounds of the optimised run (default 1000000)
#          ARC_RACE_TSAN    rounds under TSan (default 100000; 0 skips it,
#                           for a machine with no ThreadSanitizer runtime)
# ============================================================
set -u
cd "$(dirname "$0")/.."
CLANG="${CLANG:-clang}"
ROUNDS="${ARC_RACE_ROUNDS:-1000000}"
TSAN_ROUNDS="${ARC_RACE_TSAN:-100000}"

command -v "$CLANG" >/dev/null 2>&1 || { echo "SKIP: $CLANG not available"; exit 0; }

WORK="$(mktemp -d -t arc-race.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if ! "$CLANG" -O2 -pthread -Istdlib tools/arc_race.c stdlib/runtime_core.c -lm -ldl -o "$WORK/arc_race" 2>"$WORK/build.err"; then
    echo "FAIL: could not build tools/arc_race.c with stdlib/runtime_core.c:"; tail -20 "$WORK/build.err"; exit 1
fi
"$WORK/arc_race" "$ROUNDS" || exit 1

if [ "$TSAN_ROUNDS" != 0 ]; then
    if "$CLANG" -O1 -g -fsanitize=thread -pthread -Istdlib tools/arc_race.c stdlib/runtime_core.c -lm -ldl -o "$WORK/arc_race_tsan" 2>"$WORK/tsan.err"; then
        "$WORK/arc_race_tsan" "$TSAN_ROUNDS" > "$WORK/tsan.out" 2>&1; trc=$?
        # ThreadSanitizer needs a memory layout the kernel's address
        # randomisation may not give it (vm.mmap_rnd_bits above 28 on
        # x86-64); it then dies before the harness starts. That is the
        # machine, not a finding: once more with randomisation off.
        if [ $trc -ne 0 ] && grep -q "ThreadSanitizer: .*incompatible memory layout\|ThreadSanitizer: unexpected memory mapping" "$WORK/tsan.out" \
           && command -v setarch >/dev/null 2>&1; then
            setarch "$(uname -m)" -R "$WORK/arc_race_tsan" "$TSAN_ROUNDS" > "$WORK/tsan.out" 2>&1; trc=$?
        fi
        if [ $trc -ne 0 ]; then
            echo "FAIL: under ThreadSanitizer:"; tail -40 "$WORK/tsan.out"
            if grep -q "incompatible memory layout\|unexpected memory mapping" "$WORK/tsan.out"; then
                echo "  (ThreadSanitizer could not start under this kernel's address randomisation:"
                echo "   sysctl -w vm.mmap_rnd_bits=28 lets it; ARC_RACE_TSAN=0 runs without it)"
            fi
            exit 1
        fi
        if grep -q "WARNING: ThreadSanitizer" "$WORK/tsan.out"; then
            echo "FAIL: ThreadSanitizer reported:"; head -60 "$WORK/tsan.out"; exit 1
        fi
        echo "arc_race (ThreadSanitizer): $(tail -1 "$WORK/tsan.out" | sed 's/^arc_race: //')"
    else
        echo "FAIL: could not build the ThreadSanitizer harness (ARC_RACE_TSAN=0 runs without it):"; tail -20 "$WORK/tsan.err"; exit 1
    fi
fi
