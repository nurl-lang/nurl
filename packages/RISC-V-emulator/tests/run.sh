#!/usr/bin/env bash
# The emulator's tests.
#
#   tests/run.sh            all of them but riscv-tests (riscv_tests.sh)
#   NURL_SAN=1 tests/run.sh under AddressSanitizer and UBSan, with fewer programs
#
# Needs the NURL toolchain (./build.sh) and a clang that can target RISC-V.
# With qemu-riscv64 on the path the fuzzer also runs new programs; without
# it the recorded ones (tests/golden/) stand in for QEMU.
set -uo pipefail
PKG=$(cd "$(dirname "$0")/.." && pwd)
cd "$PKG"
# In the language's repository its own toolchain builds the package, on the
# packages beside it; anywhere else, or with NURL set, an installed one does.
if [ -z "${NURL:-}" ]; then
    if [ -x ../../nurl.sh ]; then
        NURL=$(cd ../.. && pwd)/nurl.sh
        export NURL_STDLIB=${NURL_STDLIB:-$(cd ../.. && pwd)}
        ../../tools/link_deps.sh . || exit 1
    else
        NURL=nurl
    fi
fi
[ -e deps/x64 ] || nurlpkg install || exit 1
OUT=${RV_TEST_OUT:-$PKG/build${NURL_SAN:+-san}}
CLANG=${CLANG:-clang}
mkdir -p "$OUT" && OUT=$(cd "$OUT" && pwd) || exit 1
# a sanitized emulator's address space ends at 256 MB, and each costs as much
[ -z "${NURL_SAN:-}" ] || export FUZZ_LOW=1 RV_ENTRY_N="${RV_ENTRY_N:-24}"
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }

build() { # source output
    local log="$OUT/build.log"
    if ! NURL_SPLIT=0 "$NURL" "$1" "$2" > "$log" 2>&1; then
        cat "$log"; echo "FAIL $1 does not build"; exit 1
    fi
}
build tools/gen.nu "$OUT/gen"
build src/main.nu "$OUT/riscv-emulator"
build tests/machine_test.nu "$OUT/machine_test"
build tests/jit_test.nu "$OUT/jit_test"
build tests/entry_test.nu "$OUT/entry_test"
build tests/facts_test.nu "$OUT/facts_test"
build tests/walk_test.nu "$OUT/walk_test"
build tests/emit_test.nu "$OUT/emit_test"
build tests/lockstep.nu "$OUT/lockstep"
build tests/fuzz_gen.nu "$OUT/fuzz_gen"
build tests/device_test.nu "$OUT/device_test"
build tests/bare_lockstep.nu "$OUT/bare_lockstep"
build tests/bare.nu "$OUT/bare"
build tests/fuzz_system.nu "$OUT/fuzz_system"
EMU="$OUT/riscv-emulator"

"$OUT/gen" . --check && pass "src/gen is what isa/ says" || fail "src/gen is not what isa/ says"
"$OUT/machine_test" && pass "machine_test" || fail "machine_test"
RV_JIT=1 "$OUT/machine_test" && pass "machine_test on generated code" || fail "machine_test on generated code"
"$OUT/jit_test" && pass "jit_test" || fail "jit_test"
"$OUT/entry_test" && pass "entry_test" || fail "entry_test"
"$OUT/device_test" && pass "device_test" || fail "device_test"
"$OUT/facts_test" && pass "facts_test" || fail "facts_test"
"$OUT/walk_test" && pass "walk_test" || fail "walk_test"

