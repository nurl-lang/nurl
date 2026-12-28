#!/bin/sh
# tests/httpfetch.sh — a real aarch64 curl
# inside the emulator fetches http://reg.nurl-lang.org/index/nq.json
# and https://reg.nurl-lang.org/index/nq.json (TLS
# handshake as guest code in the rootfs OpenSSL) over a host-proxied
# TCP socket, with glibc resolver threads (clone/futex/eventfd2) doing
# the name resolution from the rootfs /etc/hosts, and the output is
# byte-exact against the qemu-aarch64 reference run in the same
# controlled environment.
#
# This exercises the whole stack end to end: PT_INTERP dynamic loading,
# ld.so relocations as guest code, the NEON string routines (glibc
# strcspn's table load via ld1 multi-structure — the esize>1 byte
# transfer fix), the URL parser, the resolver threads, the socket
# proxy (socket/connect/send/recv/ppoll/getsockopt on PF_INET TCP),
# and the guestfs file reads.
#
# Requires: a built ./arm64-emulator, qemu-aarch64, the rootfs at
# tests/rootfs-arm64 (with /etc/hosts pinning reg.nurl-lang.org), and
# network reachability of reg.nurl-lang.org (the registry also serves
# plain HTTP). The committed tests/expected/nq_http.json and
# tests/expected/nq_https.json are the reference captures; the live
# qemu comparison is the primary check.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
ROOT=tests/rootfs-arm64
ROOT_ABS=$PWD/$ROOT
QEMU=qemu-aarch64
fail=0

run_ours() {
    timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp "$EMU" --mem 512 "$@"
}
run_qemu() {
    timeout 300 env -i PATH="/usr/bin:/bin" HOME=/tmp QEMU_LD_PREFIX="$ROOT_ABS" "$QEMU" -L "$ROOT" "$@"
}

if [ ! -x "$EMU" ]; then
    echo "httpfetch.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi
CURL=$ROOT/usr/bin/curl
if [ ! -f "$CURL" ]; then
    echo "httpfetch.sh: $CURL missing" >&2
    exit 1
fi

check_fetch() {
    # $1 = scheme (http|https), $2 = committed fixture name
    url="$1://reg.nurl-lang.org/index/nq.json"
    o_out=$(mktemp); q_out=$(mktemp)
    run_ours --root "$ROOT" "$CURL" -s "$url" >"$o_out" 2>/dev/null
    o_code=$?
    run_qemu "$CURL" -s "$url" >"$q_out" 2>/dev/null
    q_code=$?

    if [ "$o_code" != "$q_code" ]; then
        echo "FAIL $1 fetch: exit code $o_code, qemu $q_code" >&2
        fail=1
    elif ! cmp -s "$o_out" "$q_out"; then
        echo "FAIL $1 fetch: stdout differs from qemu" >&2
        diff "$q_out" "$o_out" | head -5 >&2
        fail=1
    elif ! cmp -s "$o_out" "tests/expected/$2"; then
        echo "FAIL $1 fetch: stdout differs from committed tests/expected/$2" >&2
        fail=1
    else
        echo "PASS $1 fetch (exit $o_code, $(wc -c <"$o_out") bytes, byte-exact vs qemu and committed expected)"
    fi
    rm -f "$o_out" "$q_out"
}

check_fetch http nq_http.json
check_fetch https nq_https.json

if [ "$fail" = 0 ]; then
    echo "httpfetch.sh: ALL PASS"
else
    echo "httpfetch.sh: FAIL" >&2
fi
exit "$fail"