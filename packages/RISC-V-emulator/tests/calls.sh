#!/usr/bin/env bash
# What the system calls of tests/calls.c answer, as a checksum per group and
# seed.
#
#   tests/calls.sh COMMAND...     COMMAND runs that program, in a directory
#                                 that holds `dir`; no relative paths
#   CALLS_SEEDS="1 2" CALLS_N=50 CALLS_SHOW=1 tests/calls.sh COMMAND...
#                                 other seeds, and the answers themselves
#
# tests/golden/calls.txt is what Linux 6.18 answered:
#   cc -O1 -static -o /tmp/calls tests/calls.c     on x86-64
#   TMPDIR=/dev/shm tests/calls.sh /tmp/calls > tests/golden/calls.txt
set -euo pipefail
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
mkdir -p dir/sub
printf 'hello, file\nsecond line\n' > dir/f.txt
head -c 10000 /dev/zero | tr '\0' z > dir/big
# futex words, signals, kill, clocks, memory, mapped files, files
for group in w s k c m b f; do
    for seed in ${CALLS_SEEDS:-1 2 3 4 5 6 7 8}; do
        n=${CALLS_N:-500}
        timeout 100 "$@" "$group" "$seed" "$n" < /dev/null > out || { echo "calls.sh: $group $seed ended with $?" >&2; exit 1; }
        [ -z "${CALLS_SHOW:-}" ] || cat out
        echo "$group $seed $n $(sha256sum < out | cut -d' ' -f1)"
    done
done
