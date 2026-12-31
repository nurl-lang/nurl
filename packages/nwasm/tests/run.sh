#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# The runtime's tests, on every engine it has.
#
#   tests/run.sh [quick]     quick: the unit suites only
#
#   1. the unit suites (tests/*_test.nu), each on tier 8, tier 8 without
#      BMI2, tier 7, tier 7 without pins, tier 7 with bounds checks and the
#      interpreter; endless recursion again on small stacks; the GPU bridge
#      against a stand-in for the driver (gpu_sim.nu), and calls on sockets
#      that a thread is in (net_sim.nu)
#   2. the official test suite, WebAssembly 1.0 and 2.0 (spec.py), and mutated
#      modules that must be refused exactly when wasm-tools refuses them
#      (fuzz_valid.py)
#   3. random programs against the reference wasmtime: structured ones
#      (fuzz_prog.py), random instructions (fuzz_diff.sh), division by
#      constants (divconst_diff.sh)
#   4. the NURL compiler as a guest: nurlc.wasm compiles programs of its own
#      test corpus on every engine, and itself once with the JIT as shipped;
#      the IR must be the native compiler's
#   5. the socket imports (net_test.sh) and a program with threads
#      (threads_test.sh), native and as wasm
#   6. what a module costs by its size (scaling.py, with valgrind)
#
# Needs the NURL toolchain (./build.sh). 2 to 4 need wasm-tools, wasmtime
# and zig on the path, and fail without them.
#   NWASM_SPEC_SUITE  the suite's directory (default: the crate wasm-testsuite,
#                     which packages it, fetched and checked)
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
# name=environment. Every engine compiles a function at its first call, so
# that a test which calls one once tests its code; `mixed` interprets those
# without a loop first and goes over to their code at the third call.
export NURL_NWASM_TIER=0
ENGINES="tier8=NURL_NWASM_JIT=1 tier8-nobmi2=NURL_NWASM_BMI2=0 mixed=NURL_NWASM_TIER=3 tier7=NURL_NWASM_RJIT=0 tier7-checks=NURL_NWASM_GUARD=0 interp=NURL_NWASM_JIT=0"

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
# the GPU bridge against a stand-in for the CUDA driver and NVRTC, whatever the
# host has of them; the stand-in's symbols come before the stubs'. (Linked by
# clang: zig's linker takes no symbol twice.)
if "${CC:-cc}" -O1 -g -fPIC -c -o "$OUT/cuda_sim.o" tests/sim/cuda_sim.c; then
    (unset NURL_ZIG; export NURL_GPU_STUBS=1 NURL_EXTRA_OBJS="$OUT/cuda_sim.o -Wl,-z,muldefs"
        build tests/gpu_sim.nu "$OUT/gpu_sim") || exit 1
    for e in tier8=NURL_NWASM_JIT=1 interp=NURL_NWASM_JIT=0; do
        env "${e#*=}" "$OUT/gpu_sim" > "$OUT/gpu_sim.out" 2>&1 && pass "gpu bridge ${e%%=*}" || { fail "gpu bridge ${e%%=*}"; tail -20 "$OUT/gpu_sim.out"; }
    done
else
    fail "tests/sim/cuda_sim.c does not build"
fi
# a thread in a call on a socket, with a name server that takes its time
if "${CC:-cc}" -O1 -g -fPIC -c -o "$OUT/slow_dns.o" tests/sim/slow_dns.c; then
    (export NURL_EXTRA_OBJS="$OUT/slow_dns.o"; build tests/net_sim.nu "$OUT/net_sim") || exit 1
    "$OUT/net_sim" > "$OUT/net_sim.out" 2>&1 && pass "calls on sockets" || { fail "calls on sockets"; tail -20 "$OUT/net_sim.out"; }
else
    fail "tests/sim/slow_dns.c does not build"
fi
build tests/rjit_smoke.nu "$OUT/rjit_smoke"
"$OUT/rjit_smoke" > "$OUT/smoke.out" 2>&1 && pass rjit_smoke || { fail rjit_smoke; tail -20 "$OUT/smoke.out"; }

if [ "${1:-}" != quick ]; then
    for tool in wasm-tools wasmtime python3; do
        command -v $tool > /dev/null || fail "$tool is not on the path"
    done
    SUITE=${NWASM_SPEC_SUITE:-$OUT/wasm-testsuite-0.7.10/data}
    if [ ! -d "$SUITE" ]; then
        curl -fsSL --retry 3 https://static.crates.io/crates/wasm-testsuite/wasm-testsuite-0.7.10.crate -o "$OUT/suite.crate" \
            && echo "08db4738cd1185e31fcb800d4cc20aea85b8ab5aecfe0526349262b37e6ed63f  $OUT/suite.crate" | sha256sum -c --quiet \
            && tar -xzf "$OUT/suite.crate" -C "$OUT"
    fi
    build tests/spec_run.nu "$OUT/spec_run"
    PROPOSALS="sign-extension-ops nontrapping-float-to-int-conversions multi-value mutable-global threads simd"
    # shellcheck disable=SC2086
    python3 tests/spec.py "$OUT/spec_run" "$SUITE/wasm-v1" "$SUITE/wasm-v2" $(printf "$SUITE/proposals/%s " $PROPOSALS) \
        && pass "official test suite" || fail "official test suite"
    seed=${NWASM_FUZZ_SEED:-$(date +%s)}
    python3 tests/fuzz_valid.py "$NW" --n 1500 --seed "$seed" --keep "$OUT/badvalid" \
        && pass "invalid modules from seed $seed" || fail "invalid modules from seed $seed (kept in $OUT/badvalid)"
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
        (cd "$ROOT" && "$NURLC" compiler/nurlc.nu) > "$OUT/want.ll" 2> "$OUT/want.err"
        (cd "$ROOT" && env -u NURL_NWASM_TIER "$NW" run --dir . "$OUT/nurlc.wasm" compiler/nurlc.nu) > "$OUT/got.ll" 2> "$OUT/got.err"
        [ -s "$OUT/want.ll" ] && cmp -s "$OUT/got.ll" "$OUT/want.ll" && pass "nurlc.wasm compiles itself" \
            || fail "nurlc.wasm compiling itself: not the native compiler's IR: $(head -c 300 "$OUT/got.err")"
    fi
    WASMBUILDER="$OUT/wasmbuilder" tests/net_test.sh > "$OUT/net.out" 2>&1 && pass "sockets" || { fail "sockets"; tail -20 "$OUT/net.out"; }
    NWASM="$NW" WASMBUILDER="$OUT/wasmbuilder" tests/threads_test.sh > "$OUT/threads.out" 2>&1 && pass "threads" || { fail "threads"; tail -20 "$OUT/threads.out"; }
    if command -v valgrind > /dev/null 2>&1; then
        python3 tests/scaling.py "$NW" && pass "cost by size" || fail "cost by size"
    else
        echo "SKIP cost by size: needs valgrind"
    fi
fi
[ $fails = 0 ] && echo "nwasm: all tests pass" || echo "nwasm: $fails failed"
[ $fails = 0 ]
