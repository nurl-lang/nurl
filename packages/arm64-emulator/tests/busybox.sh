#!/bin/sh
# tests/busybox.sh — run the real static Debian
# busybox-static 1.37.0 (aarch64, glibc, branch-protected) under the
# emulator and compare byte-exact against the qemu-aarch64 reference.
#
# Fairness note: qemu user-mode does NOT redirect absolute guest paths
# (it would read the host's /etc), so the reference runs qemu with its
# cwd inside the same root and the path made relative — the same
# directory our --root maps the guest's absolute path to.
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: a built ./arm64-emulator (nurlpkg build) and qemu-aarch64.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
ROOT=tests/alpine
BB=$ROOT/debstatic/usr/bin/busybox
QEMU=qemu-aarch64
fail=0

if [ ! -x "$EMU" ]; then
    echo "busybox.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi
if [ ! -f "$BB" ]; then
    echo "busybox.sh: $BB missing" >&2
    exit 1
fi

# check NAME GUEST_ARG... -- QEMU_ARG...
# ours: emulator --root ROOT BB GUEST_ARG...
# ref:  qemu BB QEMU_ARG... with cwd inside ROOT
check() {
    name=$1; shift
    guest_args=""
    while [ "$1" != "--" ]; do guest_args="$guest_args $1"; shift; done
    shift
    o_out=$(mktemp); o_err=$(mktemp); q_out=$(mktemp); q_err=$(mktemp)
    timeout 300 "$EMU" --root "$ROOT" "$BB" $guest_args >"$o_out" 2>"$o_err"
    o_code=$?
    ( cd "$ROOT" && timeout 300 "$QEMU" debstatic/usr/bin/busybox "$@" ) >"$q_out" 2>"$q_err"
    q_code=$?
    if [ "$o_code" != "$q_code" ]; then
        echo "FAIL $name: exit $o_code, qemu $q_code" >&2
        sed 's/^/  ours stderr: /' "$o_err" >&2
        fail=1
    elif ! cmp -s "$o_out" "$q_out"; then
        echo "FAIL $name: stdout differs from qemu:" >&2
        diff "$q_out" "$o_out" >&2
        fail=1
    elif [ -s "$o_err" ]; then
        echo "FAIL $name: unexpected stderr:" >&2
        sed 's/^/  /' "$o_err" >&2
        fail=1
    else
        echo "PASS $name (exit $o_code, stdout byte-identical to qemu)"
    fi
    rm -f "$o_out" "$o_err" "$q_out" "$q_err"
}

check "echo hello" echo hello -- echo hello
check "uname -m" uname -m -- uname -m
check "cat /etc/alpine-release" cat /etc/alpine-release -- cat etc/alpine-release
check "ls /" ls / -- ls
check "echo -n hi (guest dash args)" echo -n hi -- echo -n hi
check "cat /etc/passwd" cat /etc/passwd -- cat etc/passwd
check "ls /etc" ls /etc -- ls etc
check "cat /etc/hostname" cat /etc/hostname -- cat etc/hostname

if [ "$fail" = 0 ]; then
    echo "busybox: all acceptance checks pass"
else
    echo "busybox: FAILURES" >&2
fi
exit $fail
