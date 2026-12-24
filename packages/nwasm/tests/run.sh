#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# The runtime's tests, on every engine it has.
#
#   tests/run.sh [quick]     quick: the unit suites only
#
#   1. the unit suites (tests/*_test.nu), each on tier 8, tier 8 without
#      BMI2, tier 7, tier 7 without pins, tier 7 with bounds checks and the
#      interpreter; endless recursion again on small stacks
#   2. random programs against the reference wasmtime: structured ones
#      (fuzz_prog.py), random instructions (fuzz_diff.sh), division by
#      constants (divconst_diff.sh)
#   3. the NURL compiler as a guest: nurlc.wasm compiles programs of its own
#      test corpus on every engine; the IR must be the native compiler's
#   4. the socket imports (net_test.sh)
#
# Needs the NURL toolchain (./build.sh). 2 and 3 need wasm-tools, wasmtime
# and zig on the path, and fail without them.
#   NWASM_FUZZ_N      structured programs (default 4000)
#   NWASM_FUZZ_SEED   the first one's seed (default: from the clock)
#   NWASM_TEST_OUT    where the binaries go (default build/nwasm-tests)
set -uo pipefail
PKG=$(cd "$(dirname "$0")/.." && pwd)
ROOT=$(cd "$PKG/../.." && pwd)
cd "$PKG"
export NURL_STDLIB=${NURL_STDLIB:-$ROOT} NURLC=${NURLC:-$ROOT/build/nurlc}
OUT=${NWASM_TEST_OUT:-$ROOT/build/nwasm-tests}
mkdir -p "$OUT"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }
build() { # source output
    if ! "$ROOT/nurl.sh" "$1" "$2" > "$OUT/build.log" 2>&1; then
        cat "$OUT/build.log"; echo "FAIL $1 does not build"; exit 1
    fi
}
# name=environment
ENGINES="tier8=NURL_NWASM_JIT=1 tier8-nobmi2=NURL_NWASM_BMI2=0 tier7=NURL_NWASM_RJIT=0 tier7-checks=NURL_NWASM_GUARD=0 interp=NURL_NWASM_JIT=0"

build src/main.nu "$OUT/nwasm"
NW="$OUT/nwasm"

for t in tests/*_test.nu; do
    name=$(basename "$t" _test.nu)
    build "$t" "$OUT/t_$name"
    for e in $ENGINES tier7-nopins=NURL_NWASM_PIN=0; do
        env="${e#*=}"
        [ "${e%%=*}" = tier7-nopins ] && env="$env NURL_NWASM_RJIT=0"
        # shellcheck disable=SC2086
        env $env "$OUT/t_$name" > "$OUT/$name.out" 2>&1; rc=$?
        if [ $rc = 0 ]; then
            # the engines must also agree on every line they print
            [ "$e" != "${ENGINES%% *}" ] || cp "$OUT/$name.out" "$OUT/$name.want"
            cmp -s "$OUT/$name.out" "$OUT/$name.want" && pass "$name ${e%%=*}" || { fail "$name ${e%%=*}: other output than tier8"; diff "$OUT/$name.out" "$OUT/$name.want" | head; }
        else
            fail "$name ${e%%=*} (exit $rc)"; tail -20 "$OUT/$name.out"
        fi
    done
done
# the same recursion with less stack than the main thread usually has
for e in $ENGINES; do
    for kb in 8192 512 200; do
        (ulimit -s $kb && env "${e#*=}" "$OUT/t_stack") > "$OUT/stack.out" 2>&1 && pass "stack ${e%%=*} ${kb}K" \
            || { fail "stack ${e%%=*} ${kb}K"; tail -20 "$OUT/stack.out"; }
    done
done
build tests/rjit_smoke.nu "$OUT/rjit_smoke"
"$OUT/rjit_smoke" > "$OUT/smoke.out" 2>&1 && pass rjit_smoke || { fail rjit_smoke; tail -20 "$OUT/smoke.out"; }

if [ "${1:-}" != quick ]; then
    for tool in wasm-tools wasmtime python3; do
        command -v $tool > /dev/null || fail "$tool is not on the path"
    done
    seed=${NWASM_FUZZ_SEED:-$(date +%s)}
    python3 tests/fuzz_prog.py "$NW" --n "${NWASM_FUZZ_N:-4000}" --seed "$seed" --keep "$OUT/bad" \
        && pass "structured programs from seed $seed" || fail "structured programs from seed $seed (kept in $OUT/bad)"
    FUZZ_WORK="$OUT/smith" tests/fuzz_diff.sh "$NW" 200 $((seed % 1000000)) | tail -5 | tee "$OUT/fuzz.out"
    grep -q FUZZ-CLEAN "$OUT/fuzz.out" && pass "random instructions" || fail "random instructions"
    tests/divconst_diff.sh "$NW" && pass "division by constants" || fail "division by constants"

    build "$ROOT/packages/wasmbuilder/src/main.nu" "$OUT/wasmbuilder"
    if ! (cd "$ROOT" && "$OUT/wasmbuilder" -q compiler/nurlc.nu -o "$OUT/nurlc.wasm") > "$OUT/build.log" 2>&1; then
        cat "$OUT/build.log"; fail "nurlc.wasm does not build"
    else
        for src in compiler/tests/{hello,vec_basic,async_mn,json_basic,hashmap}.nu packages/nwasm/src/module.nu; do
            p=$(basename "$src" .nu)
            (cd "$ROOT" && "$NURLC" "$src") > "$OUT/want.ll" 2> "$OUT/want.err" && [ -s "$OUT/want.ll" ] || { fail "$src: $(head -c 300 "$OUT/want.err")"; continue; }
            for e in $ENGINES; do
                (cd "$ROOT" && env "${e#*=}" "$NW" run --dir . "$OUT/nurlc.wasm" "$src") > "$OUT/got.ll" 2> "$OUT/got.err" \
                    && cmp -s "$OUT/got.ll" "$OUT/want.ll" && pass "nurlc.wasm $p ${e%%=*}" \
                    || fail "nurlc.wasm $p ${e%%=*}: not the native compiler's IR: $(head -c 300 "$OUT/got.err")"
            done
        done
    fi
    WASMBUILDER="$OUT/wasmbuilder" tests/net_test.sh > "$OUT/net.out" 2>&1 && pass "sockets" || { fail "sockets"; tail -20 "$OUT/net.out"; }
fi
[ $fails = 0 ] && echo "nwasm: all tests pass" || echo "nwasm: $fails failed"
[ $fails = 0 ]
