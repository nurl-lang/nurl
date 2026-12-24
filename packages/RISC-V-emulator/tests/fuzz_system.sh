#!/usr/bin/env bash
# Random programs about privilege: page tables that change, traps, SUM and
# MXR, code that rewrites itself, on a bare machine.
#
#   tests/fuzz_system.sh BINARIES FIRST_SEED PROGRAMS [record FILE]
#
# Each program runs on generated code and on the interpreter in lockstep, all
# registers, control registers and memory compared; once more so with timer
# interrupts; and its output is compared with that of qemu-system-riscv64, or
# of the recorded ones (tests/golden/system.txt: seed and output) without it.
# `record` writes what QEMU says into FILE and tests nothing.
set -u
BIN=${1:?usage: fuzz_system.sh BINARIES SEED N [record FILE]} SEED=${2:?} N=${3:?}
ROUNDS=40
WORK=${FUZZ_WORK:-$(mktemp -d)}
mkdir -p "$WORK"
QEMU=$(command -v "${QEMU_SYSTEM_RISCV64:-qemu-system-riscv64}" || true)
qemu() { timeout 60 "$QEMU" -M virt -cpu rv64 -m 64 -nographic -bios none -kernel "$1" 2> /dev/null; }

if [ "${4:-}" = record ]; then
    [ -n "$QEMU" ] || { echo "fuzz_system.sh: recording needs qemu-system-riscv64"; exit 1; }
    for ((k = SEED; k < SEED + N; k++)); do
        "$BIN/fuzz_system" "$k" $ROUNDS "$WORK/p" && printf '%s %s\n' "$k" "$(qemu "$WORK/p")"
    done > "${5:?}"
    exit
fi

bad=0 compared=0 only=0
for ((k = SEED; k < SEED + N; k++)); do
    p="$WORK/s$k"
    "$BIN/fuzz_system" "$k" $ROUNDS "$p" || { echo "FAIL: no program for seed $k"; exit 1; }
    "$BIN/fuzz_system" "$k" $ROUNDS "$p.timers" timers || exit 1
    ok=1
    for run in "$p" "$p.timers"; do
        said=$(timeout 300 "$BIN/bare_lockstep" "$run" $((k % 97 + 1)) 4000000 2>&1); rc=$?
        if [ $rc = 2 ]; then only=$((only + 1)); break; fi
        [ $rc = 0 ] || { echo "FAIL: $run in lockstep, steps of $((k % 97 + 1)): exit $rc: $said"; ok=0; }
    done
    if [ -n "$QEMU" ]; then want=$(qemu "$p"); else want=$(sed -n "s/^$k //p" tests/golden/system.txt); fi
    if [ -n "$want" ]; then
        compared=$((compared + 1))
        got=$(timeout 60 "$BIN/riscv-emulator" -M virt -bios none -m 64 -nographic -kernel "$p" 2>&1)
        [ "$got" = "$want" ] || { echo "FAIL: $p printed $got, QEMU $want"; ok=0; }
    fi
    if [ $ok = 1 ]; then rm -f "$p" "$p.timers"; else bad=$((bad + 1)); fi
done
echo "fuzz_system: $N programs from seed $SEED, $compared compared with QEMU, $only not in lockstep for want of generated code, $bad differ"
[ $bad = 0 ]
