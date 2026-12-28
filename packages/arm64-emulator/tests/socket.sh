#!/bin/sh
# tests/socket.sh — the socket proxy (PF_INET TCP client).
#
# Assembles the static freestanding guest tests/guests/socktest.s, starts
# a host echo server on 127.0.0.1:8377 (tests/echo_server.py), and runs
# the guest under BOTH:
#   - qemu-aarch64 in a clean env (the reference: qemu-user proxies the
#     socket syscalls to the same host server), and
#   - our emulator,
# requiring byte-identical stdout and identical exit codes. The guest
# itself checks the round-trip (socket→connect→send→recv echo→EOF→close)
# and the closed-port path (connect to 8379 must return exactly
# -ECONNREFUSED = -111); any mismatch exits with a distinct code 11..18.
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: a built ./arm64-emulator, clang+lld (aarch64), qemu-aarch64,
# python3.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
GUEST=tests/guests/socktest
PORT=8377
CLOSED_PORT=8379
fail=0

if [ ! -x "$EMU" ]; then
    echo "socket.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi

# assemble the guest
clang --target=aarch64-linux-gnu -nostdlib -static -fuse-ld=lld \
    "$GUEST.s" -o "$GUEST.elf" || {
    echo "FAIL socktest: clang assembly failed" >&2
    exit 1
}

# the closed-port phase requires nothing listening on 8379
if python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); sys.exit(0 if s.connect_ex(('127.0.0.1',$CLOSED_PORT))==0 else 1)"; then
    echo "FAIL socket.sh: port $CLOSED_PORT is in use; the closed-port phase needs it free" >&2
    exit 1
fi

# start the echo server and wait until it accepts
python3 tests/echo_server.py "$PORT" &
SRV=$!
trap 'kill $SRV 2>/dev/null' EXIT INT TERM
ready=0
i=0
while [ "$i" -lt 50 ]; do
    if python3 -c "import socket; s=socket.socket(); s.settimeout(0.2); s.connect(('127.0.0.1',$PORT)); s.close()" 2>/dev/null; then
        ready=1; break
    fi
    i=$((i+1)); sleep 0.1
done
if [ "$ready" != 1 ]; then
    echo "FAIL socket.sh: echo server on $PORT did not come up" >&2
    exit 1
fi

q_out=$(mktemp); o_out=$(mktemp); q_err=$(mktemp); o_err=$(mktemp)

# reference: qemu-user in a clean env, proxying to the same host server
env -i PATH=/usr/bin:/bin qemu-aarch64 "$GUEST.elf" >"$q_out" 2>"$q_err"
q_rc=$?

# ours, also in a clean env (the emulator forwards its env to the guest)
env -i PATH=/usr/bin:/bin HOME=/tmp "$EMU" "$GUEST.elf" >"$o_out" 2>"$o_err"
o_rc=$?

kill $SRV 2>/dev/null
trap - EXIT INT TERM

if [ "$q_rc" != 0 ]; then
    echo "FAIL socktest: qemu reference exit $q_rc (want 0) — server/guest problem" >&2
    fail=1
elif [ "$o_rc" != "$q_rc" ]; then
    echo "FAIL socktest: exit code ours=$o_rc qemu=$q_rc" >&2
    fail=1
elif ! cmp -s "$q_out" "$o_out"; then
    echo "FAIL socktest: stdout differs from qemu" >&2
    diff "$q_out" "$o_out" | head -5 >&2
    fail=1
elif ! printf 'PING' | cmp -s - "$o_out"; then
    echo "FAIL socktest: stdout is not exactly PING" >&2
    fail=1
else
    echo "PASS socktest (exit $o_rc, stdout byte-exact vs qemu, closed-port errno exact)"
fi
if [ -s "$o_err" ]; then
    echo "note: emulator stderr:" >&2
    head -3 "$o_err" >&2
fi
rm -f "$q_out" "$o_out" "$q_err" "$o_err"

if [ "$fail" = 0 ]; then
    echo "socket.sh: ALL PASS"
else
    echo "socket.sh: FAILURES" >&2
fi
exit "$fail"
