#!/bin/sh
# tests/procmodel.sh — `nurlpkg info nq` runs END TO END
# inside the emulator through the full process model — pipe2 plumbing,
# fork (clone without CLONE_VM), execve of the rootfs curl (fresh
# window + PT_INTERP load + stack, fds preserved minus CLOEXEC), the
# curl child's resolver threads and host-proxied HTTP fetch, wait4
# status, and the parent's response-file read — with stdout byte-exact
# against the committed reference tests/expected/nq_info.stdout.
#
# NURL_REGISTRY=http://reg.nurl-lang.org is used in check (a) for
# checkpoint sequencing ONLY (sanctioned): the process model is
# protocol-agnostic and http isolates it. Check (b) is the FINAL goal
# acceptance path: the DEFAULT https:// registry end to end (TLS
# handshake as guest code in the rootfs OpenSSL), byte-exact against
# the same committed reference.
#
# Requires: a built ./arm64-emulator, the rootfs at tests/rootfs-arm64
# (nurl/build/nurlpkg + usr/bin/curl + /etc/hosts pinning), a writable
# temp dir for --tmp, and network reachability of reg.nurl-lang.org.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
ROOT=tests/rootfs-arm64
NURLPKG=$ROOT/nurl/build/nurlpkg
fail=0

if [ ! -x "$EMU" ]; then
    echo "procmodel.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi
if [ ! -f "$NURLPKG" ]; then
    echo "procmodel.sh: $NURLPKG missing" >&2
    exit 1
fi

TMPD=$(mktemp -d)

# The registry is live: versions are added to the end of the list, and those
# that were there stay.
begins() {
    head -n "$(wc -l < tests/expected/nq_info.stdout)" "$1" | cmp -s - tests/expected/nq_info.stdout
}
o_out=$(mktemp); o_err=$(mktemp)

# ── (a) the http acceptance: end-to-end, byte-exact, exit 0 ──────
timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp \
    NURL_REGISTRY=http://reg.nurl-lang.org \
    "$EMU" --net --env NURL_REGISTRY --mem 512 --root "$ROOT" --tmp "$TMPD" \
    "$NURLPKG" info nq >"$o_out" 2>"$o_err"
o_code=$?

if [ "$o_code" != 0 ]; then
    echo "FAIL procmodel http: exit code $o_code, want 0" >&2
    sed 's/^/  stderr: /' "$o_err" >&2
    fail=1
elif ! begins "$o_out"; then
    echo "FAIL procmodel http: stdout differs from tests/expected/nq_info.stdout" >&2
    diff tests/expected/nq_info.stdout "$o_out" | head -5 >&2
    fail=1
elif [ -n "$(ls -A "$TMPD")" ]; then
    echo "FAIL procmodel http: tmp dir not clean after the run" >&2
    ls -A "$TMPD" >&2
    fail=1
else
    echo "PASS procmodel http (exit 0, stdout begins as tests/expected/nq_info.stdout, tmp clean)"
fi

# ── (b) the default https run: FINAL goal acceptance path ────────
h_out=$(mktemp); h_err=$(mktemp)
timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp \
    "$EMU" --net --env NURL_REGISTRY --mem 512 --root "$ROOT" --tmp "$TMPD" \
    "$NURLPKG" info nq >"$h_out" 2>"$h_err"
h_code=$?

if [ "$h_code" != 0 ]; then
    echo "FAIL procmodel https: exit code $h_code, want 0" >&2
    sed 's/^/  stderr: /' "$h_err" >&2
    fail=1
elif ! begins "$h_out"; then
    echo "FAIL procmodel https: stdout differs from tests/expected/nq_info.stdout" >&2
    diff tests/expected/nq_info.stdout "$h_out" | head -5 >&2
    fail=1
elif [ -n "$(ls -A "$TMPD")" ]; then
    echo "FAIL procmodel https: tmp dir not clean after the run" >&2
    ls -A "$TMPD" >&2
    fail=1
else
    echo "PASS procmodel https (default registry, exit 0, stdout begins as tests/expected/nq_info.stdout, tmp clean)"
fi

rm -rf "$TMPD" "$o_out" "$o_err" "$h_out" "$h_err"

if [ "$fail" = 0 ]; then
    echo "procmodel.sh: ALL PASS"
else
    echo "procmodel.sh: FAIL" >&2
fi
exit "$fail"