# Guest programs, compared with their recorded output and exit status.
RVI="--target=riscv64-unknown-elf -march=rv64i -mabi=lp64 -mno-relax -O2 -ffreestanding -fno-builtin -nostdlib -static -fuse-ld=lld -Wno-unused-command-line-argument"
for want in tests/guest/*.out; do
    name=$(basename "$want" .out)
    # shellcheck disable=SC2086
    if ! "$CLANG" $RVI tests/guest/start.S "tests/guest/$name.c" -o "$OUT/$name.elf" > "$OUT/build.log" 2>&1; then
        cat "$OUT/build.log"; fail "guest $name does not build"; continue
    fi
    got=$("$EMU" "$OUT/$name.elf" one two; echo "exit $?")
    [ "$got" = "$(cat "$want")" ] && pass "guest $name" || { fail "guest $name"; diff <(echo "$got") "$want" | head; }
done

# The benchmark programs, against a real C library, compared with
# what QEMU was recorded printing. zig brings the compiler and the library.
ZIG=${NURL_ZIG:-$(command -v zig || echo /opt/zig/zig)}
if [ -x "$ZIG" ]; then
    names=$(cut -f1 tests/golden/bench.txt)
    [ -n "$names" ] || { echo "FAIL tests/golden/bench.txt names no programs"; exit 1; }
    # the sanitizers make a run a hundred times longer
    [ -z "${NURL_SAN:-}" ] || names="json_parse collatz bloom_filter"
    mkdir -p "$OUT/bench"
    [ -f tests/bench/data.json ] || python3 tests/bench/gen_data.py > "$OUT/build.log" 2>&1
    bad=0 n=0
    for name in $names; do
        n=$((n + 1))
        if ! "$ZIG" cc -target riscv64-linux-musl -mcpu=baseline_rv64 -O2 -static "tests/bench/$name.c" -lm -o "$OUT/bench/$name" > "$OUT/build.log" 2>&1; then
            cat "$OUT/build.log"; bad=$((bad + 1)); continue
        fi
        got=$(cd tests && "$EMU" --dir bench "$OUT/bench/$name" 2>&1; echo "exit $?")
        want=$(grep "^$name	" tests/golden/bench.txt | cut -f2)
        [ "$got" = "$want
exit 0" ] || { bad=$((bad + 1)); echo "$name printed: $got"; echo "expected: $want"; }
    done
    [ $bad = 0 ] && pass "$n benchmark programs" || fail "$bad of $n benchmark programs"
else
    echo "SKIP the benchmark programs: no zig (NURL_ZIG)"
fi

# System calls with odd arguments: what Linux was recorded answering.
if [ -x "$ZIG" ]; then
    if "$ZIG" cc -target riscv64-linux-musl -mcpu=baseline_rv64 -O1 -static tests/calls.c -o "$OUT/calls" > "$OUT/build.log" 2>&1; then
        # The sanitizers leave the guest a small address space, in which some
        # lengths of the clocks' and files' calls are out of reach.
        groups=wskcmbf
        [ -z "${NURL_SAN:-}" ] || groups=wskmb
        tests/calls.sh "$EMU" --dir dir "$OUT/calls" > "$OUT/calls.txt" &&
            diff <(grep "^[$groups]" tests/golden/calls.txt) <(grep "^[$groups]" "$OUT/calls.txt") \
            && pass "28000 system calls" || fail "system calls: tests/calls.sh shows the answers with CALLS_SHOW=1"
    else
        cat "$OUT/build.log"; fail "tests/calls.c does not build"
    fi
else
    echo "SKIP the system calls: no zig (NURL_ZIG)"
fi

# A guest that writes to a pipe nobody reads any more: the emulator outlives
# it, and the guest is told EPIPE, which is 32.
# shellcheck disable=SC2086
if "$CLANG" $RVI tests/guest/start.S tests/guest/pipe.c -o "$OUT/pipe.elf" > "$OUT/build.log" 2>&1; then
    { "$EMU" "$OUT/pipe.elf"; echo $? > "$OUT/pipe.rc"; } | head -c 2 > /dev/null
    [ "$(cat "$OUT/pipe.rc")" = 32 ] && pass "a closed pipe" || fail "a closed pipe: the guest ended with $(cat "$OUT/pipe.rc")"
else
    cat "$OUT/build.log"; fail "guest pipe does not build"
fi

# Random programs whose output QEMU's user mode was recorded printing.
bad=0 n=0
while read -r seed count want; do
    # every other one was recorded at a high address
    [ -n "${FUZZ_LOW:-}" ] && [ $((seed & 1)) = 1 ] && continue
    n=$((n + 1))
    "$OUT/fuzz_gen" "$seed" "$count" "$OUT/p" || { bad=$((bad + 1)); continue; }
    "$EMU" "$OUT/p" > "$OUT/p.out" 2> "$OUT/p.err"; rc=$?
    got=$(sha256sum < "$OUT/p.out" | cut -d' ' -f1)
    [ $rc = 0 ] && [ "$got" = "$want" ] || { bad=$((bad + 1)); echo "seed $seed: exit $rc, output $got, want $want: $(head -c 200 "$OUT/p.err")"; }
done < tests/golden/fuzz.txt
[ $bad = 0 ] && [ $n -gt 0 ] && pass "$n recorded random programs" || fail "$bad of $n recorded random programs"

# Generated code against the interpreter, on programs of three shapes: the
# same ones every time, and as many new ones.
fresh=${RV_FUZZ_SEED:-$((RANDOM * 32768 + RANDOM))}
tests/lockstep.sh "$OUT" 1 "${RV_LOCKSTEP_N:-100}" && pass "recorded programs in lockstep" || fail "recorded programs in lockstep"
tests/lockstep.sh "$OUT" "$fresh" "${RV_LOCKSTEP_N:-100}" && pass "fresh programs in lockstep" || fail "fresh programs in lockstep"

if command -v qemu-riscv64 > /dev/null; then
    FUZZ_WORK="$OUT/fuzz" tests/fuzz.sh "$EMU" "$OUT/fuzz_gen" "${RV_FUZZ_N:-200}" "$fresh" 500 && pass "fresh random programs" || fail "fresh random programs"
fi

# Programs about privilege on a bare machine: the same ones every time, whose
# output QEMU's machine was recorded printing, and new ones.
export FUZZ_WORK="$OUT/system"
tests/fuzz_system.sh "$OUT" 1 "${RV_SYSTEM_N:-50}" && pass "recorded privileged programs" || fail "recorded privileged programs"
tests/fuzz_system.sh "$OUT" "$fresh" "${RV_SYSTEM_N:-50}" && pass "fresh privileged programs" || fail "fresh privileged programs"
[ $fails = 0 ] && echo "riscv-emulator: all tests pass" || echo "riscv-emulator: $fails failed"
[ $fails = 0 ]
