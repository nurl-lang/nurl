#!/bin/sh
# tests/dynamic.sh — run the dynamically-linked aarch64
# NURL toolchain binaries (nurlc, nurlpkg — glibc, PT_INTERP
# /lib/ld-linux-aarch64.so.1) under the emulator with the aarch64
# rootfs at tests/rootfs-arm64, and compare byte-exact against the
# qemu-aarch64 -L reference (qemu's -L prefixes absolute guest paths
# with the rootfs, the same mapping our --root performs).
#
# The relocations are done by ld.so itself as guest code; the emulator
# only provides the PT_INTERP mapping, the auxv (AT_BASE et al.),
# file-backed mmap and the syscall set. The libc-from-rootfs proof
# hides the rootfs libc.so.6 (restored via trap) and requires the run
# to fail with ld.so's own error message and exit code 127 — proving
# libc came from the rootfs and not from anywhere else.
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: a built ./arm64-emulator (nurlpkg build), qemu-aarch64,
# and the rootfs at tests/rootfs-arm64 (see tests/README.md).
#
# Reference hygiene: BOTH sides run under the same controlled minimal
# environment (env -i). The emulator forwards its own environment to
# the guest exactly like qemu-user does, so identical process env
# means identical guest env — and no host paths (LD_LIBRARY_PATH and
# friends) can pollute the guest's library search. See the
# "Compared with QEMU" in docs/DESIGN.md.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
ROOT=tests/rootfs-arm64
ROOT_ABS=$PWD/$ROOT
QEMU=qemu-aarch64
fail=0

# run_ours / run_qemu — same guest-visible environment on both sides
run_ours() {
    timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp "$EMU" "$@"
}
run_qemu() {
    timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp QEMU_LD_PREFIX="$ROOT_ABS" "$QEMU" -L "$ROOT" "$@"
}
# run_qemu_proot — the reference presents GUEST paths (proot maps the
# guest namespace and -q prepends qemu to foreign execs). Used where the
# guest-visible program path matters (ld.so error messages print
# AT_EXECFN): plain qemu invoked with a host path presents the host
# path, which is a different (also legitimate) invocation style.
run_qemu_proot() {
    timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp \
        tests/bin/proot -r "$ROOT_ABS" -q "$QEMU" -w / \
        -b /lib64 -b /lib/x86_64-linux-gnu "$@"
}

if [ ! -x "$EMU" ]; then
    echo "dynamic.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi
if [ ! -d "$ROOT" ]; then
    echo "dynamic.sh: $ROOT missing (see tests/README.md)" >&2
    exit 1
fi

# check BIN — compare `BIN --version` byte-exact (stdout + exit code)
check() {
    bin=$1
    name=$(basename "$bin")
    o_out=$(mktemp); q_out=$(mktemp)
    run_ours --root "$ROOT" "$bin" --version >"$o_out" 2>/dev/null
    o_code=$?
    run_qemu "$bin" --version >"$q_out" 2>/dev/null
    q_code=$?
    if [ "$o_code" != "$q_code" ] || [ "$q_code" != 0 ]; then
        echo "FAIL $name: exit code $o_code, qemu $q_code" >&2
        fail=1
    elif ! cmp -s "$o_out" "$q_out"; then
        echo "FAIL $name: stdout differs from qemu" >&2
        diff "$q_out" "$o_out" | head -5 >&2
        fail=1
    else
        echo "PASS $name --version (exit $o_code, byte-exact vs qemu)"
    fi
    rm -f "$o_out" "$q_out"
}

for b in nurlc nurlpkg; do
    bin=$ROOT/nurl/build/$b
    if [ ! -f "$bin" ]; then
        echo "FAIL $b: $bin missing" >&2
        fail=1
        continue
    fi
    check "$bin"
done

# libc-from-rootfs proof: hide the rootfs libc.so.6, require failure
# with ld.so's own message and exit 127, then restore and require
# success again. The trap restores the file on any exit path.
LIBC=$ROOT/usr/lib/aarch64-linux-gnu/libc.so.6
HIDDEN=$ROOT/usr/lib/aarch64-linux-gnu/libc.so.6.dynamic-sh-hidden
if [ -f "$LIBC" ]; then
    restore() {
        if [ -f "$HIDDEN" ]; then mv "$HIDDEN" "$LIBC"; fi
    }
    trap restore EXIT INT TERM
    mv "$LIBC" "$HIDDEN"
    o_out=$(mktemp); o_err=$(mktemp); q_out=$(mktemp); q_err=$(mktemp)
    run_ours --root "$ROOT" "$ROOT/nurl/build/nurlpkg" --version >"$o_out" 2>"$o_err"
    o_code=$?
    run_qemu_proot /nurl/build/nurlpkg --version >"$q_out" 2>"$q_err"
    q_code=$?
    if [ "$o_code" != 127 ] || [ "$q_code" != 127 ]; then
        echo "FAIL libc-hidden: exit codes ours=$o_code qemu=$q_code, want 127" >&2
        fail=1
    elif ! cmp -s "$o_err" "$q_err"; then
        echo "FAIL libc-hidden: ld.so error message differs from qemu" >&2
        diff "$q_err" "$o_err" | head -5 >&2
        fail=1
    else
        echo "PASS libc-hidden: ld.so reports missing libc.so.6, exit 127 (byte-exact vs qemu)"
    fi
    rm -f "$o_out" "$o_err" "$q_out" "$q_err"
    restore
    trap - EXIT INT TERM
    o_out=$(mktemp)
    run_ours --root "$ROOT" "$ROOT/nurl/build/nurlpkg" --version >"$o_out" 2>/dev/null
    o_code=$?
    if [ "$o_code" != 0 ]; then
        echo "FAIL libc-restored: exit code $o_code, want 0" >&2
        fail=1
    else
        echo "PASS libc-restored: nurlpkg --version works again (exit 0)"
    fi
    rm -f "$o_out"
else
    echo "FAIL libc proof: $LIBC missing" >&2
    fail=1
fi

# curl -sV — regression guard. ld.so loads libcurl/libssl/libcrypto
# whose .bss overlaps file bytes (the file pages carry non-segment
# bytes past filesz, e.g. the build-id note); before the sys_mmap
# zeroing fix those bytes landed in bss and glibc's stdio-handle
# validation aborted with "Fatal error: glibc detected an invalid
# stdio handle". Byte-exact vs qemu proves the whole ld.so load path.
CURL=$ROOT/usr/bin/curl
if [ -f "$CURL" ]; then
    o_out=$(mktemp); q_out=$(mktemp)
    run_ours --root "$ROOT" "$CURL" -sV >"$o_out" 2>/dev/null
    o_code=$?
    run_qemu "$CURL" -sV >"$q_out" 2>/dev/null
    q_code=$?
    if [ "$o_code" != "$q_code" ] || [ "$q_code" != 0 ]; then
        echo "FAIL curl -sV: exit code $o_code, qemu $q_code" >&2
        fail=1
    elif ! cmp -s "$o_out" "$q_out"; then
        echo "FAIL curl -sV: stdout differs from qemu" >&2
        diff "$q_out" "$o_out" | head -5 >&2
        fail=1
    else
        echo "PASS curl -sV (exit $o_code, byte-exact vs qemu)"
    fi
    rm -f "$o_out" "$q_out"
else
    echo "FAIL curl: $CURL missing" >&2
    fail=1
fi

if [ "$fail" = 0 ]; then
    echo "dynamic.sh: ALL PASS"
else
    echo "dynamic.sh: FAILURES" >&2
fi
exit "$fail"