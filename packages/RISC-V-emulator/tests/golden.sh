#!/usr/bin/env bash
# Record what qemu-riscv64 prints for the golden fuzz programs:
#
#   tests/golden.sh GENERATOR > tests/golden/fuzz.txt
#
# One line per program: seed, instructions, SHA-256 of the output. Record
# again when the instruction table changes, since the programs then do too.
set -eu
GEN=${1:?usage: golden.sh GENERATOR}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
for ((k = 1; k <= 200; k++)); do
    n=$((100 + k % 20 * 50))
    "$GEN" "$k" "$n" "$WORK/p"
    chmod +x "$WORK/p"
    timeout 60 qemu-riscv64 "$WORK/p" > "$WORK/out" || { echo "golden.sh: qemu-riscv64 failed on seed $k" >&2; exit 1; }
    echo "$k $n $(sha256sum < "$WORK/out" | cut -d' ' -f1)"
done
