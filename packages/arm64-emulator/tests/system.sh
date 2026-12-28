#!/bin/sh
# tests/system.sh — boot the bare-metal guests in system mode.
#
# Builds the flat-binary guests in tests/guests/baremetal/ with clang
# (lld, --oformat=binary, --build-id=none), verifies every code word
# decodes with the a64 toolkit (decode_check.nu, diffed against the
# committed .decode files), then runs the built emulator on each guest
# and checks stdout byte-exact, the exit code, and the stop message:
#
#   hello.bin  prints "hello from bare metal aarch64\n" via the PL011
#              UART at 0x09000000, then stops via the test finisher at
#              0x04000000 with exit code 0
#   fin7.bin   stops via the finisher with exit code 7
#   fault.bin  stores to unmapped 0x10000000 → named memory fault,
#              exit 1 (not a crash)
#
# Also checks: --load at a different address (the guest is
# position-independent: adr is PC-relative), --mem 64 (devices route
# outside the RAM window too), and --fuel in system mode.
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: clang with the AArch64 target and lld, and a built
# ./arm64-emulator (nurlpkg build).

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
BM=tests/guests/baremetal
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
DECODE_CHECK=$WORK/decode_check
fail=0

pass() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fail=1; }

# ── build the guests ────────────────────────────────────────────────
for g in hello fin7 fault; do
    if ! clang --target=aarch64-linux-gnu -nostdlib -static -fuse-ld=lld \
        -Wl,--oformat=binary,--build-id=none "$BM/$g.S" -o "$BM/$g.bin"; then
        echo "FAIL assemble $g"
        exit 1
    fi
done

# ── build decode_check ──────────────────────────────────────────────
if ! "${NURL:-nurl}" "$BM/decode_check.nu" "$DECODE_CHECK" > /dev/null 2>&1; then
    echo "FAIL build decode_check"
    exit 1
fi

# ── every code word must decode; diff against the committed .decode ─
check_decode() {
    # $1 = guest name, $2 = code word count
    if ! "$DECODE_CHECK" "$BM/$1.bin" "$2" > $WORK/$1.decode 2>&1; then
        bad "$1 decode (a word failed a64_decode)"
        return
    fi
    if diff -q "$BM/$1.decode" $WORK/$1.decode > /dev/null 2>&1; then
        pass "$1 decode ($2 words, matches committed .decode)"
    else
        bad "$1 decode (disassembly differs from committed .decode)"
        diff "$BM/$1.decode" $WORK/$1.decode | head -10
    fi
}
check_decode hello 11
check_decode fin7 4
check_decode fault 4

# ── run the guests ──────────────────────────────────────────────────
run() {
    # $1 = name (for the err capture file), $2... = emulator args
    name=$1; shift
    "$EMU" "$@" > "$WORK/$name.out" 2> "$WORK/$name.err"
    ERRCODE=$?
    OUT=$(cat "$WORK/$name.out")  # for messages: the file is what is compared
    ERR=$(cat "$WORK/$name.err")
}

# hello: exact stdout, exit 0 via the finisher
run hello --system "$BM/hello.bin"
printf 'hello from bare metal aarch64\n' > $WORK/hello.want
if cmp -s "$WORK/$name.out" "$WORK/hello.want" && [ "$ERRCODE" = 0 ]; then
    pass "hello (exit 0 via finisher, stdout byte-exact)"
else
    bad "hello (exit=$ERRCODE stdout='$OUT')"
fi
case "$ERR" in
    *"finisher: exit code 0"*) pass "hello finisher message" ;;
    *) bad "hello finisher message (stderr='$ERR')" ;;
esac

# fin7: exit code 7 via the finisher
run fin7 --system "$BM/fin7.bin"
if [ "$ERRCODE" = 7 ] && [ ! -s "$WORK/fin7.out" ]; then
    pass "fin7 (exit 7 via finisher)"
else
    bad "fin7 (exit=$ERRCODE stdout='$OUT')"
fi
case "$ERR" in
    *"finisher: exit code 7"*) pass "fin7 finisher message" ;;
    *) bad "fin7 finisher message (stderr='$ERR')" ;;
esac

# fault: unmapped store → named fault, exit 1, not a crash
run fault --system "$BM/fault.bin"
if [ "$ERRCODE" = 1 ]; then
    pass "fault (exit 1 on unmapped store)"
else
    bad "fault (exit=$ERRCODE, want 1)"
fi
case "$ERR" in
    *"stopped: mem: write32 outside window at address 268435456"*) pass "fault named memory fault" ;;
    *) bad "fault named memory fault (stderr='$ERR')" ;;
esac

# --load at a different address: the guest is position-independent
run hello_load --system --load 0x100000 "$BM/hello.bin"
if cmp -s "$WORK/$name.out" "$WORK/hello.want" && [ "$ERRCODE" = 0 ]; then
    pass "hello --load 0x100000 (position-independent guest)"
else
    bad "hello --load 0x100000 (exit=$ERRCODE stdout='$OUT')"
fi

# --mem 64: the device pages lie outside the smaller RAM window and
# must still route to the devices
run hello_mem64 --system --mem 64 "$BM/hello.bin"
if cmp -s "$WORK/$name.out" "$WORK/hello.want" && [ "$ERRCODE" = 0 ]; then
    pass "hello --mem 64 (devices outside the RAM window)"
else
    bad "hello --mem 64 (exit=$ERRCODE stdout='$OUT')"
fi

# --fuel in system mode stops a runaway guest with the named reason
run hello_fuel --system --fuel 5 "$BM/hello.bin"
if [ "$ERRCODE" = 1 ]; then
    pass "system --fuel 5 (exit 1)"
else
    bad "system --fuel 5 (exit=$ERRCODE, want 1)"
fi
case "$ERR" in
    *"fuel exhausted after 5 instructions"*) pass "system fuel stop message" ;;
    *) bad "system fuel stop message (stderr='$ERR')" ;;
esac

# user mode rejects nothing new: --root with --system is refused
run badroot --system --root / "$BM/hello.bin"
if [ "$ERRCODE" = 2 ]; then
    pass "--root with --system refused (exit 2)"
else
    bad "--root with --system (exit=$ERRCODE, want 2)"
fi

echo "---"
if [ "$fail" = 0 ]; then
    echo "system: all checks pass"
else
    echo "system: FAILURES present"
fi
exit "$fail"