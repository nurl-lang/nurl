#!/bin/sh
# tests/threads.sh — two guest threads, futex ping-pong,
# eventfd2 counter semantics, and the clone tid/TLS mechanics
# (CLONE_SETTLS → tpidr_el0, CLONE_PARENT_SETTID birth write,
# CLONE_CHILD_CLEARTID exit clear + futex wake).
#
# Assembles the static freestanding guest tests/guests/pingpong.s and runs
# it under BOTH:
#   - qemu-aarch64 in a clean env (the reference: real host threads, same
#     deterministic turn-word protocol), and
#   - our emulator (cooperative scheduling: a thread runs until it blocks
#     or exits, then the scheduler switches),
# requiring byte-identical stdout ("OK\n") and identical exit codes (10).
# The guest itself checks every mechanic; distinct exit codes 11..18 name
# the failing step (17 = the child recorded 21..23 in child_err).
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: a built ./arm64-emulator, clang+lld (aarch64), qemu-aarch64.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
GUEST=tests/guests/pingpong
fail=0

if [ ! -x "$EMU" ]; then
    echo "threads.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi

# assemble the guest
clang --target=aarch64-linux-gnu -nostdlib -static -fuse-ld=lld \
    "$GUEST.s" -o "$GUEST.elf" || {
    echo "FAIL pingpong: clang assembly failed" >&2
    exit 1
}

q_out=$(mktemp); o_out=$(mktemp); q_err=$(mktemp); o_err=$(mktemp)

# reference: qemu-user in a clean env (real host threads)
env -i PATH=/usr/bin:/bin qemu-aarch64 "$GUEST.elf" >"$q_out" 2>"$q_err"
q_rc=$?

# ours, also in a clean env
env -i PATH=/usr/bin:/bin HOME=/tmp "$EMU" "$GUEST.elf" >"$o_out" 2>"$o_err"
o_rc=$?

if [ "$q_rc" != 10 ]; then
    echo "FAIL pingpong: qemu reference exit $q_rc (want 10) — guest problem" >&2
    fail=1
elif [ "$o_rc" != "$q_rc" ]; then
    echo "FAIL pingpong: exit code ours=$o_rc qemu=$q_rc" >&2
    fail=1
elif ! cmp -s "$q_out" "$o_out"; then
    echo "FAIL pingpong: stdout differs from qemu" >&2
    diff "$q_out" "$o_out" | head -5 >&2
    fail=1
elif ! printf 'OK\n' | cmp -s - "$o_out"; then
    echo "FAIL pingpong: stdout is not exactly OK\\n" >&2
    fail=1
else
    echo "PASS pingpong (exit $o_rc, stdout byte-exact vs qemu: futex ping-pong, eventfd2, CLONE_SETTLS/PARENT_SETTID/CHILD_CLEARTID)"
fi
if [ -s "$o_err" ]; then
    echo "note: emulator stderr:" >&2
    head -3 "$o_err" >&2
    fail=1
fi
rm -f "$q_out" "$o_out" "$q_err" "$o_err"

if [ "$fail" = 0 ]; then
    echo "threads.sh: ALL PASS"
else
    echo "threads.sh: FAILURES" >&2
fi
exit "$fail"
