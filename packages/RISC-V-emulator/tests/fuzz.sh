#!/usr/bin/env bash
# Differential fuzzing: random programs from the instruction table, run by
# the emulator and by qemu-riscv64. Both print the program's registers and
# memory, and the outputs must be the same bytes.
#
#   tests/fuzz.sh EMULATOR GENERATOR [PROGRAMS] [FIRST SEED] [INSTRUCTIONS]
#
# A program that disagrees is kept in $FUZZ_WORK (a temporary directory by
# default) and named. Needs qemu-riscv64.
set -u
EMU=${1:?usage: fuzz.sh EMULATOR GENERATOR [N] [SEED] [COUNT]}
GEN=${2:?usage: fuzz.sh EMULATOR GENERATOR [N] [SEED] [COUNT]}
N=${3:-200} SEED=${4:-1} COUNT=${5:-400}
WORK=${FUZZ_WORK:-$(mktemp -d)}
mkdir -p "$WORK"
bad=0
for ((k = SEED; k < SEED + N; k++)); do
    p="$WORK/p$k"
    timeout 60 "$GEN" "$k" "$COUNT" "$p" || { echo "FAIL: no program for seed $k"; exit 1; }
    chmod +x "$p"
    timeout 60 qemu-riscv64 "$p" > "$p.want" 2>&1; wrc=$?
    timeout 60 "$EMU" "$p" > "$p.got" 2> "$p.err"; grc=$?
    if [ $wrc != 0 ]; then
        echo "FAIL: seed $k: qemu itself ended with $wrc"; bad=$((bad + 1))
    elif [ $grc != 0 ] || ! cmp -s "$p.want" "$p.got"; then
        echo "FAIL: seed $k: exit $grc, $(head -c 200 "$p.err"); program $p"; bad=$((bad + 1))
    else
        rm -f "$p" "$p.want" "$p.got" "$p.err"
    fi
done
echo "fuzz: $((N - bad)) of $N programs agree with qemu-riscv64 (seeds $SEED to $((SEED + N - 1)), $COUNT instructions)"
[ $bad = 0 ]
